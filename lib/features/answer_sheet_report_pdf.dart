import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../services/answer_sheet_repository.dart';

/// Builds & shares the answer-sheet marking report straight from the phone:
/// which bundles are still REMAINING (out for marking) and which have been
/// SUBMITTED (returned) — programwise, with the teacher accountable for each.
/// Mirrors the on-screen Remaining/Submitted split so the paperwork matches.
class AnswerSheetReportPdf {
  /// One combined document with a programwise summary plus a Remaining section
  /// and a Submitted section. [datesheet] is a free-text label for the header.
  static Future<void> share({
    required List<PaperBatch> remaining,
    required List<PaperBatch> submitted,
    String datesheet = '',
  }) async {
    final doc = pw.Document();

    int papers(List<PaperBatch> l) => l.fold<int>(0, (s, b) => s + b.count);
    final remPapers = papers(remaining);
    final subPapers = papers(submitted);

    // Programwise summary over BOTH lists.
    final prog = <String, List<int>>{}; // program -> [subBundles, remBundles,
    //                                        subPapers, remPapers]
    final progTeachers = <String, Set<String>>{};
    void tally(PaperBatch b, bool isSub) {
      final p = b.program.trim().isEmpty ? 'Other' : b.program.trim();
      final e = prog.putIfAbsent(p, () => [0, 0, 0, 0]);
      (progTeachers[p] ??= <String>{}).add(b.teacherLabel);
      if (isSub) {
        e[0] += 1;
        e[2] += b.count;
      } else {
        e[1] += 1;
        e[3] += b.count;
      }
    }

    for (final b in submitted) {
      tally(b, true);
    }
    for (final b in remaining) {
      tally(b, false);
    }
    final progNames = prog.keys.toList()..sort();

    final content = <pw.Widget>[
      _header(datesheet.trim().isEmpty
          ? 'ANSWER-SHEET MARKING REPORT'
          : 'ANSWER-SHEET MARKING REPORT — ${datesheet.trim()}'),
      pw.SizedBox(height: 8),
      _meta(
        left:
            'Generated: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
        right: 'Remaining: ${remaining.length}   Submitted: ${submitted.length}',
      ),
      pw.SizedBox(height: 10),
      pw.Text(
        'Programwise Summary',
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 4),
      _table(
        headers: const [
          'Program',
          'Teachers',
          'Submitted',
          'Remaining',
          'Papers (sub/rem)',
        ],
        rows: [
          for (final p in progNames)
            [
              p,
              '${progTeachers[p]!.length}',
              '${prog[p]![0]}',
              '${prog[p]![1]}',
              '${prog[p]![2]} / ${prog[p]![3]}',
            ],
          [
            'TOTAL',
            '',
            '${submitted.length}',
            '${remaining.length}',
            '$subPapers / $remPapers',
          ],
        ],
        widths: const {
          0: pw.FlexColumnWidth(2.6),
          1: pw.FlexColumnWidth(1.0),
          2: pw.FlexColumnWidth(1.2),
          3: pw.FlexColumnWidth(1.2),
          4: pw.FlexColumnWidth(1.8),
        },
      ),
      pw.SizedBox(height: 14),
    ];

    content.addAll(_section(
      'REMAINING (OUT FOR MARKING)',
      remaining,
      'No pending answer sheets — everything is submitted.',
    ));
    content.add(pw.SizedBox(height: 12));
    content.addAll(_section(
      'SUBMITTED (RETURNED)',
      submitted,
      'No answer sheets submitted yet.',
    ));

    doc.addPage(
      pw.MultiPage(
        margin: const pw.EdgeInsets.all(26),
        footer: (ctx) => _footer(ctx, 'Answer-Sheet Marking Report'),
        build: (ctx) => content,
      ),
    );

    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'AnswerSheets_Report_${_fileStamp()}.pdf',
    );
  }

  /// A titled section: bundles grouped by program, each a small table of the
  /// accountable teacher, subject, paper count and hall.
  static List<pw.Widget> _section(
    String title,
    List<PaperBatch> batches,
    String emptyNote,
  ) {
    final out = <pw.Widget>[
      pw.Container(
        width: double.infinity,
        color: PdfColors.grey200,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: pw.Text(
          '$title  (${batches.length} bundle(s))',
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.SizedBox(height: 4),
    ];
    if (batches.isEmpty) {
      out.add(pw.Text(emptyNote, style: const pw.TextStyle(fontSize: 10)));
      return out;
    }
    final byProgram = <String, List<PaperBatch>>{};
    for (final b in batches) {
      final p = b.program.trim().isEmpty ? 'Other' : b.program.trim();
      (byProgram[p] ??= <PaperBatch>[]).add(b);
    }
    final progNames = byProgram.keys.toList()..sort();
    for (final p in progNames) {
      final list = byProgram[p]!
        ..sort((a, b) => a.teacherLabel
            .toLowerCase()
            .compareTo(b.teacherLabel.toLowerCase()));
      out.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3, top: 4),
          child: pw.Text(
            '$p  (${list.length})',
            style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
          ),
        ),
      );
      out.add(
        _table(
          headers: const ['Teacher', 'Subject', 'Papers', 'Hall'],
          rows: [
            for (final b in list)
              [
                b.teacherLabel,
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
      );
      out.add(pw.SizedBox(height: 8));
    }
    return out;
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
