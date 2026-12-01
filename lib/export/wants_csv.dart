// Export's second file (feature 35): the wait list, in the journal file's
// form (csv_export.dart): UTF-8 with a BOM, RFC 4180 quoting, CRLF line
// ends, every cell protected against spreadsheet formulas, and amounts as
// plain numbers ("." as the mark, no grouping). One line per want, waiting
// or answered; an amount left out is an empty cell.

import '../money/money.dart';
import '../wants/want.dart';
import 'csv_export.dart';

const List<String> wantsCsvColumns = [
  'added_on',
  'name',
  'amount',
  'currency',
  'wait_days',
  'due_on',
  'status',
  'decided_on',
];

/// The whole file: the BOM, the header, then one line per want in the
/// order given.
String buildWantsCsv(List<Want> wants) {
  final lines = <String>[wantsCsvColumns.join(',')];
  for (final w in wants) {
    lines.add(
      [
        w.addedOn,
        w.name,
        switch (w.amountMinor) {
          final minor? => plainAmount(minor, w.currency),
          null => '',
        },
        w.currency,
        '${w.waitDays}',
        w.dueOn,
        w.status.id,
        w.decidedOn ?? '',
      ].map(csvCell).join(','),
    );
  }
  return '$csvBom${lines.join('\r\n')}\r\n';
}

/// The file's name for the phone's local date:
/// piggybow-wants-2026-11-28.csv.
String wantsCsvFileName(DateTime localToday) =>
    csvFileName(localToday).replaceFirst('piggybow-', 'piggybow-wants-');
