import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'fyp_examiner_marks.dart';
import 'fyp_group_models.dart';
import 'fyp_models.dart';
import 'fyp_pdf_common.dart';

/// An examiner's own marks sheet: their sub-groups, each student's marks, group
/// totals and a grand total — ready to sign and submit.
Future<Uint8List> buildFypExaminerMarksPdf({
  required String examinerName,
  required List<FypGroup> groups,
  required List<FypExaminerMark> marks,
}) async {
  final assets = await FypPdfAssets.load();
  final byId = {for (final m in marks) m.id: m};

  String markId(String groupId, String roll) =>
      '$groupId|${roll.trim().toLowerCase()}|'
      '${examinerName.trim().toLowerCase()}';

  final document = pw.Document(
    title: 'FYP Examiner Marks — $examinerName',
    author: examinerName,
    theme: pw.ThemeData.withFont(
      base: assets.regularFont,
      bold: assets.boldFont,
      italic: assets.italicFont,
      boldItalic: assets.boldItalicFont,
    ),
  );

  pw.Widget cell(String text, {bool bold = false, PdfColor? bg}) => pw.Container(
    color: bg,
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        font: bold ? assets.boldFont : assets.regularFont,
        fontSize: 10,
      ),
    ),
  );

  var grandObtained = 0;
  var grandMax = 0;
  final blocks = <pw.Widget>[];

  for (final group in groups) {
    var groupObtained = 0;
    var groupMax = 0;
    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          cell('#', bold: true),
          cell('Roll No', bold: true),
          cell('Student Name', bold: true),
          cell('Marks', bold: true),
        ],
      ),
    ];
    for (final m in group.members) {
      final mark = byId[markId(group.id, m.rollNo)];
      final marksText = mark == null
          ? '— / —'
          : '${mark.obtained} / ${mark.maxMarks}';
      if (mark != null) {
        groupObtained += mark.obtained;
        groupMax += mark.maxMarks;
      }
      rows.add(
        pw.TableRow(
          children: [
            cell('${m.serialNo}'),
            cell(m.rollNo),
            cell(m.name),
            cell(marksText),
          ],
        ),
      );
    }
    grandObtained += groupObtained;
    grandMax += groupMax;

    blocks.add(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(height: 12),
          pw.Text(
            group.title.trim().isEmpty ? group.id : group.title,
            style: pw.TextStyle(font: assets.boldFont, fontSize: 11.5),
          ),
          pw.Text(
            group.program.label,
            style: pw.TextStyle(font: assets.regularFont, fontSize: 9.5),
          ),
          pw.SizedBox(height: 4),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
            columnWidths: const {
              0: pw.FlexColumnWidth(0.6),
              1: pw.FlexColumnWidth(2.2),
              2: pw.FlexColumnWidth(3.4),
              3: pw.FlexColumnWidth(1.4),
            },
            children: rows,
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            'Group total: $groupObtained / $groupMax',
            style: pw.TextStyle(font: assets.boldFont, fontSize: 10),
          ),
        ],
      ),
    );
  }

  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 18),
      build: (context) => [
        fypHeader(
          assets,
          formTitle: 'FYP Examiner Marks Sheet',
          subTitle: 'Examiner: $examinerName',
        ),
        pw.SizedBox(height: 8),
        fypInfoTable([
          ['Examiner', examinerName],
          ['Groups', '${groups.length}'],
          ['Grand total', '$grandObtained / $grandMax'],
          ['Generated', DateTime.now().toString().split('.').first],
        ], assets.boldFont),
        ...blocks,
        pw.SizedBox(height: 26),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Column(
              children: [
                pw.Container(width: 160, height: 0.8, color: PdfColors.black),
                pw.SizedBox(height: 3),
                pw.Text(
                  'Examiner signature',
                  style: pw.TextStyle(font: assets.regularFont, fontSize: 9.5),
                ),
              ],
            ),
            pw.Column(
              children: [
                pw.Container(width: 160, height: 0.8, color: PdfColors.black),
                pw.SizedBox(height: 3),
                pw.Text(
                  'Coordinator signature',
                  style: pw.TextStyle(font: assets.regularFont, fontSize: 9.5),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  return document.save();
}
