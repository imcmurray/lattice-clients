// The identity is opened only after a successful authentication (or on a device
// without any): AuthService, AppController.unlock and the unlock screen. No
// platform channels, no native library.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/app.dart';
import 'package:lattice_node/src/screens/onboarding.dart';
import 'package:lattice_node/src/services.dart';
import 'package:lattice_node/src/state/app_controller.dart';
import 'package:lattice_node/src/theme.dart';
import 'package:local_auth/local_auth.dart';

import 'support/fake_node.dart';
import 'support/layout_checks.dart';

const String sentence = 'The unlock did not work — please try again.';
const String button = 'Unlock with biometrics';

const Set<LocalAuthExceptionCode> cancellations = <LocalAuthExceptionCode>{
  LocalAuthExceptionCode.userCanceled,
  LocalAuthExceptionCode.systemCanceled,
};

class FakeLocalAuth extends Fake implements LocalAuthentication {
  bool supported = true;
  Object? supportThrows;
  int prompts = 0;

  /// The arguments of the last prompt.
  String? reason;
  bool? biometricOnly;
  bool? persist;

  /// What the next prompts do.
  Future<bool> Function() answer = () async => true;

  void returns(bool value) => answer = () async => value;
  void fails(Object error) => answer = () async => throw error;
  void cancels() => fails(
      const LocalAuthException(code: LocalAuthExceptionCode.userCanceled));
  void locksOut() => fails(
      const LocalAuthException(code: LocalAuthExceptionCode.temporaryLockout));

  @override
  Future<bool> isDeviceSupported() async {
    final error = supportThrows;
    if (error != null) throw error;
    return supported;
  }

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object> authMessages = const <Object>[],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) {
    prompts++;
    reason = localizedReason;
    this.biometricOnly = biometricOnly;
    persist = persistAcrossBackgrounding;
    return answer();
  }
}

class FakeStore extends Fake implements SecureStore {
  int reads = 0;
  String? value;
  Object? readThrows;

  @override
  Future<String?> getPassphrase() async {
    reads++;
    final error = readThrows;
    if (error != null) throw error;
    return value;
  }
}

/// The real [AppController.unlock], starting on the lock screen.
class LockedController extends AppController {
  LockedController({
    super.store,
    super.auth,
    this.initial = const StageLocked(biometric: true),
  });

  final AppStage initial;

  @override
  AppStage build() => initial;

  void put(AppStage stage) => state = stage;
}

class Rig {
  Rig({AppStage initial = const StageLocked(biometric: true)}) {
    controller = LockedController(
        store: store, auth: AuthService(auth), initial: initial);
    container = ProviderContainer(overrides: [
      appControllerProvider.overrideWith(() => controller),
    ]);
    addTearDown(container.dispose);
    container.listen<AppStage>(
        appControllerProvider, (_, next) => stages.add(next));
    container.read(appControllerProvider.notifier);
  }

  final FakeLocalAuth auth = FakeLocalAuth();
  final FakeStore store = FakeStore();
  late final LockedController controller;
  late final ProviderContainer container;

  /// Every stage entered after the first.
  final List<AppStage> stages = <AppStage>[];

  AppStage get stage => container.read(appControllerProvider);
}

void expectLocked(AppStage stage,
    {required bool failed, bool biometric = true}) {
  expect(stage, isA<StageLocked>());
  final locked = stage as StageLocked;
  expect(locked.failed, failed);
  expect(locked.biometric, biometric);
}

void expectKeyMissing(AppStage stage) {
  expect(stage, isA<StageError>());
  expect((stage as StageError).message,
      contains('key is missing from the keystore'));
}

Future<(FakeLocalAuth, FakeStore)> pumpGate(
  WidgetTester tester, {
  Size size = const Size(1280, 900),
}) async {
  usePlatformFonts = true;
  addTearDown(() => usePlatformFonts = false);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final auth = FakeLocalAuth();
  final store = FakeStore();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appControllerProvider.overrideWith(
            () => LockedController(store: store, auth: AuthService(auth))),
      ],
      child: MaterialApp(theme: latticeTheme(), home: const BootstrapGate()),
    ),
  );
  await settle(tester);
  return (auth, store);
}

void main() {
  group('AuthService.authenticate', () {
    late FakeLocalAuth auth;
    late int failures;
    Future<bool> run() =>
        AuthService(auth).authenticate('why', onFailed: () => failures++);

    setUp(() {
      auth = FakeLocalAuth();
      failures = 0;
    });

    test('a prompt returning true passes, without onFailed', () async {
      auth.returns(true);
      expect(await run(), isTrue);
      expect(failures, 0);
      expect(auth.prompts, 1);
    });

    test('the prompt gets the reason and the same options as before', () async {
      await run();
      expect(auth.reason, 'why');
      expect(auth.biometricOnly, isFalse);
      expect(auth.persist, isTrue);
    });

    test('a prompt returning false does not pass; onFailed runs once',
        () async {
      auth.returns(false);
      expect(await run(), isFalse);
      expect(failures, 1);
    });

    for (final code in LocalAuthExceptionCode.values) {
      final calls = cancellations.contains(code) ? 0 : 1;
      test('${code.name} does not pass; onFailed runs $calls time(s)',
          () async {
        auth.fails(LocalAuthException(code: code));
        expect(await run(), isFalse);
        expect(failures, calls);
      });
    }

    final others = <String, Object>{
      'PlatformException': PlatformException(code: 'x'),
      'MissingPluginException': MissingPluginException(),
      'StateError': StateError('x'),
    };
    for (final entry in others.entries) {
      test('${entry.key} does not pass; onFailed runs once', () async {
        auth.fails(entry.value);
        expect(await run(), isFalse);
        expect(failures, 1);
      });
    }

    test('an error thrown before the future is returned does not pass',
        () async {
      auth.answer = () => throw StateError('x');
      expect(await run(), isFalse);
      expect(failures, 1);
    });

    test('onFailed is optional', () async {
      auth.returns(false);
      expect(await AuthService(auth).authenticate('why'), isFalse);
      auth.locksOut();
      expect(await AuthService(auth).authenticate('why'), isFalse);
    });

    test('an unsupported device passes without a prompt', () async {
      auth.supported = false;
      expect(await run(), isTrue);
      expect(auth.prompts, 0);
      expect(failures, 0);
    });

    test('a throwing support check passes without a prompt', () async {
      auth.supportThrows = PlatformException(code: 'x');
      expect(await run(), isTrue);
      expect(auth.prompts, 0);
      expect(failures, 0);
    });
  });

  group('AppController.unlock', () {
    for (final code in cancellations) {
      test('${code.name} stays locked, not failed, passphrase unread',
          () async {
        final rig = Rig();
        rig.auth.fails(LocalAuthException(code: code));
        await rig.controller.unlock();
        expectLocked(rig.stage, failed: false);
        expect(rig.store.reads, 0);
        expect(rig.stages, everyElement(isA<StageLocked>()));
      });
    }

    test('a lockout stays locked and failed, passphrase unread', () async {
      final rig = Rig();
      rig.auth.locksOut();
      await rig.controller.unlock();
      expectLocked(rig.stage, failed: true);
      expect(rig.store.reads, 0);
      expect(rig.stages, everyElement(isA<StageLocked>()));
    });

    test('a false result stays locked and failed, biometric kept', () async {
      final rig = Rig(initial: const StageLocked(biometric: false));
      rig.auth.returns(false);
      await rig.controller.unlock();
      expectLocked(rig.stage, failed: true, biometric: false);
      expect(rig.store.reads, 0);
    });

    test('a new attempt clears failed while its prompt is open', () async {
      final rig = Rig(
          initial: const StageLocked(biometric: false, failed: true));
      final pending = Completer<bool>();
      rig.auth.answer = () => pending.future;
      final first = rig.controller.unlock();
      await pumpEventQueue();
      expectLocked(rig.stage, failed: false, biometric: false);
      pending.complete(false);
      await first;
      expectLocked(rig.stage, failed: true, biometric: false);
    });

    test('a cancellation after a failure leaves failed false', () async {
      final rig = Rig();
      rig.auth.locksOut();
      await rig.controller.unlock();
      rig.auth.cancels();
      await rig.controller.unlock();
      expectLocked(rig.stage, failed: false);
      expect(rig.auth.prompts, 2);
    });

    test('a second call during the prompt does nothing', () async {
      final rig = Rig();
      final pending = Completer<bool>();
      rig.auth.answer = () => pending.future;
      final first = rig.controller.unlock();
      await pumpEventQueue();
      final before = rig.stages.length;
      await rig.controller.unlock();
      expect(rig.auth.prompts, 1);
      expect(rig.stages.length, before);
      pending.complete(false);
      await first;
      await rig.controller.unlock();
      expect(rig.auth.prompts, 2);
    });

    test('two calls in the same turn start one prompt', () async {
      final rig = Rig();
      final pending = Completer<bool>();
      rig.auth.answer = () => pending.future;
      final first = rig.controller.unlock();
      final second = rig.controller.unlock();
      await pumpEventQueue();
      expect(rig.auth.prompts, 1);
      pending.complete(false);
      await Future.wait(<Future<void>>[first, second]);
    });

    test('a later attempt works after an error past authentication', () async {
      final rig = Rig();
      rig.store.readThrows = StateError('keystore unavailable');
      await rig.controller.unlock();
      expect(rig.stage, isA<StageError>());
      expect((rig.stage as StageError).message,
          contains('keystore unavailable'));
      rig.controller.put(const StageLocked(biometric: true));
      await rig.controller.unlock();
      expect(rig.auth.prompts, 2);
      expect(rig.store.reads, 2);
    });

    test('does nothing when the app is not locked', () async {
      final rig = Rig(initial: const StageOnboarding());
      await rig.controller.unlock();
      expect(rig.stage, isA<StageOnboarding>());
      expect(rig.auth.prompts, 0);
      expect(rig.store.reads, 0);
      expect(rig.stages, isEmpty);
    });

    test('a successful prompt loads, then reads the passphrase once', () async {
      final rig = Rig();
      await rig.controller.unlock();
      expect(rig.store.reads, 1);
      expect(rig.stages.first, isA<StageLoading>());
      expectKeyMissing(rig.stage);
    });

    test('an unusable passphrase gives the missing-key error', () async {
      final rig = Rig();
      rig.store.value = '';
      await rig.controller.unlock();
      expect(rig.store.reads, 1);
      expectKeyMissing(rig.stage);
    });

    test('an unsupported device reads the passphrase without a prompt',
        () async {
      final rig = Rig();
      rig.auth.supported = false;
      await rig.controller.unlock();
      expect(rig.auth.prompts, 0);
      expect(rig.store.reads, 1);
      expectKeyMissing(rig.stage);
    });
  });

  group('unlock screen in BootstrapGate', () {
    testWidgets('a lockout shows the sentence; a cancelled retry removes it',
        (tester) async {
      final (auth, store) = await pumpGate(tester);
      expect(find.text(sentence), findsNothing);

      auth.locksOut();
      await tapOn(tester, find.text(button));
      expect(find.byType(UnlockScreen), findsOneWidget);
      expect(find.text(sentence), findsOneWidget);
      expect(auth.prompts, 1);

      auth.cancels();
      await tapOn(tester, find.text(button));
      expect(auth.prompts, 2);
      expect(find.byType(UnlockScreen), findsOneWidget);
      expect(find.text(sentence), findsNothing);
      expect(store.reads, 0);
    });

    testWidgets('a cancelled first attempt shows no sentence', (tester) async {
      final (auth, store) = await pumpGate(tester);
      auth.cancels();
      await tapOn(tester, find.text(button));
      expect(auth.prompts, 1);
      expect(find.byType(UnlockScreen), findsOneWidget);
      expect(find.text(button), findsOneWidget);
      expect(find.text(sentence), findsNothing);
      expect(store.reads, 0);
    });

    testWidgets('the button stays enabled and a second tap starts no prompt',
        (tester) async {
      final (auth, _) = await pumpGate(tester);
      final pending = Completer<bool>();
      auth.answer = () => pending.future;
      await tapOn(tester, find.text(button));
      final filled = find.ancestor(
          of: find.text(button),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      expect(tester.widget<ButtonStyleButton>(filled).enabled, isTrue);
      await tapOn(tester, find.text(button));
      expect(auth.prompts, 1);
      expect(find.text(sentence), findsNothing);

      pending.complete(false);
      await settle(tester);
      expect(find.text(sentence), findsOneWidget);
    });

    testWidgets('the sentence is centred, in the danger colour, by the button',
        (tester) async {
      final (auth, _) = await pumpGate(tester);
      auth.returns(false);
      await tapOn(tester, find.text(button));
      final text = tester.widget<Text>(find.text(sentence));
      expect(text.style?.color, Lx.danger);
      expect(text.textAlign, TextAlign.center);
      expect(text.maxLines, isNull);
      final buttonRect = tester.getRect(find.ancestor(
          of: find.text(button),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      final textRect = tester.getRect(find.text(sentence));
      expect(textRect.top - buttonRect.bottom, inInclusiveRange(0, 24));
      expect(textRect.center.dx, closeTo(buttonRect.center.dx, 1));
    });

    for (final size in const <Size>[Size(1280, 720), Size(375, 640)]) {
      testWidgets(
          'at ${size.width.toInt()}×${size.height.toInt()} nothing is cut',
          (tester) async {
        final (auth, _) = await pumpGate(tester, size: size);
        auth.locksOut();
        await tapOn(tester, find.text(button));
        expect(find.text(sentence), findsOneWidget);
        await tester.ensureVisible(find.text(sentence));
        await settle(tester);
        final rect = tester.getRect(find.text(sentence));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(size.height));
        expectNothingCut(tester);
        await expectButtonsReachable(tester);
      });
    }
  });
}
