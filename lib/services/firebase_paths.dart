import 'package:cloud_firestore/cloud_firestore.dart';

const int kAustPortalBuildNumber = 117;
const String kAustPortalVersionName = '2.13.9';
const String kAustPortalVersionLabel = 'v$kAustPortalVersionName';

const String kFirestoreNamespaceCollection = 'aust_portal_v2';
const String kFirestoreNamespaceDocument = 'data';
const String kAppControlCollection = 'app_control';
const String kAppControlDocument = 'aust_portal';

/// Session segment for the *scoped* collections (Prompt 9C).
///
/// Defaults to [kFirestoreNamespaceDocument] ('data') so the app's behaviour is
/// UNCHANGED until the session-scoping migration has run. After copying the
/// scoped collections into `aust_portal_v2/<session>/…`, rebuild with
/// `--dart-define=ACTIVE_SESSION_SEGMENT=legacy` (or the chosen session id) to
/// flip the scoped collections onto the session path. Global collections always
/// stay under 'data'.
const String kActiveSessionSegment = String.fromEnvironment(
  'ACTIVE_SESSION_SEGMENT',
  defaultValue: kFirestoreNamespaceDocument,
);

/// Collections that live under the session segment. Everything else (accounts,
/// FYP, app control) stays global under 'data'.
const Set<String> kSessionScopedCollections = {
  // Attendance + exam data
  'attendance_scans',
  'exam_students',
  'exam_halls',
  'exam_sheets',
  'exam_records',
  'exam_ufm',
  'exam_deleted',
  // Per-slot attendance collection
  'slot_slots',
  'slot_rows',
  'slot_receipts',
  'slot_contributions',
  // Assessments + marks
  'cloud_assignments',
  'cloud_submissions',
  // Answer sheets
  'cloud_paper_batches',
};

class FirebasePaths {
  const FirebasePaths._();

  static DocumentReference<Map<String, dynamic>> get appControlDoc =>
      FirebaseFirestore.instance
          .collection(kAppControlCollection)
          .doc(kAppControlDocument);

  /// Resolves the namespace document: the active session segment for scoped
  /// collections, else the global 'data' document.
  static String _segmentFor(String collection) =>
      kSessionScopedCollections.contains(collection)
      ? kActiveSessionSegment
      : kFirestoreNamespaceDocument;

  static CollectionReference<Map<String, dynamic>> collection(String name) =>
      FirebaseFirestore.instance
          .collection(kFirestoreNamespaceCollection)
          .doc(_segmentFor(name))
          .collection(name);

  static DocumentReference<Map<String, dynamic>> doc(
    String collection,
    String id,
  ) => FirebasePaths.collection(collection).doc(id);

  static Map<String, Object?> clientWriteMeta() => const {
    'client_build': kAustPortalBuildNumber,
    'client_version': kAustPortalVersionName,
    'client_namespace':
        '$kFirestoreNamespaceCollection/$kFirestoreNamespaceDocument',
  };
}
