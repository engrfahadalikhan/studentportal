import 'package:flutter/material.dart';

import '../assessment/assessment_models.dart';

/// Root folder name for a course's exported folder, in the user's convention:
/// `<Session>_<Course_name>_<Instructor>_course folder`, e.g.
/// `Sp26_Digital_logic_design_Fahad_ali_khan_course folder`.
String courseFolderRootName(AssessmentCourse c) {
  String tidy(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
  String underscored(String s) {
    final t = tidy(s).toLowerCase();
    if (t.isEmpty) return '';
    return (t[0].toUpperCase() + t.substring(1)).replaceAll(' ', '_');
  }

  final s = c.session.trim().toUpperCase();
  final digits = RegExp(r'\d+').firstMatch(s)?.group(0) ?? '';
  final session = s.startsWith('S')
      ? 'Sp$digits'
      : s.startsWith('F')
      ? 'Fa$digits'
      : s.startsWith('W')
      ? 'Wi$digits'
      : tidy(c.session);

  final instructor = underscored(
    tidy(c.instructor).replaceFirst(
      RegExp(r'^(MR|MS|MRS|DR|ENGR|PROF)\.?\s+', caseSensitive: false),
      '',
    ),
  );
  final course = underscored(c.courseName);
  return '${session}_${course}_${instructor}_course folder';
}

/// One sub-folder inside a section (e.g. the section's main files, its
/// "Samples" best/average/worst, or its "Solutions"). [folderName] empty means
/// the file sits directly in the section folder.
class CourseBucket {
  const CourseBucket(this.key, this.label, this.folderName);

  final String key;
  final String label;
  final String folderName;
}

/// One section of a course folder — mirrors the numbered folders in the model
/// course folder (outline, lecture notes, quiz, assignment, …).
class CourseSection {
  const CourseSection({
    required this.key,
    required this.label,
    required this.folderName,
    required this.icon,
    this.hint = '',
    this.generatable = false,
    this.assessmentType,
    this.paperSection = false,
    this.examLabel = '',
    this.defaultItems = const [],
    this.buckets = const [CourseBucket('main', 'Files', '')],
  });

  final String key;

  /// Shown in the app.
  final String label;

  /// The real folder name written into the exported ZIP (matches the model).
  final String folderName;

  final IconData icon;
  final String hint;

  /// Quiz / Assignment / Midterm / Final term can generate a question paper
  /// from the paper generator (same header, teacher name).
  final bool generatable;

  /// Which paper-generator mode to open when [generatable].
  final AssessmentType? assessmentType;

  /// Quiz/Assignment/Midterm/Final: numbered paper items, each with an
  /// auto-created Word solution; Add offers only "Generate question paper".
  final bool paperSection;

  /// Header line for the generated Word solution (e.g. "Mid-Term Examination").
  final String examLabel;

  /// Default item base-names seeded into a fresh folder (e.g. Quiz 1/2/3).
  final List<String> defaultItems;

  final List<CourseBucket> buckets;

  CourseBucket bucket(String key) =>
      buckets.firstWhere((b) => b.key == key, orElse: () => buckets.first);
}

/// The fixed nine-section layout of a course folder, in order.
const List<CourseSection> courseSections = [
  CourseSection(
    key: 'outline',
    label: 'Course outline & description',
    folderName: '1 Course outline and description',
    icon: Icons.description_outlined,
    hint: 'Upload the course outline document.',
  ),
  CourseSection(
    key: 'lectures',
    label: 'Lecture notes',
    folderName: '2 Lecture notes',
    icon: Icons.menu_book_outlined,
    hint: 'Left empty for now — add lecture notes later.',
  ),
  CourseSection(
    key: 'quiz',
    label: 'Quiz',
    folderName: '3 Quiz',
    icon: Icons.quiz_outlined,
    generatable: true,
    assessmentType: AssessmentType.quiz,
    paperSection: true,
    examLabel: 'Quiz',
    defaultItems: ['Quiz 1', 'Quiz 2', 'Quiz 3'],
    hint: 'Generate each quiz paper; its Word solution is created alongside.',
    buckets: [
      CourseBucket('main', 'Quiz papers', ''),
      CourseBucket('samples', 'Samples — best / average / worst', 'samples'),
      CourseBucket('solution', 'Solutions', 'solution'),
    ],
  ),
  CourseSection(
    key: 'assignment',
    label: 'Assignment',
    folderName: '4 Assignment',
    icon: Icons.assignment_outlined,
    generatable: true,
    assessmentType: AssessmentType.assignment,
    paperSection: true,
    examLabel: 'Assignment',
    defaultItems: ['Assignment 1'],
    hint: 'Generate the assignment; its Word solution is created alongside.',
    buckets: [
      CourseBucket('main', 'Assignment paper', ''),
      CourseBucket('samples', 'Samples — best / average / worst', 'samples'),
      CourseBucket('solution', 'Solutions', 'solution'),
    ],
  ),
  CourseSection(
    key: 'midterm',
    label: 'Midterm',
    folderName: '5 Midterm',
    icon: Icons.edit_note_outlined,
    generatable: true,
    assessmentType: AssessmentType.examPaper,
    paperSection: true,
    examLabel: 'Mid-Term Examination',
    defaultItems: ['Midterm'],
    hint: 'Midterm paper, its Word solution and samples.',
    buckets: [
      CourseBucket('main', 'Midterm paper', ''),
      CourseBucket('samples', 'Samples — best / average / worst', 'Samples'),
      CourseBucket('solution', 'Solutions', 'solution'),
    ],
  ),
  CourseSection(
    key: 'final',
    label: 'Final term',
    folderName: '6 Final term',
    icon: Icons.school_outlined,
    generatable: true,
    assessmentType: AssessmentType.examPaper,
    paperSection: true,
    examLabel: 'Final-Term Examination',
    defaultItems: ['Final term'],
    hint: 'Final term paper, its Word solution and samples.',
    buckets: [
      CourseBucket('main', 'Final term paper', ''),
      CourseBucket('samples', 'Samples — best / average / worst', 'Samples'),
      CourseBucket('solution', 'Solutions', 'solution'),
    ],
  ),
  CourseSection(
    key: 'result',
    label: 'Result',
    folderName: '7 Result',
    icon: Icons.grading_outlined,
    hint: 'Upload the result sheet (Excel/PDF).',
  ),
  CourseSection(
    key: 'attendance',
    label: 'Attendance',
    folderName: '8 Attendance',
    icon: Icons.fact_check_outlined,
    hint: 'Upload the attendance sheet (Excel/PDF).',
  ),
  CourseSection(
    key: 'log',
    label: 'Course log',
    folderName: '9 Course log',
    icon: Icons.history_edu_outlined,
    hint: 'Upload the course log.',
  ),
];

CourseSection sectionByKey(String key) =>
    courseSections.firstWhere((s) => s.key == key, orElse: () => courseSections.first);

/// One stored file inside a course folder section/bucket.
class CourseFolderFile {
  const CourseFolderFile({
    required this.id,
    required this.courseId,
    required this.sectionKey,
    required this.bucketKey,
    required this.name,
    required this.ext,
    required this.addedAt,
    this.kind = 'file',
  });

  final String id;
  final String courseId;
  final String sectionKey;
  final String bucketKey;

  /// Display name (without extension).
  final String name;

  /// File extension without a dot, e.g. 'pdf', 'docx', 'xlsx'.
  final String ext;
  final DateTime addedAt;

  /// 'scan' | 'upload' | 'generated' | 'file' — drives the icon only.
  final String kind;

  String get fileName => '$name.$ext';

  CourseFolderFile copyWith({String? name}) => CourseFolderFile(
    id: id,
    courseId: courseId,
    sectionKey: sectionKey,
    bucketKey: bucketKey,
    name: name ?? this.name,
    ext: ext,
    addedAt: addedAt,
    kind: kind,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'courseId': courseId,
    'sectionKey': sectionKey,
    'bucketKey': bucketKey,
    'name': name,
    'ext': ext,
    'addedAt': addedAt.toIso8601String(),
    'kind': kind,
  };

  factory CourseFolderFile.fromJson(Map<dynamic, dynamic> m) => CourseFolderFile(
    id: (m['id'] ?? '').toString(),
    courseId: (m['courseId'] ?? '').toString(),
    sectionKey: (m['sectionKey'] ?? '').toString(),
    bucketKey: (m['bucketKey'] ?? 'main').toString(),
    name: (m['name'] ?? 'File').toString(),
    ext: (m['ext'] ?? 'pdf').toString(),
    addedAt:
        DateTime.tryParse((m['addedAt'] ?? '').toString()) ?? DateTime.now(),
    kind: (m['kind'] ?? 'file').toString(),
  );
}
