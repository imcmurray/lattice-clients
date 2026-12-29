import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/peer_text.dart';
import 'package:lattice_node/src/rust/api/node.dart';

void main() {
  const peer = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  test('constants carry the agreed wording', () {
    expect(kUnverifiedPeer, 'Unverified — compare the safety number out of band');
    expect(kVersionMismatch, 'The peer runs an incompatible Lattice version');
  });

  test('contact wording', () {
    expect(kNotAContact, 'Not one of your verified contacts');
    expect(kOwnDevice, 'Your own device');
    expect(
        kContactsHelp,
        'Only the verified mark tells you who you are talking to. '
        'A name in a message proves nothing: anyone can type any name.');
    expect(
        keyChangedText('Bo'),
        'This device was verified as Bo, but now uses a different key. Do not '
        'trust it until you have compared the safety number with Bo in person '
        'or by phone.');
  });

  test('peerLabel gives the name only for a verified peer', () {
    expect(peerLabel(peer, const TrustState.verified(name: 'Alice')), 'Alice');
    for (final trust in const <TrustState?>[
      null,
      TrustState.own(),
      TrustState.unverified(),
      TrustState.keyChanged(name: 'Alice'),
    ]) {
      expect(peerLabel(peer, trust), shortPeerId(peer), reason: '$trust');
    }
  });

  test('trustWord names each state', () {
    expect(trustWord(const TrustState.verified(name: 'A')), 'verified');
    expect(trustWord(const TrustState.own()), 'your own device');
    expect(trustWord(const TrustState.unverified()), 'unverified');
    expect(trustWord(const TrustState.keyChanged(name: 'A')),
        'key changed, do not trust');
  });

  test('verifiedDate gives the local date', () {
    for (final seconds in [0, 1700000000, 1767225599]) {
      final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
      expect(
          verifiedDate(seconds),
          '${d.year}-${'${d.month}'.padLeft(2, '0')}-'
          '${'${d.day}'.padLeft(2, '0')}');
    }
  });

  test('verifiedDate is unknown outside the range, without throwing', () {
    for (final seconds in [
      -1,
      -9223372036854775808,
      8640000000001,
      9223372036854775807,
    ]) {
      expect(verifiedDate(seconds), 'unknown', reason: '$seconds');
    }
    expect(() => verifiedDate(8640000000000), returnsNormally);
  });

  test('contactErrorText gives a sentence for each error', () {
    expect(
        contactErrorText(const ContactError.nameTaken(
            existingFingerprint: 'a', newFingerprint: 'b')),
        'Another contact already has this name.');
    expect(
        contactErrorText(const ContactError.notAuthenticated()),
        'This peer has not connected since the app started. Connect again, '
        'then compare the safety number.');
    expect(contactErrorText(const ContactError.notLoaded()),
        'The contacts are not loaded.');
    expect(contactErrorText(const ContactError.other(message: 'why')), 'why');
    expect(contactErrorText(StateError('boom')), 'Bad state: boom');
  });

  test('AuthFailed starts with "Authentication failed" and includes the message', () {
    final t = failureText(const LatticeEvent.authFailed(peerIdHex: peer, message: 'bad cert chain'));
    expect(t, isNotNull);
    expect(t, startsWith('Authentication failed'));
    expect(t, contains('bad cert chain'));
  });

  test('AuthFailed with an empty peer id (unattributed) still reads well', () {
    final t = failureText(const LatticeEvent.authFailed(peerIdHex: '', message: 'forged'));
    expect(t, startsWith('Authentication failed'));
    expect(t, contains('forged'));
  });

  test('VersionMismatch contains kVersionMismatch', () {
    final t = failureText(const LatticeEvent.versionMismatch(peerIdHex: peer, message: 'wire version 3'));
    expect(t, isNotNull);
    expect(t, contains(kVersionMismatch));
  });

  test('PeerBusy says busy and that the app is retrying', () {
    final t = failureText(const LatticeEvent.peerBusy(peerIdHex: peer));
    expect(t, isNotNull);
    expect(t!.toLowerCase(), contains('busy'));
    expect(t.toLowerCase(), contains('retrying'));
  });

  test('BadTicket mentions the ticket and asks for a new one', () {
    final t = failureText(const LatticeEvent.badTicket(message: 'old ticket version 2'));
    expect(t, isNotNull);
    expect(t!.toLowerCase(), contains('ticket'));
    expect(t.toLowerCase(), contains('new ticket'));
    expect(t, contains('old ticket version 2'));
  });

  test('retryText names the attempt', () {
    expect(retryText(3), 'Still looking for a route, try 3');
  });

  test('a retry is not a failure text', () {
    expect(
        failureText(const LatticeEvent.retrying(peerIdHex: peer, attempt: 2)),
        isNull);
  });

  test('the four failure texts are distinct', () {
    final texts = <String?>[
      failureText(const LatticeEvent.authFailed(peerIdHex: peer, message: 'm')),
      failureText(const LatticeEvent.versionMismatch(peerIdHex: peer, message: 'm')),
      failureText(const LatticeEvent.peerBusy(peerIdHex: peer)),
      failureText(const LatticeEvent.badTicket(message: 'm')),
    ];
    expect(texts.every((t) => t != null && t.isNotEmpty), isTrue);
    expect(texts.toSet().length, 4);
  });

  test('null for Message, Listening and PeerConnected (and other events)', () {
    expect(failureText(const LatticeEvent.message(peerIdHex: peer, body: 'hi')), isNull);
    expect(failureText(const LatticeEvent.listening(ticket: 'abcd')), isNull);
    expect(
      failureText(const LatticeEvent.peerConnected(
        peerIdHex: peer,
        rootFingerprint: 'aaaa bbbb',
        safetyNumber: '11111 22222',
        rootIdHex: 'r',
        trust: TrustState.unverified(),
      )),
      isNull,
    );
    expect(
      failureText(const LatticeEvent.resumed(
        peerIdHex: peer,
        rootFingerprint: 'aaaa bbbb',
        safetyNumber: '11111 22222',
        rootIdHex: 'r',
        trust: TrustState.unverified(),
      )),
      isNull,
    );
    expect(failureText(const LatticeEvent.listeningStopped()), isNull);
    expect(failureText(const LatticeEvent.reconnecting(peerIdHex: peer)), isNull);
    expect(failureText(const LatticeEvent.peerDisconnected(peerIdHex: peer)), isNull);
    expect(failureText(const LatticeEvent.error(message: 'x')), isNull);
    expect(failureText(const LatticeEvent.link(peerIdHex: peer, direct: true, rttMs: 5)), isNull);
  });
}
