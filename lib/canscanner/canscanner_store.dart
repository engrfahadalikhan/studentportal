import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// One saved scan: a multi-page PDF assembled from the document-scanner
/// images. The PDF lives at `<canscanner-dir>/<id>.pdf`; this record is the
/// index entry (name, when, how many pages).
class ScannedDoc {
  const ScannedDoc({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.pageCount,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final int pageCount;

  ScannedDoc copyWith({String? name}) => ScannedDoc(
        id: id,
        name: name ?? this.name,
        createdAt: createdAt,
        pageCount: pageCount,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'pageCount': pageCount,
      };

  factory ScannedDoc.fromJson(Map<dynamic, dynamic> m) => ScannedDoc(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? 'Scan').toString(),
        createdAt:
            DateTime.tryParse((m['createdAt'] ?? '').toString()) ??
                DateTime.now(),
        pageCount: int.tryParse('${m['pageCount'] ?? 1}') ?? 1,
      );
}

/// Local, on-device store for CanScanner. Nothing leaves the phone unless the
/// user shares a PDF — scanned documents can be large and personal, so they
/// are deliberately NOT cloud-synced.
class CanScannerStore {
  static const _indexName = 'canscanner_index.json';

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/canscanner');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _indexFile() async => File('${(await _dir()).path}/$_indexName');

  /// The PDF file for a saved scan (may not exist yet for a new id).
  Future<File> pdfFile(String id) async =>
      File('${(await _dir()).path}/$id.pdf');

  /// All saved scans, newest first.
  Future<List<ScannedDoc>> loadAll() async {
    final file = await _indexFile();
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      final list = (decoded is Map ? decoded['docs'] : decoded) as List? ?? [];
      final docs = [
        for (final m in list)
          if (m is Map) ScannedDoc.fromJson(m),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return docs;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeIndex(List<ScannedDoc> docs) async {
    final file = await _indexFile();
    await file.writeAsString(
      jsonEncode({'v': 1, 'docs': [for (final d in docs) d.toJson()]}),
    );
  }

  /// Assembles the scanner images into an A4 PDF, writes it, and adds the
  /// index entry. Returns the saved record.
  Future<ScannedDoc> saveScan({
    required String name,
    required List<String> imagePaths,
  }) async {
    if (imagePaths.isEmpty) {
      throw const FormatException('No pages to save.');
    }
    final id = 'scan_${DateTime.now().millisecondsSinceEpoch}';
    final bytes = await _buildPdf(imagePaths);
    final pdf = await pdfFile(id);
    await pdf.writeAsBytes(bytes, flush: true);

    final doc = ScannedDoc(
      id: id,
      name: name.trim().isEmpty ? 'Scan' : name.trim(),
      createdAt: DateTime.now(),
      pageCount: imagePaths.length,
    );
    final all = await loadAll();
    await _writeIndex([doc, ...all]);
    return doc;
  }

  /// Renames a saved scan (the PDF file keeps its id-based name; only the
  /// display label changes, and the share filename follows it).
  Future<void> rename(String id, String name) async {
    final all = await loadAll();
    final updated = [
      for (final d in all)
        if (d.id == id) d.copyWith(name: name) else d,
    ];
    await _writeIndex(updated);
  }

  /// Deletes the PDF and its index entry.
  Future<void> delete(String id) async {
    final pdf = await pdfFile(id);
    if (await pdf.exists()) {
      await pdf.delete();
    }
    final all = await loadAll();
    await _writeIndex([for (final d in all) if (d.id != id) d]);
  }

  /// One A4 page per scanned image, whole image shown (BoxFit.contain), no
  /// margins — the scanner has already cropped and enhanced each page.
  Future<Uint8List> _buildPdf(List<String> imagePaths) =>
      buildScanPdf(imagePaths);
}

/// Assembles document-scanner images into an A4 PDF (one page per image,
/// BoxFit.contain, no margins). Shared by CanScanner and the Course Folders
/// module so a scan can be saved into either place.
Future<Uint8List> buildScanPdf(List<String> imagePaths) async {
  final doc = pw.Document();
  for (final path in imagePaths) {
    final file = File(path);
    if (!await file.exists()) continue;
    final image = pw.MemoryImage(await file.readAsBytes());
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (ctx) => pw.Center(
          child: pw.Image(image, fit: pw.BoxFit.contain),
        ),
      ),
    );
  }
  return doc.save();
}
