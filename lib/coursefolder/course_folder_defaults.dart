import 'dart:typed_data';

import '../assessment/assessment_models.dart';
import '../assessment/paper_generator_models.dart';
import '../assessment/paper_generator_pdf_service.dart';
import '../assessment/registration_course_data.dart';
import 'course_folder_models.dart';
import 'course_folder_store.dart';
import 'course_outline_docx.dart';
import 'exam_solution_docx.dart';

/// Every distinct course across all instructors — the bulk "generate all
/// folders" button iterates this.
List<AssessmentCourse> allDistinctCourses() {
  final seen = <String>{};
  return [
    for (final c in registrationCourses)
      if (seen.add(c.id)) c,
  ];
}

/// Solution file name for a paper item, e.g. "Quiz 1 — Solution".
String solutionName(String item) => '$item — Solution';

Future<bool> _has(
  CourseFolderStore store,
  AssessmentCourse c,
  String sectionKey,
  String bucketKey,
  String name,
) async {
  final files = await store.filesFor(c.id, sectionKey, bucketKey: bucketKey);
  final lower = name.trim().toLowerCase();
  return files.any((f) => f.name.trim().toLowerCase() == lower);
}

/// A blank exam paper PDF (AUST header + info table + one placeholder line) —
/// the default paper before the teacher builds a real one in the generator.
Future<Uint8List> _blankPaperPdf(AssessmentCourse c) {
  return buildExamPdf(
    PaperFormData(
      teacherName: c.instructor,
      subject: '${c.courseName} (${c.courseCode})',
      dateTime: '',
      className: '${c.program} ${c.section}',
      program: c.program,
      questions: const [
        PaperQuestionData(
          number: '1',
          text: '(Questions to be added)',
          marks: '0',
          clo: '',
          plo: '',
          subparts: [],
        ),
      ],
    ),
  );
}

/// Seeds one course's default content, skipping anything already present
/// (safe to re-run): the course outline (Word) + for every paper section every
/// default item a blank paper PDF and a Word solution.
Future<void> seedCourseDefaults(
  CourseFolderStore store,
  AssessmentCourse c,
) async {
  final outlineName = '${c.courseCode} Course Outline';
  if (!await _has(store, c, 'outline', 'main', outlineName)) {
    final bytes = await buildCourseOutlineDocx(
      course: c,
      session: c.session,
      effectiveFrom: '',
      durationWeeks: 16,
      lecturesPerWeek: 2,
      weeklyPattern: '2 Lectures (90 Minutes each)',
      courseIntro: '',
      courseOutlines: '',
      textResources: '',
      weekTopics: const [],
    );
    await store.addBytes(
      courseId: c.id,
      sectionKey: 'outline',
      bucketKey: 'main',
      name: outlineName,
      ext: 'docx',
      bytes: bytes,
      kind: 'generated',
    );
  }

  for (final section in courseSections) {
    if (!section.paperSection) continue;
    for (final item in section.defaultItems) {
      if (!await _has(store, c, section.key, 'main', item)) {
        final pdf = await _blankPaperPdf(c);
        await store.addBytes(
          courseId: c.id,
          sectionKey: section.key,
          bucketKey: 'main',
          name: item,
          ext: 'pdf',
          bytes: pdf,
          kind: 'generated',
        );
      }
      final sol = solutionName(item);
      if (!await _has(store, c, section.key, 'solution', sol)) {
        final bytes = await buildExamSolutionDocx(
          course: c,
          title: item,
          examTerm: section.examLabel,
        );
        await store.addBytes(
          courseId: c.id,
          sectionKey: section.key,
          bucketKey: 'solution',
          name: sol,
          ext: 'docx',
          bytes: bytes,
          kind: 'generated',
        );
      }
    }
  }
}

/// Seeds defaults for EVERY course of every instructor. Reports progress and
/// yields between courses so the UI stays responsive; honours [cancelled].
Future<void> seedAllCourses(
  CourseFolderStore store, {
  void Function(int done, int total)? onProgress,
  bool Function()? cancelled,
}) async {
  final courses = allDistinctCourses();
  for (var i = 0; i < courses.length; i++) {
    if (cancelled?.call() ?? false) break;
    await seedCourseDefaults(store, courses[i]);
    onProgress?.call(i + 1, courses.length);
    await Future<void>.delayed(Duration.zero);
  }
}
