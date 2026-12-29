import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network_changes.dart';
import '../peer_text.dart';
import '../rust/api/node.dart';
import '../services.dart';
import '../theme.dart';
import '../validation.dart';
import 'app_controller.dart';
import 'contacts_controller.dart';

enum LogKind { info, signal, peer, message, error }

class LogLine {
  LogLine(this.kind, this.text, this.at, {this.verified = false});

  /// The line is about a peer that was verified when it was logged.
  final bool verified;
  final LogKind kind;
  final String text;
  final DateTime at;

  Color get color => switch (kind) {
        LogKind.signal => Lx.teal,
        LogKind.peer => Lx.violet,
        LogKind.message => Lx.text,
        LogKind.error => Lx.danger,
        LogKind.info => Lx.muted,
      };
}

/// Live link health for one peer: direct-vs-relay path and RTT (ms).
class PeerLink {
  const PeerLink({required this.direct, this.rttMs});
  final bool direct;
  final int? rttMs;
}

/// What is known about one connected peer's trust: its root, the values the
/// user can compare out of band, and the node's trust state. Never
/// auto-verified; the node persists contacts, not this.
class PeerTrust {
  const PeerTrust({
    required this.rootIdHex,
    required this.rootFingerprint,
    required this.safetyNumber,
    required this.trust,
  });
  final String rootIdHex;
  final String rootFingerprint;
  final String safetyNumber;
  final TrustState trust;

  PeerTrust withTrust(TrustState trust) => PeerTrust(
        rootIdHex: rootIdHex,
        rootFingerprint: rootFingerprint,
        safetyNumber: safetyNumber,
        trust: trust,
      );
}

/// A ticket whose root is not a contact, to ask the user about before dialing.
class TicketQuestion {
  const TicketQuestion({
    required this.ticket,
    required this.fingerprint,
    required this.contacts,
  });

  /// Trimmed, as given to the node.
  final String ticket;

  /// Of the root the ticket names.
  final String fingerprint;

  /// Never empty.
  final List<ContactInfo> contacts;
}

/// Posts a notification while the app is in the background.
final notifyProvider = Provider<void Function(String title, String body)>(
    (_) => NotificationService.notifyBackground);

/// Largest outgoing message in UTF-8 bytes.
final maxMessageBytesProvider = Provider<int>((_) => maxMessageBytes());

class DashboardState {
  const DashboardState({
    this.listening = false,
    this.ticket,
    this.peers = const <String>{},
    this.links = const <String, PeerLink>{},
    this.trust = const <String, PeerTrust>{},
    this.log = const <LogLine>[],
  });

  final bool listening;
  final String? ticket;

  /// Connected peers by DEVICE PeerId hex (the session key used by `send`).
  final Set<String> peers;
  final Map<String, PeerLink> links;

  /// Trust details per connected peer (DEVICE PeerId hex); removed on disconnect.
  final Map<String, PeerTrust> trust;
  final List<LogLine> log;

  DashboardState copyWith({
    bool? listening,
    String? ticket,
    Set<String>? peers,
    Map<String, PeerLink>? links,
    Map<String, PeerTrust>? trust,
    List<LogLine>? log,
  }) =>
      DashboardState(
        listening: listening ?? this.listening,
        ticket: ticket ?? this.ticket,
        peers: peers ?? this.peers,
        links: links ?? this.links,
        trust: trust ?? this.trust,
        log: log ?? this.log,
      );
}

/// A network switch arrives as a burst of events; the node is told once, this
/// long after the last one.
const _networkChangeDelay = Duration(milliseconds: 500);

final dashboardProvider =
    NotifierProvider<DashboardController, DashboardState>(DashboardController.new);

class DashboardController extends Notifier<DashboardState> {
  Node? _node;

  /// The root of each device's last session, to name it while reconnecting.
  final Map<String, String> _lastRoot = {};

  /// The current dial's retry line, replaced by the next one.
  LogLine? _retryLine;

  @override
  DashboardState build() {
    _lastRoot.clear();
    _retryLine = null;
    final stage = ref.watch(appControllerProvider);
    if (stage is! StageUnlocked) {
      _node = null;
      return const DashboardState();
    }
    _node = stage.node;
    final sub = stage.node.events().listen(_onEvent);
    ref.onDispose(sub.cancel);
    Timer? networkTimer;
    final networkSub = ref.watch(networkChangesProvider).listen(
      (_) {
        networkTimer?.cancel();
        networkTimer = Timer(_networkChangeDelay, stage.node.networkChange);
      },
      // An error says nothing about the network.
      onError: (Object _) {},
    );
    ref.onDispose(() {
      networkSub.cancel();
      networkTimer?.cancel();
    });
    // Seed the console via the returned state — `state` isn't readable until
    // build() returns, so we can't call _log() here.
    return DashboardState(
      log: [LogLine(LogKind.info, 'Identity loaded · ${stage.identity.fingerprint}', DateTime.now())],
    );
  }

  void _onEvent(LatticeEvent e) {
    switch (e) {
      case LatticeEvent_Listening(:final ticket):
        state = state.copyWith(listening: true, ticket: ticket);
        _log(LogKind.signal, 'Online · accepting connections');
        _syncForegroundService();
      case LatticeEvent_ListeningStopped():
        state = state.copyWith(listening: false);
        _log(LogKind.signal, 'Stopped listening');
        _syncForegroundService();
      case LatticeEvent_PeerConnected(
          :final peerIdHex,
          :final rootFingerprint,
          :final safetyNumber,
          :final rootIdHex,
          :final trust,
        ):
        _lastRoot[peerIdHex] = rootIdHex;
        state = state.copyWith(
          peers: {...state.peers, peerIdHex},
          trust: {
            ...state.trust,
            peerIdHex: PeerTrust(
              rootIdHex: rootIdHex,
              rootFingerprint: rootFingerprint,
              safetyNumber: safetyNumber,
              trust: trust,
            ),
          },
        );
        final label = _label(peerIdHex);
        _log(
          LogKind.peer,
          'Secure session up · $label · root $rootFingerprint · '
          'safety number $safetyNumber (${trustWord(trust)})',
          verified: _verified(peerIdHex),
        );
        _syncForegroundService();
        ref.read(notifyProvider)('Peer connected · $label', 'Secure session up');
      case LatticeEvent_Resumed(
          :final peerIdHex,
          :final rootFingerprint,
          :final safetyNumber,
          :final rootIdHex,
          :final trust,
        ):
        _lastRoot[peerIdHex] = rootIdHex;
        state = state.copyWith(trust: {
          ...state.trust,
          peerIdHex: PeerTrust(
            rootIdHex: rootIdHex,
            rootFingerprint: rootFingerprint,
            safetyNumber: safetyNumber,
            trust: trust,
          ),
        });
        _log(LogKind.signal, 'Resumed without re-handshake · ${_label(peerIdHex)}',
            verified: _verified(peerIdHex));
      case LatticeEvent_TrustChanged(:final peerIdHex, :final trust):
        final entry = state.trust[peerIdHex];
        if (entry != null) {
          state = state.copyWith(
              trust: {...state.trust, peerIdHex: entry.withTrust(trust)});
        }
      case LatticeEvent_Reconnecting(:final peerIdHex):
        _retryLine = null;
        _log(LogKind.info, 'Reconnecting to ${_lastLabel(peerIdHex)}…');
      case LatticeEvent_Retrying(:final attempt):
        final line = LogLine(LogKind.info, retryText(attempt), DateTime.now());
        // By identity: a message with the same words must stay.
        _append(line, state.log.where((l) => !identical(l, _retryLine)));
        _retryLine = line;
      case LatticeEvent_Link(:final peerIdHex, :final direct, :final rttMs):
        state = state.copyWith(links: {
          ...state.links,
          peerIdHex: PeerLink(direct: direct, rttMs: rttMs),
        });
      case LatticeEvent_PeerDisconnected(:final peerIdHex):
        // Taken before the entry is removed.
        final label = _label(peerIdHex);
        final verified = _verified(peerIdHex);
        state = state.copyWith(
          peers: {...state.peers}..remove(peerIdHex),
          links: {...state.links}..remove(peerIdHex),
          trust: {...state.trust}..remove(peerIdHex),
        );
        _log(LogKind.peer, 'Session closed · $label', verified: verified);
        _syncForegroundService();
      case LatticeEvent_Message(:final peerIdHex, :final body):
        final label = _label(peerIdHex);
        _log(LogKind.message, '$label » $body', verified: _verified(peerIdHex));
        ref.read(notifyProvider)('Message · $label', body);
      case LatticeEvent_AuthFailed() ||
            LatticeEvent_VersionMismatch() ||
            LatticeEvent_PeerBusy() ||
            LatticeEvent_BadTicket():
        _log(LogKind.error, failureText(e) ?? e.toString());
      case LatticeEvent_Error(:final message):
        _log(LogKind.error, message);
    }
  }

  void toggleListen() {
    final node = _node;
    if (node == null) return;
    if (state.listening) {
      node.stopListening();
    } else {
      _log(LogKind.info, 'Going online (contacting relay)…');
      node.startListening();
    }
    // FGS state is reconciled from events (listening / peer connected).
  }

  /// Run the foreground service whenever the node needs to stay alive in the
  /// background — listening, or holding at least one live peer session (so a
  /// dialer-only connection survives backgrounding too).
  void _syncForegroundService() {
    if (state.listening || state.peers.isNotEmpty) {
      ForegroundService.instance.start();
    } else {
      ForegroundService.instance.stop();
    }
  }

  Future<String?> ticketForShare() async {
    final node = _node;
    if (node == null) return null;
    // A peer can only dial the ticket while the node is listening.
    if (!state.listening) {
      _log(LogKind.info, 'Going online (contacting relay)…');
      node.startListening();
    }
    try {
      final t = await node.myTicket();
      state = state.copyWith(ticket: t);
      return t;
    } catch (e) {
      _log(LogKind.error, 'Ticket failed: $e');
      return null;
    }
  }

  /// Dials [ticket], or returns the question to ask first. A returned question
  /// means that nothing was dialed and the node did not go online.
  TicketQuestion? connect(String ticket) {
    final node = _node;
    final t = ticket.trim();
    if (node == null || t.isEmpty) return null;
    final TicketOwner owner;
    try {
      owner = node.ticketOwner(ticket: t);
    } catch (e) {
      _log(LogKind.error, failureText(LatticeEvent.badTicket(message: '$e'))!);
      return null;
    }
    switch (owner) {
      case TicketOwner_Own():
        break;
      case TicketOwner_Contact(:final name):
        _log(LogKind.info, ticketFromText(name));
      case TicketOwner_Other(:final fingerprint):
        final contacts = ref.read(contactsProvider).contacts;
        if (contacts.isNotEmpty) {
          return TicketQuestion(ticket: t, fingerprint: fingerprint, contacts: contacts);
        }
    }
    _dial(node, t);
    return null;
  }

  /// Dials the ticket of [question].
  void dial(TicketQuestion question) {
    final node = _node;
    if (node != null) _dial(node, question.ticket);
  }

  void _dial(Node node, String ticket) {
    // Go online when we dial: a listening node makes iroh actively maintain its
    // relay link (to stay reachable), which keeps the connection warm in the
    // background — the difference between a dialer-only node (relay idles out,
    // no background delivery) and a listener (stays reachable, notifications fire).
    if (!state.listening) {
      _log(LogKind.info, 'Going online…');
      node.startListening();
    }
    _retryLine = null;
    _log(LogKind.info, 'Dialing peer…');
    node.connect(ticket: ticket);
  }

  Future<void> send(String peerIdHex, String body) async {
    final node = _node;
    if (node == null || body.isEmpty) return;
    final tooLarge = messageSizeError(body, ref.read(maxMessageBytesProvider));
    if (tooLarge != null) {
      _log(LogKind.error, tooLarge);
      return;
    }
    try {
      await node.send(peerIdHex: peerIdHex, body: body);
      _log(LogKind.message, 'you » $body');
    } catch (e) {
      _log(LogKind.error, 'Send failed: $e');
    }
  }

  void clearLog() => state = state.copyWith(log: const []);

  void _log(LogKind kind, String text, {bool verified = false}) =>
      _append(LogLine(kind, text, DateTime.now(), verified: verified), state.log);

  /// Sets the console to [log] followed by [line].
  void _append(LogLine line, Iterable<LogLine> log) {
    final next = [...log, line];
    // Bound the console.
    state = state.copyWith(log: next.length > 300 ? next.sublist(next.length - 300) : next);
  }

  String _label(String hex) => peerLabel(hex, state.trust[hex]?.trust);

  bool _verified(String hex) => state.trust[hex]?.trust is TrustState_Verified;

  /// The contact's name for the root of [hex]'s last session, else the short id.
  String _lastLabel(String hex) {
    final root = _lastRoot[hex];
    for (final c in ref.read(contactsProvider).contacts) {
      if (c.rootIdHex == root) return c.name;
    }
    return shortPeerId(hex);
  }
}
