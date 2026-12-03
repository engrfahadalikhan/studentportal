import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../services/answer_sheet_repository.dart';

/// Builds & shares the answer-sheet marking report straight from the phone.
/// One document per FILTER (Remaining OR Submitted), grouped by whatever the
/// screen has selected (By teacher OR By program), so the paperwork exactly
/// matches the on-screen list the user is looking at.
class AnswerSheetReportPdf {
  /// A single-filter report. [submitted] false = Remaining (out for marking),
  /// true = Submitted (returned). [byTeacher] false = group by program,
  /// true = group by teacher — mirrors the on-screen By teacher/By program
  /// toggle. [datesheet] is a free-text label for the header.
  static Future<void> shareList({
    required List<PaperBatch> batches,
    required bool submitted,
    required bool byTeacher,
    String datesheet = '',
  }) async {
    final doc = pw.Document();
    final filterWord = submitted ? 'SUBMITTED' : 'REMAINING';
    final filterSub = submitted ? 'returned' : 'out for marking';
    final groupWord = byTeacher ? 'BY TEACHER' : 'BY PROGRAM';
    final totalPapers = batches.fold<int>(0, (s, b) => s + b.count);

    // Group by the chosen dimension; the "other" dimension becomes a per-row
    // column so nothing is lost.
    String keyOf(PaperBatch b) => byTeacher
        ? b.teacherLabel
        : (b.program.trim().isEmpty ? 'Other' : b.program.trim());
    String otherOf(PaperBatch b) =>
        byTeacher ? (b.program.trim().isEmpty ? 'Other' : b.program.trim())
            : b.teacherLabel;

    final groups = <String, List<PaperBatch>>{};
    for (final b in batches) {
      (groups[keyOf(b)] ??= <PaperBatch>[]).add(b);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    final content = <pw.Widget>[
      _header(
        '$filterWord ANSWER SHEETS — $groupWord'
        '${datesheet.trim().isEmpty ? '' : '  (${datesheet.trim()})'}',
      ),
      pw.SizedBox(height: 8),
      _meta(
        left:
            'Generated: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
        right: '$filterWord: ${batches.length} bundle(s) · $totalPapers papers',
      ),
      pw.SizedBox(height: 10),
    ];

    if (batches.isEmpty) {
      content.add(
        pw.Text(
          submitted
              ? 'No answer sheets submitted yet.'
              : 'No pending answer sheets — everything is submitted.',
          style: const pw.TextStyle(fontSize: 11),
        ),
      );
    } else {
      // Summary table: one row per group.
      content.add(
        pw.Text(
          '${byTeacher ? 'Teacher' : 'Program'}wise Summary ($filterSub)',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
      );
      content.add(pw.SizedBox(height: 4));
      content.add(
        _table(
          headers: [
            byTeacher ? 'Teacher' : 'Program',
            byTeacher ? 'Programs' : 'Teachers',
            'Bundles',
            'Papers',
          ],
          rows: [
            for (final k in keys)
              [
                k,
                '${groups[k]!.map(otherOf).toSet().length}',
                '${groups[k]!.length}',
                '${groups[k]!.fold<int>(0, (s, b) => s + b.count)}',
              ],
            [
              'TOTAL',
              '',
              '${batches.length}',
              '$totalPapers',
            ],
          ],
          widths: const {
            0: pw.FlexColumnWidth(3.0),
            1: pw.FlexColumnWidth(1.2),
            2: pw.FlexColumnWidth(1.0),
            3: pw.FlexColumnWidth(1.0),
          },
        ),
      );
      content.add(pw.SizedBox(height: 14));

      // One detail section per group.
      for (final k in keys) {
        content.addAll(_groupSection(k, groups[k]!, byTeacher, otherOf));
      }
    }

    doc.addPage(
      pw.MultiPage(
        margin: const pw.EdgeInsets.all(26),
        footer: (ctx) => _footer(ctx, '$filterWord answer sheets'),
        build: (ctx) => content,
      ),
    );

    final tag = submitted ? 'Submitted' : 'Remaining';
    final by = byTeacher ? 'ByTeacher' : 'ByProgram';
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'AnswerSheets_${tag}_${by}_${_fileStamp()}.pdf',
    );
  }

  /// A titled section for one teacher/program: a table listing the "other"
  /// dimension, the subject, paper count and hall for each bundle.
  static List<pw.Widget> _groupSection(
    String title,
    List<PaperBatch> batches,
    bool byTeacher,
    String Function(PaperBatch) otherOf,
  ) {
    final list = [...batches]
      ..sort((a, b) {
        final o = otherOf(a).toLowerCase().compareTo(otherOf(b).toLowerCase());
        if (o != 0) return o;
        return a.subject.toLowerCase().compareTo(b.subject.toLowerCase());
      });
    final papers = list.fold<int>(0, (s, b) => s + b.count);
    final otherHeader = byTeacher ? 'Program' : 'Teacher';
    return [
      pw.Container(
        width: double.infinity,
        color: PdfColors.grey200,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: pw.Text(
          '$title   (${list.length} bundle(s) · $papers papers)',
          style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.SizedBox(height: 4),
      _table(
        headers: [otherHeader, 'Subject', 'Papers', 'Hall'],
        rows: [
          for (final b in list)
            [
              otherOf(b),
              b.subject.trim().isEmpty ? '-' : b.subject.trim(),
              '${b.count}',
              b.hall.trim(),
            ],
        ],
        widths: const {
          0: pw.FlexColumnWidth(2.4),
          1: pw.FlexColumnWidth(3.2),
          2: pw.FlexColumnWidth(0.9),
          3: pw.FlexColumnWidth(1.4),
        },
      ),
      pw.SizedBox(height: 10),
    ];
  }

  // ---- shared bits --------------------------------------------------------

  static String _fileStamp() =>
      DateFormat('yyyyMMdd-HHmm').format(DateTime.now());

  static pw.Widget _header(String title) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(height: 1.5, color: PdfColors.black),
        pw.SizedBox(height: 4),
        pw.Text(
          'ABBOTTABAD UNIVERSITY OF SCIENCE & TECHNOLOGY',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          'Department of Computer Science',
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 9.5),
        ),
        pw.SizedBox(height: 4),
        pw.Container(height: 1.5, color: PdfColors.black),
        pw.SizedBox(height: 8),
        pw.Text(
          title,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
      ],
    );
  }

  static pw.Widget _meta({required String left, required String right}) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(left, style: const pw.TextStyle(fontSize: 9)),
        pw.Text(
          right,
          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        ),
      ],
    );
  }

  static pw.Widget _footer(pw.Context ctx, String label) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: PdfColors.grey600)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
          ),
          pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
          ),
        ],
      ),
    );
  }

  static pw.Widget _table({
    required List<String> headers,
    required List<List<String>> rows,
    required Map<int, pw.TableColumnWidth> widths,
  }) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.black, width: 0.6),
      columnWidths: widths,
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey300),
          children: [
            for (final h in headers)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 4,
                ),
                child: pw.Text(
                  h,
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        for (final row in rows)
          pw.TableRow(
            children: [
              for (final v in row)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 3.5,
                  ),
                  child: pw.Text(v, style: const pw.TextStyle(fontSize: 8)),
                ),
            ],
          ),
      ],
    );
  }
}
