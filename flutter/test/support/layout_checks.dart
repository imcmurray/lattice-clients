// Checks shared by the narrow-screen and large-text tests.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_node.dart';

/// No layout error, and no text that is ellipsized, line-limited, clipped in
/// height or outside the screen's width.
void expectNothingCut(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  for (final text in tester.widgetList<Text>(find.byType(Text))) {
    expect(text.maxLines, isNull, reason: '"${text.data}" is line-limited');
    expect(text.overflow, isNot(TextOverflow.ellipsis), reason: '${text.data}');
    expect(text.overflow, isNot(TextOverflow.fade), reason: '${text.data}');
  }
  for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    final what = p.text.toPlainText();
    expect(p.maxLines, isNull, reason: '"$what" is line-limited');
    expect(p.overflow, isNot(TextOverflow.ellipsis), reason: what);
    expect(p.size.height + 0.5,
        greaterThanOrEqualTo(p.getMaxIntrinsicHeight(p.size.width)),
        reason: '"$what" is clipped in height');
    final left = p.localToGlobal(Offset.zero).dx;
    expect(left, greaterThanOrEqualTo(-0.5), reason: what);
    expect(left + p.size.width, lessThanOrEqualTo(width + 0.5), reason: what);
  }
}

/// Every button can be scrolled into view and lies within the screen's width.
Future<void> expectButtonsReachable(WidgetTester tester, {Finder? within}) async {
  Finder buttons = find.byWidgetPredicate(
      (w) => w is ButtonStyleButton || w is IconButton || w is Checkbox);
  if (within != null) {
    buttons = find.descendant(of: within, matching: buttons);
  }
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  final count = buttons.evaluate().length;
  expect(count, greaterThan(0));
  for (var i = 0; i < count; i++) {
    final button = buttons.at(i);
    await tester.ensureVisible(button);
    await settle(tester);
    final rect = tester.getRect(button);
    final what = '${button.evaluate().single.widget}';
    expect(rect.left, greaterThanOrEqualTo(-0.5), reason: what);
    expect(rect.right, lessThanOrEqualTo(screen.width + 0.5), reason: what);
    expect(rect.center.dy, inInclusiveRange(0, screen.height), reason: what);
  }
}

/// The hint of each empty field is shown inside the field.
void expectHintInside(WidgetTester tester, String hint) {
  final text = find.text(hint);
  expect(text, findsOneWidget);
  final field = find.ancestor(of: text, matching: find.byType(TextField));
  final outer = tester.getRect(field).inflate(0.5);
  final inner = tester.getRect(text);
  expect(outer.contains(inner.topLeft), isTrue, reason: '$hint $inner $outer');
  expect(outer.contains(inner.bottomRight - const Offset(0.1, 0.1)), isTrue,
      reason: '$hint $inner $outer');
}
