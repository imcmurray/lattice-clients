import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/services.dart';

/// Records every plugin call. [startGate], [stopGate] and [question] hold the
/// matching call open until completed.
class FakePlugin extends Fake implements ForegroundPlugin {
  final List<String> calls = [];

  bool isSupported = true;
  bool running = false;
  bool exempt = false;

  Completer<void>? startGate;
  Completer<void>? stopGate;
  Completer<void>? question;

  Object? isRunningError;
  Object? startError;
  Object? stopError;
  Object? checkError;
  Object? requestError;

  int count(String name) => calls.where((c) => c == name).length;

  @override
  bool get supported => isSupported;

  @override
  Future<bool> get isRunning async {
    calls.add('isRunning');
    if (isRunningError != null) throw isRunningError!;
    return running;
  }

  @override
  Future<void> startService() async {
    calls.add('startService');
    if (startGate != null) await startGate!.future;
    if (startError != null) throw startError!;
    running = true;
    calls.add('started');
  }

  @override
  Future<void> stopService() async {
    calls.add('stopService');
    if (stopGate != null) await stopGate!.future;
    if (stopError != null) throw stopError!;
    running = false;
    calls.add('stopped');
  }

  @override
  Future<bool> get isIgnoringBatteryOptimizations async {
    calls.add('checkExemption');
    if (checkError != null) throw checkError!;
    return exempt;
  }

  @override
  Future<void> requestIgnoreBatteryOptimization() async {
    calls.add('ask');
    if (question != null) await question!.future;
    if (requestError != null) throw requestError!;
  }
}

void main() {
  late FakePlugin plugin;
  late ForegroundService service;

  setUp(() {
    plugin = FakePlugin();
    service = ForegroundService(plugin);
  });

  group('order of start and question', () {
    test('the service is started before the question is asked', () async {
      plugin.question = Completer<void>(); // never completed

      unawaited(service.start());
      await pumpEventQueue();

      expect(plugin.count('startService'), 1);
      expect(plugin.running, isTrue);
      expect(plugin.calls, [
        'isRunning',
        'startService',
        'started',
        'checkExemption',
        'ask',
      ]);
    });

    test('nothing is checked or asked while the start is in progress',
        () async {
      plugin.startGate = Completer<void>();
      plugin.question = Completer<void>();

      unawaited(service.start());
      await pumpEventQueue();

      expect(plugin.count('startService'), 1);
      expect(plugin.count('checkExemption'), 0);
      expect(plugin.count('ask'), 0);

      plugin.startGate!.complete();
      await pumpEventQueue();

      expect(plugin.count('ask'), 1);
    });

    test('the future of the asking start completes when the question ends',
        () async {
      plugin.question = Completer<void>();
      var done = false;

      unawaited(service.start().then((_) => done = true));
      await pumpEventQueue();
      expect(done, isFalse);

      plugin.question!.complete();
      await pumpEventQueue();
      expect(done, isTrue);
    });
  });

  group('overlapping starts', () {
    test('two starts give one start and one question', () async {
      plugin.question = Completer<void>();

      unawaited(service.start());
      unawaited(service.start());
      await pumpEventQueue();

      expect(plugin.count('startService'), 1);
      expect(plugin.count('ask'), 1);
    });

    test('a second start while the first start is held gives one of each',
        () async {
      plugin.startGate = Completer<void>();
      plugin.question = Completer<void>();

      unawaited(service.start());
      await pumpEventQueue();
      unawaited(service.start());
      await pumpEventQueue();
      expect(plugin.count('startService'), 1);

      plugin.startGate!.complete();
      await pumpEventQueue();

      expect(plugin.count('startService'), 1);
      expect(plugin.count('ask'), 1);
      expect(plugin.running, isTrue);
    });
  });

  group('exemption', () {
    test('an exempt app is started and never asked', () async {
      plugin.exempt = true;

      await service.start();

      expect(plugin.count('startService'), 1);
      expect(plugin.count('ask'), 0);
      expect(plugin.running, isTrue);
    });

    test('a running service is neither started nor asked about', () async {
      plugin.running = true;

      await service.start();

      expect(plugin.calls, ['isRunning']);
    });

    test('a failing request leaves the service running', () async {
      plugin.requestError = StateError('request');

      await expectLater(service.start(), completes);

      expect(plugin.count('ask'), 1);
      expect(plugin.running, isTrue);
      expect(plugin.count('stopService'), 0);
      expect(plugin.count('startService'), 1);
    });

    test('a failing exemption check leaves the service running', () async {
      plugin.checkError = StateError('check');

      await expectLater(service.start(), completes);

      expect(plugin.count('checkExemption'), 1);
      expect(plugin.count('ask'), 0);
      expect(plugin.running, isTrue);
      expect(plugin.count('stopService'), 0);
      expect(plugin.count('startService'), 1);
    });

    test('a later start may ask again after a refusal', () async {
      await service.start();
      await service.stop();
      await service.start();

      expect(plugin.count('startService'), 2);
      expect(plugin.count('ask'), 2);
    });

    test('a later start may ask again after a failed request', () async {
      plugin.requestError = StateError('request');

      await service.start();
      await service.stop();
      await service.start();

      expect(plugin.count('ask'), 2);
    });

    test('a later start may ask again after a failed check', () async {
      plugin.checkError = StateError('check');
      await service.start();
      await service.stop();

      plugin.checkError = null;
      await service.start();

      expect(plugin.count('ask'), 1);
    });
  });

  group('stop', () {
    test('stop with the question open stops at once, and stays stopped',
        () async {
      plugin.question = Completer<void>();
      unawaited(service.start());
      await pumpEventQueue();
      expect(plugin.count('ask'), 1);

      await service.stop();
      expect(plugin.count('stopService'), 1);
      expect(plugin.running, isFalse);

      plugin.question!.complete();
      await pumpEventQueue();

      expect(plugin.count('startService'), 1);
      expect(plugin.count('stopService'), 1);
      expect(plugin.running, isFalse);
    });

    test('stop during a held start stops the service once it has started',
        () async {
      plugin.startGate = Completer<void>();
      plugin.question = Completer<void>();
      unawaited(service.start());
      await pumpEventQueue();

      var stopped = false;
      unawaited(service.stop().then((_) => stopped = true));
      await pumpEventQueue();
      expect(stopped, isFalse);
      expect(plugin.count('stopService'), 0);

      plugin.startGate!.complete();
      await pumpEventQueue();

      expect(stopped, isTrue);
      expect(plugin.count('stopService'), 1);
      expect(plugin.running, isFalse);
      expect(plugin.calls.indexOf('started'),
          lessThan(plugin.calls.indexOf('stopService')));
    });

    test('start, stop, start with the question open asks only once', () async {
      plugin.question = Completer<void>();

      unawaited(service.start());
      await pumpEventQueue();
      await service.stop();
      unawaited(service.start());
      await pumpEventQueue();

      expect(plugin.count('startService'), 2);
      expect(plugin.count('stopService'), 1);
      expect(plugin.count('ask'), 1);
      expect(plugin.running, isTrue);
    });

    test('start, stop, start made together run in call order', () async {
      plugin.startGate = Completer<void>();
      plugin.question = Completer<void>();

      unawaited(service.start());
      unawaited(service.stop());
      unawaited(service.start());
      await pumpEventQueue();
      plugin.startGate!.complete();
      await pumpEventQueue();

      expect(
        plugin.calls.where((c) => c == 'startService' || c == 'stopService'),
        ['startService', 'stopService', 'startService'],
      );
      expect(plugin.count('ask'), 1);
      expect(plugin.running, isTrue);
    });

    test('a start made during a held stop starts the service again', () async {
      plugin.exempt = true;
      await service.start();
      plugin.stopGate = Completer<void>();

      final stopping = service.stop();
      final starting = service.start();
      await pumpEventQueue();
      expect(plugin.count('startService'), 1);

      plugin.stopGate!.complete();
      await stopping;
      await starting;

      expect(plugin.count('startService'), 2);
      expect(plugin.running, isTrue);
    });

    test('stop without a running service does not call stopService', () async {
      await service.stop();

      expect(plugin.count('stopService'), 0);
    });
  });

  group('task options', () {
    // The four arguments the app sets, and nothing else.
    ForegroundTaskOptions expected() => ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          autoRunOnBoot: false,
          allowWakeLock: true,
          allowWifiLock: true,
        );

    test('stopWithTask is left unset', () {
      expect(ForegroundService.taskOptions().stopWithTask, isNull);
    });

    test('no boot start, wake and wifi locks, no repeating event', () {
      final options = ForegroundService.taskOptions();

      expect(options.autoRunOnBoot, isFalse);
      expect(options.allowWakeLock, isTrue);
      expect(options.allowWifiLock, isTrue);
      expect(options.eventAction.toJson(),
          ForegroundTaskEventAction.nothing().toJson());
    });

    test('every other option keeps the plugin default', () {
      expect(ForegroundService.taskOptions().toJson(), expected().toJson());
    });
  });

  group('unsupported platform', () {
    test('start and stop call nothing else', () async {
      plugin.isSupported = false;

      await service.start();
      await service.stop();

      expect(plugin.calls, isEmpty);
    });
  });

  group('plugin errors', () {
    test('a failed start fails its future, asks nothing and can be retried',
        () async {
      plugin.startError = StateError('start');

      await expectLater(service.start(), throwsStateError);
      expect(plugin.count('checkExemption'), 0);
      expect(plugin.count('ask'), 0);

      plugin.startError = null;
      await service.start();

      expect(plugin.count('startService'), 2);
      expect(plugin.count('ask'), 1);
      expect(plugin.running, isTrue);
    });

    test('a stop queued behind a failing start still completes', () async {
      plugin.startGate = Completer<void>();
      plugin.startError = StateError('start');

      final failing = expectLater(service.start(), throwsStateError);
      final stopping = service.stop();
      await pumpEventQueue();
      plugin.startGate!.complete();

      await failing;
      await stopping;
      expect(plugin.count('stopService'), 0);
    });

    test('a failed stop fails its future and later calls work', () async {
      plugin.exempt = true;
      await service.start();
      plugin.stopError = StateError('stop');

      await expectLater(service.stop(), throwsStateError);

      plugin.stopError = null;
      await service.stop();
      expect(plugin.running, isFalse);
      await service.start();
      expect(plugin.running, isTrue);
    });

    test('a failed running check fails its future and later calls work',
        () async {
      plugin.exempt = true;
      plugin.isRunningError = StateError('running');

      await expectLater(service.start(), throwsStateError);
      await expectLater(service.stop(), throwsStateError);
      expect(plugin.count('startService'), 0);

      plugin.isRunningError = null;
      await service.start();
      expect(plugin.running, isTrue);
    });
  });
}
