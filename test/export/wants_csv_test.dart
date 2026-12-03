import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/export/csv_export.dart' show csvBom;
import 'package:piggybow/export/wants_csv.dart';
import 'package:piggybow/wants/want.dart';

/// Export's second file (feature 35): the wait list as its own CSV, beside
/// the journal's, in the same form: a BOM, CRLF, RFC 4180 quoting, formula
/// starts neutralized, amounts as plain numbers.
void main() {
  final stamp = DateTime.utc(2026, 10, 2);

  Want want(
    String id,
    String name, {
    int? amount,
    WantStatus status = WantStatus.waiting,
    String? decidedOn,
    String? entryId,
  }) => Want(
    id: id,
    name: name,
    amountMinor: amount,
    currency: 'THB',
    waitDays: 7,
    addedOn: '2026-09-28',
    dueOn: '2026-10-05',
    status: status,
    decidedOn: decidedOn,
    entryId: entryId,
    createdAt: stamp,
    updatedAt: stamp,
  );

  test('its name: piggybow-wants-YYYY-MM-DD.csv', () {
    expect(
      wantsCsvFileName(DateTime(2026, 1, 5)),
      'piggybow-wants-2026-01-05.csv',
    );
  });

  test('one line per want, in the order given, every status', () {
    final csv = buildWantsCsv([
      want('w1', 'New headphones', amount: 249050),
      want('w2', 'A bike, red', status: WantStatus.letGo, decidedOn: '2026-10-05'),
      want(
        'w3',
        'Boots',
        amount: 120000,
        status: WantStatus.added,
        decidedOn: '2026-10-06',
        entryId: 'e1',
      ),
    ]);
    expect(csv, startsWith(csvBom));
    final lines = csv.substring(csvBom.length).split('\r\n');
    expect(lines.last, '', reason: 'ends with a line break');
    expect(lines.first, wantsCsvColumns.join(','));
    expect(wantsCsvColumns, [
      'added_on',
      'name',
      'amount',
      'currency',
      'wait_days',
      'due_on',
      'status',
      'decided_on',
    ]);
    expect(lines.sublist(1, 4), [
      '2026-09-28,New headphones,2490.50,THB,7,2026-10-05,waiting,',
      '2026-09-28,"A bike, red",,THB,7,2026-10-05,let_go,2026-10-05',
      '2026-09-28,Boots,1200.00,THB,7,2026-10-05,added,2026-10-06',
    ]);
  });

  test('a name a spreadsheet would run as a formula is kept as text', () {
    final csv = buildWantsCsv([want('w1', '=HYPERLINK("x")')]);
    expect(csv, contains(',"\'=HYPERLINK(""x"")",'));
  });
}
