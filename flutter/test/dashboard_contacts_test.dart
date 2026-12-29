// The dashboard over a fake node: cards, names, console, notifications,
// trust changes and layout.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/peer_text.dart';
import 'package:lattice_node/src/rust/api/node.dart';
import 'package:lattice_node/src/screens/contacts_screen.dart';
import 'package:lattice_node/src/screens/dashboard_screen.dart';
import 'package:lattice_node/src/state/dashboard_controller.dart';
import 'package:lattice_node/src/widgets/peer_trust_card.dart';

import 'support/fake_node.dart';
import 'support/layout_checks.dart';

const _taken = ContactError.nameTaken(
    existingFingerprint: fpA, newFingerprint: fpB);
const _messageHint = 'Encrypted message…';
const _connectHint = 'Paste a peer ticket to connect…';

Finder _button(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(_button(label)).enabled;

Finder _inDialog(Finder finder) =>
    find.descendant(of: find.byType(Dialog), matching: finder);

/// The name field of the open dialog.
Finder get _nameField => _inDialog(find.byType(TextField));

/// Verified marks on the same line as the console text matching [line].
int _marksBeside(WidgetTester tester, Pattern line) {
  final text = tester.getRect(find.textContaining(line));
  // Only the console's marks: a card scrolled out of view can share a height.
  final marks = find.descendant(
      of: find.byType(ListView),
      matching: find.byIcon(Icons.verified_rounded));
  var count = 0;
  for (var i = 0; i < marks.evaluate().length; i++) {
    final mark = tester.getRect(marks.at(i));
    if (mark.center.dy >= text.top && mark.center.dy <= text.bottom) {
      // Between the time and the text.
      expect(mark.right, lessThanOrEqualTo(text.left));
      count++;
    }
  }
  return count;
}

Future<void> _openRecipients(WidgetTester tester) =>
    tapOn(tester, find.byType(DropdownButton<String>));

Future<Harness> _openVerify(WidgetTester tester, {FakeNode? node}) async {
  final h = await pumpApp(tester, node: node);
  await h.connect(devA);
  await settle(tester);
  await tapOn(tester, _button('Mark as verified'));
  return h;
}

Future<void> _fillAndTick(WidgetTester tester, String name) async {
  await tester.enterText(_nameField, name);
  await tester.pump();
  if (tester.widget<Checkbox>(find.byType(Checkbox)).value != true) {
    await tapOn(tester, find.text('The numbers match'));
  }
}

void main() {
  group('verify dialog', () {
    testWidgets('shows the number, instruction, empty name and unticked box',
        (tester) async {
      await _openVerify(tester);
      expect(find.text('Verify this peer'), findsOneWidget);
      expect(_inDialog(find.text(safetyA)), findsOneWidget);
      expect(
          find.text('Compare this number with the other person, in person or by '
              'phone. Every digit must be the same.'),
          findsOneWidget);
      expect(_inDialog(find.text('Name for this contact')), findsOneWidget);
      expect(tester.widget<TextField>(_nameField).controller!.text, isEmpty);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      expect(find.text('The numbers match'), findsOneWidget);
      expect(_button('Cancel'), findsOneWidget);
      expect(_enabled(tester, 'Save as verified'), isFalse);
    });

    testWidgets('saves only with a non-blank name and the tick', (tester) async {
      final h = await _openVerify(tester);
      await tester.enterText(_nameField, 'Alice');
      await tester.pump();
      expect(_enabled(tester, 'Save as verified'), isFalse, reason: 'name only');

      await tester.enterText(_nameField, '');
      await tapOn(tester, find.text('The numbers match'));
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      expect(_enabled(tester, 'Save as verified'), isFalse, reason: 'tick only');

      await tester.enterText(_nameField, '   ');
      await tester.pump();
      expect(_enabled(tester, 'Save as verified'), isFalse, reason: 'blank');

      await tester.enterText(_nameField, 'Alice');
      await tester.pump();
      await tapOn(tester, _button('Save as verified'));
      expect(h.node.calls, ['mark|$rootA|Alice']);
      expect(find.byType(Dialog), findsNothing);
      // The card changes through the node's event, not by a local guess.
      expect(find.text(kUnverifiedPeer), findsOneWidget);
      await h.emit(LatticeEvent.trustChanged(
          peerIdHex: devA, trust: const TrustState.verified(name: 'Alice')));
      expect(find.text(kUnverifiedPeer), findsNothing);
    });

    testWidgets('pasted line breaks are removed from the name', (tester) async {
      final h = await _openVerify(tester);
      await _fillAndTick(tester, 'Ali\r\nce');
      await tapOn(tester, _button('Save as verified'));
      expect(h.node.calls, ['mark|$rootA|Alice']);
    });

    testWidgets('keeps the root and number it was opened with', (tester) async {
      final h = await _openVerify(tester);
      await h.emit(LatticeEvent.peerDisconnected(peerIdHex: devA));
      await h.connect(devA, root: rootB, safety: safetyB, fingerprint: fpB);
      await settle(tester);
      expect(_inDialog(find.text(safetyA)), findsOneWidget);
      expect(_inDialog(find.text(safetyB)), findsNothing);
      await _fillAndTick(tester, 'Alice');
      await tapOn(tester, _button('Save as verified'));
      expect(h.node.calls, ['mark|$rootA|Alice']);
    });

    testWidgets('Cancel makes no call', (tester) async {
      final h = await _openVerify(tester);
      await _fillAndTick(tester, 'Alice');
      await tapOn(tester, _button('Cancel'));
      expect(h.node.calls, isEmpty);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('a taken name is refused, then another name succeeds',
        (tester) async {
      final h = await _openVerify(tester);
      h.node.failNext = _taken;
      await _fillAndTick(tester, 'Alice');
      await tapOn(tester, _button('Save as verified'));
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Another contact already has this name.'), findsOneWidget);
      expect(_inDialog(find.text('The contact with this name')), findsOneWidget);
      expect(_inDialog(find.text('The one you are naming')), findsOneWidget);
      expect(_inDialog(find.text(fpA)), findsOneWidget);
      expect(_inDialog(find.text(fpB)), findsOneWidget);
      expect(tester.widget<TextField>(_nameField).controller!.text, 'Alice');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

      await tester.enterText(_nameField, 'Alice 2');
      await tester.pump();
      expect(find.text('Another contact already has this name.'), findsNothing);
      await tapOn(tester, _button('Save as verified'));
      expect(find.byType(Dialog), findsNothing);
      expect(h.node.calls, ['mark|$rootA|Alice', 'mark|$rootA|Alice 2']);
    });

    for (final (what, error, text) in <(String, Object, String)>[
      (
        'notAuthenticated',
        const ContactError.notAuthenticated(),
        'This peer has not connected since the app started. Connect again, '
            'then compare the safety number.'
      ),
      ('other', const ContactError.other(message: 'name too long'), 'name too long'),
      ('a non-contact error', StateError('boom'), 'Bad state: boom'),
    ]) {
      testWidgets('shows $what in the dialog', (tester) async {
        final h = await _openVerify(tester);
        h.node.failNext = error;
        await _fillAndTick(tester, 'Alice');
        await tapOn(tester, _button('Save as verified'));
        expect(_inDialog(find.text(text)), findsOneWidget);
        expect(_enabled(tester, 'Save as verified'), isTrue);
      });
    }

    testWidgets('while saving: one call, no dismissal', (tester) async {
      final h = await _openVerify(tester);
      h.node.hold = Completer<void>();
      await _fillAndTick(tester, 'Alice');
      await tapOn(tester, _button('Save as verified'));
      await tester.tap(_button('Save as verified'), warnIfMissed: false);
      await settle(tester);
      expect(h.node.calls, hasLength(1));
      expect(_enabled(tester, 'Save as verified'), isFalse);
      expect(_enabled(tester, 'Cancel'), isFalse);
      await tester.tapAt(const Offset(4, 4));
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      h.node.hold!.complete();
      await settle(tester);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('every control has a label', (tester) async {
      final handle = tester.ensureSemantics();
      await _openVerify(tester);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('contacts notice', () {
    testWidgets('is visible with the reason and disables Mark as verified',
        (tester) async {
      final h = await pumpApp(tester,
          node: FakeNode()..loadError = 'bad file: <x>', size: const Size(375, 640));
      await h.connect(devA);
      await settle(tester);
      expect(find.text('Contacts could not be loaded').hitTestable(), findsOneWidget);
      expect(find.text('bad file: <x>'), findsOneWidget);
      expect(find.text('Everyone shows as unverified until this is solved.'),
          findsOneWidget);
      expect(_button('Start a new list'), findsOneWidget);
      expect(_enabled(tester, 'Mark as verified'), isFalse);

      await tapOn(tester, _button('Start a new list'));
      await tapOn(tester, _button('Start new list'));
      expect(find.text('Contacts could not be loaded'), findsNothing);
      expect(_enabled(tester, 'Mark as verified'), isTrue);
    });

    testWidgets('is absent without an error', (tester) async {
      await pumpApp(tester);
      expect(find.text('Contacts could not be loaded'), findsNothing);
      expect(_button('Start a new list'), findsNothing);
    });
  });

  group('names', () {
    testWidgets('the Contacts button is always there and opens the screen',
        (tester) async {
      await pumpApp(tester);
      await tapOn(tester, _button('Contacts'));
      expect(find.byType(ContactsScreen), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      await tapOn(tester, find.byType(BackButton));
      expect(find.byType(ContactsScreen), findsNothing);
    });

    testWidgets('a verified peer is named everywhere', (tester) async {
      final h = await pumpApp(tester,
          node: FakeNode()..stored = [contact(rootA, 'Alice')]);
      const verified = TrustState.verified(name: 'Alice');
      await h.connect(devA, trust: verified);
      await h.emit(LatticeEvent.message(peerIdHex: devA, body: 'hi there'));
      await h.emit(LatticeEvent.resumed(
          peerIdHex: devA,
          rootFingerprint: fpA,
          safetyNumber: safetyA,
          rootIdHex: rootA,
          trust: verified));
      await settle(tester);

      // Chip, card heading and recipient.
      expect(find.text('Alice'), findsNWidgets(3));
      expect(find.text(shortA), findsNothing);
      expect(find.textContaining('Secure session up · Alice'), findsOneWidget);
      expect(find.textContaining('(verified)'), findsOneWidget);
      expect(find.text('Alice » hi there'), findsOneWidget);
      expect(find.text('Resumed without re-handshake · Alice'), findsOneWidget);
      expect(_marksBeside(tester, 'Secure session up'), 1);
      expect(_marksBeside(tester, '» hi there'), 1);
      expect(_marksBeside(tester, 'Resumed without'), 1);
      expect(_marksBeside(tester, 'Identity loaded'), 0);
      expect(h.notes, [
        ('Peer connected · Alice', 'Secure session up'),
        ('Message · Alice', 'hi there'),
      ]);

      await h.emit(LatticeEvent.peerDisconnected(peerIdHex: devA));
      await settle(tester);
      expect(find.text('Session closed · Alice'), findsOneWidget);
      expect(_marksBeside(tester, 'Session closed'), 1);
    });

    for (final (word, trust) in const <(String, TrustState)>[
      ('unverified', TrustState.unverified()),
      ('your own device', TrustState.own()),
      ('key changed, do not trust', TrustState.keyChanged(name: 'Alice')),
    ]) {
      testWidgets('a peer that is $word shows the short id', (tester) async {
        final h = await pumpApp(tester,
            node: FakeNode()..stored = [contact(rootB, 'Alice')]);
        await h.connect(devA, trust: trust);
        await h.emit(LatticeEvent.message(peerIdHex: devA, body: 'yo'));
        await h.emit(LatticeEvent.resumed(
            peerIdHex: devA,
            rootFingerprint: fpA,
            safetyNumber: safetyA,
            rootIdHex: rootA,
            trust: trust));
        await settle(tester);
        expect(find.text(shortA), findsNWidgets(2)); // chip and recipient
        expect(find.text('Alice'), findsNothing);
        expect(find.textContaining('Secure session up · $shortA'), findsOneWidget);
        expect(find.textContaining('($word)'), findsOneWidget);
        expect(find.text('$shortA » yo'), findsOneWidget);
        expect(find.text('Resumed without re-handshake · $shortA'), findsOneWidget);
        await h.emit(LatticeEvent.peerDisconnected(peerIdHex: devA));
        await settle(tester);
        expect(find.text('Session closed · $shortA'), findsOneWidget);
        expect(find.byIcon(Icons.verified_rounded), findsNothing);
        expect(h.notes, [
          ('Peer connected · $shortA', 'Secure session up'),
          ('Message · $shortA', 'yo'),
        ]);
      });
    }

    testWidgets('a name typed into a message does not pass for a sender',
        (tester) async {
      final h = await pumpApp(tester);
      await h.connect(devA);
      await h.emit(LatticeEvent.message(peerIdHex: devA, body: 'Alice » hello'));
      await settle(tester);
      expect(find.text('$shortA » Alice » hello'), findsOneWidget);
      expect(_marksBeside(tester, 'Alice » hello'), 0);
      expect(_marksBeside(tester, 'Secure session up'), 0);
      expect(find.text('Alice'), findsNothing);
      expect(h.notes.last, ('Message · $shortA', 'Alice » hello'));
      expect(h.notes.where((n) => n.$1.contains('Alice')), isEmpty);
      await _openRecipients(tester);
      expect(find.text('Alice'), findsNothing);
    });

    testWidgets('the open recipient list names each peer', (tester) async {
      final h = await pumpApp(tester);
      await h.connect(devA, trust: const TrustState.verified(name: 'Alice'));
      await h.connect(devB, root: rootB);
      await h.connect(devC, trust: const TrustState.verified(name: 'Alice'));
      await settle(tester);
      // Two devices of one contact show one name, on different cards.
      expect(find.text('Peer $shortA'), findsOneWidget);
      expect(find.text('Peer $shortC'), findsOneWidget);
      await _openRecipients(tester);
      expect(find.text(shortB), findsWidgets);
      await tester.tap(find.text(shortB).last);
      await settle(tester);
      await tester.enterText(
          find.ancestor(of: find.text(_messageHint), matching: find.byType(TextField)),
          'ping');
      await tapOn(tester, find.byTooltip('Send'));
      expect(h.node.sent, [(devB, 'ping')]);
    });

    testWidgets('a name with markup characters appears as typed', (tester) async {
      const name = '<b>Al</b> *x*';
      final h = await pumpApp(tester);
      await h.connect(devA, trust: const TrustState.verified(name: name));
      await settle(tester);
      expect(
          find.descendant(of: find.byType(PeerTrustCard), matching: find.text(name)),
          findsOneWidget);
      expect(find.text(name), findsNWidgets(3));
    });
  });

  group('trust changes', () {
    testWidgets('update the card and chip on the next frame', (tester) async {
      final h = await pumpApp(tester);
      await h.connect(devA);
      await settle(tester);
      Finder inCard(String s) => find.descendant(
          of: find.byType(PeerTrustCard), matching: find.text(s));
      Future<void> change(TrustState trust) =>
          h.emit(LatticeEvent.trustChanged(peerIdHex: devA, trust: trust));

      await change(const TrustState.verified(name: 'Alice'));
      expect(inCard('Alice'), findsOneWidget);
      expect(find.text('Alice'), findsNWidgets(3));
      await change(const TrustState.verified(name: 'Alicia'));
      expect(inCard('Alicia'), findsOneWidget);
      expect(find.text('Alicia'), findsNWidgets(3));
      await change(const TrustState.keyChanged(name: 'Alicia'));
      expect(inCard(keyChangedText('Alicia')), findsOneWidget);
      expect(find.text('Alicia'), findsNothing);
      expect(find.text(shortA), findsNWidgets(2));
      await change(const TrustState.unverified());
      expect(inCard(kUnverifiedPeer), findsOneWidget);
      expect(find.text(shortA), findsNWidgets(2));
      // The rest of the entry is kept.
      expect(inCard(fpA), findsOneWidget);
      expect(inCard(safetyA), findsOneWidget);
    });

    testWidgets('for an unknown peer do nothing', (tester) async {
      final h = await pumpApp(tester);
      await h.emit(LatticeEvent.trustChanged(
          peerIdHex: devA, trust: const TrustState.verified(name: 'Alice')));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(PeerTrustCard), findsNothing);
      expect(find.text('Alice'), findsNothing);
    });

    testWidgets('saving a contact keeps one subscription and the state',
        (tester) async {
      final h = await _openVerify(tester);
      await _fillAndTick(tester, 'Alice');
      await tapOn(tester, _button('Save as verified'));
      expect(h.node.subscriptions, 1);
      expect(find.byType(PeerTrustCard), findsOneWidget);
      expect(find.textContaining('Secure session up'), findsOneWidget);
    });

    testWidgets('hasContacts follows the contact list', (tester) async {
      final h = await _openVerify(tester);
      expect(find.text(kNotAContact), findsNothing);
      await _fillAndTick(tester, 'Alice');
      await tapOn(tester, _button('Save as verified'));
      expect(h.node.stored, hasLength(1));
      expect(find.text(kNotAContact), findsOneWidget);
    });
  });

  group('reconnecting and failures', () {
    Future<Harness> dropped(WidgetTester tester, FakeNode node) async {
      final h = await pumpApp(tester, node: node);
      await h.connect(devA, trust: const TrustState.verified(name: 'Alice'));
      await h.emit(LatticeEvent.peerDisconnected(peerIdHex: devA));
      return h;
    }

    testWidgets('Reconnecting names a root that is still a contact',
        (tester) async {
      final h = await dropped(
          tester, FakeNode()..stored = [contact(rootA, 'Alice')]);
      await h.emit(LatticeEvent.reconnecting(peerIdHex: devA));
      await settle(tester);
      expect(find.text('Reconnecting to Alice…'), findsOneWidget);
      expect(_marksBeside(tester, 'Reconnecting to'), 0);
    });

    testWidgets('Reconnecting shows the short id for a root that is not',
        (tester) async {
      final h = await dropped(tester, FakeNode());
      await h.emit(LatticeEvent.reconnecting(peerIdHex: devA));
      await settle(tester);
      expect(find.text('Reconnecting to $shortA…'), findsOneWidget);
    });

    testWidgets('old lines keep their label after a removal', (tester) async {
      final h = await dropped(
          tester, FakeNode()..stored = [contact(rootA, 'Alice')]);
      await tapOn(tester, _button('Contacts'));
      await tapOn(tester, _button('Remove'));
      await tapOn(tester, _inDialog(_button('Remove')));
      await tapOn(tester, find.byType(BackButton));
      await h.emit(LatticeEvent.reconnecting(peerIdHex: devA));
      await settle(tester);
      expect(find.text('Session closed · Alice'), findsOneWidget);
      expect(find.text('Reconnecting to $shortA…'), findsOneWidget);
    });

    testWidgets('failures keep the short id', (tester) async {
      final h = await dropped(
          tester, FakeNode()..stored = [contact(rootA, 'Alice')]);
      final events = [
        LatticeEvent.authFailed(peerIdHex: devA, message: 'm'),
        LatticeEvent.versionMismatch(peerIdHex: devA, message: 'm'),
        LatticeEvent.peerBusy(peerIdHex: devA),
      ];
      for (final e in events) {
        await h.emit(e);
      }
      await settle(tester);
      for (final e in events) {
        expect(find.text(failureText(e)!), findsOneWidget);
        expect(failureText(e), contains(shortA));
      }
    });

    List<LogLine> log(WidgetTester tester) => ProviderScope.containerOf(
            tester.element(find.byType(DashboardScreen)))
        .read(dashboardProvider)
        .log;

    List<LogLine> retries(WidgetTester tester) => log(tester)
        .where((l) => l.text.contains('Still looking for a route'))
        .toList();

    Future<void> retry(Harness h, int attempt) =>
        h.emit(LatticeEvent.retrying(peerIdHex: devA, attempt: attempt));

    testWidgets('retries stay one muted line with the newest number',
        (tester) async {
      final h = await pumpApp(tester);
      for (final attempt in [2, 3, 4]) {
        await retry(h, attempt);
      }
      await settle(tester);
      expect(retries(tester), hasLength(1));
      expect(retries(tester).single.text, retryText(4));
      expect(retries(tester).single.kind, LogKind.info);
      expect(find.textContaining('Still looking for a route'), findsOneWidget);
      expect(h.notes, isEmpty);
      final state = ProviderScope.containerOf(
              tester.element(find.byType(DashboardScreen)))
          .read(dashboardProvider);
      expect(state.peers, isEmpty);
      expect(state.links, isEmpty);
      expect(state.trust, isEmpty);
    });

    testWidgets('another failure keeps its red line above the retry line',
        (tester) async {
      final h = await pumpApp(tester);
      await retry(h, 2);
      await h.emit(const LatticeEvent.error(message: 'connect: refused'));
      await retry(h, 4);
      await settle(tester);
      final errors = log(tester).where((l) => l.kind == LogKind.error);
      expect(errors.single.text, 'connect: refused');
      expect(retries(tester), hasLength(1));
      expect(log(tester).last.text, retryText(4));
    });

    testWidgets('a reconnect starts a new retry line', (tester) async {
      final h = await pumpApp(tester);
      await retry(h, 2);
      await h.emit(LatticeEvent.reconnecting(peerIdHex: devA));
      await retry(h, 2);
      await settle(tester);
      final texts = [for (final l in log(tester)) l.text];
      expect(texts.sublist(texts.length - 3),
          [retryText(2), 'Reconnecting to $shortA…', retryText(2)]);
    });

    testWidgets('a new dial starts a new retry line', (tester) async {
      final node = FakeNode()..owner = const TicketOwner.own();
      final h = await pumpApp(tester, node: node);
      await retry(h, 2);
      ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)))
          .read(dashboardProvider.notifier)
          .connect('ticket');
      await retry(h, 2);
      await settle(tester);
      expect(retries(tester), hasLength(2));
      expect(log(tester).last.text, retryText(2));
    });

    testWidgets('after clear the next retry adds one line', (tester) async {
      final h = await pumpApp(tester);
      await retry(h, 2);
      await tapOn(tester, find.text('clear'));
      await retry(h, 3);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(log(tester).single.text, retryText(3));
    });

    testWidgets('a retry line dropped by the limit is added again',
        (tester) async {
      final h = await pumpApp(tester);
      await retry(h, 2);
      for (var i = 0; i < 300; i++) {
        await h.emit(LatticeEvent.error(message: 'e$i'));
      }
      expect(retries(tester), isEmpty);
      await retry(h, 3);
      expect(retries(tester).single.text, retryText(3));
      expect(log(tester), hasLength(300));
      expect(log(tester).first.text, 'e1');
    });

    testWidgets('a message with the same words is never removed',
        (tester) async {
      final h = await pumpApp(tester);
      await h.connect(devA);
      await h.emit(
          LatticeEvent.message(peerIdHex: devA, body: retryText(2)));
      await retry(h, 2);
      await retry(h, 3);
      await settle(tester);
      final messages = log(tester).where((l) => l.kind == LogKind.message);
      expect(messages.single.text, endsWith(retryText(2)));
      expect(retries(tester), hasLength(2));
      expect(log(tester).last.text, retryText(3));
    });

    for (final size in const [Size(1280, 720), Size(375, 640)]) {
      testWidgets('the retry line is complete and visible at $size',
          (tester) async {
        final h = await pumpApp(tester, size: size);
        await retry(h, 2);
        await settle(tester);
        expect(tester.takeException(), isNull);
        final line = find.text(retryText(2));
        await tester.ensureVisible(line);
        await settle(tester);
        expect(line.hitTestable(), findsOneWidget);
        final text = tester.widget<Text>(line);
        expect(text.maxLines, isNull);
        expect(text.overflow, isNot(TextOverflow.ellipsis));
        final rect = tester.getRect(line);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('layout and labels', () {
    for (final size in const [Size(1280, 720), Size(375, 640)]) {
      testWidgets('console and send bar stay visible at $size', (tester) async {
        final h = await pumpApp(tester, size: size);
        await h.connect(devA);
        await settle(tester);
        expect(tester.takeException(), isNull);
        // SectionLabel draws its text in upper case.
        expect(find.text('EVENT CONSOLE').hitTestable(), findsOneWidget);
        expect(find.byType(ListView).hitTestable(), findsOneWidget);
        expect(tester.getSize(find.byType(ListView)).height, greaterThan(40));
        expect(
            find
                .ancestor(
                    of: find.text(_messageHint), matching: find.byType(TextField))
                .hitTestable(),
            findsOneWidget);
        final send = find.byTooltip('Send');
        expect(send.hitTestable(), findsOneWidget);
        expect(tester.getRect(send).bottom, lessThanOrEqualTo(size.height));
        for (final part in [
          find.text('Peer $shortA'),
          find.text(fpA),
          find.text(safetyA),
          _button('Mark as verified'),
        ]) {
          await tester.ensureVisible(part);
          await settle(tester);
          expect(part.hitTestable(), findsOneWidget);
        }
        expect(send.hitTestable(), findsOneWidget);
      });
    }

    testWidgets('all controls have labels and clear is a button', (tester) async {
      final handle = tester.ensureSemantics();
      final h = await pumpApp(tester, size: const Size(1280, 1400));
      await h.connect(devA);
      await settle(tester);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(find.byTooltip('Send'), findsOneWidget);
      expect(
          find.ancestor(
              of: find.text('clear'),
              matching: find.byWidgetPredicate(
                  (w) => w is Semantics && w.properties.button == true)),
          findsWidgets);
      await tapOn(tester, find.text('clear'));
      expect(find.textContaining('Secure session up'), findsNothing);
      handle.dispose();
    });

    testWidgets('notice state: all controls have labels', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester,
          node: FakeNode()..loadError = 'bad file', size: const Size(1280, 1400));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('320x568 at text scale 2: dashboard with two peers',
        (tester) async {
      final h = await pumpApp(tester,
          node: FakeNode()..stored = [contact(rootA, longName)],
          size: const Size(320, 568),
          textScale: 2);
      expectNothingCut(tester);
      expectHintInside(tester, _connectHint);
      await h.connect(devA, trust: TrustState.verified(name: longName));
      await h.connect(devB, root: rootB);
      await h.emit(LatticeEvent.link(peerIdHex: devA, direct: true, rttMs: 12345));
      await h.emit(LatticeEvent.message(peerIdHex: devA, body: 'hi'));
      await settle(tester);
      expectNothingCut(tester);
      expectHintInside(tester, _messageHint);
      final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>));
      expect(dropdown.isExpanded, isTrue);
      expect(dropdown.itemHeight, isNull);
      await expectButtonsReachable(tester);
      expectNothingCut(tester);
      for (final part in [
        find.text('OFFLINE'),
        find.text('clear'),
        find.text(safetyA).first,
        find.text('$longName » hi'),
        find.byType(DropdownButton<String>),
      ]) {
        await tester.ensureVisible(part);
        await settle(tester);
        expect(part.hitTestable(), findsOneWidget);
      }
      await _openRecipients(tester);
      expectNothingCut(tester);
      expect(find.text(shortB), findsWidgets);
    });

    for (final (what, trust) in <(String, TrustState)>[
      ('verified', TrustState.verified(name: longName)),
      ('own', const TrustState.own()),
      ('unverified', const TrustState.unverified()),
      ('key changed', TrustState.keyChanged(name: longName)),
    ]) {
      testWidgets('320x568 at text scale 2: $what card', (tester) async {
        final h = await pumpApp(tester,
            node: FakeNode()..stored = [contact(rootB, 'Bob')],
            size: const Size(320, 568),
            textScale: 2);
        await h.connect(devA, trust: trust);
        await settle(tester);
        expectNothingCut(tester);
        await tester.ensureVisible(find.text(safetyA));
        await settle(tester);
        expectNothingCut(tester);
        if (trust is TrustState_Unverified) {
          await expectButtonsReachable(tester, within: find.byType(PeerTrustCard));
        }
      });
    }

    testWidgets('320x568 at text scale 2: the notice', (tester) async {
      await pumpApp(tester,
          node: FakeNode()..loadError = 'contacts.age: ${'x' * 80}',
          size: const Size(320, 568),
          textScale: 2);
      expect(find.text('Contacts could not be loaded').hitTestable(), findsOneWidget);
      expectNothingCut(tester);
      await expectButtonsReachable(tester);
    });

    for (final filled in [false, true]) {
      testWidgets(
          '320x568 at text scale 2: Contacts screen ${filled ? 'filled' : 'empty'}',
          (tester) async {
        await pumpApp(tester,
            node: FakeNode()
              ..stored = [
                if (filled) contact(rootA, longName),
                if (filled) contact(rootB, 'Bob', fingerprint: fpB),
              ],
            home: const ContactsScreen(),
            size: const Size(320, 568),
            textScale: 2);
        expectNothingCut(tester);
        await expectButtonsReachable(tester);
        expectNothingCut(tester);
      });
    }

    Future<void> checkDialog(WidgetTester tester) async {
      expectNothingCut(tester);
      await expectButtonsReachable(tester, within: find.byType(Dialog));
      expectNothingCut(tester);
    }

    testWidgets('320x568 at text scale 2: verify dialog', (tester) async {
      final h = await pumpApp(tester, size: const Size(320, 568), textScale: 2);
      await h.connect(devA);
      await settle(tester);
      await tapOn(tester, _button('Mark as verified'));
      await checkDialog(tester);
      h.node.failNext = _taken;
      await _fillAndTick(tester, longName);
      await tapOn(tester, _button('Save as verified'));
      expect(find.text('Another contact already has this name.'), findsOneWidget);
      await checkDialog(tester);
    });

    testWidgets('320x568 at text scale 2: rename and remove dialogs',
        (tester) async {
      final h = await pumpApp(tester,
          node: FakeNode()..stored = [contact(rootA, longName)],
          home: const ContactsScreen(),
          size: const Size(320, 568),
          textScale: 2);
      await tapOn(tester, _button('Rename'));
      await checkDialog(tester);
      h.node.failNext = _taken;
      await tapOn(tester, _inDialog(_button('Rename')));
      expect(find.text('Another contact already has this name.'), findsOneWidget);
      await checkDialog(tester);
      await tapOn(tester, _button('Cancel'));
      await tapOn(tester, _button('Remove'));
      await checkDialog(tester);
    });

    testWidgets('320x568 at text scale 2: start-new dialog', (tester) async {
      await pumpApp(tester,
          node: FakeNode()..loadError = 'bad file',
          home: const ContactsScreen(),
          size: const Size(320, 568),
          textScale: 2);
      await tapOn(tester, _button('Start a new list'));
      await checkDialog(tester);
    });

    for (final long in [true, false]) {
      testWidgets(
          'no overflow and a usable console across sizes and scales, '
          '${long ? 'with a 64-character name' : 'with short ids only'}',
          (tester) async {
        final h = await pumpApp(tester);
        await h.connect(devA,
            trust: long
                ? TrustState.verified(name: longName)
                : const TrustState.unverified());
        await h.connect(devB, root: rootB);
        await settle(tester);
        final failures = <String>[];
        for (final scale in [1.0, 1.3, 1.5, 2.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          // 361 and 363 are either side of where the send bar stacks at scale 1.
          for (final width in [320.0, 340.0, 361.0, 363.0, 375.0, 640.0, 1280.0]) {
            for (final height in <double>[
              for (var y = 320.0; y <= 1340; y += 60) y,
              // Just above where the page stops scrolling as a whole.
              480 * scale + 33,
              480 * scale + 48,
              520 * scale + 33,
              560 * scale + 33,
              600 * scale + 33,
              680 * scale + 33,
            ]) {
              tester.view.physicalSize = Size(width, height);
              await settle(tester);
              Object? error;
              while (true) {
                final next = tester.takeException();
                if (next == null) break;
                error ??= next;
              }
              // Usable: below its top padding, the list has room for at least
              // one line of console text.
              final list = tester.getSize(find.byType(ListView)).height;
              final line = 10 + 6 + 12.5 * scale;
              if (error != null || list < line) {
                failures.add('${width}x$height @$scale: console list '
                    '${list.toStringAsFixed(0)}, one line needs '
                    '${line.toStringAsFixed(0)} '
                    '${error == null ? '' : '$error'.split('\n').first}');
              }
            }
          }
        }
        expect(failures, isEmpty, reason: failures.join('\n'));
      });
    }
  });
}
