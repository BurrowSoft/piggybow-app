import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/note_suggestions.dart';

import 'helpers.dart';

/// Feature 29, note suggestions: while a note is typed in the Add or Edit
/// sheet, up to 3 earlier notes that start the same way (in any case) show
/// as chips under it, the same category's first, each once, never what's
/// typed; nothing until 2 characters are typed. A tap fills the note and
/// saves nothing. From the journal on the phone only.
void main() {
  final t0 = DateTime.utc(2026, 10, 1, 1);

  Entry entry(
    int minutes,
    String note, {
    EntryType type = EntryType.spent,
    SpendCategory category = SpendCategory.food,
    String? custom,
  }) {
    final at = t0.add(Duration(minutes: minutes));
    final spend = type == EntryType.spent;
    return Entry(
      id: 'e$minutes',
      type: type,
      amountMinor: 100,
      currency: 'USD',
      localDate: '2026-10-01',
      createdAt: at,
      updatedAt: at,
      category: spend && custom == null ? category : null,
      customCategory: spend ? custom : null,
      note: note,
    );
  }

  List<String> suggest(
    List<Entry> entries,
    String typed, {
    EntryType type = EntryType.spent,
    String? categoryId = 'food',
    String? editing,
  }) => noteSuggestions(
    entries,
    typed: typed,
    type: type,
    categoryId: type == EntryType.spent ? categoryId : null,
    editing: editing,
  );

  group('the suggestions', () {
    test('notes that start the way the typed one does, in any case, newest '
        'first', () {
      final entries = [
        entry(1, 'Coffee with Mai'),
        entry(2, 'Lunch'),
        entry(3, 'coconut water'),
        entry(4, 'Cocoa'),
      ];
      expect(suggest(entries, 'co'), ['Cocoa', 'coconut water', 'Coffee with Mai']);
      expect(suggest(entries, 'COF'), ['Coffee with Mai']);
      expect(suggest(entries, 'Cod'), isEmpty);
      expect(suggest(entries, 'with'), isEmpty, reason: 'the start only');
    });

    test('the same category first, then the rest, each newest first', () {
      final entries = [
        entry(1, 'Bus to work', category: SpendCategory.transport),
        entry(2, 'Bubble tea'),
        entry(3, 'Bus home', category: SpendCategory.transport),
        entry(4, 'Burger'),
      ];
      expect(suggest(entries, 'Bu'), ['Burger', 'Bubble tea', 'Bus home']);
      expect(
        suggest(entries, 'Bu', categoryId: 'transport'),
        ['Bus home', 'Bus to work', 'Burger'],
      );
      // No category picked yet: spends first, all alike.
      expect(suggest(entries, 'Bu', categoryId: null), ['Burger', 'Bus home', 'Bubble tea']);
    });

    test('a category of your own counts as the same by its id', () {
      final entries = [
        entry(1, 'Milk tea', custom: 'c:tea'),
        entry(2, 'Milk'),
        entry(3, 'Mint', custom: 'c:other'),
      ];
      expect(suggest(entries, 'mi', categoryId: 'c:tea'), ['Milk tea', 'Mint', 'Milk']);
    });

    test('for a save, saves first', () {
      final entries = [
        entry(1, 'Birthday money', type: EntryType.saved),
        entry(2, 'Bike lights'),
        entry(3, 'Big coin jar', type: EntryType.saved),
      ];
      expect(suggest(entries, 'Bi', type: EntryType.saved), [
        'Big coin jar',
        'Birthday money',
        'Bike lights',
      ]);
      expect(suggest(entries, 'Bi'), ['Bike lights', 'Big coin jar', 'Birthday money']);
    });

    test('at most 3, each note once in any case, never the text typed', () {
      final entries = [
        for (var i = 0; i < 6; i++) entry(i, 'Tea $i'),
        entry(10, 'tea 5'),
        entry(11, 'Tea'),
      ];
      expect(suggest(entries, 'Te'), ['Tea', 'tea 5', 'Tea 4']);
      expect(suggest(entries, 'tea'), ['tea 5', 'Tea 4', 'Tea 3'], reason: 'not "Tea" itself');
      expect(suggest(entries, 'Tea 5 '), isEmpty, reason: 'nothing starts with that');
    });

    test('nothing until 2 characters are typed, spaces before them aside', () {
      // One character as people count them, five UTF-16 units (woman,
      // joiner, girl), built from its code points.
      final family = String.fromCharCodes([0x1F469, 0x200D, 0x1F467]);
      final entries = [entry(1, 'Coffee'), entry(2, '$family at the zoo')];
      expect(suggest(entries, ''), isEmpty);
      expect(suggest(entries, 'C'), isEmpty);
      expect(suggest(entries, '  C'), isEmpty);
      expect(suggest(entries, '  Co'), ['Coffee']);
      expect(suggest(entries, family), isEmpty, reason: 'one character');
      expect(suggest(entries, '$family '), ['$family at the zoo']);
    });

    test('never the note of the entry being edited, nor empty ones', () {
      final entries = [entry(1, 'Lunch with Ana'), entry(2, ''), entry(3, 'Lunch')];
      expect(suggest(entries, 'Lu', editing: 'e1'), ['Lunch']);
    });
  });

  group('in the sheet', () {
    // The sheet's own list (Home's or Timeline's scrolls behind it).
    Finder sheetList() => find
        .descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable))
        .first;

    Future<TestApp> open(
      WidgetTester tester, {
      List<(String, SpendCategory)> notes = const [
        ('Coffee with Mai', SpendCategory.food),
        ('Concert tickets', SpendCategory.fun),
        ('Cocoa', SpendCategory.food),
      ],
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final clock = MovableClock(t0);
      final app = TestApp(currency: 'USD', clock: clock);
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        for (final (i, (note, category)) in notes.indexed) {
          clock.now = t0.add(Duration(minutes: i));
          await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 450,
            currency: 'USD',
            localDate: '2026-10-01',
            category: category,
            note: note,
          );
        }
      });
      await app.pump(tester);
      return app;
    }

    Future<void> typeNote(WidgetTester tester, String text) async {
      await tester.scrollUntilVisible(byId('add-note'), 100, scrollable: sheetList());
      await tester.pumpAndSettle();
      await tester.enterId('add-note', text);
    }

    Finder chip(int i, String note) =>
        find.descendant(of: byId('add-note-suggestion-$i'), matching: find.text(note));

    TextField noteField(WidgetTester tester) => tester.widget<TextField>(
      find.descendant(of: byId('add-note'), matching: find.byType(TextField)),
    );

    testWidgets('typed: chips under the note, the category picked first; a '
        'tap fills the note and saves nothing', (tester) async {
      final app = await open(tester);
      await tester.tapId('home-add');
      await tester.tapId('add-cat-food');
      await typeNote(tester, 'C');
      expect(byId('add-note'), findsOneWidget);
      expect(byId('add-note-suggestion-0'), findsNothing, reason: 'one character');
      await tester.enterId('add-note', 'Co');
      expect(chip(0, 'Cocoa'), findsOneWidget);
      expect(chip(1, 'Coffee with Mai'), findsOneWidget);
      expect(chip(2, 'Concert tickets'), findsOneWidget);
      expect(byId('add-note-suggestion-3'), findsNothing);
      expect(
        tester.getSemantics(byId('add-note-suggestion-1')),
        isSemantics(label: 'Use the note Coffee with Mai', isButton: true),
      );
      // Under the note.
      expect(
        tester.getRect(byId('add-note-suggestion-0')).top,
        greaterThan(tester.getRect(byId('add-note')).bottom),
      );

      await tester.tapId('add-note-suggestion-1');
      expect(noteField(tester).controller!.text, 'Coffee with Mai');
      expect(byId('add-submit'), findsOneWidget, reason: 'the sheet stays');
      expect(
        (await tester.runAsync(app.journal.entries))!,
        hasLength(3),
        reason: 'nothing saved on a tap',
      );
      // What's typed now isn't offered, nor anything it doesn't start.
      expect(byId('add-note-suggestion-0'), findsNothing);
    });

    testWidgets('the note filled in is the one saved', (tester) async {
      final app = await open(tester);
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '3.20');
      await tester.tapId('add-cat-food');
      await typeNote(tester, 'coc');
      expect(chip(0, 'Cocoa'), findsOneWidget);
      await tester.tapId('add-note-suggestion-0');
      await tester.tapId('add-submit');
      final added = (await tester.runAsync(app.journal.entries))!
          .where((e) => e.amountMinor == 320)
          .single;
      expect(added.note, 'Cocoa');
    });

    testWidgets('editing: none for the note it opened with; typed, none of '
        'its own', (tester) async {
      await open(tester);
      await tester.tapId('tab-timeline');
      // Coffee with Mai, the first added.
      await tester.tapId('tl-row-entry-1');
      await tester.scrollUntilVisible(byId('add-note'), 100, scrollable: sheetList());
      await tester.pumpAndSettle();
      expect(byId('add-note'), findsOneWidget);
      expect(byId('add-note-suggestion-0'), findsNothing, reason: 'nothing typed yet');
      await tester.enterId('add-note', 'Co');
      expect(chip(0, 'Cocoa'), findsOneWidget);
      expect(chip(1, 'Concert tickets'), findsOneWidget);
      expect(byId('add-note-suggestion-2'), findsNothing, reason: 'not its own note');
    });

    testWidgets('editing: the note cleared and retyped whole, the other '
        'notes that start that way show', (tester) async {
      await open(
        tester,
        notes: const [
          ('Coffee beans', SpendCategory.food),
          ('Cookies', SpendCategory.food),
          ('Coach fare', SpendCategory.transport),
          ('Coffee with Mai', SpendCategory.food),
          ('Cookies', SpendCategory.food),
        ],
      );
      await tester.tapId('tab-timeline');
      await tester.tap(find.text('Coffee with Mai'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(byId('add-note'), 100, scrollable: sheetList());
      await tester.pumpAndSettle();
      await tester.enterId('add-note', '');
      await tester.enterId('add-note', 'Coffee');
      expect(chip(0, 'Coffee beans'), findsOneWidget);
      expect(byId('add-note-suggestion-1'), findsNothing, reason: 'not its own note');
    });

    // On a phone the keyboard leaves a short form, and the note is scrolled
    // only just into view, at the form's foot over Delete and Save: the
    // chips that show under it must come into view too, or they're there
    // for no one (not seen, not read out).
    for (final editing in [false, true]) {
      testWidgets(
        '${editing ? 'editing' : 'adding'}, with the keyboard up and the '
        'note at the foot of the form: the chips come into view',
        (tester) async {
          await open(
            tester,
            notes: const [
              ('Coffee beans', SpendCategory.food),
              ('Coffee with Mai', SpendCategory.food),
            ],
          );
          if (editing) {
            await tester.tapId('tab-timeline');
            await tester.tap(find.text('Coffee with Mai'));
          } else {
            await tester.tapId('home-add');
            await tester.tapId('add-cat-food');
          }
          await tester.pumpAndSettle();
          // The sheet open, at its top: then a phone's height, with the
          // keyboard up.
          await tester.drag(sheetList(), const Offset(0, 2000));
          tester.view.physicalSize = const Size(360 * 3, 640 * 3);
          tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
          await tester.pumpAndSettle();
          // The note scrolled to the form's foot, 14 dp above Delete and
          // Save, where a phone left it (with the keyboard up, the form
          // scrolls only as far as the note being typed in).
          final list = sheetList();
          // Built first (the form is a lazy list), then placed.
          await tester.scrollUntilVisible(byId('add-note'), 40, scrollable: list);
          await tester.pumpAndSettle();
          final position = tester.state<ScrollableState>(list).position;
          final gap = tester.getRect(list).bottom -
              tester.getRect(byId('add-note')).bottom;
          position.jumpTo(
            (position.pixels - (gap - 14)).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.getRect(list).bottom - tester.getRect(byId('add-note')).bottom,
            moreOrLessEquals(14, epsilon: 1),
            reason: 'the note at the foot, as on the phone',
          );
          await tester.enterId('add-note', '');
          await tester.enterId('add-note', 'Coffee');
          await tester.pumpAndSettle();
          final first = editing ? 'Coffee beans' : 'Coffee with Mai';
          expect(chip(0, first), findsOneWidget);
          expect(
            byId('add-note-suggestion-0').hitTestable(),
            findsOneWidget,
            reason: 'in view, above Delete and Save',
          );
          expect(
            byId('add-note').hitTestable(),
            findsOneWidget,
            reason: 'the note stays in view above them',
          );
        },
      );
    }
  });
}
