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
  final _lecturesPerWeek = TextEditingController(text: '2');
  final _weekly = TextEditingController(text: '2 Lectures (90 Minutes each)');
  final _intro = TextEditingController();
  final _outlines = TextEditingController();
  final _resources = TextEditingController();
  // One controller per lecture (weeks × lectures-per-week), in order.
  final List<TextEditingController> _lectureCtrls = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _session = TextEditingController(text: widget.course.session);
    _syncLectureControllers();
  }

  @override
  void dispose() {
    _session.dispose();
    _effective.dispose();
    _duration.dispose();
    _lecturesPerWeek.dispose();
    _weekly.dispose();
    _intro.dispose();
    _outlines.dispose();
    _resources.dispose();
    for (final c in _lectureCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  int get _weeks => int.tryParse(_duration.text.trim()) ?? 0;
  int get _lpw => int.tryParse(_lecturesPerWeek.text.trim()) ?? 0;

  /// Resizes the per-lecture controllers to weeks × lectures-per-week,
  /// keeping any text already typed.
  void _syncLectureControllers() {
    final target = (_weeks < 0 ? 0 : _weeks) * (_lpw < 0 ? 0 : _lpw);
    final capped = target > 300 ? 300 : target; // safety cap
    while (_lectureCtrls.length < capped) {
      _lectureCtrls.add(TextEditingController());
    }
    while (_lectureCtrls.length > capped) {
      _lectureCtrls.removeLast().dispose();
    }
  }

  Future<void> _generate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final weeks = _weeks < 1 ? 16 : _weeks;
      final lpw = _lpw < 1 ? 2 : _lpw;
      final topics = [for (final c in _lectureCtrls) c.text.trim()];
      final bytes = await buildCourseOutlineDocx(
        course: widget.course,
        session: _session.text.trim(),
        effectiveFrom: _effective.text.trim(),
        durationWeeks: weeks,
        lecturesPerWeek: lpw,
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
          _field(_weekly, 'Weekly tuition pattern'),
          _field(_intro, 'Course introduction', lines: 4, optional: true),
          _field(_outlines, 'Course outlines', lines: 4, optional: true),
          _field(
            _resources,
            'Text and other resources',
            lines: 4,
            optional: true,
          ),
          _weekPlanSection(),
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

  Widget _weekPlanSection() {
    final weeks = _weeks;
    final lpw = _lpw;
    final showRows = weeks > 0 && lpw > 0 && weeks * lpw <= 300;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Week-wise plan',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            'Enter total weeks and lectures per week, then fill each lecture’s '
            'topic (optional — blanks stay blank to fill in Word).',
            style: TextStyle(fontSize: 11.5, color: PortalColors.subtleText),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _field(
                  _duration,
                  'Total weeks',
                  keyboard: TextInputType.number,
                  bottom: 0,
                  onChanged: (_) => setState(_syncLectureControllers),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _field(
                  _lecturesPerWeek,
                  'Lectures / week',
                  keyboard: TextInputType.number,
                  bottom: 0,
                  onChanged: (_) => setState(_syncLectureControllers),
                ),
              ),
            ],
          ),
          if (!showRows) ...[
            const SizedBox(height: 10),
            Text(
              'Enter a valid number of weeks and lectures per week to list the '
              'lectures.',
              style: TextStyle(fontSize: 12, color: PortalColors.subtleText),
            ),
          ] else
            for (var w = 1; w <= weeks; w++) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(
                  'Week $w',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: PortalColors.brandBlue,
                  ),
                ),
              ),
              for (var l = 1; l <= lpw; l++)
                if ((w - 1) * lpw + (l - 1) < _lectureCtrls.length)
                  _field(
                    _lectureCtrls[(w - 1) * lpw + (l - 1)],
                    'Lecture ${(w - 1) * lpw + l}',
                    lines: 2,
                    optional: true,
                    bottom: 8,
                  ),
            ],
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
    double bottom = 12,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: TextField(
        controller: c,
        maxLines: lines,
        onChanged: onChanged,
        keyboardType: keyboard ??
            (lines > 1 ? TextInputType.multiline : TextInputType.text),
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: optional ? '$label (optional)' : label,
          hintText: hint,
          isDense: true,
          alignLabelWithHint: true,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
