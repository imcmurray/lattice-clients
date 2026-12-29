// Sharing a ticket: an offline node starts listening before the ticket is shown.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/rust/api/node.dart';
import 'package:lattice_node/src/state/app_controller.dart';
import 'package:lattice_node/src/state/dashboard_controller.dart';

import 'support/fake_node.dart';

const _goingOnline = 'Going online (contacting relay)…';
const _offlineLabel = 'Go online to share a ticket';
const _onlineLabel = 'Share connect ticket';

({
  ProviderContainer container,
  DashboardController ctrl,
  List<LogLine> Function() log,
}) _setUp(FakeNode node) {
  final container = ProviderContainer.test(overrides: [
    appControllerProvider.overrideWith(
        () => FakeAppController(StageUnlocked(node, identity))),
  ]);
  final sub = container.listen(dashboardProvider, (_, _) {});
  return (
    container: container,
    ctrl: container.read(dashboardProvider.notifier),
    log: () => sub.read().log,
  );
}

Future<void> _goOnline(FakeNode node) async {
  node.controller.add(const LatticeEvent.listening(ticket: 'event-ticket'));
  await Future<void>.delayed(Duration.zero);
}

Finder _inDialog(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));

void main() {
  group('ticketForShare', () {
    test('offline: listens, then returns and stores the ticket', () async {
      final node = FakeNode();
      final t = _setUp(node);
      expect(await t.ctrl.ticketForShare(), node.ticket);
      expect(node.dialCalls, ['listen', 'ticket']);
      final state = t.container.read(dashboardProvider);
      expect(state.ticket, node.ticket);
      // Only the node's event marks it as listening.
      expect(state.listening, isFalse);
    });

    test('offline: logs one line before listening starts', () async {
      final node = FakeNode();
      final t = _setUp(node);
      final before = t.log().length;
      final atListen = <String>[];
      node.onDialCall = (call) {
        if (call == 'listen') {
          atListen.addAll(t.log().skip(before).map((l) => l.text));
        }
      };
      await t.ctrl.ticketForShare();
      expect(atListen, [_goingOnline]);
      final added = t.log().skip(before).toList();
      expect([for (final l in added) l.text], [_goingOnline]);
      expect(added.single.kind, LogKind.info);
    });

    test('listening: only asks for the ticket and logs nothing', () async {
      final node = FakeNode();
      final t = _setUp(node);
      await _goOnline(node);
      expect(t.container.read(dashboardProvider).listening, isTrue);
      final before = t.log().length;
      expect(await t.ctrl.ticketForShare(), node.ticket);
      expect(node.dialCalls, ['ticket']);
      expect(t.log(), hasLength(before));
    });

    test('offline: a failing ticket is logged and listening is kept', () async {
      final node = FakeNode()..ticketThrows = 'no relay';
      final t = _setUp(node);
      final before = t.log().length;
      expect(await t.ctrl.ticketForShare(), isNull);
      // The fake has no stopListening, so a call to it would throw.
      expect(node.dialCalls, ['listen', 'ticket']);
      final added = t.log().skip(before).toList();
      expect([for (final l in added) l.text],
          [_goingOnline, 'Ticket failed: no relay']);
      expect(added.last.kind, LogKind.error);
    });

    test('listening: a failing ticket is logged', () async {
      final node = FakeNode()..ticketThrows = 'no relay';
      final t = _setUp(node);
      await _goOnline(node);
      final before = t.log().length;
      expect(await t.ctrl.ticketForShare(), isNull);
      expect(node.dialCalls, ['ticket']);
      final added = t.log().skip(before).single;
      expect(added.text, 'Ticket failed: no relay');
      expect(added.kind, LogKind.error);
    });

    test('a locked app returns nothing and logs nothing', () async {
      final container = ProviderContainer.test(overrides: [
        appControllerProvider.overrideWith(
            () => FakeAppController(const StageLocked(biometric: false))),
      ]);
      final sub = container.listen(dashboardProvider, (_, _) {});
      final ctrl = container.read(dashboardProvider.notifier);
      expect(await ctrl.ticketForShare(), isNull);
      expect(sub.read().log, isEmpty);
    });
  });

  group('dashboard button', () {
    testWidgets('offline: goes online and shows the ticket', (tester) async {
      final node = FakeNode();
      final h = await pumpApp(tester, node: node);
      await tapOn(tester, find.text(_offlineLabel));
      expect(node.dialCalls, ['listen', 'ticket']);
      expect(_inDialog(node.ticket), findsOneWidget);
      await h.emit(const LatticeEvent.listening(ticket: 'event-ticket'));
      await settle(tester);
      expect(find.text('ONLINE'), findsOneWidget);
    });

    testWidgets('stopped after being online: goes online again',
        (tester) async {
      final node = FakeNode()..ticket = 'fresh-ticket';
      final h = await pumpApp(tester, node: node);
      await h.emit(const LatticeEvent.listening(ticket: 'old-ticket'));
      await h.emit(const LatticeEvent.listeningStopped());
      await settle(tester);
      await tapOn(tester, find.text(_offlineLabel));
      expect(node.dialCalls, ['listen', 'ticket']);
      expect(_inDialog('fresh-ticket'), findsOneWidget);
      expect(find.text('old-ticket'), findsNothing);
    });

    testWidgets('listening: shows the remembered ticket without a node call',
        (tester) async {
      final node = FakeNode();
      final h = await pumpApp(tester, node: node);
      await h.emit(const LatticeEvent.listening(ticket: 'event-ticket'));
      await settle(tester);
      await tapOn(tester, find.text(_onlineLabel));
      expect(_inDialog('event-ticket'), findsOneWidget);
      expect(node.dialCalls, isEmpty);
    });
  });
}
