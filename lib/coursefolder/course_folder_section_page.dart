import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../assessment/assessment_models.dart';
import '../assessment/paper_generator_screen.dart';
import '../services/app_repository.dart';
import '../ui/student_portal_shell.dart';
import 'course_folder_models.dart';
import 'course_folder_store.dart';
import 'course_outline_form_page.dart';

/// One section of a course folder (e.g. Assignment): its buckets (papers /
/// samples / solutions) with the stored files, and Scan / Upload / Generate
/// actions to add more.
class CourseFolderSectionPage extends StatefulWidget {
  const CourseFolderSectionPage({
    super.key,
    required this.course,
    required this.section,
    required this.store,
    required this.repository,
    required this.teacher,
  });

  final AssessmentCourse course;
  final CourseSection section;
  final CourseFolderStore store;
  final AppRepository repository;
  final AssessmentTeacher teacher;

  @override
  State<CourseFolderSectionPage> createState() =>
      _CourseFolderSectionPageState();
}

class _CourseFolderSectionPageState extends State<CourseFolderSectionPage> {
  bool _loading = true;
  bool _busy = false;
  List<CourseFolderFile> _files = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final files = await widget.store.filesFor(
      widget.course.id,
      widget.section.key,
    );
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  List<CourseFolderFile> _inBucket(String bucketKey) =>
      [for (final f in _files) if (f.bucketKey == bucketKey) f];

  // ---- actions -----------------------------------------------------------

  Future<void> _scan(CourseBucket bucket) async {
    if (_busy) return;
    List<String>? images;
    try {
      images = await CunningDocumentScanner.getPictures(noOfPages: 100);
    } catch (e) {
      _snack('Scanner could not start: $e', error: true);
      return;
    }
    if (images == null || images.isEmpty) return;
    final name = await _askName(
      'Name this scan',
      'Scan ${DateFormat('dd MMM, hh:mm a').format(DateTime.now())}',
    );
    if (name == null) return;
    setState(() => _busy = true);
    try {
      await widget.store.saveScan(
        courseId: widget.course.id,
        sectionKey: widget.section.key,
        bucketKey: bucket.key,
        name: name,
        imagePaths: images,
      );
      await _reload();
      _snack('Scan saved.');
    } catch (e) {
      _snack('Could not save the scan: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload(CourseBucket bucket) async {
    if (_busy) return;
    final result = await FilePicker.platform.pickFiles(withData: false);
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.first;
    final path = picked.path;
    if (path == null) {
      _snack('Could not read the selected file.', error: true);
      return;
    }
    final suggested = picked.name.contains('.')
        ? picked.name.substring(0, picked.name.lastIndexOf('.'))
        : picked.name;
    final name = await _askName('Name this file', suggested);
    if (name == null) return;
    setState(() => _busy = true);
    try {
      await widget.store.addFromPath(
        courseId: widget.course.id,
        sectionKey: widget.section.key,
        bucketKey: bucket.key,
        name: name,
        sourcePath: path,
      );
      await _reload();
      _snack('File added.');
    } catch (e) {
      _snack('Could not add the file: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _generate(CourseBucket bucket) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PaperGeneratorScreen(
          repository: widget.repository,
          teacher: widget.teacher,
          initialCourseId: widget.course.id,
          assessmentType:
              widget.section.assessmentType ?? AssessmentType.examPaper,
          onAssessmentCreated: (_) {},
          onSaveToFolder: (pdf, suggestedName) async {
            final base = suggestedName.toLowerCase().endsWith('.pdf')
                ? suggestedName.substring(0, suggestedName.length - 4)
                : suggestedName;
            await widget.store.addBytes(
              courseId: widget.course.id,
              sectionKey: widget.section.key,
              bucketKey: bucket.key,
              name: base,
              ext: 'pdf',
              bytes: pdf,
              kind: 'generated',
            );
          },
        ),
      ),
    );
    await _reload();
  }

  Future<void> _open(CourseFolderFile f) async {
    try {
      final file = await widget.store.physicalFile(f);
      if (f.ext == 'pdf') {
        final bytes = await file.readAsBytes();
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: f.name);
      } else {
        // Word/Excel/images can't render in-app — hand off to another app.
        await Share.shareXFiles([XFile(file.path)]);
      }
    } catch (e) {
      _snack('Could not open: $e', error: true);
    }
  }

  Future<void> _share(CourseFolderFile f) async {
    try {
      final file = await widget.store.physicalFile(f);
      if (f.ext == 'pdf') {
        await Printing.sharePdf(
          bytes: await file.readAsBytes(),
          filename: f.fileName,
        );
      } else {
        await Share.shareXFiles([XFile(file.path)]);
      }
    } catch (e) {
      _snack('Could not share: $e', error: true);
    }
  }

  Future<void> _rename(CourseFolderFile f) async {
    final name = await _askName('Rename', f.name);
    if (name == null || name.trim().isEmpty) return;
    await widget.store.rename(f, name.trim());
    await _reload();
  }

  Future<void> _delete(CourseFolderFile f) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete file?'),
        content: Text('"${f.fileName}" will be removed from this phone.'),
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await widget.store.delete(f);
    await _reload();
  }

  Future<String?> _askName(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? const Color(0xFFB91C1C) : null,
      ),
    );
  }

  Future<void> _addSheet(CourseBucket bucket) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.document_scanner_rounded),
              title: const Text('Scan (CamScanner)'),
              subtitle: const Text('Photograph pages → PDF'),
              onTap: () => Navigator.pop(ctx, 'scan'),
            ),
            ListTile(
              leading: const Icon(Icons.upload_file_rounded),
              title: const Text('Upload a file'),
              subtitle: const Text('PDF, Word, Excel, image…'),
              onTap: () => Navigator.pop(ctx, 'upload'),
            ),
            if (widget.section.generatable && bucket.key == 'main')
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: const Text('Generate question paper'),
                subtitle: const Text('Same header & teacher name'),
                onTap: () => Navigator.pop(ctx, 'generate'),
              ),
            if (widget.section.key == 'outline' && bucket.key == 'main')
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Generate course outline (Word)'),
                subtitle: const Text('AUST outline — auto-filled, editable'),
                onTap: () => Navigator.pop(ctx, 'outline'),
              ),
          ],
        ),
      ),
    );
    switch (action) {
      case 'scan':
        await _scan(bucket);
      case 'upload':
        await _upload(bucket);
      case 'generate':
        await _generate(bucket);
      case 'outline':
        await _generateOutline(bucket);
    }
  }

  Future<void> _generateOutline(CourseBucket bucket) async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CourseOutlineFormPage(
          course: widget.course,
          store: widget.store,
          sectionKey: widget.section.key,
          bucketKey: bucket.key,
        ),
      ),
    );
    if (done == true) {
      await _reload();
      _snack('Course outline saved.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    final section = widget.section;
    return Scaffold(
      backgroundColor: PortalColors.pageBackground,
      appBar: AppBar(title: Text(section.label)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                if (section.hint.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: PortalColors.softBlue,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: PortalColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, color: brand, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            section.hint,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: PortalColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                for (final bucket in section.buckets)
                  _BucketBlock(
                    bucket: bucket,
                    files: _inBucket(bucket.key),
                    brand: brand,
                    busy: _busy,
                    onAdd: () => _addSheet(bucket),
                    onOpen: _open,
                    onShare: _share,
                    onRename: _rename,
                    onDelete: _delete,
                  ),
              ],
            ),
    );
  }
}

class _BucketBlock extends StatelessWidget {
  const _BucketBlock({
    required this.bucket,
    required this.files,
    required this.brand,
    required this.busy,
    required this.onAdd,
    required this.onOpen,
    required this.onShare,
    required this.onRename,
    required this.onDelete,
  });

  final CourseBucket bucket;
  final List<CourseFolderFile> files;
  final Color brand;
  final bool busy;
  final VoidCallback onAdd;
  final void Function(CourseFolderFile) onOpen;
  final void Function(CourseFolderFile) onShare;
  final void Function(CourseFolderFile) onRename;
  final void Function(CourseFolderFile) onDelete;

  IconData _iconFor(CourseFolderFile f) {
    switch (f.ext) {
      case 'pdf':
        return Icons.picture_as_pdf_rounded;
      case 'xlsx':
      case 'xls':
      case 'csv':
        return Icons.table_chart_outlined;
      case 'doc':
      case 'docx':
        return Icons.article_outlined;
      case 'jpg':
      case 'jpeg':
      case 'png':
        return Icons.image_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PortalColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    bucket.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: busy ? null : onAdd,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),
          ),
          if (files.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Text(
                'Empty — tap Add to scan, upload or generate.',
                style: TextStyle(color: PortalColors.subtleText, fontSize: 12.5),
              ),
            )
          else
            for (final f in files)
              ListTile(
                dense: true,
                leading: Icon(_iconFor(f), color: brand),
                title: Text(
                  f.fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                subtitle: Text(
                  DateFormat('dd MMM yyyy, hh:mm a').format(f.addedAt),
                  style: TextStyle(
                    color: PortalColors.subtleText,
                    fontSize: 11.5,
                  ),
                ),
                onTap: () => onOpen(f),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'open':
                        onOpen(f);
                      case 'share':
                        onShare(f);
                      case 'rename':
                        onRename(f);
                      case 'delete':
                        onDelete(f);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'open', child: Text('Open')),
                    PopupMenuItem(value: 'share', child: Text('Share')),
                    PopupMenuItem(value: 'rename', child: Text('Rename')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
