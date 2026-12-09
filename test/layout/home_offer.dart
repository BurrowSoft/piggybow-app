import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'layout_matrix.dart';

/// Home at rest with the reminder offer (nothing scrolled): the offer first,
/// none of it under the +; at 360 dp, text ×1, the pig and its line still
/// whole in view under it, the first spend's reaction not lost.
void expectOfferAtRest(WidgetTester tester, LayoutCase c, String id) {
  final card = tester.getRect(
    find
        .ancestor(of: byId('home-reminder-yes'), matching: find.byType(Card))
        .first,
  );
  // "Not today": the close icon at the card's top end, its full 48 dp
  // target, and the title beside it, never under it (it wraps instead).
  final later = tester.getRect(byId('home-reminder-later'));
  expect(later.width, moreOrLessEquals(48), reason: '$id: the icon 48 dp');
  expect(later.height, moreOrLessEquals(48), reason: '$id: the icon 48 dp');
  expect(
    card.right - later.right,
    inInclusiveRange(0, 12),
    reason: '$id: the icon at the end',
  );
  expect(
    later.top - card.top,
    inInclusiveRange(0, 12),
    reason: '$id: the icon at the top',
  );
  final title = tester.getRect(
    find
        .descendant(
          of: find
              .ancestor(of: byId('home-reminder-yes'), matching: find.byType(Card))
              .first,
          matching: find.byType(Text),
        )
        .first,
  );
  expect(
    title.right,
    lessThanOrEqualTo(later.left + 0.5),
    reason: '$id: the title beside the icon',
  );
  expect(
    title.top,
    lessThan(later.bottom),
    reason: '$id: the title on the icon\'s row',
  );
  final add = tester.getRect(byId('home-add'));
  expect(
    card.overlaps(add),
    isFalse,
    reason: '$id: the offer clear of the + at rest',
  );
  expect(
    card.top,
    lessThan(tester.getRect(byId('home-pig')).top),
    reason: '$id: the offer above the pig',
  );
  if (c.width == 360 && c.textScale == 1) {
    final view = tester.getRect(
      find.descendant(of: byId('home-screen'), matching: find.byType(ListView)),
    );
    for (final part in ['home-pig', 'home-pig-line']) {
      final r = tester.getRect(byId(part));
      expect(
        r.top >= view.top && r.bottom <= view.bottom,
        isTrue,
        reason: '$id: $part whole in view under the offer',
      );
      expect(r.overlaps(add), isFalse, reason: '$id: $part clear of the +');
    }
  }
}
