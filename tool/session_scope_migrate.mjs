// ─────────────────────────────────────────────────────────────────────────
// SESSION-SCOPING MIGRATION  (Prompt 9C)
//
// COPIES the session-scoped collections from
//     aust_portal_v2/data/{collection}/{id}
// to
//     aust_portal_v2/{LEGACY_SESSION}/{collection}/{id}
// leaving the originals under /data untouched (they remain a live backup).
//
// SAFE BY DEFAULT: runs as a DRY RUN unless you pass --apply.
// Requires Admin credentials (Firestore rules block anonymous access):
//   1) npm install firebase-admin        (in this repo, one time)
//   2) set GOOGLE_APPLICATION_CREDENTIALS to your service-account JSON path
//   3) node tool/session_scope_migrate.mjs            # dry run (counts only)
//   4) node tool/session_scope_migrate.mjs --apply    # performs the copy
//
// Idempotent: re-running --apply overwrites the same destination docs (merge),
// so a partial run can simply be re-run. Nothing under /data is ever modified
// or deleted by this script.
// ─────────────────────────────────────────────────────────────────────────

import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const legacySession = process.env.LEGACY_SESSION || 'legacy';
const apply = process.argv.includes('--apply');
const namespaceCollection = 'aust_portal_v2';
const dataDoc = 'data';

// Session-scoped collections only. Global collections (cloud_credentials, all
// cloud_fyp_*) are intentionally NOT listed and stay under /data.
const scopedCollections = [
  'attendance_scans',
  'exam_students',
  'exam_halls',
  'exam_sheets',
  'exam_records',
  'exam_ufm',
  'exam_deleted',
  'slot_slots',
  'slot_rows',
  'slot_receipts',
  'slot_contributions',
  'cloud_assignments', // assessments
  'cloud_submissions', // marks / attempts
  'cloud_paper_batches', // answer sheets
];

initializeApp({ credential: applicationDefault() });
const db = getFirestore();

function line() {
  console.log('──────────────────────────────────────────────────────────────');
}

console.log('══════════════════════════════════════════════════════════════');
console.log(`  SESSION-SCOPING MIGRATION  —  ${apply ? 'APPLY (writes!)' : 'DRY RUN (no writes)'}`);
console.log(`  Source:  ${namespaceCollection}/${dataDoc}/{collection}`);
console.log(`  Dest:    ${namespaceCollection}/${legacySession}/{collection}`);
console.log('══════════════════════════════════════════════════════════════');

let totalSrc = 0;
let totalCopied = 0;
const report = [];

for (const coll of scopedCollections) {
  const srcRef = db.collection(namespaceCollection).doc(dataDoc).collection(coll);
  const dstRef = db
    .collection(namespaceCollection)
    .doc(legacySession)
    .collection(coll);

  const srcSnap = await srcRef.get();
  totalSrc += srcSnap.size;

  if (!apply) {
    console.log(`  ${coll.padEnd(20)} ${String(srcSnap.size).padStart(6)} docs → would copy`);
    continue;
  }

  let copied = 0;
  let batch = db.batch();
  let ops = 0;
  for (const d of srcSnap.docs) {
    batch.set(dstRef.doc(d.id), d.data(), { merge: true });
    ops += 1;
    copied += 1;
    if (ops >= 400) {
      await batch.commit();
      batch = db.batch();
      ops = 0;
    }
  }
  if (ops > 0) await batch.commit();

  // Verify: destination count should be >= source count.
  const dstSnap = await dstRef.get();
  const ok = dstSnap.size >= srcSnap.size;
  report.push({ coll, src: srcSnap.size, dst: dstSnap.size, ok });
  totalCopied += copied;
  console.log(
    `  ${coll.padEnd(20)} copied ${String(copied).padStart(6)}  ` +
      `(src ${srcSnap.size} → dst ${dstSnap.size}) ${ok ? 'OK' : '!! MISMATCH'}`,
  );
}

line();
if (!apply) {
  console.log(`  DRY RUN complete. ${totalSrc} docs across ${scopedCollections.length} collections would be copied.`);
  console.log('  Re-run with --apply to perform the copy. Nothing was written.');
} else {
  const allOk = report.every((r) => r.ok);
  console.log(`  APPLIED. Copied ${totalCopied} docs. Verify: ${allOk ? 'ALL OK' : 'CHECK MISMATCHES ABOVE'}`);
  console.log('  Originals under /data are unchanged (kept as backup).');
  console.log('  Next: rebuild the app with --dart-define=ACTIVE_SESSION_SEGMENT=' + legacySession);
}
console.log('══════════════════════════════════════════════════════════════');
