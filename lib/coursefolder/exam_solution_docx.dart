import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../assessment/assessment_models.dart';
import '../assessment/paper_generator_models.dart';

/// "S26" / "SP26" → "Spring 2026", "F26" → "Fall 2026" (fallback: as-is).
String examTermLabel(String session) {
  final s = session.trim().toUpperCase();
  final digits = RegExp(r'\d+').firstMatch(s)?.group(0) ?? '';
  final year = digits.length == 2 ? '20$digits' : digits;
  if (s.startsWith('S')) return year.isEmpty ? 'Spring' : 'Spring $year';
  if (s.startsWith('F')) return year.isEmpty ? 'Fall' : 'Fall $year';
  if (s.startsWith('W')) return year.isEmpty ? 'Winter' : 'Winter $year';
  return session.trim();
}

/// Fills the bundled AUST exam Word template — the same PDF-style header
/// (logo | university one line + department + exam line | logo, ruled above
/// and below), then the Class/Date · Subject/Instructor · Time/Marks info
/// table and a blank body the teacher completes in Word later.
Future<Uint8List> _buildExamDocx({
  required AssessmentCourse course,
  required String headline,
  String marks = '',
  String date = '',
  String time = '',
  List<PaperQuestionData> questions = const [],
  bool withAnswers = false,
}) async {
  final data = await rootBundle.load('assets/exam_paper_template.docx');
  final archive = ZipDecoder().decodeBytes(data.buffer.asUint8List());

  final semSection = '${course.semester}${course.section}'.trim();
  final tokens = <String, String>{
    '{{HEADLINE}}': _esc(headline),
    '{{SUBJECT}}': _esc('${course.courseName} (${course.courseCode})'),
    '{{CLASS}}': _esc('${course.program} $semSection'),
    '{{INSTRUCTOR}}': _esc(course.instructor),
    '{{TIME}}': _esc(time),
    '{{MARKS}}': _esc(marks),
    '{{DATE}}': _esc(date),
    '{{COURSE_REF}}': _esc('${course.courseCode} ${course.courseName}'),
  };
  final questionsXml = _questionsXml(questions, withAnswers: withAnswers);

  final out = Archive();
  for (final file in archive.files) {
    if (file.isFile &&
        (file.name == 'word/document.xml' || file.name == 'word/footer2.xml')) {
      var xml = utf8.decode(file.content as List<int>);
      if (file.name == 'word/document.xml') {
        xml = _replaceQuestions(xml, questionsXml);
      }
      tokens.forEach((k, v) => xml = xml.replaceAll(k, v));
      final bytes = utf8.encode(xml);
      out.addFile(ArchiveFile(file.name, bytes.length, bytes));
    } else {
      out.addFile(file);
    }
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

/// Swaps the whole `{{QUESTIONS}}` paragraph for the built question paragraphs
/// (or an empty run when there are no questions yet).
String _replaceQuestions(String xml, String questionsXml) {
  final at = xml.indexOf('{{QUESTIONS}}');
  if (at < 0) return xml;
  final pStart = xml.lastIndexOf('<w:p', at);
  final pEnd = xml.indexOf('</w:p>', at) + '</w:p>'.length;
  if (pStart < 0 || pEnd < '</w:p>'.length) {
    return xml.replaceAll('{{QUESTIONS}}', '');
  }
  return xml.replaceRange(pStart, pEnd, questionsXml);
}

String _para(String text, {bool bold = false, int size = 22, int indent = 0}) {
  final rpr = StringBuffer('<w:rPr><w:rFonts w:ascii="Times New Roman" '
      'w:hAnsi="Times New Roman"/>');
  if (bold) rpr.write('<w:b/>');
  rpr.write('<w:sz w:val="$size"/></w:rPr>');
  final ppr = indent > 0
      ? '<w:pPr><w:ind w:left="$indent"/></w:pPr>'
      : '';
  return '<w:p>$ppr<w:r>$rpr<w:t xml:space="preserve">${_esc(text)}</w:t>'
      '</w:r></w:p>';
}

/// Builds the question list as Word paragraphs. In [withAnswers] (the
/// solution) each question is followed by an "Answer:" label and blank lines
/// to fill in Word.
String _questionsXml(
  List<PaperQuestionData> questions, {
  required bool withAnswers,
}) {
  final real = [
    for (final q in questions)
      if (q.text.trim().isNotEmpty) q,
  ];
  if (real.isEmpty) return _para('', size: 22);
  final sb = StringBuffer();
  const letters = 'abcdefghijklmnopqrstuvwxyz';
  for (var i = 0; i < real.length; i++) {
    final q = real[i];
    final num = q.number.trim().isEmpty ? '${i + 1}' : q.number.trim();
    final marks = q.effectiveMarksText.trim();
    final head = 'Q$num. ${q.text.trim()}'
        '${marks.isEmpty ? '' : '   [$marks marks]'}';
    sb.write(_para(head, bold: true, size: 24));
    for (var s = 0; s < q.subparts.length; s++) {
      final sp = q.subparts[s];
      final m = sp.marks.trim();
      sb.write(_para(
        '(${letters[s % letters.length]}) ${sp.text}'
        '${m.isEmpty ? '' : '   [$m]'}',
        indent: 360,
      ));
    }
    for (final opt in q.options) {
      if (opt.trim().isEmpty) continue;
      sb.write(_para('•  $opt', indent: 360));
    }
    if (withAnswers) {
      sb.write(_para('Answer:', bold: true));
      sb.write(_para(''));
      sb.write(_para(''));
    }
    sb.write(_para('')); // spacer between questions
  }
  return sb.toString();
}

/// Header third line, PDF-style: "Mid-Term Examination - Spring 2026",
/// "Quiz 1 - Spring 2026", … ([title] for per-number items, the section's
/// [examTerm] label for midterm/final).
String _headline(AssessmentCourse course, String title, String examTerm) {
  final term = examTermLabel(course.session);
  final head = (examTerm == 'Quiz' || examTerm == 'Assignment')
      ? title
      : examTerm;
  return term.isEmpty ? head : '$head - $term';
}

/// The editable **question paper** (Word). [questions] are listed in the body
/// (empty when the teacher hasn't added any yet — they can type them in Word or
/// edit them in the app).
Future<Uint8List> buildExamPaperDocx({
  required AssessmentCourse course,
  required String title,
  required String examTerm,
  String marks = '',
  String date = '',
  List<PaperQuestionData> questions = const [],
}) => _buildExamDocx(
  course: course,
  headline: _headline(course, title, examTerm),
  marks: marks,
  date: date,
  questions: questions,
);

/// The Word **solution** paired with a paper: the SAME questions, each followed
/// by an "Answer:" label and blank lines to complete in Word.
Future<Uint8List> buildExamSolutionDocx({
  required AssessmentCourse course,
  required String title,
  required String examTerm,
  String marks = '',
  String date = '',
  List<PaperQuestionData> questions = const [],
}) => _buildExamDocx(
  course: course,
  headline: '${_headline(course, title, examTerm)} (Solution)',
  marks: marks,
  date: date,
  questions: questions,
  withAnswers: true,
);

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
