// Whose ticket it is, checked before dialing: the console, the question sheet,
// scanned tickets and layout.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/rust/api/node.dart';
import 'package:lattice_node/src/screens/dashboard_screen.dart';
import 'package:lattice_node/src/state/app_controller.dart';
import 'package:lattice_node/src/state/dashboard_controller.dart';

import 'support/fake_node.dart';
import 'support/layout_checks.dart';

const _ticket = 'ticket-123';
const _hint = 'Paste a peer ticket to connect…';
const _question =
    'This ticket is not from any of your verified contacts. Who gave it to you?';
const _new = 'Someone new';
const _yours = 'Your verified contacts';
const _verifiedKey = 'The key you verified';
const _ticketKey = 'The key in this ticket';
const _help = 'They may have a new phone, or someone else made this ticket. '
    'Ask them in person or by phone.';
const _badLine =
    'That ticket cannot be used (bad hex) — ask your peer for a new ticket';
const _goingOnline = 'Going online…';
const _dialing = 'Dialing peer…';
const _dialed = ['owner|$_ticket', 'listen', 'connect|$_ticket'];
const _asked = ['owner|$_ticket'];

String _otherKey(String name) => 'This is not the key you verified for $name';

FakeNode _node({TicketOwner? owner, List<String> names = const []}) {
  final node = FakeNode()
    ..stored = [
      for (var i = 0; i < names.length; i++)
        contact('${i + 1}'.padLeft(64, '0'), names[i]),
    ];
  if (owner != null) node.owner = owner;
  return node;
}

FakeNode _two() => _node(names: ['Alice', 'Bob']);

List<String> _many() =>
    [for (var i = 0; i < 30; i++) 'Contact ${i.toString().padLeft(2, '0')}'];

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(DashboardScreen, skipOffstage: false)));

List<LogLine> _log(WidgetTester tester) =>
    _container(tester).read(dashboardProvider).log;

/// The console lines added after the one about the identity.
List<String> _lines(WidgetTester tester) =>
    [for (final l in _log(tester).skip(1)) l.text];

Finder get _sheet => find.byType(BottomSheet);
Finder _inSheet(Finder f) => find.descendant(of: _sheet, matching: f);
Finder _text(String text) => _inSheet(find.text(text));
Finder _button(String label) => find.ancestor(
    of: _text(label),
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
Finder get _sheetScrollable => _inSheet(find.byType(Scrollable));
ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(_sheetScrollable).position;

Finder get _field => find.ancestor(
    of: find.text(_hint, skipOffstage: false),
    matching: find.byType(TextField));

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller!.text;

Future<void> _submit(WidgetTester tester, [String ticket = _ticket]) async {
  await tester.ensureVisible(_field);
  await settle(tester);
  await tester.enterText(_field, ticket);
  // The field scrolls its caret into view, and a scrolling page ignores taps.
  // The first settle only starts that animation; the second lets it finish.
  await settle(tester);
  await settle(tester);
  await tapOn(tester, find.widgetWithText(FilledButton, 'Connect'));
}

Future<Harness> _ask(WidgetTester tester,
    {FakeNode? node,
    Size size = const Size(1280, 900),
    double textScale = 1}) async {
  final h = await pumpApp(tester,
      node: node ?? _two(), size: size, textScale: textScale);
  await _submit(tester);
  expect(_sheet, findsOneWidget);
  return h;
}

/// Nothing was dialed or logged, and the sheet is gone.
void _expectClosedUndialed(WidgetTester tester, FakeNode node) {
  expect(tester.takeException(), isNull);
  expect(_sheet, findsNothing);
  expect(node.dialCalls, _asked);
  expect(_lines(tester), isEmpty);
}

/// Within the screen and the visible part of the sheet, as it is now.
void _expectInView(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  final rect = tester.getRect(finder);
  final view = tester.getRect(_sheetScrollable);
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(rect.top, greaterThanOrEqualTo(view.top - 0.5), reason: '$finder');
  expect(rect.bottom, lessThanOrEqualTo(view.bottom + 0.5), reason: '$finder');
  expect(rect.bottom, lessThanOrEqualTo(screen.height + 0.5),
      reason: '$finder');
  expect(rect.left, greaterThanOrEqualTo(-0.5), reason: '$finder');
  expect(rect.right, lessThanOrEqualTo(screen.width + 0.5), reason: '$finder');
}

Future<void> _tapOutside(WidgetTester tester) async {
  expect(tester.getRect(_sheet).top, greaterThan(10));
  await tester.tapAt(const Offset(5, 5));
  await settle(tester);
}

Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

/// Drags down from the top edge of the sheet, where its handle is.
Future<void> _dragHandle(WidgetTester tester) async {
  final rect = tester.getRect(_sheet);
  await tester.dragFrom(
      Offset(rect.center.dx, rect.top + 10), const Offset(0, 800));
  await settle(tester);
  await settle(tester);
}

void main() {
  group('dialing at once', () {
    testWidgets('own ticket, node offline', (tester) async {
      final node = _node(owner: const TicketOwner.own(), names: ['Alice']);
      await pumpApp(tester, node: node);
      final seen = <(String, List<String>)>[];
      node.onDialCall = (call) => seen.add((call, _lines(tester)));
      await _submit(tester);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
      expect(_lines(tester), [_goingOnline, _dialing]);
      expect(find.textContaining('Ticket from'), findsNothing);
      // Nothing is logged before the owner is looked up.
      expect(seen.first.$2, isEmpty);
    });

    testWidgets('contact ticket is named first, without a verified mark',
        (tester) async {
      final node = _node(
          owner: const TicketOwner.contact(name: 'Alice', fingerprint: fpA),
          names: ['Alice']);
      await pumpApp(tester, node: node);
      await _submit(tester);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
      expect(_lines(tester), ['Ticket from Alice', _goingOnline, _dialing]);
      final line = _log(tester)[1];
      expect(line.kind, LogKind.info);
      expect(line.verified, isFalse);
      expect(find.text('Ticket from Alice'), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);
    });

    testWidgets('unknown ticket with an empty contacts list', (tester) async {
      final node = _node();
      await pumpApp(tester, node: node);
      await _submit(tester);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
      expect(_lines(tester), [_goingOnline, _dialing]);
    });

    testWidgets('unknown ticket when loading the contacts reports an error',
        (tester) async {
      final node = _two()..loadError = 'the file is damaged';
      await pumpApp(tester, node: node);
      await _submit(tester);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
    });

    testWidgets('unknown ticket when listing the contacts throws',
        (tester) async {
      final node = _two()..listThrows = const ContactError.notLoaded();
      await pumpApp(tester, node: node);
      await _submit(tester);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
    });

    testWidgets('a listening node is not started again', (tester) async {
      final node = _node(owner: const TicketOwner.own());
      final h = await pumpApp(tester, node: node);
      await h.emit(const LatticeEvent.listening(ticket: 'mine'));
      await settle(tester);
      final before = _lines(tester).length;
      await _submit(tester);
      expect(node.dialCalls, ['owner|$_ticket', 'connect|$_ticket']);
      expect(_lines(tester).skip(before), [_dialing]);
    });
  });

  group('malformed ticket', () {
    for (final names in [<String>[], ['Alice', 'Bob']]) {
      testWidgets('is refused with ${names.length} contacts', (tester) async {
        final node = _node(names: names)..ownerThrows = 'bad hex';
        await pumpApp(tester, node: node);
        await _submit(tester);
        expect(_sheet, findsNothing);
        expect(node.dialCalls, _asked);
        expect(_lines(tester), [_badLine]);
        expect(_log(tester).last.kind, LogKind.error);
        expect(find.text(_badLine), findsOneWidget);
        expect(find.textContaining(_goingOnline), findsNothing);
        expect(find.textContaining(_dialing), findsNothing);
        expect(_fieldText(tester), isEmpty);
      });
    }

    testWidgets('any thrown object is refused with one line', (tester) async {
      final node = _two()..ownerThrows = StateError('broken');
      await pumpApp(tester, node: node);
      await _submit(tester);
      expect(tester.takeException(), isNull);
      expect(node.dialCalls, _asked);
      expect(_lines(tester), hasLength(1));
      expect(_lines(tester).single, contains('broken'));
      expect(_log(tester).last.kind, LogKind.error);
    });
  });

  group('input', () {
    testWidgets('whitespace is trimmed', (tester) async {
      final node = _node(owner: const TicketOwner.own());
      await pumpApp(tester, node: node);
      await _submit(tester, '   $_ticket  ');
      expect(node.dialCalls, _dialed);
    });

    testWidgets('empty and blank tickets do nothing', (tester) async {
      final node = _two();
      await pumpApp(tester, node: node);
      for (final ticket in ['', '    ']) {
        await _submit(tester, ticket);
        expect(_sheet, findsNothing);
      }
      expect(node.dialCalls, isEmpty);
      expect(_lines(tester), isEmpty);
    });

    for (final keyboard in [true, false]) {
      testWidgets(
          '${keyboard ? 'keyboard submit' : 'Connect button'} asks, then dials',
          (tester) async {
        final node = _two();
        await pumpApp(tester, node: node);
        await tester.enterText(_field, ' $_ticket ');
        if (keyboard) {
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await settle(tester);
        } else {
          await tapOn(tester, find.widgetWithText(FilledButton, 'Connect'));
        }
        expect(_sheet, findsOneWidget);
        expect(_fieldText(tester), isEmpty);
        expect(node.dialCalls, _asked);
        await tapOn(tester, _button(_new));
        expect(node.dialCalls, _dialed);
      });
    }

    test('a locked app ignores a ticket', () {
      final container = ProviderContainer.test(overrides: [
        appControllerProvider.overrideWith(
            () => FakeAppController(const StageLocked(biometric: false))),
      ]);
      final ctrl = container.read(dashboardProvider.notifier);
      expect(ctrl.connect(_ticket), isNull);
      expect(container.read(dashboardProvider).log, isEmpty);
    });

    test('the question carries the trimmed ticket, and dial needs a node', () {
      final node = _two();
      final container = ProviderContainer.test(overrides: [
        appControllerProvider.overrideWith(
            () => FakeAppController(StageUnlocked(node, identity))),
      ]);
      final sub = container.listen(dashboardProvider, (_, _) {});
      final ctrl = container.read(dashboardProvider.notifier);
      final question = ctrl.connect('  $_ticket\n')!;
      expect(question.ticket, _ticket);
      expect(question.fingerprint, fpB);
      expect([for (final c in question.contacts) c.name], ['Alice', 'Bob']);
      expect(sub.read().log, hasLength(1));
      expect(node.dialCalls, _asked);

      (container.read(appControllerProvider.notifier) as FakeAppController)
          .lock();
      container.read(dashboardProvider.notifier).dial(question);
      expect(node.dialCalls, _asked);
    });
  });

  group('the sheet', () {
    testWidgets('asks, and nothing is dialed or logged meanwhile',
        (tester) async {
      final node = _node(names: ['Zed', 'Alice', 'Mia']);
      await _ask(tester, node: node);
      for (final text in [_question, _new, _yours, 'Cancel']) {
        expect(_text(text), findsOneWidget);
      }
      for (final label in [_new, 'Zed', 'Alice', 'Mia', 'Cancel']) {
        expect(_button(label), findsOneWidget);
      }
      // The contacts are in the node's order, under their caption.
      final tops = [
        for (final t in [_yours, 'Zed', 'Alice', 'Mia'])
          tester.getTopLeft(_text(t)).dy
      ];
      expect(tops, [...tops]..sort());
      expect(node.dialCalls, _asked);
      expect(_lines(tester), isEmpty);
    });

    testWidgets('Someone new dials exactly once', (tester) async {
      final node = _two();
      await _ask(tester, node: node);
      await tapOn(tester, _button(_new));
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
      expect(_lines(tester), [_goingOnline, _dialing]);
    });

    testWidgets('a contact shows both keys and offers no way to dial',
        (tester) async {
      final node = _two();
      node.stored = [
        contact(rootA, 'Alice', fingerprint: fpA),
        contact(rootB, 'Bob', fingerprint: fpA),
      ];
      node.owner = const TicketOwner.other(fingerprint: fpB);
      await _ask(tester, node: node);
      await tapOn(tester, _button('Alice'));
      for (final text in [
        _otherKey('Alice'),
        _verifiedKey,
        fpA,
        _ticketKey,
        fpB,
        _help,
      ]) {
        expect(_text(text), findsOneWidget);
      }
      final tops = [
        for (final t in [_verifiedKey, fpA, _ticketKey, fpB])
          tester.getTopLeft(_text(t)).dy
      ];
      expect(tops, [...tops]..sort());
      expect(find.text(_new), findsNothing);
      expect(find.text(_question), findsNothing);
      expect(
          _inSheet(find.byWidgetPredicate(
              (w) => w is ButtonStyleButton || w is IconButton)),
          findsOneWidget);
      expect(_button('Close'), findsOneWidget);
      expect(node.dialCalls, _asked);
      expect(_lines(tester), isEmpty);
    });

    testWidgets('a contact named Someone new is not the button', (tester) async {
      final node = _node(names: [_new]);
      await _ask(tester, node: node);
      expect(_text(_new), findsNWidgets(2));
      final caption = tester.getTopLeft(_text(_yours)).dy;
      final listed = _text(_new).last;
      expect(tester.getTopLeft(listed).dy, greaterThan(caption));
      await tapOn(tester, listed);
      expect(_text(_otherKey(_new)), findsOneWidget);
      expect(node.dialCalls, _asked);
    });

    final stepOne = <String, Future<void> Function(WidgetTester)>{
      'Cancel': (t) => tapOn(t, _button('Cancel')),
      'a tap outside': _tapOutside,
      'a drag down on the content': (t) async {
        await t.drag(_text(_question), const Offset(0, 800));
        await settle(t);
        await settle(t);
      },
      'a drag down on the handle': _dragHandle,
      'system back': _systemBack,
    };
    for (final way in stepOne.entries) {
      testWidgets('step one: ${way.key} closes without dialing',
          (tester) async {
        final node = _two();
        await _ask(tester, node: node);
        await way.value(tester);
        _expectClosedUndialed(tester, node);
      });
    }

    final stepTwo = <String, Future<void> Function(WidgetTester)>{
      'Close': (t) => tapOn(t, _button('Close')),
      'a tap outside': _tapOutside,
      'a drag down on the content': (t) async {
        await t.drag(_text(_help), const Offset(0, 800));
        await settle(t);
        await settle(t);
      },
      'a drag down on the handle': _dragHandle,
      'system back': _systemBack,
    };
    for (final way in stepTwo.entries) {
      testWidgets('step two: ${way.key} closes without dialing',
          (tester) async {
        final node = _two();
        await _ask(tester, node: node);
        await tapOn(tester, _button('Bob'));
        expect(_text(_otherKey('Bob')), findsOneWidget);
        await way.value(tester);
        _expectClosedUndialed(tester, node);
      });
    }

    testWidgets('a long list is closed by dragging the handle', (tester) async {
      final node = _node(names: _many());
      await _ask(tester, node: node, size: const Size(375, 640));
      await _dragHandle(tester);
      _expectClosedUndialed(tester, node);
    });

    testWidgets('node events are handled and leave the sheet alone',
        (tester) async {
      final node = _two();
      final h = await _ask(tester, node: node);
      await h.connect(devA);
      await h.emit(LatticeEvent.message(peerIdHex: devA, body: 'hello'));
      await h.emit(const LatticeEvent.listening(ticket: 'mine'));
      await settle(tester);
      expect(_text(_question), findsOneWidget);
      expect(_lines(tester), contains('$shortA » hello'));

      await tapOn(tester, _button('Alice'));
      await h.emit(LatticeEvent.peerDisconnected(peerIdHex: devA));
      await settle(tester);
      expect(_text(_otherKey('Alice')), findsOneWidget);
      expect(node.dialCalls, _asked);
    });

    testWidgets('dialing after the node began listening does not restart it',
        (tester) async {
      final node = _two();
      final h = await _ask(tester, node: node);
      await h.emit(const LatticeEvent.listening(ticket: 'mine'));
      await settle(tester);
      await tapOn(tester, _button(_new));
      expect(node.dialCalls, ['owner|$_ticket', 'connect|$_ticket']);
      expect(_lines(tester), isNot(contains(_goingOnline)));
    });

    testWidgets('every tappable control is labelled in both steps',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _ask(tester);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tapOn(tester, _button('Alice'));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  });

  group('scanning', () {
    final android = TargetPlatformVariant.only(TargetPlatform.android);

    Future<void> scanWith(WidgetTester tester, FakeNode node,
        [String? result = _ticket]) async {
      await pumpApp(tester, node: node, scan: (_) async => result);
      await tapOn(tester, find.byTooltip('Scan QR'));
    }

    testWidgets('a contact ticket is named and dialed', (tester) async {
      final node = _node(
          owner: const TicketOwner.contact(name: 'Alice', fingerprint: fpA),
          names: ['Alice']);
      await scanWith(tester, node, ' $_ticket ');
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _dialed);
      expect(_lines(tester), ['Ticket from Alice', _goingOnline, _dialing]);
    }, variant: android);

    testWidgets('an unknown ticket is dialed only after Someone new',
        (tester) async {
      final node = _two();
      await scanWith(tester, node);
      expect(_text(_question), findsOneWidget);
      expect(node.dialCalls, _asked);
      await tapOn(tester, _button(_new));
      expect(node.dialCalls, _dialed);
    }, variant: android);

    testWidgets('an unknown ticket is not dialed after Cancel', (tester) async {
      final node = _two();
      await scanWith(tester, node);
      await tapOn(tester, _button('Cancel'));
      _expectClosedUndialed(tester, node);
    }, variant: android);

    testWidgets('a malformed ticket is refused', (tester) async {
      final node = _two()..ownerThrows = 'bad hex';
      await scanWith(tester, node);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, _asked);
      expect(_lines(tester), [_badLine]);
    }, variant: android);

    testWidgets('no result does nothing', (tester) async {
      final node = _two();
      await scanWith(tester, node, null);
      expect(_sheet, findsNothing);
      expect(node.dialCalls, isEmpty);
      expect(_lines(tester), isEmpty);
    }, variant: android);

    testWidgets('a result after the dashboard is gone does nothing',
        (tester) async {
      final node = _two();
      final result = Completer<String?>();
      late BuildContext dashboard;
      await pumpApp(tester, node: node, scan: (context) {
        dashboard = context;
        return result.future;
      });
      await tapOn(tester, find.byTooltip('Scan QR'));
      unawaited(Navigator.of(dashboard).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const Scaffold())));
      await settle(tester);
      expect(find.byType(DashboardScreen, skipOffstage: false), findsNothing);
      result.complete(_ticket);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(node.dialCalls, isEmpty);
    }, variant: android);
  });

  group('layout', () {
    for (final size in const [Size(1280, 720), Size(375, 640)]) {
      final at = '${size.width.toInt()}×${size.height.toInt()}';

      testWidgets('two contacts fit without scrolling at $at', (tester) async {
        await _ask(tester, size: size);
        for (final finder in [
          _text(_question),
          _button(_new),
          _button('Alice'),
          _button('Bob'),
          _button('Cancel'),
        ]) {
          _expectInView(tester, finder);
        }
        await tapOn(tester, _button('Alice'));
        for (final finder in [
          _text(_otherKey('Alice')),
          _text(_verifiedKey),
          _text(fpA),
          _text(_ticketKey),
          _text(fpB),
          _text(_help),
          _button('Close'),
        ]) {
          _expectInView(tester, finder);
        }
        expectNothingCut(tester);
      });

      testWidgets('thirty contacts scroll at $at', (tester) async {
        final node = _node(names: _many());
        await _ask(tester, node: node, size: size);
        _expectInView(tester, _text(_question));
        _expectInView(tester, _button(_new));
        final bar = tester.widget<Scrollbar>(_inSheet(find.byType(Scrollbar)).first);
        expect(bar.thumbVisibility, isTrue);
        expect(_position(tester).maxScrollExtent, greaterThan(0));

        // Scrolled by hand to the end.
        for (var i = 0; i < 20 && _position(tester).extentAfter > 0; i++) {
          await tester.drag(_sheetScrollable, const Offset(0, -300));
          await settle(tester);
        }
        _expectInView(tester, _button('Contact 29'));
        await tester.tap(_button('Contact 29'));
        await settle(tester);
        expect(_position(tester).pixels, 0);
        _expectInView(tester, _text(_otherKey('Contact 29')));
        expect(node.dialCalls, _asked);
      });
    }

    testWidgets('the last of 200 contacts can be chosen', (tester) async {
      final names = [for (var i = 0; i < 200; i++) 'Person $i'];
      await _ask(tester, node: _node(names: names), size: const Size(375, 640));
      await tapOn(tester, _button('Person 199'));
      expect(_text(_otherKey('Person 199')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long name at 320×568 and text scale 2', (tester) async {
      final node = _node(names: [longName, 'Bob']);
      await _ask(tester,
          node: node, size: const Size(320, 568), textScale: 2);
      expect(longName, hasLength(64));
      expect(_text(longName), findsOneWidget);
      expectNothingCut(tester);
      await expectButtonsReachable(tester, within: _sheet);
      expectNothingCut(tester);

      await tapOn(tester, _button(longName));
      expect(_position(tester).pixels, 0);
      expect(_text(_otherKey(longName)), findsOneWidget);
      expectNothingCut(tester);
      for (final text in [fpA, fpB, _help]) {
        await tester.ensureVisible(_text(text));
        await settle(tester);
        expectNothingCut(tester);
      }
      await expectButtonsReachable(tester, within: _sheet);
      await tapOn(tester, _button('Close'));
      _expectClosedUndialed(tester, node);
    });

    testWidgets('the sheet stays inside the safe area', (tester) async {
      tester.view.padding = const FakeViewPadding(top: 40, bottom: 30);
      tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 30);
      await _ask(tester,
          node: _node(names: _many()), size: const Size(375, 640));
      expect(tester.getRect(_sheet).top, greaterThanOrEqualTo(40));
      // Taller than the default half screen.
      expect(tester.getRect(_sheet).height, greaterThan(400));
      await tester.ensureVisible(_button('Cancel'));
      await settle(tester);
      expect(tester.getRect(_button('Cancel')).bottom,
          lessThanOrEqualTo(640 - 30));
    });
  });
}
