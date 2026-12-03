/// One examiner's mark for a single student in one FYP group.
///
/// Kept deliberately simple (obtained / max) and separate from the rubric
/// [FypEvaluation]s — this is the fast "list of marks" entry an examiner fills
/// for all their sub-groups at once. Stored per (group · member roll ·
/// examiner) and persisted in `fyp_store.json`.
class FypExaminerMark {
  const FypExaminerMark({
    required this.groupId,
    required this.examinerName,
    required this.rollNo,
    required this.memberName,
    required this.obtained,
    required this.maxMarks,
    required this.updatedAt,
  });

  final String groupId;
  final String examinerName;
  final String rollNo;
  final String memberName;
  final int obtained;
  final int maxMarks;
  final DateTime updatedAt;

  /// Stable key so re-saving updates the same row instead of duplicating.
  String get id =>
      '$groupId|${rollNo.trim().toLowerCase()}|'
      '${examinerName.trim().toLowerCase()}';

  Map<String, Object?> toMap() => {
    'groupId': groupId,
    'examinerName': examinerName,
    'rollNo': rollNo,
    'memberName': memberName,
    'obtained': obtained,
    'maxMarks': maxMarks,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory FypExaminerMark.fromMap(Map<dynamic, dynamic> m) => FypExaminerMark(
    groupId: (m['groupId'] ?? '').toString(),
    examinerName: (m['examinerName'] ?? '').toString(),
    rollNo: (m['rollNo'] ?? '').toString(),
    memberName: (m['memberName'] ?? '').toString(),
    obtained: int.tryParse('${m['obtained'] ?? 0}') ?? 0,
    maxMarks: int.tryParse('${m['maxMarks'] ?? 100}') ?? 100,
    updatedAt:
        DateTime.tryParse((m['updatedAt'] ?? '').toString()) ?? DateTime.now(),
  );
}
