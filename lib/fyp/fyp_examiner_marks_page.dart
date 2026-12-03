import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import 'fyp_examiner_marks.dart';
import 'fyp_examiner_marks_pdf.dart';
import 'fyp_group_models.dart';
import 'fyp_models.dart';
import 'fyp_repository.dart';

/// Fast, list-style marks entry for an examiner: every sub-group and its
/// students on one screen, one marks box each, set the max once, save, and
/// generate a signed marks-sheet PDF.
class FypExaminerMarksPage extends StatefulWidget {
  const FypExaminerMarksPage({
    super.key,
    required this.examinerName,
    required this.repo,
  });

  final String examinerName;
  final FypRepository repo;

  @override
  State<FypExaminerMarksPage> createState() => _FypExaminerMarksPageState();
}

class _FypExaminerMarksPageState extends State<FypExaminerMarksPage> {
  late final List<FypGroup> _groups;
  final Map<String, TextEditingController> _obtained = {};
  late final TextEditingController _max;
  bool _busy = false;

  String _key(String groupId, String roll) =>
      '$groupId|${roll.trim().toLowerCase()}';

  @override
  void initState() {
    super.initState();
    _groups = widget.repo.groupsWhereExaminer(widget.examinerName);
    final examinerKey = widget.examinerName.trim().toLowerCase();
    var maxSeen = 100;
    for (final group in _groups) {
      final saved = widget.repo.examinerMarksFor(widget.examinerName, group.id);
      // The group's Total (final /100) entered on the Examination cards:
      // every member gets the same marks here, so nothing is typed twice.
      FypEvaluation? total;
      for (final e in widget.repo.evaluationsForGroup(group.id)) {
        if (e.kind != FypEvaluationKind.total) continue;
        if (e.examinerName.trim().toLowerCase() != examinerKey) continue;
        if (total == null || e.submittedAt.isAfter(total.submittedAt)) {
          total = e;
        }
      }
      for (final member in group.members) {
        final roll = member.rollNo.trim().toLowerCase();
        FypExaminerMark? existing;
        for (final m in saved) {
          if (m.rollNo.trim().toLowerCase() == roll) {
            existing = m;
            break;
          }
        }
        // Whichever was entered last wins: an inline Total newer than the
        // per-member mark prefills over it, and vice versa.
        final useTotal =
            total != null &&
            (existing == null || total.submittedAt.isAfter(existing.updatedAt));
        if (existing != null && !useTotal) maxSeen = existing.maxMarks;
        _obtained[_key(group.id, member.rollNo)] = TextEditingController(
          text: useTotal
              ? '${total.marksObtained}'
              : (existing == null ? '' : '${existing.obtained}'),
        );
      }
    }
    _max = TextEditingController(text: '$maxSeen');
  }

  @override
  void dispose() {
    for (final c in _obtained.values) {
      c.dispose();
    }
    _max.dispose();
    super.dispose();
  }

  List<FypExaminerMark> _collect() {
    final max = int.tryParse(_max.text.trim()) ?? 100;
    final now = DateTime.now();
    final out = <FypExaminerMark>[];
    for (final group in _groups) {
      for (final member in group.members) {
        final text = _obtained[_key(group.id, member.rollNo)]?.text.trim() ?? '';
        if (text.isEmpty) continue;
        final obt = (int.tryParse(text) ?? 0).clamp(0, max);
        out.add(FypExaminerMark(
          groupId: group.id,
          examinerName: widget.examinerName,
          rollNo: member.rollNo,
          memberName: member.name,
          obtained: obt,
          maxMarks: max,
          updatedAt: now,
        ));
      }
    }
    return out;
  }

  void _save() {
    final marks = _collect();
    widget.repo.saveExaminerMarks(marks);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved ${marks.length} mark(s).'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _generatePdf() async {
    setState(() => _busy = true);
    try {
      final marks = _collect();
      widget.repo.saveExaminerMarks(marks);
      final bytes = await buildFypExaminerMarksPdf(
        examinerName: widget.examinerName,
        groups: _groups,
        marks: marks,
      );
      final safeName =
          widget.examinerName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      await Printing.sharePdf(bytes: bytes, filename: 'FYP_Marks_$safeName.pdf');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Enter FYP Marks')),
      body: _groups.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'You are not on any examiner panel yet. The FYP coordinator '
                  'assigns examiners from the Groups workspace.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Row(
                  children: [
                    Icon(Icons.grade_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Enter each student\'s marks, then Save or make a PDF.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _max,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Out of',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Total marks entered on the Examination cards are pre-filled '
                  'for every member — edit only where needed. Empty boxes stay '
                  'blank in the PDF.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                for (final group in _groups) _groupCard(group, scheme),
              ],
            ),
      bottomNavigationBar: _groups.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _save,
                      icon: const Icon(Icons.save_outlined, size: 18),
                      label: const Text('Save marks'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _generatePdf,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('Save + PDF'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _groupCard(FypGroup group, ColorScheme scheme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.title.trim().isEmpty ? group.id : group.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                Text(
                  group.program.label,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (group.members.isEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('No members in this group.'),
            )
          else
            for (final member in group.members)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            member.name.trim().isEmpty
                                ? '(name not set)'
                                : member.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            member.rollNo,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _obtained[_key(group.id, member.rollNo)],
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(
                          hintText: 'Marks',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
