// Shared fakes for the contacts and dashboard tests: no native library, no
// network, no fetched fonts.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/rust/api/node.dart';
import 'package:lattice_node/src/screens/dashboard_screen.dart';
import 'package:lattice_node/src/state/app_controller.dart';
import 'package:lattice_node/src/state/dashboard_controller.dart';
import 'package:lattice_node/src/theme.dart';

// DEVICE PeerIds, and the short form of each.
final String devA = 'aaaaaaaa' * 8;
final String devB = 'bbbbbbbb' * 8;
final String devC = 'cccccccc' * 8;
const String shortA = 'aaaaaaaa…';
const String shortB = 'bbbbbbbb…';
const String shortC = 'cccccccc…';

// ROOT ids, never equal to a device id.
final String rootA = '11111111' * 8;
final String rootB = '22222222' * 8;
final String rootC = '33333333' * 8;

const String fpA = '0a1b 2c3d 4e5f 6071 8293 a4b5 c6d7 e8f9 0123 4567';
const String fpB = '9999 8888 7777 6666 5555 4444 3333 2222 1111 0000';
const String safetyA =
    '12345 67890 11223 34455 66778 89900 13579 24680 97531 86420 11111 22222';
const String safetyB =
    '33333 44444 55555 66666 77777 88888 99999 00000 12121 34343 56565 78787';

/// 64 characters without a space.
final String longName = 'Wolfeschlegelste' * 4;

ContactInfo contact(String root, String name,
        {String fingerprint = fpA, int verifiedAt = 1700000000}) =>
    ContactInfo(
      rootIdHex: root,
      name: name,
      fingerprint: fingerprint,
      verifiedAt: verifiedAt,
    );

class FakeNode extends Fake implements Node {
  final StreamController<LatticeEvent> controller =
      StreamController<LatticeEvent>.broadcast();
  int subscriptions = 0;

  /// Calls to `networkChange`.
  int networkChanges = 0;

  @override
  void networkChange() => networkChanges++;

  List<ContactInfo> stored = <ContactInfo>[];
  String? loadError;
  Object? listThrows;

  /// Contact-changing calls, as `op|arg|arg`.
  final List<String> calls = <String>[];
  final List<(String, String)> sent = <(String, String)>[];

  /// Thrown by the next contact-changing call, then cleared.
  Object? failNext;

  /// While set, contact-changing calls wait for it.
  Completer<void>? hold;

  /// Ticket calls in order: `owner|ticket`, `listen`, `connect|ticket`, `ticket`.
  final List<String> dialCalls = <String>[];

  /// What `ticketOwner` returns, unless [ownerThrows] is set.
  TicketOwner owner = const TicketOwner.other(fingerprint: fpB);
  Object? ownerThrows;

  /// What `myTicket` returns, unless [ticketThrows] is set.
  String ticket = 'fake-ticket';
  Object? ticketThrows;

  /// Runs on each entry added to [dialCalls].
  void Function(String call)? onDialCall;

  void _record(String call) {
    dialCalls.add(call);
    onDialCall?.call(call);
  }

  @override
  TicketOwner ticketOwner({required String ticket}) {
    _record('owner|$ticket');
    final error = ownerThrows;
    if (error != null) throw error;
    return owner;
  }

  @override
  void startListening() => _record('listen');

  @override
  Future<String> myTicket() async {
    _record('ticket');
    final error = ticketThrows;
    if (error != null) throw error;
    return ticket;
  }

  @override
  void connect({required String ticket}) => _record('connect|$ticket');

  @override
  Stream<LatticeEvent> events() {
    subscriptions++;
    return controller.stream;
  }

  @override
  String? contactsError() => loadError;

  @override
  List<ContactInfo> contacts() {
    final error = listThrows;
    if (error != null) throw error;
    return List<ContactInfo>.of(stored);
  }

  Future<void> _change(String call, void Function() apply) async {
    calls.add(call);
    final wait = hold;
    if (wait != null) await wait.future;
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
    apply();
  }

  @override
  Future<void> markVerified({required String rootIdHex, required String name}) =>
      _change('mark|$rootIdHex|$name',
          () => stored = [...stored, contact(rootIdHex, name)]);

  @override
  Future<void> renameContact({required String rootIdHex, required String name}) =>
      _change('rename|$rootIdHex|$name', () {
        stored = [
          for (final c in stored)
            c.rootIdHex == rootIdHex
                ? contact(rootIdHex, name,
                    fingerprint: c.fingerprint, verifiedAt: c.verifiedAt.toInt())
                : c,
        ];
      });

  @override
  Future<void> removeContact({required String rootIdHex}) => _change(
      'remove|$rootIdHex',
      () => stored = stored.where((c) => c.rootIdHex != rootIdHex).toList());

  @override
  Future<void> startNewContacts() => _change('startNew', () {
        loadError = null;
        listThrows = null;
        stored = <ContactInfo>[];
      });

  @override
  Future<void> send({required String peerIdHex, required String body}) async {
    sent.add((peerIdHex, body));
  }
}

class FakeAppController extends AppController {
  FakeAppController(this.stage);
  final AppStage stage;

  @override
  AppStage build() => stage;

  /// Takes the node away.
  void lock() => state = const StageLocked(biometric: false);
}

const IdentitySummary identity = IdentitySummary(
  peerIdHex: 'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd',
  fingerprint: 'dead beef dead beef dead beef dead beef dead beef',
);

class Harness {
  Harness(this.tester, this.node);
  final WidgetTester tester;
  final FakeNode node;

  /// Notifications, as (title, body).
  final List<(String, String)> notes = <(String, String)>[];

  Future<void> emit(LatticeEvent event) async {
    node.controller.add(event);
    // With a duration, so that the event is delivered before the one frame.
    await tester.pump(Duration.zero);
  }

  Future<void> connect(
    String device, {
    String? root,
    TrustState trust = const TrustState.unverified(),
    String fingerprint = fpA,
    String safety = safetyA,
  }) =>
      emit(LatticeEvent.peerConnected(
        peerIdHex: device,
        rootFingerprint: fingerprint,
        safetyNumber: safety,
        rootIdHex: root ?? rootA,
        trust: trust,
      ));
}

/// Lets route transitions and scrolling finish. Not `pumpAndSettle`: the
/// background animation repeats while the node is online.
Future<void> settle(WidgetTester tester) async {
  // With a duration, so that pending work runs before the frame that starts a
  // route transition.
  await tester.pump(Duration.zero);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

/// Pumps [home] (the dashboard when null) over a fake node.
Future<Harness> pumpApp(
  WidgetTester tester, {
  FakeNode? node,
  Widget? home,
  Size size = const Size(1280, 900),
  double textScale = 1,
  Future<String?> Function(BuildContext context)? scan,
}) async {
  usePlatformFonts = true;
  addTearDown(() => usePlatformFonts = false);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final harness = Harness(tester, node ?? FakeNode());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appControllerProvider.overrideWith(
            () => FakeAppController(StageUnlocked(harness.node, identity))),
        notifyProvider.overrideWithValue(
            (title, body) => harness.notes.add((title, body))),
        maxMessageBytesProvider.overrideWithValue(1000),
        if (scan != null) scanTicketProvider.overrideWithValue(scan),
      ],
      child: MaterialApp(
        theme: latticeTheme(),
        home: home ?? const DashboardScreen(identity: identity),
      ),
    ),
  );
  await settle(tester);
  return harness;
}
