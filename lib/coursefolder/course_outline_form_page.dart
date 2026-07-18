import 'package:flutter/material.dart';

import '../assessment/assessment_models.dart';
import '../ui/student_portal_shell.dart';
import 'course_outline_docx.dart';
import 'course_folder_store.dart';

/// Collects the runtime inputs for a course-outline Word document (session,
/// effective-from, optional intro / outlines / resources / week topics) — the
/// rest is auto-fetched from the course — then generates the `.docx` and saves
/// it into the course folder's outline section.
class CourseOutlineFormPage extends StatefulWidget {
  const CourseOutlineFormPage({
    super.key,
    required this.course,
    required this.store,
    required this.sectionKey,
    required this.bucketKey,
  });

  final AssessmentCourse course;
  final CourseFolderStore store;
  final String sectionKey;
  final String bucketKey;

  @override
  State<CourseOutlineFormPage> createState() => _CourseOutlineFormPageState();
}

class _CourseOutlineFormPageState extends State<CourseOutlineFormPage> {
  late final TextEditingController _session;
  final _effective = TextEditingController();
  final _duration = TextEditingController(text: '16');
  final _weekly = TextEditingController(text: '2 Lectures (90 Minutes each)');
  final _intro = TextEditingController();
  final _outlines = TextEditingController();
  final _resources = TextEditingController();
  final _weekTopics = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _session = TextEditingController(text: widget.course.session);
  }

  @override
  void dispose() {
    _session.dispose();
    _effective.dispose();
    _duration.dispose();
    _weekly.dispose();
    _intro.dispose();
    _outlines.dispose();
    _resources.dispose();
    _weekTopics.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final weeks = int.tryParse(_duration.text.trim()) ?? 16;
      // One line per lecture (in order); keep internal blanks so positions map,
      // drop only trailing empty lines.
      final lines = _weekTopics.text.replaceAll('\r\n', '\n').split('\n');
      while (lines.isNotEmpty && lines.last.trim().isEmpty) {
        lines.removeLast();
      }
      final topics = [for (final l in lines) l.trim()];
      final bytes = await buildCourseOutlineDocx(
        course: widget.course,
        session: _session.text.trim(),
        effectiveFrom: _effective.text.trim(),
        durationWeeks: weeks < 1 ? 16 : weeks,
        weeklyPattern: _weekly.text.trim(),
        courseIntro: _intro.text.trim(),
        courseOutlines: _outlines.text.trim(),
        textResources: _resources.text.trim(),
        weekTopics: topics,
      );
      await widget.store.addBytes(
        courseId: widget.course.id,
        sectionKey: widget.sectionKey,
        bucketKey: widget.bucketKey,
        name: '${widget.course.courseCode} Course Outline',
        ext: 'docx',
        bytes: bytes,
        kind: 'generated',
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not generate: $e'),
            backgroundColor: const Color(0xFFB91C1C),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    final brand = PortalColors.brandBlue;
    return Scaffold(
      backgroundColor: PortalColors.pageBackground,
      appBar: AppBar(title: const Text('Course outline (Word)')),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome_outlined, color: brand, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Auto-filled from the course',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _kv('Course', '${c.courseName} (${c.courseCode})'),
                _kv('Credit hours', '${c.credits} (${c.credits}-0)'),
                _kv('Instructor / Designed by', c.instructor),
                _kv('Department', 'Department of Computer Science'),
                const SizedBox(height: 4),
                Text(
                  'Anything you leave blank stays blank in the Word file — '
                  'fill it in later in Word.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: PortalColors.subtleText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _field(_session, 'Session', hint: 'e.g. SP26'),
          _field(_effective, 'Effective from', hint: 'e.g. 2nd March, 2026'),
          _field(
            _duration,
            'Course duration (weeks)',
            keyboard: TextInputType.number,
          ),
          _field(_weekly, 'Weekly tuition pattern'),
          _field(_intro, 'Course introduction', lines: 4, optional: true),
          _field(_outlines, 'Course outlines', lines: 4, optional: true),
          _field(
            _resources,
            'Text and other resources',
            lines: 4,
            optional: true,
          ),
          _field(
            _weekTopics,
            'Week-wise topics (one lecture per line)',
            lines: 6,
            optional: true,
            hint: 'Line 1 → Week 1 Lecture 1, line 2 → Lecture 2, …',
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _generate,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(Colors.white),
                      ),
                    )
                  : const Icon(Icons.description_rounded),
              label: Text(_busy ? 'Generating…' : 'Generate & save to folder'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$k: ',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
          TextSpan(text: v, style: const TextStyle(fontSize: 12.5)),
        ],
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String label, {
    int lines = 1,
    bool optional = false,
    String? hint,
    TextInputType? keyboard,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        maxLines: lines,
        keyboardType: keyboard ??
            (lines > 1 ? TextInputType.multiline : TextInputType.text),
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: optional ? '$label (optional)' : label,
          hintText: hint,
          alignLabelWithHint: true,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
