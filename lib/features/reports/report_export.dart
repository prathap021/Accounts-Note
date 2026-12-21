import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:material_ui/material_ui.dart'
    show Color, DateTimeRange, Icons;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/category_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/category_model.dart';
import '../../models/transaction_model.dart';
import 'report_pdf_ink.dart';

/// The file types a report can be exported as.
enum ReportFormat {
  pdf('PDF document', 'pdf', 'application/pdf'),
  excel(
    'Excel spreadsheet',
    'xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ),
  csv('CSV file', 'csv', 'text/csv');

  const ReportFormat(this.label, this.extension, this.mimeType);

  final String label;
  final String extension;
  final String mimeType;
}

/// Everything a report file shows: the period, its totals and its entries.
class ReportData {
  ReportData({
    required this.range,
    required this.periodLabel,
    required this.currency,
    required Iterable<TransactionModel> transactions,
    this.categories = const {},
  }) : transactions =
           transactions
               .where(
                 (t) =>
                     // Card bill payments: their purchases are already in.
                     !t.isCardSettlement &&
                     !t.date.isBefore(range.start) &&
                     !t.date.isAfter(range.end),
               )
               .toList()
             ..sort((a, b) => a.date.compareTo(b.date));

  final DateTimeRange range;

  /// As shown on screen, e.g. "1 Mar 2025 – 31 Mar 2025".
  final String periodLabel;
  final String currency;

  /// The user's categories by id, for their icons and colours. An entry whose
  /// category is gone gets an arrow, as it does in the app.
  final Map<String, CategoryModel> categories;

  /// The entries dated inside [range], oldest first.
  final List<TransactionModel> transactions;

  double _sum(TransactionType type) => transactions
      .where((t) => t.type == type)
      .fold(0, (sum, t) => sum + t.amount);

  double get income => _sum(TransactionType.income);
  double get expense => _sum(TransactionType.expense);
  double get net => income - expense;

  bool get isEmpty => transactions.isEmpty;

  /// e.g. `accounts_note_report_2025-03-01_2025-03-31.pdf`.
  String fileName(ReportFormat format) {
    final d = DateFormat('yyyy-MM-dd');
    return 'accounts_note_report_${d.format(range.start)}_'
        '${d.format(range.end)}.${format.extension}';
  }
}

/// Builds report files. Pure apart from [share], so each format can be tested
/// on its bytes.
class ReportExporter {
  static const _headers = [
    'Date',
    'Type',
    'Category',
    'Amount',
    'Payment method',
    'Credit card',
    'Note',
  ];

  static final _dateTime = DateFormat('yyyy-MM-dd HH:mm');

  static String _type(TransactionModel t) =>
      t.type == TransactionType.income ? 'Income' : 'Expense';

  static Future<Uint8List> build(ReportData data, ReportFormat format) async =>
      switch (format) {
        ReportFormat.pdf => await buildPdf(data),
        ReportFormat.excel => buildExcel(data),
        ReportFormat.csv => buildCsv(data),
      };

  static Uint8List buildCsv(ReportData data) {
    final rows = <List<dynamic>>[
      _headers,
      for (final t in data.transactions)
        [
          _dateTime.format(t.date),
          _type(t),
          t.categoryName,
          t.amount,
          t.paymentMethod ?? '',
          t.creditCardName ?? '',
          t.note ?? '',
        ],
    ];
    return Uint8List.fromList(utf8.encode(Csv().encode(rows)));
  }

  /// Two sheets: a summary of the period, and every entry in it. Amounts are
  /// numbers, so the spreadsheet can total and chart them.
  static Uint8List buildExcel(ReportData data) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();

    final summary = excel['Summary'];
    final bold = CellStyle(bold: true);
    void row(Sheet sheet, List<CellValue> cells, {bool header = false}) {
      sheet.appendRow(cells);
      if (!header) return;
      final r = sheet.maxRows - 1;
      for (var c = 0; c < cells.length; c++) {
        sheet
                .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
                .cellStyle =
            bold;
      }
    }

    row(summary, [TextCellValue('Accounts Note report')], header: true);
    row(summary, [TextCellValue('Period'), TextCellValue(data.periodLabel)]);
    row(summary, [TextCellValue('Currency'), TextCellValue(data.currency)]);
    row(summary, [TextCellValue('Income'), DoubleCellValue(data.income)]);
    row(summary, [TextCellValue('Expenses'), DoubleCellValue(data.expense)]);
    row(summary, [TextCellValue('Net'), DoubleCellValue(data.net)]);
    row(summary, [
      TextCellValue('Transactions'),
      IntCellValue(data.transactions.length),
    ]);

    final entries = excel['Transactions'];
    row(entries, [for (final h in _headers) TextCellValue(h)], header: true);
    for (final t in data.transactions) {
      row(entries, [
        TextCellValue(_dateTime.format(t.date)),
        TextCellValue(_type(t)),
        TextCellValue(t.categoryName),
        DoubleCellValue(t.amount),
        TextCellValue(t.paymentMethod ?? ''),
        TextCellValue(t.creditCardName ?? ''),
        TextCellValue(t.note ?? ''),
      ]);
    }

    if (defaultSheet != null && defaultSheet != 'Summary') {
      excel.delete(defaultSheet);
    }
    excel.setDefaultSheet('Summary');
    return Uint8List.fromList(excel.save()!);
  }

  /// A printable A4 report: title, period, totals, then every entry with its
  /// category icon. [ReportInk] draws the text and icons, so rupee signs,
  /// Hindi or Tamil notes and emoji look as they do in the app.
  static Future<Uint8List> buildPdf(ReportData data) async {
    final ink = await ReportInk.load();
    final money = _pdfMoney(data.currency, ink);

    // Pictures first: only the main isolate can draw them, and laying a page
    // out cannot wait for one.
    final period = await ink.text(
      data.periodLabel,
      fontSize: 11,
      maxWidth: _pageWidth,
      color: _muted,
    );
    final rows = <List<dynamic>>[
      for (final t in data.transactions)
        [
          DateFormat('d MMM yyyy').format(t.date),
          _type(t),
          await _categoryCell(t, data.categories[t.categoryId], ink),
          money(t.amount),
          await ink.text(
            [
              if (t.creditCardName != null) t.creditCardName!,
              if (t.note != null && t.note!.isNotEmpty) t.note!,
            ].join(' · '),
            fontSize: _cellFont,
            maxWidth: _noteWidth - 2 * _cellPadding,
          ),
        ],
    ];

    // Then the pages, which take seconds for a year or more of entries, away
    // from the screen's isolate so the app stays responsive.
    final theme = ink.theme;
    final totals = (
      income: money(data.income),
      expense: money(data.expense),
      netLabel: data.net >= 0 ? 'Net saved' : 'Net overspend',
      net: money(data.net.abs()),
    );
    return Isolate.run(() => _layOut(theme, period, totals, rows));
  }

  static const _muted = PdfColor.fromInt(0xFF64748B);
  static const _brand = PdfColor.fromInt(0xFF1A6B6D);

  static Future<Uint8List> _layOut(
    pw.ThemeData theme,
    pw.Widget period,
    ({String income, String expense, String netLabel, String net}) totals,
    List<List<dynamic>> rows,
  ) {
    final doc = pw.Document(
      title: 'Accounts Note report',
      author: 'Accounts Note',
    );

    pw.Widget total(String label, String value, PdfColor color) => pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: const PdfColor.fromInt(0xFFE2E8F0)),
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: _muted)),
            pw.SizedBox(height: 4),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );

    doc.addPage(
      pw.MultiPage(
        theme: theme,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(_margin),
        // Only checked in debug builds, where the default stops at 20.
        maxPages: 10000,
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ),
        build: (context) => [
          pw.Text(
            'Accounts Note report',
            style: pw.TextStyle(
              fontSize: 20,
              fontWeight: pw.FontWeight.bold,
              color: _brand,
            ),
          ),
          pw.SizedBox(height: 4),
          period,
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              total('Income', totals.income, const PdfColor.fromInt(0xFF059669)),
              pw.SizedBox(width: 8),
              total(
                'Expenses',
                totals.expense,
                const PdfColor.fromInt(0xFFE11D48),
              ),
              pw.SizedBox(width: 8),
              total(totals.netLabel, totals.net, _brand),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Text(
            '${rows.length} transactions',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          if (rows.isEmpty)
            pw.Text(
              'Nothing was logged in this period.',
              style: const pw.TextStyle(color: _muted),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: const ['Date', 'Type', 'Category', 'Amount', 'Note'],
              data: rows,
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: _brand),
              cellStyle: const pw.TextStyle(fontSize: _cellFont),
              cellPadding: const pw.EdgeInsets.all(_cellPadding),
              cellHeight: _badge + 2 * _cellPadding,
              cellAlignment: pw.Alignment.centerLeft,
              cellAlignments: {3: pw.Alignment.centerRight},
              headerAlignment: pw.Alignment.centerLeft,
              headerHeight: 0,
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF4F7F8),
              ),
              border: null,
              columnWidths: const {
                0: pw.FixedColumnWidth(_dateWidth),
                1: pw.FixedColumnWidth(_typeWidth),
                2: pw.FixedColumnWidth(_categoryWidth),
                3: pw.FixedColumnWidth(_amountWidth),
                4: pw.FixedColumnWidth(_noteWidth),
              },
            ),
        ],
      ),
    );
    return doc.save();
  }

  // The table's measurements, in points. Fixed, because a note drawn as a
  // picture has to be wrapped to its column before the page is laid out.
  static const _margin = 32.0;
  static const _pageWidth = 595.28 - 2 * _margin; // A4
  static const _cellFont = 9.0;
  static const _cellPadding = 5.0;
  static const _dateWidth = 66.0;
  static const _typeWidth = 48.0;
  static const _categoryWidth = 135.0;
  static const _amountWidth = 92.0;
  static const _noteWidth =
      _pageWidth - _dateWidth - _typeWidth - _categoryWidth - _amountWidth;
  static const _badge = 15.0;
  static const _badgeGap = 5.0;

  /// The category's icon on its colour, then its name.
  static Future<pw.Widget> _categoryCell(
    TransactionModel t,
    CategoryModel? category,
    ReportInk ink,
  ) async {
    final income = t.type == TransactionType.income;
    final color = category != null
        ? categoryColor(category.color)
        : (income ? AppColors.income : AppColors.expense);
    final icon = category != null
        ? iconFor(category.icon)
        : (income ? Icons.south_west_rounded : Icons.north_east_rounded);
    final name = await ink.text(
      t.categoryName,
      fontSize: _cellFont,
      maxWidth: _categoryWidth - 2 * _cellPadding - _badge - _badgeGap,
    );
    return pw.Row(
      children: [
        pw.Container(
          width: _badge,
          height: _badge,
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(
            color: _tint(color),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: await ink.icon(icon, size: 10, color: color),
        ),
        pw.SizedBox(width: _badgeGap),
        pw.Expanded(child: name),
      ],
    );
  }

  /// [color] at 15% on white: the pale tile behind a category icon.
  static PdfColor _tint(Color color) {
    double mix(double channel) => 1 - 0.15 * (1 - channel);
    return PdfColor(mix(color.r), mix(color.g), mix(color.b));
  }

  /// Amounts as the app writes them ("₹1,20,000.00"), or with the currency
  /// code when the app's font lacks the symbol: drawing every amount as a
  /// picture would make a long report slow and heavy.
  static String Function(num) _pdfMoney(String currency, ReportInk ink) {
    if (ink.canWrite(CurrencyFormatter.symbolFor(currency))) {
      return (amount) =>
          CurrencyFormatter.format(amount, currencyCode: currency);
    }
    final plain = NumberFormat.currency(
      locale: 'en_US',
      symbol: '$currency ',
      decimalDigits: CurrencyFormatter.decimalDigitsFor(currency),
    );
    return plain.format;
  }

  /// Writes the file and opens the share sheet (save to Files, Drive, email,
  /// WhatsApp…).
  static Future<void> share(ReportData data, ReportFormat format) async {
    final bytes = await build(data, format);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${data.fileName(format)}');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: format.mimeType)],
        text: 'Accounts Note report, ${data.periodLabel}',
      ),
    );
  }
}
