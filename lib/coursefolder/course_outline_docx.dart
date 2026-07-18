import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../assessment/assessment_models.dart';

/// Fills the bundled AUST course-outline Word template (header with both logos,
/// course-info table, grading policy, approval boxes, footer) with this
/// course's details and the teacher's runtime inputs, and returns a ready
/// `.docx`. Anything left blank stays blank so the teacher can complete it in
/// Word later.
Future<Uint8List> buildCourseOutlineDocx({
  required AssessmentCourse course,
  required String session,
  required String effectiveFrom,
  required int durationWeeks,
  required int lecturesPerWeek,
  required String weeklyPattern,
  required String courseIntro,
  required String courseOutlines,
  required String textResources,
  required List<String> weekTopics,
}) async {
  final data = await rootBundle.load('assets/course_outline_template.docx');
  final archive = ZipDecoder().decodeBytes(data.buffer.asUint8List());

  final creditHours = '${course.credits} (${course.credits}-0)';
  final titleCode = '${course.courseName} (${course.courseCode})';

  final scalar = <String, String>{
    '{{SESSION}}': _esc(session),
    '{{EFFECTIVE_FROM}}': _esc(effectiveFrom),
    '{{COURSE_TITLE_CODE}}': _esc(titleCode),
    '{{CREDIT_HOURS}}': _esc(creditHours),
    '{{COURSE_DURATION}}': _esc('$durationWeeks Weeks'),
    '{{WEEKLY_PATTERN}}': _esc(weeklyPattern),
    '{{INSTRUCTOR}}': _esc(course.instructor),
    '{{DESIGNED_BY}}': _esc(course.instructor),
    '{{COURSE_INTRO}}': _multiline(courseIntro),
    '{{COURSE_OUTLINES}}': _multiline(courseOutlines),
    '{{TEXT_RESOURCES}}': _multiline(textResources),
  };

  final out = Archive();
  for (final file in archive.files) {
    if (!file.isFile) {
      out.addFile(file);
      continue;
    }
    if (file.name == 'word/document.xml') {
      var xml = utf8.decode(file.content as List<int>);
      xml = _fillWeekRows(xml, durationWeeks, lecturesPerWeek, weekTopics);
      scalar.forEach((k, v) => xml = xml.replaceAll(k, v));
      final bytes = utf8.encode(xml);
      out.addFile(ArchiveFile(file.name, bytes.length, bytes));
    } else if (file.name == 'word/footer2.xml') {
      var xml = utf8.decode(file.content as List<int>);
      xml = xml.replaceAll(
        '{{COURSE_REF}}',
        _esc('${course.courseCode} ${course.courseName}'),
      );
      final bytes = utf8.encode(xml);
      out.addFile(ArchiveFile(file.name, bytes.length, bytes));
    } else {
      out.addFile(file);
    }
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

/// Replaces the single template week-row (`{{WK_W}}…`) with one row per lecture:
/// weeks × [lecturesPerWeek], auto-numbered, content taken from [topics] in
/// order (blank when not provided).
String _fillWeekRows(
  String xml,
  int weeks,
  int lecturesPerWeek,
  List<String> topics,
) {
  final tokenAt = xml.indexOf('{{WK_W}}');
  if (tokenAt < 0) return xml;
  final trStart = xml.lastIndexOf('<w:tr', tokenAt);
  final trEndMarker = xml.indexOf('</w:tr>', tokenAt);
  if (trStart < 0 || trEndMarker < 0) return xml;
  final trEnd = trEndMarker + '</w:tr>'.length;
  final rowTemplate = xml.substring(trStart, trEnd);

  final perWeek = lecturesPerWeek < 1 ? 1 : lecturesPerWeek;
  final buffer = StringBuffer();
  final totalLectures = weeks * perWeek;
  for (var lecture = 1; lecture <= totalLectures; lecture++) {
    final week = ((lecture - 1) ~/ perWeek) + 1;
    final content = lecture - 1 < topics.length ? topics[lecture - 1] : '';
    buffer.write(
      rowTemplate
          .replaceAll('{{WK_W}}', '$week')
          .replaceAll('{{WK_L}}', '$lecture')
          .replaceAll('{{WK_C}}', _multiline(content))
          .replaceAll('{{WK_D}}', ''),
    );
  }
  return xml.replaceRange(trStart, trEnd, buffer.toString());
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// Escapes XML and turns newlines into Word line breaks inside a run.
String _multiline(String s) => _esc(s.replaceAll('\r\n', '\n'))
    .replaceAll('\n', '</w:t><w:br/><w:t xml:space="preserve">');
