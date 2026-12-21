import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:material_ui/material_ui.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/features/reports/report_export.dart';
import 'package:accounts_note/features/reports/report_pdf_ink.dart';
import 'package:accounts_note/models/category_model.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:pdf/widgets.dart' as pw;

import '../support/fixtures.dart';

/// Whole amounts read back as integers, fractional ones as doubles; both are
/// numbers in the sheet, which is what matters.
num number(CellValue? v) => switch (v) {
  IntCellValue(:final value) => value,
  DoubleCellValue(:final value) => value,
  _ => throw TestFailure('not a number: $v'),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final march = DateTimeRange(
    start: DateTime(2025, 3, 1),
    end: DateTime(2025, 3, 31, 23, 59, 59, 999),
  );

  ReportData report() => ReportData(
    range: march,
    periodLabel: '1 Mar 2025 – 31 Mar 2025',
    currency: 'INR',
    transactions: [
      txFixture(
        id: 'pay',
        type: TransactionType.income,
        amount: 5000,
        categoryName: 'Salary',
        note: null,
        date: DateTime(2025, 3, 10, 9),
      ),
      txFixture(
        id: 'late',
        amount: 750,
        note: 'Dinner ₹ घर',
        date: DateTime(2025, 3, 31, 21, 45),
      ),
      txFixture(id: 'april', amount: 999, date: DateTime(2025, 4, 1)),
      txFixture(id: 'feb', amount: 111, date: DateTime(2025, 2, 28, 23)),
    ],
  );

  test('a report holds only the period, oldest first, with its totals', () {
    final r = report();
    expect(r.transactions.map((t) => t.id), ['pay', 'late']);
    expect(r.income, 5000);
    expect(r.expense, 750);
    expect(r.net, 4250);
    expect(
      r.fileName(ReportFormat.pdf),
      'accounts_note_report_2025-03-01_2025-03-31.pdf',
    );
    expect(r.fileName(ReportFormat.excel), endsWith('.xlsx'));
  });

  test('CSV has a header and one row per entry', () {
    final lines = const LineSplitter().convert(
      utf8.decode(ReportExporter.buildCsv(report())),
    );
    expect(lines.first, startsWith('Date,Type,Category,Amount'));
    expect(lines, hasLength(3));
    expect(lines[1], contains('Income'));
    expect(lines[1], contains('5000'));
  });

  test('Excel has a summary sheet and a transactions sheet', () {
    final book = Excel.decodeBytes(ReportExporter.buildExcel(report()));
    expect(book.tables.keys, containsAll(['Summary', 'Transactions']));
    expect(book.tables.keys, isNot(contains('Sheet1')));

    final summary = book.tables['Summary']!.rows;
    String label(int r) => summary[r][0]!.value.toString();
    num amount(int r) => number(summary[r][1]!.value);
    expect(label(3), 'Income');
    expect(amount(3), 5000);
    expect(label(4), 'Expenses');
    expect(amount(4), 750);
    expect(label(5), 'Net');
    expect(amount(5), 4250);

    final rows = book.tables['Transactions']!.rows;
    expect(rows, hasLength(3), reason: 'header and two entries');
    expect(rows[1][2]!.value.toString(), 'Salary');
    expect(
      number(rows[2][3]!.value),
      750,
      reason: 'amounts stay numbers',
    );
  });

  test('PDF is a real PDF document', () async {
    final bytes = await ReportExporter.buildPdf(report());
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });

  test('an empty period still makes a PDF', () async {
    final empty = ReportData(
      range: march,
      periodLabel: 'March',
      currency: 'INR',
      transactions: const [],
    );
    expect(empty.isEmpty, isTrue);
    final bytes = await ReportExporter.buildPdf(empty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  /// The report's PDF source, for what it embeds.
  Future<String> pdf(
    List<TransactionModel> transactions, {
    String currency = 'INR',
    Map<String, CategoryModel> categories = const {},
  }) async => latin1.decode(
    await ReportExporter.buildPdf(
      ReportData(
        range: march,
        periodLabel: '1 Mar 2025 – 31 Mar 2025',
        currency: currency,
        transactions: transactions,
        categories: categories,
      ),
    ),
  );

  int pictures(String pdf) => '/Subtype/Image'.allMatches(pdf).length;

  CategoryModel category(String id, String icon, int color) => CategoryModel(
    id: id,
    name: id,
    icon: icon,
    color: color,
    type: TransactionType.expense,
    createdAt: DateTime(2025),
  );

  final inMarch = DateTime(2025, 3, 5);

  test("the PDF embeds the app's font, not a built-in one", () async {
    final source = await pdf([txFixture(date: inMarch)]);
    expect(source, contains('Figtree-Regular'));
    expect(source, contains('Figtree-Bold'));
    expect(
      source,
      isNot(contains('Helvetica')),
      reason: 'the built-in fonts draw a box for ₹ and –',
    );
  });

  test('each entry carries its category icon, drawn once per category', () async {
    final food = category('food', 'restaurant', 0xFFEF6C00);
    final rent = category('rent', 'home', 0xFF5D4037);
    final none = pictures(await pdf(const []));
    // A picture with transparency is stored as two: colours and mask.
    final one = pictures(
      await pdf(
        [
          for (var i = 0; i < 3; i++)
            txFixture(id: '$i', categoryId: 'food', date: inMarch),
        ],
        categories: {'food': food},
      ),
    );
    final two = pictures(
      await pdf(
        [
          txFixture(id: 'a', categoryId: 'food', date: inMarch),
          txFixture(id: 'b', categoryId: 'rent', date: inMarch),
        ],
        categories: {'food': food, 'rent': rent},
      ),
    );
    expect(none, 0);
    expect(one, greaterThan(0));
    expect(two, 2 * one);
  });

  test('an entry whose category was deleted still gets an icon', () async {
    final source = await pdf([
      txFixture(categoryId: 'gone', date: inMarch),
    ]);
    expect(pictures(source), greaterThan(0));
  });

  test('a long report and a very long note fit on the pages', () async {
    final source = await pdf([
      txFixture(id: 'long', note: 'word\n' * 3000, date: inMarch),
      txFixture(id: 'unbroken', note: 'W' * 5000, date: inMarch),
      for (var i = 0; i < 900; i++) txFixture(id: '$i', date: inMarch),
    ]);
    expect(
      RegExp(r'/Type/Page\b').allMatches(source).length,
      greaterThan(20),
    );
  });

  group('ReportInk', () {
    late ReportInk ink;
    setUp(() async => ink = await ReportInk.load());

    Future<pw.Widget> draw(String text) =>
        ink.text(text, fontSize: 9, maxWidth: 100);

    test('writes what the font covers as real text', () async {
      for (final text in [
        '₹1,20,000.00',
        '1 Mar 2025 – 31 Mar 2025',
        'HDFC •• 4821 · mum’s café…',
      ]) {
        expect(ink.canWrite(text), isTrue, reason: text);
        expect(await draw(text), isA<pw.Text>(), reason: text);
      }
    });

    test('draws other scripts and emoji instead of replacing them', () async {
      for (final text in ['घर', 'உணவு', 'Gift 🎁', 'طعام']) {
        final widget = await draw(text);
        expect(widget, isA<pw.Image>(), reason: text);
        expect((widget as pw.Image).width, lessThanOrEqualTo(100.25));
      }
    });

    test('puts a note on one paragraph and cuts a very long one', () async {
      final short = await draw('  Two\nlines\t ') as pw.Text;
      expect(short.text.toPlainText(), 'Two lines');
      final long = await draw('a' * 5000) as pw.Text;
      expect(long.text.toPlainText(), hasLength(ReportInk.maxLength));
      expect(long.text.toPlainText(), endsWith('…'));
    });
  });
}
