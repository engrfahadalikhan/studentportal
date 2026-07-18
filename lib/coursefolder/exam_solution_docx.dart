import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../assessment/assessment_models.dart';

/// Fills the bundled AUST exam Word template — the SAME header as the course
/// outline (both logos trimmed to equal size and aligned), an exam-info table
/// and a blank body — for one paper (Quiz N / Assignment / Midterm / Final).
/// [docType] labels it "Question Paper" or "Solution". The body is left blank
/// so the teacher completes it in Word later.
Future<Uint8List> _buildExamDocx({
  required AssessmentCourse course,
  required String title,
  required String docType,
  required String examTerm,
  String marks = '',
  String date = '',
}) async {
  final data = await rootBundle.load('assets/exam_paper_template.docx');
  final archive = ZipDecoder().decodeBytes(data.buffer.asUint8List());

  final tokens = <String, String>{
    '{{TITLE}}': _esc(title),
    '{{DOCTYPE}}': _esc(docType),
    '{{SUBJECT}}': _esc('${course.courseName} (${course.courseCode})'),
    '{{CLASS}}': _esc('${course.program} ${course.section}'),
    '{{INSTRUCTOR}}': _esc(course.instructor),
    '{{EXAMTERM}}': _esc(examTerm),
    '{{MARKS}}': _esc(marks),
    '{{DATE}}': _esc(date),
    '{{COURSE_REF}}': _esc('${course.courseCode} ${course.courseName}'),
  };

  final out = Archive();
  for (final file in archive.files) {
    if (file.isFile &&
        (file.name == 'word/document.xml' || file.name == 'word/footer2.xml')) {
      var xml = utf8.decode(file.content as List<int>);
      tokens.forEach((k, v) => xml = xml.replaceAll(k, v));
      final bytes = utf8.encode(xml);
      out.addFile(ArchiveFile(file.name, bytes.length, bytes));
    } else {
      out.addFile(file);
    }
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

/// The default editable **question paper** (Word) — teacher writes the
/// questions in Word later.
Future<Uint8List> buildExamPaperDocx({
  required AssessmentCourse course,
  required String title,
  required String examTerm,
  String marks = '',
  String date = '',
}) => _buildExamDocx(
  course: course,
  title: title,
  docType: 'Question Paper',
  examTerm: examTerm,
  marks: marks,
  date: date,
);

/// The Word **solution** paired with a paper (blank body, filled in Word later).
Future<Uint8List> buildExamSolutionDocx({
  required AssessmentCourse course,
  required String title,
  required String examTerm,
  String marks = '',
  String date = '',
}) => _buildExamDocx(
  course: course,
  title: title,
  docType: 'Solution',
  examTerm: examTerm,
  marks: marks,
  date: date,
);

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
