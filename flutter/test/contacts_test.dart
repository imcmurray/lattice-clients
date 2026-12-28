// Contacts controller, dialogs, Contacts screen and the "not loaded" notice.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/peer_text.dart';
import 'package:lattice_node/src/rust/api/node.dart';
import 'package:lattice_node/src/screens/contacts_screen.dart';
import 'package:lattice_node/src/state/app_controller.dart';
import 'package:lattice_node/src/state/contacts_controller.dart';
import 'package:lattice_node/src/widgets/contacts_notice.dart';

import 'support/fake_node.dart';

const _taken = ContactError.nameTaken(
    existingFingerprint: fpA, newFingerprint: fpB);
const _emptyHelp = 'To add someone, connect to them, compare the safety number '
    'on their card in person or by phone, then choose "Mark as verified".';

ProviderContainer _container(AppStage stage) {
  final container = ProviderContainer(overrides: [
    appControllerProvider.overrideWith(() => FakeAppController(stage)),
  ]);
  addTearDown(container.dispose);
  return container;
}

Finder _button(String label) =>
    find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(_button(label)).enabled;

Finder _inDialog(Finder finder) =>
    find.descendant(of: find.byType(Dialog), matching: finder);

FakeNode _two() => FakeNode()
  ..stored = [
    contact(rootB, 'Zed', fingerprint: fpB),
    contact(rootA, 'Alice'),
  ];

Future<Harness> _screen(WidgetTester tester, FakeNode node) =>
    pumpApp(tester, node: node, home: const ContactsScreen());

void main() {
  testWidgets('a short Contacts screen starts at the top', (tester) async {
    await _screen(tester, _two());
    expect(tester.getTopLeft(find.byType(BackButton)).dy, lessThan(40));
  });

  group('ContactsController', () {
    test('is empty without an error when the app is not unlocked', () {
      final state = _container(const StageLoading()).read(contactsProvider);
      expect(state.contacts, isEmpty);
      expect(state.error, isNull);
    });

    test('gives the load error and no contacts', () {
      final node = _two()..loadError = 'bad file';
      final state = _container(StageUnlocked(node, identity)).read(contactsProvider);
      expect(state.contacts, isEmpty);
      expect(state.error, 'bad file');
    });

    test('turns a throwing list into an error text', () {
      final node = FakeNode()
        ..listThrows = const ContactError.other(message: 'disk gone');
      final state = _container(StageUnlocked(node, identity)).read(contactsProvider);
      expect(state.contacts, isEmpty);
      expect(state.error, 'disk gone');
    });

    test('re-reads the list after each change and passes errors on', () async {
      final node = FakeNode();
      final container = _container(StageUnlocked(node, identity));
      final controller = container.read(contactsProvider.notifier);
      List<String> names() =>
          [for (final c in container.read(contactsProvider).contacts) c.name];

      await controller.markVerified(rootA, 'Alice');
      expect(names(), ['Alice']);
      await controller.rename(rootA, 'Al');
      expect(names(), ['Al']);
      node.failNext = _taken;
      await expectLater(controller.markVerified(rootB, 'Al'),
          throwsA(isA<ContactError_NameTaken>()));
      await controller.remove(rootA);
      expect(names(), isEmpty);
      expect(node.calls, [
        'mark|$rootA|Alice',
        'rename|$rootA|Al',
        'mark|$rootB|Al',
        'remove|$rootA',
      ]);
    });
  });

  group('Contacts screen', () {
    testWidgets('lists contacts in node order with fingerprint and date',
        (tester) async {
      await _screen(tester, _two());
      expect(find.text('Contacts'), findsOneWidget);
      expect(find.text(kContactsHelp), findsOneWidget);
      expect(find.text(fpA), findsOneWidget);
      expect(find.text(fpB), findsOneWidget);
      expect(find.text('Verified on ${verifiedDate(1700000000)}'), findsNWidgets(2));
      expect(tester.getTopLeft(find.text('Zed')).dy,
          lessThan(tester.getTopLeft(find.text('Alice')).dy));
      expect(
          find.byWidgetPredicate(
              (w) => w is Icon && w.semanticLabel == 'Verified'),
          findsNWidgets(2));
      for (final label in ['Rename Alice', 'Rename Zed', 'Remove Alice', 'Remove Zed']) {
        expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
      }
      expect(find.text('No verified contacts yet'), findsNothing);
      expect(find.text('Contacts could not be loaded'), findsNothing);
    });

    testWidgets('every control has a label', (tester) async {
      final handle = tester.ensureSemantics();
      await _screen(tester, _two());
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    for (final open in ['Rename', 'Remove', 'Start a new list']) {
      testWidgets('every control of the "$open" dialog has a label',
          (tester) async {
        final handle = tester.ensureSemantics();
        final node = _two();
        if (open == 'Start a new list') node.loadError = 'bad file';
        await _screen(tester, node);
        await tapOn(tester, _button(open).last);
        expect(find.byType(Dialog), findsOneWidget);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }

    testWidgets('a huge or negative date does not throw', (tester) async {
      final node = FakeNode()
        ..stored = [
          contact(rootA, 'Alice', verifiedAt: 9223372036854775807),
          contact(rootB, 'Bob', verifiedAt: -1),
        ];
      await _screen(tester, node);
      expect(tester.takeException(), isNull);
      expect(find.text('Verified on unknown'), findsNWidgets(2));
    });

    testWidgets('a name with markup characters appears as typed', (tester) async {
      final node = FakeNode()..stored = [contact(rootA, '<b>Al</b> *x* :smile:')];
      await _screen(tester, node);
      expect(find.text('<b>Al</b> *x* :smile:'), findsOneWidget);
    });

    testWidgets('an empty list explains how to add someone', (tester) async {
      await _screen(tester, FakeNode());
      expect(find.text(kContactsHelp), findsOneWidget);
      expect(find.text('No verified contacts yet'), findsOneWidget);
      expect(find.text(_emptyHelp), findsOneWidget);
    });

    testWidgets('a load error replaces the empty-list text with the notice',
        (tester) async {
      await _screen(tester, FakeNode()..loadError = 'bad file');
      expect(find.text(kContactsHelp), findsOneWidget);
      expect(find.byType(ContactsNotice), findsOneWidget);
      expect(find.text('Contacts could not be loaded'), findsOneWidget);
      expect(find.text('bad file'), findsOneWidget);
      expect(find.text('No verified contacts yet'), findsNothing);
    });
  });

  group('Rename', () {
    testWidgets('starts with the current name and saves the new one',
        (tester) async {
      final h = await _screen(tester, _two());
      await tapOn(tester, _button('Rename').last);
      expect(find.text('Rename contact'), findsOneWidget);
      expect(_inDialog(find.text('Name for this contact')), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Alice');

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(_enabled(tester, 'Cancel'), isTrue);
      expect(tester.widget<ButtonStyleButton>(_inDialog(find.byType(FilledButton))).enabled,
          isFalse);

      await tester.enterText(find.byType(TextField), 'Alicia');
      await tester.pump();
      await tapOn(tester, _inDialog(find.byType(FilledButton)));
      expect(h.node.calls, ['rename|$rootA|Alicia']);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Alicia'), findsOneWidget);
      expect(find.text('Alice'), findsNothing);
    });

    testWidgets('a taken name stays in the dialog with both fingerprints',
        (tester) async {
      final h = await _screen(tester, _two());
      h.node.failNext = _taken;
      await tapOn(tester, _button('Rename').last);
      await tester.enterText(find.byType(TextField), 'Zed');
      await tester.pump();
      await tapOn(tester, _inDialog(find.byType(FilledButton)));

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Another contact already has this name.'), findsOneWidget);
      expect(_inDialog(find.text('The contact with this name')), findsOneWidget);
      expect(_inDialog(find.text('The one you are naming')), findsOneWidget);
      expect(_inDialog(find.text(fpA)), findsOneWidget);
      expect(_inDialog(find.text(fpB)), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Zed');

      await tester.enterText(find.byType(TextField), 'Zed 2');
      await tester.pump();
      expect(find.text('Another contact already has this name.'), findsNothing);
      await tapOn(tester, _inDialog(find.byType(FilledButton)));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Zed 2'), findsOneWidget);
    });
  });

  group('Remove', () {
    testWidgets('asks first; Cancel makes no call', (tester) async {
      final h = await _screen(tester, _two());
      await tapOn(tester, _button('Remove').last);
      expect(find.text('Remove contact?'), findsOneWidget);
      expect(
          find.text('Alice will show as unverified until you compare the safety '
              'number and verify them again.'),
          findsOneWidget);
      await tapOn(tester, _button('Cancel'));
      expect(h.node.calls, isEmpty);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Alice'), findsOneWidget);
    });

    testWidgets('Remove removes by root id', (tester) async {
      final h = await _screen(tester, _two());
      await tapOn(tester, _button('Remove').last);
      await tapOn(tester, _inDialog(_button('Remove')));
      expect(h.node.calls, ['remove|$rootA']);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Alice'), findsNothing);
      expect(find.text('Zed'), findsOneWidget);
    });

    testWidgets('an error stays in the dialog', (tester) async {
      final h = await _screen(tester, _two());
      h.node.failNext = const ContactError.other(message: 'cannot write');
      await tapOn(tester, _button('Remove').last);
      await tapOn(tester, _inDialog(_button('Remove')));
      expect(find.byType(Dialog), findsOneWidget);
      expect(_inDialog(find.text('cannot write')), findsOneWidget);
      expect(_enabled(tester, 'Cancel'), isTrue);
    });
  });

  group('Start a new list', () {
    Future<Harness> open(WidgetTester tester) async {
      final h = await _screen(tester, FakeNode()..loadError = 'bad file');
      await tapOn(tester, _button('Start a new list'));
      expect(find.text('Start a new list?'), findsOneWidget);
      expect(
          find.text('The old file is kept, but the app will no longer use it. '
              'The new list starts empty.'),
          findsOneWidget);
      return h;
    }

    testWidgets('Cancel makes no call', (tester) async {
      final h = await open(tester);
      await tapOn(tester, _button('Cancel'));
      expect(h.node.calls, isEmpty);
      expect(find.text('bad file'), findsOneWidget);
    });

    testWidgets('confirming calls once and the notice goes away', (tester) async {
      final h = await open(tester);
      await tapOn(tester, _button('Start new list'));
      expect(h.node.calls, ['startNew']);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Contacts could not be loaded'), findsNothing);
      expect(find.text('No verified contacts yet'), findsOneWidget);
    });

    testWidgets('a failure shows in the dialog and the notice stays',
        (tester) async {
      final h = await open(tester);
      h.node.failNext = const ContactError.other(message: 'read-only disk');
      await tapOn(tester, _button('Start new list'));
      expect(_inDialog(find.text('read-only disk')), findsOneWidget);
      await tapOn(tester, _button('Cancel'));
      expect(find.text('Contacts could not be loaded'), findsOneWidget);
      expect(find.text('bad file'), findsOneWidget);
    });
  });

  group('while a call is running', () {
    Future<void> expectLocked(
        WidgetTester tester, FakeNode node, Finder action) async {
      node.hold = Completer<void>();
      await tapOn(tester, action);
      await tester.tap(action, warnIfMissed: false);
      await settle(tester);
      expect(node.calls, hasLength(1));
      for (final b in tester.widgetList<ButtonStyleButton>(
          _inDialog(find.byWidgetPredicate((w) => w is ButtonStyleButton)))) {
        expect(b.enabled, isFalse);
      }
      await tester.tapAt(const Offset(4, 4)); // the barrier
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      await tester.binding.handlePopRoute(); // the back button
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      node.hold!.complete();
      await settle(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(node.calls, hasLength(1));
      expect(tester.takeException(), isNull);
    }

    testWidgets('rename cannot be repeated or dismissed', (tester) async {
      final h = await _screen(tester, _two());
      await tapOn(tester, _button('Rename').last);
      await expectLocked(tester, h.node, _inDialog(find.byType(FilledButton)));
    });

    testWidgets('remove cannot be repeated or dismissed', (tester) async {
      final h = await _screen(tester, _two());
      await tapOn(tester, _button('Remove').last);
      await expectLocked(tester, h.node, _inDialog(_button('Remove')));
    });

    testWidgets('start-new cannot be repeated or dismissed', (tester) async {
      final h = await _screen(tester, FakeNode()..loadError = 'bad file');
      await tapOn(tester, _button('Start a new list'));
      await expectLocked(tester, h.node, _button('Start new list'));
    });

    testWidgets('tearing the app down before the call ends throws nothing',
        (tester) async {
      final h = await _screen(tester, _two());
      h.node.hold = Completer<void>();
      await tapOn(tester, _button('Remove').last);
      await tapOn(tester, _inDialog(_button('Remove')));
      await tester.pumpWidget(const SizedBox());
      h.node.hold!.complete();
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
