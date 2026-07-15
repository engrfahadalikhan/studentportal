import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../ui/student_portal_shell.dart';
import 'canscanner_store.dart';

/// CanScanner — a built-in document scanner. Tap "New scan" to open the native
/// camera scanner (automatic edge detection, perspective correction and page
/// enhancement), capture one or more pages, name the document, and it is saved
/// on the phone as a PDF you can open, share or delete. Everything stays local.
class CanScannerPage extends StatefulWidget {
  const CanScannerPage({super.key});

  @override
  State<CanScannerPage> createState() => _CanScannerPageState();
}

class _CanScannerPageState extends State<CanScannerPage> {
  final _store = CanScannerStore();
  bool _loading = true;
  bool _busy = false;
  List<ScannedDoc> _docs = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final docs = await _store.loadAll();
    if (!mounted) return;
    setState(() {
      _docs = docs;
      _loading = false;
    });
  }

  Future<void> _newScan() async {
    if (_busy) return;
    setState(() => _error = null);
    List<String>? images;
    try {
      images = await CunningDocumentScanner.getPictures(noOfPages: 100);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Scanner could not start: $e');
      return;
    }
    if (images == null || images.isEmpty) return; // user cancelled

    final name = await _askName(
      title: 'Name this scan',
      initial: 'Scan ${DateFormat('dd MMM, hh:mm a').format(DateTime.now())}',
    );
    if (name == null) return; // cancelled the name dialog

    setState(() => _busy = true);
    try {
      await _store.saveScan(name: name, imagePaths: images);
      await _reload();
      if (!mounted) return;
      _snack('Saved "$name" — ${images.length} page(s).');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not save the scan: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(ScannedDoc doc) async {
    try {
      final file = await _store.pdfFile(doc.id);
      final bytes = await file.readAsBytes();
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: doc.name,
      );
    } catch (e) {
      if (!mounted) return;
      _snack('Could not open: $e', error: true);
    }
  }

  Future<void> _share(ScannedDoc doc) async {
    try {
      final file = await _store.pdfFile(doc.id);
      await Printing.sharePdf(
        bytes: await file.readAsBytes(),
        filename: '${doc.name}.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      _snack('Could not share: $e', error: true);
    }
  }

  Future<void> _rename(ScannedDoc doc) async {
    final name = await _askName(title: 'Rename', initial: doc.name);
    if (name == null || name.trim().isEmpty) return;
    await _store.rename(doc.id, name.trim());
    await _reload();
  }

  Future<void> _delete(ScannedDoc doc) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete scan?'),
        content: Text('"${doc.name}" will be permanently removed from this '
            'phone. This cannot be undone.'),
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
    await _store.delete(doc.id);
    await _reload();
    if (mounted) _snack('Deleted "${doc.name}".');
  }

  Future<String?> _askName({
    required String title,
    required String initial,
  }) {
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
            labelText: 'Document name',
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
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? const Color(0xFFB91C1C) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = PortalColors.brandBlue;
    return Scaffold(
      backgroundColor: PortalColors.pageBackground,
      appBar: AppBar(
        title: const Text('CanScanner'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _newScan,
        backgroundColor: brand,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(Colors.white),
                ),
              )
            : const Icon(Icons.document_scanner_rounded),
        label: Text(_busy ? 'Saving…' : 'New scan'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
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
                      Icon(Icons.info_outline_rounded, color: brand, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Scan documents with the camera — edges are detected '
                          'and the page is straightened automatically. Each '
                          'scan is saved here as a PDF on this phone.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: PortalColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (_docs.isEmpty)
                  _EmptyState(brand: brand)
                else
                  for (final doc in _docs) _DocCard(
                    doc: doc,
                    brand: brand,
                    onOpen: () => _open(doc),
                    onShare: () => _share(doc),
                    onRename: () => _rename(doc),
                    onDelete: () => _delete(doc),
                  ),
              ],
            ),
    );
  }
}

class _DocCard extends StatelessWidget {
  const _DocCard({
    required this.doc,
    required this.brand,
    required this.onOpen,
    required this.onShare,
    required this.onRename,
    required this.onDelete,
  });

  final ScannedDoc doc;
  final Color brand;
  final VoidCallback onOpen;
  final VoidCallback onShare;
  final VoidCallback onRename;
  final VoidCallback onDelete;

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
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: PortalColors.softBlue,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.picture_as_pdf_rounded, color: brand),
        ),
        title: Text(
          doc.name,
          style: const TextStyle(fontWeight: FontWeight.w700),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${doc.pageCount} page(s)  ·  '
          '${DateFormat('dd MMM yyyy, hh:mm a').format(doc.createdAt)}',
          style: TextStyle(color: PortalColors.subtleText, fontSize: 12),
        ),
        onTap: onOpen,
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            switch (v) {
              case 'open':
                onOpen();
              case 'share':
                onShare();
              case 'rename':
                onRename();
              case 'delete':
                onDelete();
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
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.brand});
  final Color brand;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(Icons.document_scanner_outlined,
              size: 64, color: brand.withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          const Text(
            'No scans yet',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            'Tap "New scan" to scan your first document.',
            style: TextStyle(color: PortalColors.subtleText),
          ),
        ],
      ),
    );
  }
}
