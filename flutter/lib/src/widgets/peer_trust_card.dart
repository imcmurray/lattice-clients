import 'package:flutter/material.dart';

import '../peer_text.dart';
import '../rust/api/node.dart';
import '../theme.dart';

/// Trust details for one connected peer: its short device id, the peer's ROOT
/// fingerprint, the safety number of both roots and how far the peer is
/// trusted. Nothing is verified automatically: an unverified peer is marked as
/// verified only by the user.
///
/// Every value is shown in full and wraps across lines on narrow screens —
/// nothing is truncated or ellipsized. Uses platform monospace fonts (no
/// runtime font fetching) so it renders the same in widget tests.
class PeerTrustCard extends StatelessWidget {
  const PeerTrustCard({
    super.key,
    required this.peerIdHex,
    required this.rootFingerprint,
    required this.safetyNumber,
    required this.trust,
    this.hasContacts = false,
    this.onMarkVerified,
  });

  /// The peer's DEVICE PeerId hex (the session key).
  final String peerIdHex;

  /// The peer's ROOT fingerprint (10 groups of 4 hex).
  final String rootFingerprint;

  /// The safety number of both roots (12 groups of 5 digits).
  final String safetyNumber;

  final TrustState trust;

  /// Whether there is any verified contact an unverified peer could be.
  final bool hasContacts;

  /// Null: the "Mark as verified" button is shown disabled.
  final VoidCallback? onMarkVerified;

  static TextStyle _mono(double size, Color color, {FontWeight weight = FontWeight.w500}) =>
      TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: const ['Menlo', 'Consolas', 'Roboto Mono'],
        fontSize: size,
        color: color,
        fontWeight: weight,
        letterSpacing: 0.2,
        height: 1.35,
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(
          text.toUpperCase(),
          style: _mono(10.5, Lx.muted, weight: FontWeight.w700).copyWith(letterSpacing: 1.4),
        ),
      );

  Widget _note(IconData icon, Color color, String text) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              softWrap: true,
              style: TextStyle(color: color, fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      );

  List<Widget> _status() => switch (trust) {
        TrustState_Verified() => [
            const Text(
              'Verified',
              style: TextStyle(color: Lx.teal, fontSize: 12.5, height: 1.35),
            ),
          ],
        TrustState_Own() => [
            const Text(
              kOwnDevice,
              style: TextStyle(color: Lx.muted, fontSize: 12.5, height: 1.35),
            ),
          ],
        TrustState_KeyChanged(:final name) => [
            _note(Icons.warning_amber_rounded, Lx.danger, keyChangedText(name)),
          ],
        TrustState_Unverified() => [
            _note(Icons.warning_amber_rounded, Lx.amber, kUnverifiedPeer),
            if (hasContacts) ...[
              const SizedBox(height: 6),
              const Text(
                kNotAContact,
                style: TextStyle(color: Lx.muted, fontSize: 12.5, height: 1.35),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: onMarkVerified,
                child: const Text('Mark as verified'),
              ),
            ),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final trust = this.trust;
    final verified = trust is TrustState_Verified;
    final peer = 'Peer ${shortPeerId(peerIdHex)}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Lx.raised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: trust is TrustState_KeyChanged ? Lx.danger : Lx.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (verified)
                const Icon(Icons.verified_rounded,
                    size: 18, color: Lx.teal, semanticLabel: 'Verified')
              else
                const Icon(Icons.shield_outlined, size: 18, color: Lx.violet),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trust is TrustState_Verified ? trust.name : peer,
                  style: _mono(verified ? 15 : 12.5, Lx.text, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (verified) Text(peer, style: _mono(12.5, Lx.muted)),
          _label('Root fingerprint'),
          Text(rootFingerprint, softWrap: true, style: _mono(14, Lx.violet)),
          _label('Safety number'),
          Text(safetyNumber, softWrap: true, style: _mono(14, Lx.text)),
          const SizedBox(height: 10),
          ..._status(),
        ],
      ),
    );
  }
}
