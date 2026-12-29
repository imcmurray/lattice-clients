import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';

import 'validation.dart';

/// The app-private directory holding the encrypted identity file.
Future<String> identityDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/lattice');
  await dir.create(recursive: true);
  return dir.path;
}

/// Wraps the platform keystore (Android Keystore / iOS Keychain / libsecret on
/// Linux / Credential Manager on Windows) to hold the high-entropy passphrase
/// that decrypts the age identity file. The passphrase never leaves the device
/// and is never shown to the user.
class SecureStore {
  SecureStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _key = 'lattice_identity_passphrase';

  Future<String?> getPassphrase() => _storage.read(key: _key);

  Future<String> getOrCreatePassphrase() async {
    final existing = await _storage.read(key: _key);
    if (isUsablePassphrase(existing)) return existing!;
    final created = _randomPassphrase();
    await _storage.write(key: _key, value: created);
    return created;
  }

  Future<void> clear() => _storage.delete(key: _key);

  String _randomPassphrase() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64Url.encode(bytes);
  }
}

/// Biometric / device-credential gate. On a device without any authentication
/// (e.g. Linux desktop), [available] is false and [authenticate] passes — the
/// keystore itself is the protection there. Otherwise only a successful prompt
/// passes.
class AuthService {
  AuthService([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// [onFailed] runs once when the result is false for any reason other than
  /// a cancellation by the user or the system.
  Future<bool> authenticate(String reason, {void Function()? onFailed}) async {
    if (!await available()) return true;
    var passed = false;
    var cancelled = false;
    try {
      passed = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (e) {
      // Only these two are cancellations; any other code is a failure.
      cancelled = e.code == LocalAuthExceptionCode.userCanceled ||
          e.code == LocalAuthExceptionCode.systemCanceled;
    } catch (_) {
      // Any other error is a failure too.
    }
    if (!passed && !cancelled) onFailed?.call();
    return passed;
  }
}

/// System notifications for node activity (incoming messages, peer connections).
///
/// Local notifications only — Lattice is serverless, so events come from the
/// on-device node, not a push backend. We notify only while the app is *not*
/// foreground (no point popping a banner over the screen you're looking at).
/// True delivery while the app is killed needs a foreground service (future).
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _id = 0;
  static const String _channelId = 'lattice_events';
  static const String _channelName = 'Lattice activity';

  /// Updated by the app's lifecycle observer; we only notify when false.
  static bool appResumed = true;

  static Future<void> init() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const linux = LinuxInitializationSettings(defaultActionName: 'Open');
    // Windows toasts via flutter_local_notifications_windows. The GUID is a
    // stable per-app identifier (any fixed GUID works); appUserModelId ties the
    // toasts to this app in Action Center.
    const windows = WindowsInitializationSettings(
      appName: 'Lattice Node',
      appUserModelId: 'dev.lattice.node',
      guid: '5f3c9a1e-8b2d-4e7a-9c1f-2a6b4d8e0c31',
    );
    const settings = InitializationSettings(
      android: android,
      linux: linux,
      windows: windows,
    );
    try {
      await _plugin.initialize(settings: settings);
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl
          ?.createNotificationChannel(const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Incoming messages and peer connections',
        importance: Importance.high,
      ));
      await androidImpl?.requestNotificationsPermission();
      _ready = true;
    } catch (_) {
      _ready = false; // unsupported platform — silently no-op
    }
  }

  /// Post a notification, but only when the app is backgrounded.
  static Future<void> notifyBackground(String title, String body) async {
    if (!_ready || appResumed) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        importance: Importance.high,
        priority: Priority.high,
      ),
      linux: LinuxNotificationDetails(),
      windows: WindowsNotificationDetails(),
    );
    _id = (_id + 1) % 100000;
    try {
      await _plugin.show(
        id: _id,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {}
  }
}

/// The platform check and the plugin calls ForegroundService uses; replaced in
/// tests.
class ForegroundPlugin {
  const ForegroundPlugin();

  bool get supported => Platform.isAndroid || Platform.isIOS;

  Future<bool> get isRunning => FlutterForegroundTask.isRunningService;

  Future<void> startService() => FlutterForegroundTask.startService(
        serviceId: 4242,
        notificationTitle: 'Lattice Node — online',
        notificationText: 'Reachable for peer connections',
        // Must match the manifest's foregroundServiceType; without it Android 14
        // starts the service with no type and tears it down ("Stop FGS timeout").
        serviceTypes: const [ForegroundServiceTypes.dataSync],
        callback: foregroundStartCallback,
      );

  Future<void> stopService() => FlutterForegroundTask.stopService();

  Future<bool> get isIgnoringBatteryOptimizations =>
      FlutterForegroundTask.isIgnoringBatteryOptimizations;

  Future<void> requestIgnoreBatteryOptimization() =>
      FlutterForegroundTask.requestIgnoreBatteryOptimization();
}

/// Foreground service that keeps the P2P node alive while the app is
/// backgrounded. Android freezes cached processes within seconds, which stops
/// the iroh node entirely — a typed foreground service (dataSync) exempts the
/// process from freezing so messages keep arriving and notifications fire.
///
/// Tied to the ONLINE toggle: started when the node goes online, stopped when
/// it goes offline. Swiping the app away stops the service (and the node) — a
/// node running in the UI isolate can't outlive the activity.
///
/// [start] starts the service first and only then asks to be exempt from battery
/// optimization: the request completes only when the user answers, and the app
/// can be left with the question open, so the service must not wait for it.
///
/// The running checks, starts and stops run one at a time, in call order. The
/// question is not part of that sequence, so [stop] never waits for the answer.
class ForegroundService {
  ForegroundService([ForegroundPlugin? plugin])
      : _plugin = plugin ?? const ForegroundPlugin();

  static final ForegroundService instance = ForegroundService();

  final ForegroundPlugin _plugin;

  /// Completes when the last queued service call has finished.
  Future<void> _turn = Future<void>.value();

  /// Whether the battery-optimization question is being handled.
  bool _asking = false;

  static void init() {
    if (!const ForegroundPlugin().supported) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'lattice_service',
        channelName: 'Lattice node',
        channelDescription: 'Keeps your node online in the background',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: taskOptions(),
    );
  }

  /// The task options [init] passes to the plugin.
  @visibleForTesting
  static ForegroundTaskOptions taskOptions() => ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
        // No stopWithTask: it would also stop the service on every app pause.
        // The manifest sets it, and the plugin reads that only while unset here.
      );

  /// Starts the service unless it is already running. After a start, asks for
  /// the battery exemption if needed; the returned future then completes when
  /// the question ends.
  Future<void> start() async {
    if (!_plugin.supported) return;
    final started = await _inTurn(() async {
      if (await _plugin.isRunning) return false;
      await _plugin.startService();
      return true;
    });
    // Outside the turn: stop() must not wait for the answer.
    if (started) await _askForExemption();
  }

  Future<void> stop() async {
    if (!_plugin.supported) return;
    await _inTurn(() async {
      if (await _plugin.isRunning) await _plugin.stopService();
    });
  }

  /// Runs [call] after the earlier ones have finished, also when one failed.
  Future<T> _inTurn<T>(Future<T> Function() call) {
    final result = _turn.then((_) => call());
    _turn = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Asks to be exempt from battery optimization (Doze), unless a question is
  /// already open: a foreground service keeps the process alive, but Doze still
  /// throttles its *network* — the exemption is what lets the connection stay up
  /// in the background.
  Future<void> _askForExemption() async {
    if (_asking) return;
    _asking = true;
    try {
      if (!await _plugin.isIgnoringBatteryOptimizations) {
        await _plugin.requestIgnoreBatteryOptimization();
      }
    } catch (_) {
      // The service runs either way.
    } finally {
      _asking = false;
    }
  }
}

/// Entry point for the foreground service's task isolate. The node itself runs
/// in the main isolate (kept alive by the service); this handler is a no-op
/// placeholder the plugin requires.
@pragma('vm:entry-point')
void foregroundStartCallback() {
  FlutterForegroundTask.setTaskHandler(_LatticeTaskHandler());
}

class _LatticeTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
