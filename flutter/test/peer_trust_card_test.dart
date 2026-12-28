import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice_node/src/peer_text.dart';
import 'package:lattice_node/src/rust/api/node.dart';
import 'package:lattice_node/src/theme.dart';
import 'package:lattice_node/src/widgets/peer_trust_card.dart';

// 10 groups of 4 hex.
const _fingerprint = '0a1b 2c3d 4e5f 6071 8293 a4b5 c6d7 e8f9 0123 4567';
// 12 groups of 5 digits.
const _safety =
    '12345 67890 11223 34455 66778 89900 13579 24680 97531 86420 11111 22222';
const _peer = 'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789';

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  TrustState trust = const TrustState.unverified(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: PeerTrustCard(
              peerIdHex: _peer,
              rootFingerprint: _fingerprint,
              safetyNumber: _safety,
              trust: trust,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final (name, size) in const [
    ('desktop 1280x720', Size(1280, 720)),
    ('phone 375x640', Size(375, 640)),
  ]) {
    testWidgets('PeerTrustCard shows everything in full at $name', (tester) async {
      await _pump(tester, size);

      // No overflow / layout exceptions were thrown.
      expect(tester.takeException(), isNull);

      // Full root fingerprint (all 10 groups) and full safety number (all 12).
      expect(find.text(_fingerprint), findsOneWidget);
      expect(find.text(_safety), findsOneWidget);
      expect(_fingerprint.split(' ').length, 10);
      expect(_safety.split(' ').length, 12);
      expect(find.text(kUnverifiedPeer), findsOneWidget);

      // Short device id is shown, never the full 64 chars.
      expect(find.textContaining('abcdef01'), findsOneWidget);

      // Nothing is truncated or ellipsized.
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        expect(t.overflow == null || t.overflow == TextOverflow.clip || t.overflow == TextOverflow.visible, isTrue,
            reason: 'Text "${t.data}" must not use ellipsis/fade');
        expect(t.maxLines, isNull, reason: 'Text "${t.data}" must not be line-limited');
      }
      for (final e in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
        expect(e.didExceedMaxLines, isFalse);
      }

      // Everything fits horizontally in the viewport.
      final card = tester.getRect(find.byType(PeerTrustCard));
      expect(card.left, greaterThanOrEqualTo(0));
      expect(card.right, lessThanOrEqualTo(size.width));
      for (final s in [_fingerprint, _safety, kUnverifiedPeer]) {
        final r = tester.getRect(find.text(s));
        expect(r.right, lessThanOrEqualTo(size.width), reason: s);
        expect(r.left, greaterThanOrEqualTo(0), reason: s);
      }
    });
  }

  testWidgets('every state shows device id, fingerprint and safety number',
      (tester) async {
    for (final trust in const [
      TrustState.verified(name: 'Alice'),
      TrustState.own(),
      TrustState.unverified(),
      TrustState.keyChanged(name: 'Alice'),
    ]) {
      await _pump(tester, const Size(375, 640), trust: trust);
      expect(find.textContaining('abcdef01…'), findsOneWidget, reason: '$trust');
      expect(find.text(_fingerprint), findsOneWidget, reason: '$trust');
      expect(find.text(_safety), findsOneWidget, reason: '$trust');
    }
  });

  testWidgets('the button calls back, and hasContacts adds a line',
      (tester) async {
    var taps = 0;
    Future<void> pump({required bool has, VoidCallback? onMark}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PeerTrustCard(
                peerIdHex: _peer,
                rootFingerprint: _fingerprint,
                safetyNumber: _safety,
                trust: const TrustState.unverified(),
                hasContacts: has,
                onMarkVerified: onMark,
              ),
            ),
          ),
        ));

    await pump(has: true, onMark: () => taps++);
    expect(find.text(kNotAContact), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(taps, 1);

    await pump(has: false);
    expect(find.text(kNotAContact), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).enabled, isFalse);
  });

  testWidgets('the key-changed warning and border use the danger colour',
      (tester) async {
    await _pump(tester, const Size(375, 640),
        trust: const TrustState.keyChanged(name: 'Alice'));
    expect(tester.widget<Text>(find.text(keyChangedText('Alice'))).style!.color,
        Lx.danger);
    expect(tester.widget<Icon>(find.byIcon(Icons.warning_amber_rounded)).color,
        Lx.danger);
    final box = tester
        .widget<Container>(find
            .descendant(
                of: find.byType(PeerTrustCard), matching: find.byType(Container))
            .first)
        .decoration! as BoxDecoration;
    expect((box.border! as Border).top.color, Lx.danger);
    expect(find.byWidgetPredicate((w) => w is ButtonStyleButton), findsNothing);
    expect(find.bySemanticsLabel('Verified'), findsNothing);
  });

  testWidgets('a verified card says Verified', (tester) async {
    await _pump(tester, const Size(375, 640),
        trust: const TrustState.verified(name: 'Alice'));
    expect(find.text('Verified'), findsOneWidget);
    expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
  });

  testWidgets('an unverified card offers "Mark as verified"', (tester) async {
    await _pump(tester, const Size(375, 640));
    expect(find.text(kUnverifiedPeer), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Mark as verified'), findsOneWidget);
    expect(find.text(kNotAContact), findsNothing);
  });

  testWidgets('a verified card shows the name and mark, without a button', (tester) async {
    await _pump(tester, const Size(375, 640),
        trust: const TrustState.verified(name: 'Alice'));
    expect(find.text('Alice'), findsOneWidget);
    expect(find.bySemanticsLabel('Verified'), findsWidgets);
    expect(find.text(kUnverifiedPeer), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('an own card says so, without a button or mark', (tester) async {
    await _pump(tester, const Size(375, 640), trust: const TrustState.own());
    expect(find.text(kOwnDevice), findsOneWidget);
    expect(find.byIcon(Icons.verified_rounded), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('a key-changed card warns, without a button or mark', (tester) async {
    await _pump(tester, const Size(375, 640),
        trust: const TrustState.keyChanged(name: 'Alice'));
    expect(find.text(keyChangedText('Alice')), findsOneWidget);
    expect(find.text('Alice'), findsNothing);
    expect(find.byIcon(Icons.verified_rounded), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });
}
