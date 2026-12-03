import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'assessment/assessment_models.dart';
import 'coursefolder/course_folder_defaults.dart';
import 'coursefolder/course_folder_detail_page.dart';
import 'coursefolder/course_folder_store.dart';
import 'services/admin_password.dart';
import 'services/app_repository.dart';

/// Standalone "Course Folder Application" — a separate, offline app that does
/// ONLY course-folder generation (no login, no Firebase, none of the portal's
/// wheel / cloud / tiles UI). Built with `COURSE_FOLDER_APP=1 flutter build apk
/// --release -t lib/coursefolder_app.dart`.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CourseFolderApp());
}

/// After this moment the app locks itself.
final DateTime _kLockAfter = DateTime(2026, 9, 15, 23, 59, 59);
// Unlock password = the built-in admin password from secrets.json (build with
// --dart-define-from-file=secrets.json); see services/admin_password.dart.

const Color _green = Color(0xFF047857);

class CourseFolderApp extends StatelessWidget {
  const CourseFolderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Course Folder Application',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _green,
          primary: _green,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F8F7),
        appBarTheme: const AppBarTheme(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(backgroundColor: _green),
        ),
      ),
      home: const _LockGate(),
    );
  }
}

/// Locks the whole app after [_kLockAfter]; an admin password unlocks it for
/// the session so it is never permanently bricked.
class _LockGate extends StatefulWidget {
  const _LockGate();

  @override
  State<_LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<_LockGate> {
  bool _unlocked = false;
  final _pass = TextEditingController();
  String? _error;

  bool get _expired => DateTime.now().isAfter(_kLockAfter);

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  void _tryUnlock() {
    if (isBuiltInAdminPassword(_pass.text.trim())) {
      setState(() => _unlocked = true);
    } else {
      setState(() => _error = 'Incorrect password.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_expired || _unlocked) return const CourseFolderAppHome();
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 64, color: _green),
              const SizedBox(height: 16),
              const Text(
                'Application locked',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              const Text(
                'The free APIs have been locked. Please contact the admin.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 22),
              TextField(
                controller: _pass,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Admin password',
                  errorText: _error,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _tryUnlock(),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _tryUnlock,
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Unlock'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CourseFolderAppHome extends StatefulWidget {
  const CourseFolderAppHome({super.key});

  @override
  State<CourseFolderAppHome> createState() => _CourseFolderAppHomeState();
}

class _CourseFolderAppHomeState extends State<CourseFolderAppHome> {
  final _store = CourseFolderStore();
  final _repo = AppRepository();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<AssessmentCourse> get _courses {
    final q = _search.text.trim().toLowerCase();
    final all = allDistinctCourses();
    if (q.isEmpty) return all;
    return [
      for (final c in all)
        if (c.courseName.toLowerCase().contains(q) ||
            c.courseCode.toLowerCase().contains(q) ||
            c.instructor.toLowerCase().contains(q))
          c,
    ];
  }

  Future<void> _openCourse(AssessmentCourse course) async {
    // A single-course synthetic teacher so the reused pages/generator show
    // only this course.
    final teacher = AssessmentTeacher(
      id: course.instructor.isEmpty ? course.id : course.instructor,
      name: course.instructor,
      email: '',
      password: '',
      courseIds: [course.id],
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CourseFolderDetailPage(
          course: course,
          store: _store,
          repository: _repo,
          teacher: teacher,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _generateAll() async {
    final courses = allDistinctCourses();
    final total = courses.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Generate all folders?'),
        content: Text(
          'This builds the default files (course outline, 3 quizzes, '
          'assignment, midterm, final term — each with a Word solution) for '
          'ALL $total courses, then prepares ONE combined ZIP to send.\n\n'
          'It can take several minutes and use a lot of storage. '
          'Already-made files are kept. You can stop midway.',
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

    final progress = ValueNotifier<int>(0);
    var cancel = false;
    var phase = 'Generating folders';
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (_, done, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(phase, style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: total == 0 ? null : done / total,
                ),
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
    if (cancel) {
      progress.dispose();
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Stopped — partial folders generated.')),
      );
      if (mounted) setState(() {});
      return;
    }

    phase = 'Preparing ZIP';
    progress.value = 0;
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
      navigator.pop();
      if (cancel) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Stopped — ZIP not sent.')),
        );
        return;
      }
      final mb = (await File(path).length()) / (1024 * 1024);
      messenger.showSnackBar(
        SnackBar(content: Text('ZIP ready (${mb.toStringAsFixed(0)} MB).')),
      );
      await Share.shareXFiles([
        XFile(path, mimeType: 'application/zip'),
      ], subject: 'AUST course folders');
    } catch (e) {
      progress.dispose();
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final courses = _courses;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Course Folder Application'),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
          ),
          onPressed: _generateAll,
          icon: const Icon(Icons.folder_zip_outlined),
          label: const Text('Generate all folders'),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search course, code or instructor…',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${courses.length} course(s)',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.black54,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Expanded(
            child: courses.isEmpty
                ? const Center(child: Text('No courses match your search.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: courses.length,
                    itemBuilder: (_, i) {
                      final c = courses[i];
                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        child: ListTile(
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: _green.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.folder_rounded,
                                color: _green),
                          ),
                          title: Text(
                            c.courseName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${c.courseCode}  ·  ${c.program} ${c.section}\n'
                            '${c.instructor}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _openCourse(c),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
