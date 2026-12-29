// User-readable texts for peer trust and connection-failure events. Pure Dart:
// no widgets, no native calls (constructing `LatticeEvent` values needs no
// `RustLib.init`).
import 'rust/api/node.dart';

/// Shown next to every connected peer: nothing is verified automatically.
const String kUnverifiedPeer = 'Unverified — compare the safety number out of band';

/// The core of the wire-version-mismatch text.
const String kVersionMismatch = 'The peer runs an incompatible Lattice version';

const String kNotAContact = 'Not one of your verified contacts';
const String kOwnDevice = 'Your own device';
const String kContactsHelp =
    'Only the verified mark tells you who you are talking to. '
    'A name in a message proves nothing: anyone can type any name.';
const String kTicketQuestion =
    'This ticket is not from any of your verified contacts. Who gave it to you?';
const String kSomeoneNew = 'Someone new';
const String kOtherKeyHelp =
    'They may have a new phone, or someone else made this ticket. '
    'Ask them in person or by phone.';

/// The answer for a ticket that a contact is said to have given.
String otherKeyText(String name) => 'This is not the key you verified for $name';

/// The console line for a dialed ticket that names a contact's root.
String ticketFromText(String name) => 'Ticket from $name';

/// The console line while a dial keeps running out of time.
String retryText(int attempt) => 'Still looking for a route, try $attempt';

/// The warning for a contact's device that now uses a different key.
String keyChangedText(String name) =>
    'This device was verified as $name, but now uses a different key. Do not '
    'trust it until you have compared the safety number with $name in person '
    'or by phone.';

/// The contact's name for a verified peer, else the short id.
String peerLabel(String peerIdHex, TrustState? trust) => switch (trust) {
      TrustState_Verified(:final name) => name,
      _ => shortPeerId(peerIdHex),
    };

/// One or a few words for a trust state.
String trustWord(TrustState trust) => switch (trust) {
      TrustState_Verified() => 'verified',
      TrustState_Own() => 'your own device',
      TrustState_Unverified() => 'unverified',
      TrustState_KeyChanged() => 'key changed, do not trust',
    };

/// Local date as YYYY-MM-DD; 'unknown' if outside DateTime's range or negative.
String verifiedDate(int unixSeconds) {
  // DateTime covers 8.64e15 milliseconds on either side of the epoch.
  if (unixSeconds < 0 || unixSeconds > 8640000000000) return 'unknown';
  try {
    final d = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
  } on ArgumentError {
    // The local offset can push the last instants out of range.
    return 'unknown';
  }
}

/// A readable sentence for a refused or failed contacts operation.
String contactErrorText(Object error) => switch (error) {
      ContactError_NameTaken() => 'Another contact already has this name.',
      ContactError_NotAuthenticated() =>
        'This peer has not connected since the app started. Connect again, '
            'then compare the safety number.',
      ContactError_NotLoaded() => 'The contacts are not loaded.',
      ContactError_Other(:final message) => message,
      _ => '$error',
    };

/// A short, readable form of a hex peer id: the first 8 hex chars plus "…".
String shortPeerId(String hex) => hex.length <= 12 ? hex : '${hex.substring(0, 8)}…';

/// User-readable console text for AuthFailed / VersionMismatch / PeerBusy /
/// BadTicket; null for any other event.
String? failureText(LatticeEvent e) => switch (e) {
      LatticeEvent_AuthFailed(:final peerIdHex, :final message) =>
        'Authentication failed${_who(peerIdHex)}: $message',
      LatticeEvent_VersionMismatch(:final peerIdHex, :final message) =>
        '$kVersionMismatch${_who(peerIdHex)} — update both apps ($message)',
      LatticeEvent_PeerBusy(:final peerIdHex) =>
        'The peer${_who(peerIdHex)} is busy — retrying automatically with backoff',
      LatticeEvent_BadTicket(:final message) =>
        'That ticket cannot be used ($message) — ask your peer for a new ticket',
      _ => null,
    };

String _who(String peerIdHex) => peerIdHex.isEmpty ? '' : ' · ${shortPeerId(peerIdHex)}';
