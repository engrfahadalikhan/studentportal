import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path_provider/path_provider.dart';

import '../assessment/assessment_models.dart';
import '../canscanner/canscanner_store.dart';
import 'course_folder_models.dart';

/// Local, on-device store for the Course Folders module. Each teacher's course
/// folders live under `app-documents/coursefolders/<courseId>/<section>/…`;
/// an index maps every course id to its file records. Local-only (files can be
/// large and personal), exported to the teacher as a ZIP with the real folder
/// tree that mirrors the model course folder.
class CourseFolderStore {
  static const _indexName = 'index.json';

  Future<Directory> _root() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/coursefolders');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _indexFile() async => File('${(await _root()).path}/$_indexName');

  // -------- persisted questions (for editable papers) ----------------------
  static const _questionsName = 'questions.json';
  Future<File> _questionsFile() async =>
      File('${(await _root()).path}/$_questionsName');

  String _qKey(String courseId, String sectionKey, String item) =>
      '$courseId|$sectionKey|${item.trim().toLowerCase()}';

  Future<Map<String, dynamic>> _loadQuestionsMap() async {
    final file = await _questionsFile();
    if (!await file.exists()) return {};
    try {
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }

  /// The saved question list (as JSON maps) for a paper item, or empty.
  Future<List<dynamic>> loadQuestions(
    String courseId,
    String sectionKey,
    String item,
  ) async {
    final map = await _loadQuestionsMap();
    final v = map[_qKey(courseId, sectionKey, item)];
    return v is List ? v : const [];
  }

  Future<void> saveQuestions(
    String courseId,
    String sectionKey,
    String item,
    List<dynamic> questionsJson,
  ) async {
    final map = await _loadQuestionsMap();
    map[_qKey(courseId, sectionKey, item)] = questionsJson;
    await (await _questionsFile()).writeAsString(jsonEncode(map));
  }

  Map<String, List<CourseFolderFile>>? _cache;

  Future<Map<String, List<CourseFolderFile>>> _load() async {
    if (_cache != null) return _cache!;
    final file = await _indexFile();
    final out = <String, List<CourseFolderFile>>{};
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        final files = (decoded is Map ? decoded['files'] : null) as Map? ?? {};
        files.forEach((courseId, list) {
          if (list is List) {
            out['$courseId'] = [
              for (final m in list)
                if (m is Map) CourseFolderFile.fromJson(m),
            ];
          }
        });
      } catch (_) {
        // Corrupt index → start clean rather than crash.
      }
    }
    _cache = out;
    return out;
  }

  Future<void> _save(Map<String, List<CourseFolderFile>> data) async {
    _cache = data;
    final file = await _indexFile();
    await file.writeAsString(
      jsonEncode({
        'v': 1,
        'files': {
          for (final e in data.entries)
            e.key: [for (final f in e.value) f.toJson()],
        },
      }),
    );
  }

  /// Physical file on disk for a stored record.
  Future<File> physicalFile(CourseFolderFile f) async {
    final root = (await _root()).path;
    return File('$root/${f.courseId}/${f.id}.${f.ext}');
  }

  /// All files a course has, across sections.
  Future<List<CourseFolderFile>> filesForCourse(String courseId) async {
    final data = await _load();
    return List.of(data[courseId] ?? const []);
  }

  /// Files in one section (optionally one bucket), newest first.
  Future<List<CourseFolderFile>> filesFor(
    String courseId,
    String sectionKey, {
    String? bucketKey,
  }) async {
    final data = await _load();
    return [
      for (final f in data[courseId] ?? const [])
        if (f.sectionKey == sectionKey &&
            (bucketKey == null || f.bucketKey == bucketKey))
          f,
    ]..sort((a, b) => b.addedAt.compareTo(a.addedAt));
  }

  Future<int> countForCourse(String courseId) async =>
      (await filesForCourse(courseId)).length;

  Future<CourseFolderFile> _add({
    required String courseId,
    required String sectionKey,
    required String bucketKey,
    required String name,
    required String ext,
    required String kind,
    required Uint8List bytes,
  }) async {
    final id = 'cf_${DateTime.now().millisecondsSinceEpoch}';
    final root = (await _root()).path;
    final courseDir = Directory('$root/$courseId');
    if (!await courseDir.exists()) await courseDir.create(recursive: true);
    await File('${courseDir.path}/$id.$ext').writeAsBytes(bytes, flush: true);

    final record = CourseFolderFile(
      id: id,
      courseId: courseId,
      sectionKey: sectionKey,
      bucketKey: bucketKey,
      name: name.trim().isEmpty ? 'File' : name.trim(),
      ext: ext.toLowerCase(),
      addedAt: DateTime.now(),
      kind: kind,
    );
    final data = await _load();
    data[courseId] = [record, ...(data[courseId] ?? const [])];
    await _save(data);
    return record;
  }

  Future<CourseFolderFile> addBytes({
    required String courseId,
    required String sectionKey,
    required String bucketKey,
    required String name,
    required String ext,
    required Uint8List bytes,
    String kind = 'file',
  }) => _add(
    courseId: courseId,
    sectionKey: sectionKey,
    bucketKey: bucketKey,
    name: name,
    ext: ext,
    kind: kind,
    bytes: bytes,
  );

  /// Copies a picked/existing file into the store.
  Future<CourseFolderFile> addFromPath({
    required String courseId,
    required String sectionKey,
    required String bucketKey,
    required String name,
    required String sourcePath,
    String kind = 'upload',
  }) async {
    final src = File(sourcePath);
    final bytes = await src.readAsBytes();
    final dotExt = sourcePath.contains('.')
        ? sourcePath.split('.').last
        : 'dat';
    return _add(
      courseId: courseId,
      sectionKey: sectionKey,
      bucketKey: bucketKey,
      name: name,
      ext: dotExt,
      kind: kind,
      bytes: bytes,
    );
  }

  /// Scans (already-captured image paths) → one PDF saved into the section.
  Future<CourseFolderFile> saveScan({
    required String courseId,
    required String sectionKey,
    required String bucketKey,
    required String name,
    required List<String> imagePaths,
  }) async {
    final bytes = await buildScanPdf(imagePaths);
    return _add(
      courseId: courseId,
      sectionKey: sectionKey,
      bucketKey: bucketKey,
      name: name,
      ext: 'pdf',
      kind: 'scan',
      bytes: bytes,
    );
  }

  Future<void> rename(CourseFolderFile f, String name) async {
    final data = await _load();
    data[f.courseId] = [
      for (final x in data[f.courseId] ?? const [])
        if (x.id == f.id) x.copyWith(name: name) else x,
    ];
    await _save(data);
  }

  Future<void> delete(CourseFolderFile f) async {
    final phys = await physicalFile(f);
    if (await phys.exists()) await phys.delete();
    final data = await _load();
    data[f.courseId] = [
      for (final x in data[f.courseId] ?? const [])
        if (x.id != f.id) x,
    ];
    await _save(data);
  }

  /// Builds the exportable ZIP for one course: the real nine-section tree
  /// (`<Course> (<Code>)/1 course outline.../…`) with every stored file in its
  /// section/bucket. Empty sections still appear (as a `.keep` placeholder).
  Future<Uint8List> exportCourseZip(AssessmentCourse course) async {
    final files = await filesForCourse(course.id);
    final byLoc = <String, List<CourseFolderFile>>{};
    for (final f in files) {
      byLoc.putIfAbsent('${f.sectionKey}|${f.bucketKey}', () => []).add(f);
    }

    final rootName = _safe(courseFolderRootName(course));

    final archive = Archive();
    final usedNames = <String>{};

    for (final section in courseSections) {
      final sectionPath = '$rootName/${section.folderName}';
      var sectionHasFile = false;
      for (final bucket in section.buckets) {
        final bucketPath = bucket.folderName.isEmpty
            ? sectionPath
            : '$sectionPath/${bucket.folderName}';
        final here = byLoc['${section.key}|${bucket.key}'] ?? const [];
        for (final f in here) {
          final phys = await physicalFile(f);
          if (!await phys.exists()) continue;
          final bytes = await phys.readAsBytes();
          var entry = '$bucketPath/${_safe(f.name)}.${f.ext}';
          // De-dup identical names within a folder.
          var n = 2;
          while (usedNames.contains(entry)) {
            entry = '$bucketPath/${_safe(f.name)} ($n).${f.ext}';
            n++;
          }
          usedNames.add(entry);
          archive.addFile(ArchiveFile(entry, bytes.length, bytes));
          sectionHasFile = true;
        }
      }
      if (!sectionHasFile) {
        // Keep the empty section folder visible in the zip as a real empty
        // directory entry (no placeholder .keep file).
        archive.addFile(ArchiveFile.directory('$sectionPath/'));
      }
    }

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  /// Streams EVERY course's folder tree into one ZIP file on disk (memory-safe
  /// for hundreds of courses — files are read one at a time, never the whole
  /// archive in RAM). Same per-course tree as [exportCourseZip].
  Future<void> exportAllCoursesZip({
    required String zipPath,
    required List<AssessmentCourse> courses,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final encoder = ZipFileEncoder();
    encoder.create(zipPath);
    try {
      for (var i = 0; i < courses.length; i++) {
        if (cancelled?.call() ?? false) break;
        await _addCourseToEncoder(encoder, courses[i]);
        onProgress?.call(i + 1, courses.length);
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      await encoder.close();
    }
  }

  Future<void> _addCourseToEncoder(
    ZipFileEncoder encoder,
    AssessmentCourse course,
  ) async {
    final files = await filesForCourse(course.id);
    final byLoc = <String, List<CourseFolderFile>>{};
    for (final f in files) {
      byLoc.putIfAbsent('${f.sectionKey}|${f.bucketKey}', () => []).add(f);
    }
    final rootName = _safe(courseFolderRootName(course));
    final usedNames = <String>{};
    for (final section in courseSections) {
      final sectionPath = '$rootName/${section.folderName}';
      var sectionHasFile = false;
      for (final bucket in section.buckets) {
        final bucketPath = bucket.folderName.isEmpty
            ? sectionPath
            : '$sectionPath/${bucket.folderName}';
        for (final f in byLoc['${section.key}|${bucket.key}'] ?? const []) {
          final phys = await physicalFile(f);
          if (!await phys.exists()) continue;
          var entry = '$bucketPath/${_safe(f.name)}.${f.ext}';
          var n = 2;
          while (usedNames.contains(entry)) {
            entry = '$bucketPath/${_safe(f.name)} ($n).${f.ext}';
            n++;
          }
          usedNames.add(entry);
          await encoder.addFile(phys, entry);
          sectionHasFile = true;
        }
      }
      if (!sectionHasFile) {
        encoder.addArchiveFile(ArchiveFile.directory('$sectionPath/'));
      }
    }
  }

  static String _safe(String s) =>
      s.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
}
