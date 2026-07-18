import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../assessment/assessment_models.dart';
import '../services/app_repository.dart';
import '../ui/student_portal_shell.dart';
import 'course_folder_defaults.dart';
import 'course_folder_models.dart';
import 'course_folder_section_page.dart';
import 'course_folder_store.dart';

/// The nine sections of one course folder, plus an "Export as ZIP" action that
/// hands the teacher the full folder tree to share/save.
class CourseFolderDetailPage extends StatefulWidget {
  const CourseFolderDetailPage({
    super.key,
    required this.course,
    required this.store,
    required this.repository,
    required this.teacher,
  });

  final AssessmentCourse course;
  final CourseFolderStore store;
  final AppRepository repository;
  final AssessmentTeacher teacher;

  @override
  State<CourseFolderDetailPage> createState() => _CourseFolderDetailPageState();
}

class _CourseFolderDetailPageState extends State<CourseFolderDetailPage> {
  Map<String, int> _counts = const {};
  bool _exporting = false;
  bool _seeding = false;

  @override
  void initState() {
    super.initState();
    _seedThenReload();
  }

  /// Every open tops up the course's defaults (outline + the 3 quizzes /
  /// assignment / midterm / final papers + Word solutions). Idempotent — only
  /// missing items are created, so a course that already has some files (e.g.
  /// a scanned sample) still receives the rest of its defaults.
  Future<void> _seedThenReload() async {
    final count = await widget.store.countForCourse(widget.course.id);
    // Spinner only when the folder is empty (first build takes a moment);
    // top-ups on later opens are quick and run quietly.
    if (count == 0 && mounted) setState(() => _seeding = true);
    try {
      await seedCourseDefaults(widget.store, widget.course);
    } catch (_) {}
    if (mounted) setState(() => _seeding = false);
    await _reload();
  }

  Future<void> _reload() async {
    final files = await widget.store.filesForCourse(widget.course.id);
    final counts = <String, int>{};
    for (final f in files) {
      counts[f.sectionKey] = (counts[f.sectionKey] ?? 0) + 1;
    }
    if (!mounted) return;
    setState(() => _counts = counts);
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Zipping the course folder…')),
    );
    try {
      final bytes = await widget.store.exportCourseZip(widget.course);
      final dir = await getTemporaryDirectory();
      final safe = '${widget.course.courseCode} ${widget.course.courseName}'
          .replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ')
          .trim();
      final path = '${dir.path}/$safe.zip';
      await File(path).writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await Share.shareXFiles([
        XFile(path, mimeType: 'application/zip'),
      ], subject: '${widget.course.courseName} course folder');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: const Color(0xFFB91C1C),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _openSection(CourseSection section) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CourseFolderSectionPage(
          course: widget.course,
          section: section,
          store: widget.store,
          repository: widget.repository,
          teacher: widget.teacher,
        ),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    final c = widget.course;
    return Scaffold(
      backgroundColor: PortalColors.pageBackground,
      appBar: AppBar(
        title: const Text('Course folder'),
        actions: [
          IconButton(
            tooltip: 'Export as ZIP',
            onPressed: _exporting ? null : _export,
            icon: _exporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: brand,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.courseName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${c.courseCode}  ·  ${c.program} ${c.section}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_seeding)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: PortalColors.softBlue,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Preparing default files (outline, quizzes, solutions)…',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: PortalColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (final section in courseSections)
            _SectionTile(
              section: section,
              count: _counts[section.key] ?? 0,
              brand: brand,
              onTap: () => _openSection(section),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _exporting ? null : _export,
            icon: const Icon(Icons.folder_zip_outlined),
            label: const Text('Export whole folder as ZIP'),
          ),
        ],
      ),
    );
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.section,
    required this.count,
    required this.brand,
    required this.onTap,
  });

  final CourseSection section;
  final int count;
  final Color brand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: ListTile(
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: PortalColors.softBlue,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(section.icon, color: brand),
        ),
        title: Text(
          section.label,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          count == 0 ? 'Empty' : '$count file(s)',
          style: TextStyle(color: PortalColors.subtleText, fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}
