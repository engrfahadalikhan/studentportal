import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/answer_sheet_repository.dart';
import '../services/cloud_sync_service.dart';
import '../ui/student_portal_shell.dart';
import 'answer_sheet_report_pdf.dart';

/// Admin module: track answer-sheet custody. Scan a csexam "program stats" /
/// hall QR in **Issue** mode when handing papers to teachers, and in **Return**
/// mode when the marked papers come back. The lists show who is holding papers
/// and who has submitted.
enum _GroupBy { teacher, program }

enum _Filter { remaining, submitted }

class AnswerSheetTrackerPage extends StatefulWidget {
  const AnswerSheetTrackerPage({super.key});

  @override
  State<AnswerSheetTrackerPage> createState() => _AnswerSheetTrackerPageState();
}

bool get _cameraSupported =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

class _AnswerSheetTrackerPageState extends State<AnswerSheetTrackerPage> {
  final _repository = AnswerSheetRepository();
  final _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  final _pasteController = TextEditingController();

  bool _isReturn = false; // false = Issue, true = Return
  _GroupBy _groupBy = _GroupBy.teacher;
  _Filter _filter = _Filter.remaining;
  bool _loading = true;
  List<PaperBatch> _batches = const [];
  String? _message;
  bool _ok = true;

  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastCode;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _scanner.dispose();
    _pasteController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _repository.open();
    await _reload();
  }

  Future<void> _reload() async {
    final batches = await _repository.loadAll();
    if (!mounted) return;
    setState(() {
      _batches = batches;
      _loading = false;
    });
  }

  Future<void> _apply(String raw) async {
    final payload = raw.trim();
    if (payload.isEmpty) return;
    try {
      final result = await _repository.recordScan(
        rawPayload: payload,
        isReturn: _isReturn,
      );
      await _reload();
      if (!mounted) return;
      setState(() {
        _ok = true;
        _message = result.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _message = error is FormatException ? error.message : error.toString();
      });
    }
  }

  /// Loads the Final_Term_26 (193-row) datesheet shipped inside the APK —
  /// no file transfer needed. Seed-only: adds missing bundles as pending and
  /// never touches bundles that already exist (returned stays returned), so
  /// tapping it again is always safe.
  Future<void> _loadBuiltin193() async {
    try {
      final raw = await rootBundle.loadString('assets/datesheet_193.json');
      final result = await _repository.seedBatches(raw);
      await _reload();
      if (!mounted) return;
      setState(() {
        _ok = true;
        _message = result.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _message = error is FormatException ? error.message : error.toString();
      });
    }
  }

  /// Imports a CSEXAM "answer_sheet_list" file (whole datesheet) — every
  /// program·subject·teacher bundle registered at once as issued/pending,
  /// including papers that were never scanned. Reuses the QR parser.
  Future<void> _importDatesheetFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'json'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    String content;
    if (file.bytes != null) {
      content = utf8.decode(file.bytes!, allowMalformed: true);
    } else if (file.path != null) {
      content = await File(file.path!).readAsString();
    } else {
      return;
    }
    try {
      final result = await _repository.recordScan(
        rawPayload: content,
        isReturn: false, // a datesheet import registers every bundle as issued
      );
      await _reload();
      if (!mounted) return;
      setState(() {
        _ok = true;
        _message = result.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _message = error is FormatException ? error.message : error.toString();
      });
    }
  }

  Future<void> _openManualEntry() async {
    final result = await showModalBottomSheet<_ManualBatchInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => _ManualEntrySheet(isReturn: _isReturn),
    );
    if (result == null) return;
    try {
      final scanResult = await _repository.recordManualBatch(
        program: result.program,
        subject: result.subject,
        faculty: result.faculty,
        hall: result.hall,
        examDate: result.examDate,
        shift: result.shift,
        count: result.count,
        isReturn: _isReturn,
      );
      await _reload();
      if (!mounted) return;
      setState(() {
        _ok = true;
        _message = scanResult.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _message = error is FormatException ? error.message : error.toString();
      });
    }
  }

  void _onDetect(BarcodeCapture capture) {
    final now = DateTime.now();
    final raw = capture.barcodes
        .map((b) => b.rawValue?.trim() ?? '')
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;
    // Allow the same QR again only after a short pause, or when the mode flips.
    if (raw == _lastCode && now.isBefore(_cooldownUntil)) return;
    _lastCode = raw;
    _cooldownUntil = now.add(const Duration(seconds: 2));
    unawaited(_apply(raw));
  }

  Future<void> _confirmClear() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all tracking?'),
        content: const Text(
          'This removes every issued/returned record from this device. The '
          'papers themselves are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final items = await _repository.clearAll();
    CloudSyncService.instance.pushDeletions(items);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final out = _batches.where((b) => !b.isReturned).toList(growable: false);
    final returned = _batches.where((b) => b.isReturned).toList(growable: false);
    final outPapers = out.fold<int>(0, (sum, b) => sum + b.count);
    final returnedPapers = returned.fold<int>(0, (sum, b) => sum + b.count);

    return Scaffold(
      backgroundColor: PortalColors.pageBackground,
      appBar: AppBar(
        title: const Text('Answer Sheets — Marking Tracker'),
        actions: [
          IconButton(
            // Exports whatever is on screen right now: the selected filter
            // (Remaining/Submitted) grouped by the selected dimension.
            tooltip: 'PDF of the current list',
            onPressed: _batches.isEmpty
                ? null
                : () => _sharePdf(_filter == _Filter.submitted),
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'Clear all',
            onPressed: _batches.isEmpty ? null : _confirmClear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                _ModeToggle(
                  isReturn: _isReturn,
                  onChanged: (value) => setState(() {
                    _isReturn = value;
                    _lastCode = null; // let the same QR be scanned in new mode
                  }),
                ),
                const SizedBox(height: 14),
                _ScannerCard(
                  controller: _scanner,
                  onDetect: _onDetect,
                  isReturn: _isReturn,
                  pasteController: _pasteController,
                  onPaste: () {
                    _apply(_pasteController.text);
                    _pasteController.clear();
                  },
                  message: _message,
                  ok: _ok,
                ),
                const SizedBox(height: 12),
                // Fallback when a QR will not scan — type the bundle by hand.
                OutlinedButton.icon(
                  onPressed: _openManualEntry,
                  icon: const Icon(Icons.keyboard_rounded, size: 18),
                  label: Text(
                    _isReturn
                        ? 'Manual entry — return a bundle'
                        : 'Manual entry — issue a bundle',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _importDatesheetFile,
                  icon: const Icon(Icons.file_open_rounded, size: 18),
                  label: const Text('Import datesheet file (all bundles)'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _loadBuiltin193,
                  icon: const Icon(Icons.inventory_2_rounded, size: 18),
                  label: const Text('Load built-in datesheet (Final Term 26)'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _StatPill(
                      label: 'Out for marking',
                      value: '${out.length}',
                      sub: '$outPapers papers',
                      color: const Color(0xFFB45309),
                      background: const Color(0xFFFEF3C7),
                    ),
                    const SizedBox(width: 10),
                    _StatPill(
                      label: 'Returned',
                      value: '${returned.length}',
                      sub: '$returnedPapers papers',
                      color: const Color(0xFF047857),
                      background: const Color(0xFFD1FAE5),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // A teacher submits their marked sheets: pick the teacher, tick
                // the subject(s) they returned. QR (Return mode) still works.
                FilledButton.icon(
                  onPressed: out.isEmpty ? null : _openTeacherSubmit,
                  icon: const Icon(Icons.how_to_reg_rounded, size: 18),
                  label: const Text('Teacher submitted answer sheets'),
                ),
                const SizedBox(height: 16),
                _GroupFilterBar(
                  groupBy: _groupBy,
                  filter: _filter,
                  remainingCount: out.length,
                  submittedCount: returned.length,
                  onGroupBy: (g) => setState(() => _groupBy = g),
                  onFilter: (f) => setState(() => _filter = f),
                ),
                const SizedBox(height: 10),
                // Two separate PDFs — each follows the By teacher / By program
                // toggle above. Remaining PDF = out-for-marking; Submitted PDF
                // = returned.
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: out.isEmpty ? null : () => _sharePdf(false),
                        icon: const Icon(Icons.picture_as_pdf_outlined,
                            size: 18),
                        label: const Text('Remaining PDF'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            returned.isEmpty ? null : () => _sharePdf(true),
                        icon: const Icon(Icons.picture_as_pdf_outlined,
                            size: 18),
                        label: const Text('Submitted PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ..._buildGroupedList(
                  _filter == _Filter.remaining ? out : returned,
                ),
              ],
            ),
    );
  }

  /// Groups the filtered batches by teacher or program, each group a card of
  /// tickable subjects. Ticking marks that bundle submitted (or back to
  /// pending) — the "checklist" entry path.
  List<Widget> _buildGroupedList(List<PaperBatch> batches) {
    if (batches.isEmpty) {
      return [
        _EmptyHint(
          _filter == _Filter.remaining
              ? 'No pending answer sheets. Scan or issue in Issue mode to hand '
                    'papers out.'
              : 'No submitted answer sheets yet.',
        ),
      ];
    }
    final groups = <String, List<PaperBatch>>{};
    for (final b in batches) {
      final key = _groupBy == _GroupBy.teacher
          ? b.teacherLabel
          : (b.program.trim().isEmpty ? 'Other' : b.program.trim());
      (groups[key] ??= <PaperBatch>[]).add(b);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [
      for (final k in keys)
        _GroupBlock(
          title: k,
          isTeacher: _groupBy == _GroupBy.teacher,
          batches: groups[k]!,
          submitted: _filter == _Filter.submitted,
          onToggle: _toggle,
          onToggleAll: (v) => _toggleGroup(k, groups[k]!, v),
        ),
    ];
  }

  /// Marks every bundle of one program/teacher submitted (or back to pending)
  /// in a single click — the "check the whole program at once" checkbox.
  Future<void> _toggleGroup(
    String groupTitle,
    List<PaperBatch> batches,
    bool submitted,
  ) async {
    if (batches.isEmpty) return;
    final what = _groupBy == _GroupBy.teacher ? 'teacher' : 'program';
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(
          'Mark all ${batches.length} bundle(s) '
          '${submitted ? 'submitted' : 'pending'}?',
        ),
        content: Text(
          'Every answer-sheet bundle in $what "$groupTitle" will be marked '
          '${submitted ? 'submitted (returned)' : 'pending (out for marking)'} '
          'at once — whether it was issued by scan or by hand.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(submitted ? 'Mark submitted' : 'Mark pending'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _repository.markReturned(
      batches.map((b) => b.id).toList(growable: false),
      submitted,
    );
    await _reload();
    if (!mounted) return;
    setState(() {
      _ok = true;
      _message = '${batches.length} bundle(s) in "$groupTitle" marked '
          '${submitted ? 'submitted' : 'pending'}.';
    });
  }

  Future<void> _openTeacherSubmit() async {
    final out = _batches.where((b) => !b.isReturned).toList(growable: false);
    final ids = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => _TeacherSubmitSheet(pending: out),
    );
    if (ids == null || ids.isEmpty) return;
    await _repository.markReturned(ids, true);
    await _reload();
    if (!mounted) return;
    setState(() {
      _ok = true;
      _message = '${ids.length} bundle(s) marked submitted.';
    });
  }

  Future<void> _toggle(PaperBatch batch) async {
    await _repository.toggleStatus(batch.id);
    await _reload();
  }

  /// Shares a PDF for ONE filter — [submitted] false = Remaining, true =
  /// Submitted — grouped exactly as the screen is currently set (By teacher /
  /// By program). So "Remaining + By teacher" ⇒ a remaining-by-teacher PDF,
  /// "Submitted + By program" ⇒ a submitted-by-program PDF, and so on.
  Future<void> _sharePdf(bool submitted) async {
    final list = _batches
        .where((b) => b.isReturned == submitted)
        .toList(growable: false);
    if (list.isEmpty) {
      setState(() {
        _ok = false;
        _message = submitted
            ? 'Nothing submitted yet — no PDF to make.'
            : 'Nothing remaining — no PDF to make.';
      });
      return;
    }
    try {
      await AnswerSheetReportPdf.shareList(
        batches: list,
        submitted: submitted,
        byTeacher: _groupBy == _GroupBy.teacher,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ok = false;
        _message = 'PDF failed: $error';
      });
    }
  }
}

/// What the manual-entry sheet returns — the same fields a scanned bundle has.
class _ManualBatchInput {
  const _ManualBatchInput({
    required this.faculty,
    required this.program,
    required this.subject,
    required this.hall,
    required this.examDate,
    required this.shift,
    required this.count,
  });

  final String faculty;
  final String program;
  final String subject;
  final String hall;
  final String examDate;
  final String shift;
  final int count;
}

/// Type a bundle by hand when the QR will not scan. Works for both Issue and
/// Return — the mode is decided by the page's current toggle.
class _ManualEntrySheet extends StatefulWidget {
  const _ManualEntrySheet({required this.isReturn});

  final bool isReturn;

  @override
  State<_ManualEntrySheet> createState() => _ManualEntrySheetState();
}

class _ManualEntrySheetState extends State<_ManualEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  final _faculty = TextEditingController();
  final _program = TextEditingController();
  final _subject = TextEditingController();
  final _hall = TextEditingController();
  final _date = TextEditingController();
  final _shift = TextEditingController();
  final _count = TextEditingController();

  @override
  void dispose() {
    _faculty.dispose();
    _program.dispose();
    _subject.dispose();
    _hall.dispose();
    _date.dispose();
    _shift.dispose();
    _count.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      _ManualBatchInput(
        faculty: _faculty.text.trim(),
        program: _program.text.trim(),
        subject: _subject.text.trim(),
        hall: _hall.text.trim(),
        examDate: _date.text.trim(),
        shift: _shift.text.trim(),
        count: int.tryParse(_count.text.trim()) ?? 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final verb = widget.isReturn ? 'Return' : 'Issue';
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, bottom + 18),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  widget.isReturn
                      ? Icons.move_to_inbox_rounded
                      : Icons.outbox_rounded,
                  color: PortalColors.brandBlue,
                ),
                const SizedBox(width: 8),
                Text(
                  'Manual entry — $verb bundle',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              widget.isReturn
                  ? 'Type the bundle the teacher is returning after marking.'
                  : 'Type the bundle you are handing to the teacher.',
              style: const TextStyle(
                color: PortalColors.subtleText,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _faculty,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Teacher / faculty',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _program,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Program',
                hintText: 'e.g. BSCS',
                prefixIcon: Icon(Icons.school_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _subject,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Subject',
                prefixIcon: Icon(Icons.menu_book_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _count,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Number of papers',
                prefixIcon: Icon(Icons.tag_rounded),
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                if (n == null || n <= 0) return 'Enter a number greater than 0';
                return null;
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _hall,
                    decoration: const InputDecoration(
                      labelText: 'Hall (optional)',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _shift,
                    decoration: const InputDecoration(
                      labelText: 'Shift (optional)',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _date,
              decoration: const InputDecoration(
                labelText: 'Exam date (optional)',
                hintText: 'e.g. 22-Jun-2026',
                prefixIcon: Icon(Icons.event_outlined),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text('$verb this bundle'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.isReturn, required this.onChanged});

  final bool isReturn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: Row(
        children: [
          _segment(
            label: 'Issue to teacher',
            icon: Icons.outbox_rounded,
            selected: !isReturn,
            onTap: () => onChanged(false),
          ),
          _segment(
            label: 'Collect / Return',
            icon: Icons.move_to_inbox_rounded,
            selected: isReturn,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }

  Widget _segment({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? PortalColors.brandBlue
                    : PortalColors.subtleText,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: selected
                        ? PortalColors.brandBlue
                        : PortalColors.subtleText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScannerCard extends StatelessWidget {
  const _ScannerCard({
    required this.controller,
    required this.onDetect,
    required this.isReturn,
    required this.pasteController,
    required this.onPaste,
    required this.message,
    required this.ok,
  });

  final MobileScannerController controller;
  final ValueChanged<BarcodeCapture> onDetect;
  final bool isReturn;
  final TextEditingController pasteController;
  final VoidCallback onPaste;
  final String? message;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final accent = isReturn
        ? const Color(0xFF047857)
        : const Color(0xFFB45309);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isReturn
                ? 'Scan the QR when a teacher RETURNS marked papers.'
                : 'Scan the QR when you ISSUE papers to a teacher.',
            style: TextStyle(fontWeight: FontWeight.w700, color: accent),
          ),
          const SizedBox(height: 12),
          if (_cameraSupported)
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 240,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(controller: controller, onDetect: onDetect),
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 170,
                          height: 170,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white, width: 3),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: pasteController,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Or paste the QR text',
              prefixIcon: Icon(Icons.keyboard_alt_outlined),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: onPaste,
            icon: Icon(isReturn ? Icons.move_to_inbox_rounded : Icons.outbox_rounded),
            label: Text(isReturn ? 'Mark returned' : 'Mark issued'),
          ),
          if (message != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ok ? const Color(0xFFD1FAE5) : const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                message!,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: ok ? const Color(0xFF047857) : const Color(0xFFB91C1C),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
    required this.background,
  });

  final String label;
  final String value;
  final String sub;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(
              sub,
              style: TextStyle(fontSize: 11, color: color.withValues(alpha: 0.8)),
            ),
          ],
        ),
      ),
    );
  }
}


/// Group-by (teacher/program) + filter (remaining/submitted) controls.
class _GroupFilterBar extends StatelessWidget {
  const _GroupFilterBar({
    required this.groupBy,
    required this.filter,
    required this.remainingCount,
    required this.submittedCount,
    required this.onGroupBy,
    required this.onFilter,
  });

  final _GroupBy groupBy;
  final _Filter filter;
  final int remainingCount;
  final int submittedCount;
  final ValueChanged<_GroupBy> onGroupBy;
  final ValueChanged<_Filter> onFilter;

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    Widget chip(String label, bool selected, VoidCallback onTap) {
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: brand.withValues(alpha: 0.16),
        backgroundColor: Colors.white,
        labelStyle: TextStyle(
          color: selected ? brand : PortalColors.subtleText,
          fontWeight: FontWeight.w700,
        ),
        side: BorderSide(color: selected ? brand : PortalColors.cardBorder),
      );
    }

    Widget label(String text) => Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: PortalColors.subtleText,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label('GROUP BY'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            chip('By teacher', groupBy == _GroupBy.teacher,
                () => onGroupBy(_GroupBy.teacher)),
            chip('By program', groupBy == _GroupBy.program,
                () => onGroupBy(_GroupBy.program)),
          ],
        ),
        const SizedBox(height: 12),
        label('SHOW'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            chip('Remaining ($remainingCount)', filter == _Filter.remaining,
                () => onFilter(_Filter.remaining)),
            chip('Submitted ($submittedCount)', filter == _Filter.submitted,
                () => onFilter(_Filter.submitted)),
          ],
        ),
      ],
    );
  }
}

/// A teacher/program card with its subjects as tickable rows (checklist entry).
class _GroupBlock extends StatelessWidget {
  const _GroupBlock({
    required this.title,
    required this.isTeacher,
    required this.batches,
    required this.submitted,
    required this.onToggle,
    required this.onToggleAll,
  });

  final String title;
  final bool isTeacher;
  final List<PaperBatch> batches;
  final bool submitted;
  final ValueChanged<PaperBatch> onToggle;
  final ValueChanged<bool> onToggleAll;

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    final papers = batches.fold<int>(0, (sum, b) => sum + b.count);
    // Collapsed header shows only who + which programs — no hall/subject
    // details until the tile is expanded.
    final summary = <String>{
      for (final b in batches)
        if (isTeacher)
          (b.program.trim().isEmpty ? 'Other' : b.program.trim())
        else
          b.teacherLabel,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: Theme(
        // Hide ExpansionTile's own top/bottom dividers.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.only(left: 4, right: 12),
          childrenPadding: EdgeInsets.zero,
          leading: Tooltip(
            message: submitted
                ? 'Mark whole ${isTeacher ? 'teacher' : 'program'} pending'
                : 'Mark whole ${isTeacher ? 'teacher' : 'program'} submitted',
            child: Checkbox(
              value: submitted,
              activeColor: brand,
              onChanged: (v) => onToggleAll(v ?? !submitted),
            ),
          ),
          title: Row(
            children: [
              Icon(isTeacher ? Icons.person_rounded : Icons.folder_rounded,
                  size: 18, color: brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${batches.length} subject(s) · $papers papers\n'
              '${summary.join(' · ')}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: PortalColors.subtleText, fontSize: 12),
            ),
          ),
          children: [
            const Divider(height: 1),
            for (final b in batches)
              CheckboxListTile(
                value: b.isReturned,
                onChanged: (_) => onToggle(b),
                dense: true,
                activeColor: brand,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  b.subject.trim().isEmpty ? '(subject not set)' : b.subject,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  [
                    isTeacher ? b.program : b.teacherLabel,
                    '${b.count} papers',
                    if (b.hall.trim().isNotEmpty) b.hall,
                  ].where((e) => e.trim().isNotEmpty).join(' · '),
                  style:
                      TextStyle(color: PortalColors.subtleText, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Teacher-submit sheet: pick a teacher (from pending bundles), tick the
/// subject(s) they returned, confirm. Returns the selected bundle ids.
class _TeacherSubmitSheet extends StatefulWidget {
  const _TeacherSubmitSheet({required this.pending});
  final List<PaperBatch> pending;

  @override
  State<_TeacherSubmitSheet> createState() => _TeacherSubmitSheetState();
}

class _TeacherSubmitSheetState extends State<_TeacherSubmitSheet> {
  String? _teacher;
  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    final teachers = <String>{for (final b in widget.pending) b.teacherLabel}
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final theirs = _teacher == null
        ? const <PaperBatch>[]
        : widget.pending
            .where((b) => b.teacherLabel == _teacher)
            .toList(growable: false);
    final allSelected = theirs.isNotEmpty && _selected.length == theirs.length;

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.how_to_reg_rounded, color: brand),
              const SizedBox(width: 8),
              const Text('Teacher submitted sheets',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          Text(
            'Pick the teacher, then tick the subject(s) they handed back.',
            style: TextStyle(color: PortalColors.subtleText, fontSize: 13),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _teacher,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Teacher',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final t in teachers)
                DropdownMenuItem(
                    value: t,
                    child: Text(t, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              _teacher = v;
              _selected.clear();
            }),
          ),
          if (_teacher != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Text('Subjects (${theirs.length})',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() {
                    if (allSelected) {
                      _selected.clear();
                    } else {
                      _selected
                        ..clear()
                        ..addAll(theirs.map((b) => b.id));
                    }
                  }),
                  child: Text(allSelected ? 'Clear' : 'Select all'),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final b in theirs)
                      CheckboxListTile(
                        value: _selected.contains(b.id),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _selected.add(b.id);
                          } else {
                            _selected.remove(b.id);
                          }
                        }),
                        dense: true,
                        activeColor: brand,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(b.subject.trim().isEmpty
                            ? '(subject not set)'
                            : b.subject),
                        subtitle: Text(
                          '${b.program} · ${b.count} papers',
                          style: TextStyle(
                              color: PortalColors.subtleText, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _selected.isEmpty
                    ? null
                    : () => Navigator.pop(context, _selected.toList()),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text('Mark ${_selected.length} submitted'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: Text(
        text,
        style: const TextStyle(color: PortalColors.subtleText, fontSize: 12.5),
      ),
    );
  }
}
