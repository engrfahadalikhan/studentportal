import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../assessment/assessment_models.dart';
import '../services/app_repository.dart';
import '../ui/student_portal_shell.dart';
import 'course_folder_defaults.dart';
import 'course_folder_detail_page.dart';
import 'course_folder_store.dart';

/// Course Folders — one auto-created folder per course assigned to the teacher,
/// each with the standard nine sections (outline, lecture notes, quiz,
/// assignment, midterm, final term, result, attendance, course log). Fill each
/// by scanning, uploading or generating a paper, then export the whole folder
/// as a ZIP.
class CourseFoldersPage extends StatefulWidget {
  const CourseFoldersPage({
    super.key,
    required this.repository,
    required this.teacher,
  });

  final AppRepository repository;
  final AssessmentTeacher teacher;

  @override
  State<CourseFoldersPage> createState() => _CourseFoldersPageState();
}

class _CourseFoldersPageState extends State<CourseFoldersPage> {
  final _store = CourseFolderStore();
  List<AssessmentCourse> _courses = const [];
  Map<String, int> _counts = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // The teacher's assigned courses, de-duplicated by id.
    final seen = <String>{};
    final courses = [
      for (final c in widget.repository.coursesForTeacher(widget.teacher))
        if (seen.add(c.id)) c,
    ];
    final counts = <String, int>{};
    for (final c in courses) {
      counts[c.id] = await _store.countForCourse(c.id);
    }
    if (!mounted) return;
    setState(() {
      _courses = courses;
      _counts = counts;
    });
  }

  Future<void> _open(AssessmentCourse course) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CourseFolderDetailPage(
          course: course,
          store: _store,
          repository: widget.repository,
          teacher: widget.teacher,
        ),
      ),
    );
    await _load();
  }

  /// Bulk-generate the default content (outline + papers + solutions) for every
  /// course of every instructor, with a progress dialog. Idempotent.
  Future<void> _generateAll() async {
    final total = allDistinctCourses().length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Generate all folders?'),
        content: Text(
          'This builds the default files (course outline, 3 quizzes, '
          'assignment, midterm, final term — each with a Word solution) for '
          'ALL $total courses of every teacher, then prepares ONE combined '
          'ZIP to send — just like exporting a single folder.\n\n'
          'It can take several minutes, use a lot of storage, and the '
          'combined ZIP can be very large. Already-made files are kept. '
          'You can stop midway.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final progress = ValueNotifier<int>(0);
    var cancel = false;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Generating folders'),
          content: ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (_, done, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: total == 0 ? null : done / total),
                const SizedBox(height: 12),
                Text('$done of $total courses'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => cancel = true,
              child: const Text('Stop'),
            ),
          ],
        ),
      ),
    );

    await seedAllCourses(
      _store,
      onProgress: (done, _) => progress.value = done,
      cancelled: () => cancel,
    );
    progress.dispose();
    navigator.pop(); // close the progress dialog
    await _load();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          cancel
              ? 'Stopped — partial folders generated.'
              : 'All folders generated — preparing the ZIP…',
        ),
      ),
    );
    if (cancel || !mounted) return;
    await _exportAllZip();
  }

  /// Streams every course folder into ONE zip (with progress) and opens the
  /// share sheet — the same send flow as a single folder's export.
  Future<void> _exportAllZip() async {
    final courses = allDistinctCourses();
    final total = courses.length;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final progress = ValueNotifier<int>(0);
    var cancel = false;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Preparing ZIP'),
          content: ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (_, done, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: total == 0 ? null : done / total),
                const SizedBox(height: 12),
                Text('$done of $total course folders zipped'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => cancel = true,
              child: const Text('Stop'),
            ),
          ],
        ),
      ),
    );
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/All course folders.zip';
      await _store.exportAllCoursesZip(
        zipPath: path,
        courses: courses,
        onProgress: (done, _) => progress.value = done,
        cancelled: () => cancel,
      );
      progress.dispose();
      navigator.pop(); // close the zip progress dialog
      if (cancel) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Stopped — ZIP not sent.')),
        );
        return;
      }
      final sizeMb = (await File(path).length()) / (1024 * 1024);
      messenger.showSnackBar(
        SnackBar(
          content: Text('ZIP ready (${sizeMb.toStringAsFixed(0)} MB) — '
              'choose where to send it.'),
        ),
      );
      await Share.shareXFiles([
        XFile(path, mimeType: 'application/zip'),
      ], subject: 'AUST course folders (all teachers)');
    } catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    return Scaffold(
      backgroundColor: PortalColors.pageBackground,
      appBar: AppBar(title: const Text('Course Folders')),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF047857),
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: _generateAll,
          icon: const Icon(Icons.auto_awesome_motion_outlined),
          label: const Text('Generate all folders (all teachers)'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: PortalColors.softBlue,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PortalColors.cardBorder),
            ),
            child: Row(
              children: [
                Icon(Icons.folder_special_outlined, color: brand, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'A folder for every course assigned to you. Open one to '
                    'fill its sections (scan solutions, upload papers, or '
                    'generate a question paper), then export the whole folder '
                    'as a ZIP.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: PortalColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_courses.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Column(
                children: [
                  Icon(
                    Icons.folder_off_outlined,
                    size: 64,
                    color: brand.withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No courses assigned',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'No courses are assigned to ${widget.teacher.name} in the '
                    'local enrollment data.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PortalColors.subtleText),
                  ),
                ],
              ),
            )
          else
            for (final course in _courses)
              _CourseCard(
                course: course,
                count: _counts[course.id] ?? 0,
                brand: brand,
                onTap: () => _open(course),
              ),
        ],
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({
    required this.course,
    required this.count,
    required this.brand,
    required this.onTap,
  });

  final AssessmentCourse course;
  final int count;
  final Color brand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: PortalColors.softBlue,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.folder_rounded, color: brand),
        ),
        title: Text(
          course.courseName,
          style: const TextStyle(fontWeight: FontWeight.w700),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${course.courseCode}  ·  ${course.program} ${course.section}'
          '${count == 0 ? '' : '  ·  $count file(s)'}',
          style: TextStyle(color: PortalColors.subtleText, fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}
