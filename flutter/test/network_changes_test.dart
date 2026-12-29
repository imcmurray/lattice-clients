// Network changes: an unlocked dashboard tells the node once, 500 ms after the
// last event of a burst.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/network_changes.dart';
import 'package:lattice_node/src/state/app_controller.dart';
import 'package:lattice_node/src/state/dashboard_controller.dart';

import 'support/fake_node.dart';

const _channel = 'lattice/network_changes';

class _Controller extends FakeAppController {
  _Controller(super.stage);

  /// Puts a node back.
  void unlockWith(FakeNode node) => state = StageUnlocked(node, identity);
}

({
  ProviderContainer container,
  _Controller app,
  FakeNode node,
  StreamController<void> changes,
}) _setUp({bool locked = false}) {
  final node = FakeNode();
  // Broadcast, so that a rebuild can listen again.
  final changes = StreamController<void>.broadcast();
  final app = _Controller(locked
      ? const StageLocked(biometric: false)
      : StageUnlocked(node, identity));
  final container = ProviderContainer.test(overrides: [
    appControllerProvider.overrideWith(() => app),
    networkChangesProvider.overrideWithValue(changes.stream),
  ]);
  container.listen(dashboardProvider, (_, _) {});
  return (container: container, app: app, node: node, changes: changes);
}

Duration _ms(int value) => Duration(milliseconds: value);

/// Adds one event and delivers it, without advancing time.
Future<void> _event(WidgetTester tester, StreamController<void> changes) async {
  changes.add(null);
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets('one event gives one call 500 ms later', (tester) async {
    final t = _setUp();
    await _event(tester, t.changes);
    expect(t.node.networkChanges, 0);
    await tester.pump(_ms(499));
    expect(t.node.networkChanges, 0);
    await tester.pump(_ms(1));
    expect(t.node.networkChanges, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(t.node.networkChanges, 1);
    t.container.dispose();
  });

  testWidgets('a burst longer than 500 ms gives one call after its last event',
      (tester) async {
    final t = _setUp();
    for (var i = 0; i < 5; i++) {
      await _event(tester, t.changes);
      if (i < 4) await tester.pump(_ms(400));
      expect(t.node.networkChanges, 0);
    }
    await tester.pump(_ms(499));
    expect(t.node.networkChanges, 0);
    await tester.pump(_ms(1));
    expect(t.node.networkChanges, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(t.node.networkChanges, 1);
    t.container.dispose();
  });

  testWidgets('events more than 500 ms apart give one call each',
      (tester) async {
    final t = _setUp();
    for (var i = 1; i <= 3; i++) {
      await _event(tester, t.changes);
      await tester.pump(_ms(501));
      expect(t.node.networkChanges, i);
    }
    t.container.dispose();
  });

  testWidgets('a call changes neither the log nor the state', (tester) async {
    final t = _setUp();
    final before = t.container.read(dashboardProvider);
    await _event(tester, t.changes);
    await tester.pump(_ms(500));
    expect(t.node.networkChanges, 1);
    expect(identical(t.container.read(dashboardProvider), before), isTrue);
    t.container.dispose();
  });

  testWidgets('disposing cancels the waiting call and the subscription',
      (tester) async {
    final t = _setUp();
    await _event(tester, t.changes);
    await tester.pump(_ms(200));
    t.container.dispose();
    expect(t.changes.hasListener, isFalse);
    await _event(tester, t.changes);
    await tester.pump(const Duration(seconds: 2));
    expect(t.node.networkChanges, 0);
  });

  testWidgets('locking cancels the waiting call and stops listening',
      (tester) async {
    final t = _setUp();
    expect(t.changes.hasListener, isTrue);
    await _event(tester, t.changes);
    await tester.pump(_ms(200));
    t.app.lock();
    t.container.read(dashboardProvider);
    await tester.pump(Duration.zero);
    expect(t.changes.hasListener, isFalse);
    await _event(tester, t.changes);
    await tester.pump(const Duration(seconds: 2));
    expect(t.node.networkChanges, 0);
    t.container.dispose();
  });

  testWidgets('after unlocking again only the new node is told', (tester) async {
    final t = _setUp();
    await _event(tester, t.changes);
    t.app.lock();
    t.container.read(dashboardProvider);
    await tester.pump(Duration.zero);

    final next = FakeNode();
    t.app.unlockWith(next);
    t.container.read(dashboardProvider);
    await tester.pump(Duration.zero);
    expect(t.changes.hasListener, isTrue);
    await _event(tester, t.changes);
    await tester.pump(_ms(500));
    expect(next.networkChanges, 1);
    expect(t.node.networkChanges, 0);
    t.container.dispose();
  });

  testWidgets('a stream error gives no call and keeps the subscription',
      (tester) async {
    final t = _setUp();
    t.changes.addError(StateError('no callback'));
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(t.node.networkChanges, 0);
    expect(t.changes.hasListener, isTrue);

    await _event(tester, t.changes);
    await tester.pump(_ms(500));
    expect(t.node.networkChanges, 1);
    t.container.dispose();
  });

  testWidgets('a stream error does not move a waiting call', (tester) async {
    final t = _setUp();
    await _event(tester, t.changes);
    await tester.pump(_ms(300));
    t.changes.addError(StateError('no callback'));
    await tester.pump(Duration.zero);
    expect(t.node.networkChanges, 0);
    await tester.pump(_ms(199));
    expect(t.node.networkChanges, 0);
    await tester.pump(_ms(1));
    expect(t.node.networkChanges, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(t.node.networkChanges, 1);
    expect(tester.takeException(), isNull);
    t.container.dispose();
  });

  testWidgets('the end of the stream leaves a waiting call in place',
      (tester) async {
    final t = _setUp();
    await _event(tester, t.changes);
    unawaited(t.changes.close());
    await tester.pump(Duration.zero);
    await tester.pump(_ms(499));
    expect(t.node.networkChanges, 0);
    await tester.pump(_ms(1));
    expect(t.node.networkChanges, 1);
    t.container.dispose();
  });

  testWidgets('a locked app does not listen', (tester) async {
    final t = _setUp(locked: true);
    await tester.pump(Duration.zero);
    expect(t.changes.hasListener, isFalse);
    await _event(tester, t.changes);
    await tester.pump(const Duration(seconds: 2));
    expect(t.node.networkChanges, 0);
    t.container.dispose();
  });

  testWidgets('off Android nothing is reported and the channel is not used',
      (tester) async {
    final messages = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler(_channel, (message) async {
      messages.add(message);
      return null;
    });
    addTearDown(() => messenger.setMockMessageHandler(_channel, null));

    final node = FakeNode();
    final container = ProviderContainer.test(overrides: [
      appControllerProvider.overrideWith(
          () => FakeAppController(StageUnlocked(node, identity))),
    ]);
    container.listen(dashboardProvider, (_, _) {});
    await tester.pump(const Duration(seconds: 2));
    expect(node.networkChanges, 0);
    expect(messages, isEmpty);

    // The stream is empty and can be listened to again.
    final stream = container.read(networkChangesProvider);
    var events = 0;
    var ended = 0;
    for (var i = 0; i < 2; i++) {
      stream.listen((_) => events++, onDone: () => ended++);
    }
    await tester.pump(Duration.zero);
    expect(events, 0);
    expect(ended, 2);
    expect(messages, isEmpty);
    container.dispose();
  });
}
