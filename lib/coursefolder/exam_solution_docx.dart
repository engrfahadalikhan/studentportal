import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../assessment/assessment_models.dart';

/// Fills the bundled AUST exam-header Word template (both logos equal size,
/// university/department header, exam-info table, "Solution:" heading + blank
/// body) for one paper (Quiz N / Assignment / Midterm / Final). The body is
/// left blank so the teacher writes the solution in Word later.
Future<Uint8List> buildExamSolutionDocx({
  required AssessmentCourse course,
  required String title, // e.g. "Quiz 1"
  required String examTerm, // e.g. "Quiz 1 - Spring 2026"
  String date = '',
  String marks = '',
}) async {
  final data = await rootBundle.load('assets/exam_solution_template.docx');
  final archive = ZipDecoder().decodeBytes(data.buffer.asUint8List());

  final tokens = <String, String>{
    '{{TITLE}}': _esc(title),
    '{{EXAMTERM}}': _esc(examTerm),
    '{{SUBJECT}}': _esc('${course.courseName} (${course.courseCode})'),
    '{{CLASS}}': _esc('${course.program} ${course.section}'),
    '{{INSTRUCTOR}}': _esc(course.instructor),
    '{{SESSION}}': _esc(course.session),
    '{{MARKS}}': _esc(marks),
    '{{DATE}}': _esc(date),
  };

  final out = Archive();
  for (final file in archive.files) {
    if (file.isFile && file.name == 'word/document.xml') {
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

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
