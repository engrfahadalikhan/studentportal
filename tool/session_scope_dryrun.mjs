// ─────────────────────────────────────────────────────────────────────────
// SESSION-SCOPING DRY RUN  (Prompt 9C)  —  READ ONLY. MAKES NO WRITES.
//
// Reports how the live Firestore data would be re-homed under a per-session
// path, WITHOUT touching anything. It only issues GET/list requests and counts
// documents. There is no PATCH/POST/DELETE anywhere in this file.
//
// Current layout:   aust_portal_v2/data/{collection}/{id}
// Proposed layout:  aust_portal_v2/{session}/{collection}/{id}   (scoped)
//                   aust_portal_v2/data/{collection}/{id}        (global, unchanged)
//
// Run:  node tool/session_scope_dryrun.mjs
// Optional:  LEGACY_SESSION=spring_2026 node tool/session_scope_dryrun.mjs
// ─────────────────────────────────────────────────────────────────────────

const projectId = process.env.FIREBASE_PROJECT_ID || 'studentportal-36d0a';
const apiKey =
  process.env.FIREBASE_API_KEY || 'AIzaSyDyf9pt9HQfsQxh7FPOYb8jKa9NXwHqwPs';
const namespaceCollection = 'aust_portal_v2';
const namespaceDocument = 'data';
const legacySession = process.env.LEGACY_SESSION || 'legacy';

// name: cloud collection under aust_portal_v2/data
// scope: true  → would move under aust_portal_v2/{session}/…
//        false → stays global (accounts / app-wide)
const inventory = [
  { name: 'attendance_scans', scope: true, note: 'QR attendance scans' },
  { name: 'exam_students', scope: true, note: 'exam student roster' },
  { name: 'exam_halls', scope: true, note: 'exam halls' },
  { name: 'exam_sheets', scope: true, note: 'attendance sheets' },
  { name: 'exam_records', scope: true, note: 'attendance records' },
  { name: 'exam_ufm', scope: true, note: 'UFM cases' },
  { name: 'slot_slots', scope: true, note: 'per-slot attendance' },
  { name: 'slot_rows', scope: true, note: 'per-slot attendance rows' },
  { name: 'slot_receipts', scope: true, note: 'per-slot receipts' },
  { name: 'slot_contributions', scope: true, note: 'per-slot contributions' },
  { name: 'exam_deleted', scope: true, note: 'tombstones (follow their data)' },
  { name: 'cloud_assignments', scope: true, note: 'assessments' },
  { name: 'cloud_submissions', scope: true, note: 'marks / attempts' },
  { name: 'cloud_paper_batches', scope: true, note: 'answer sheets' },
  { name: 'cloud_credentials', scope: false, note: 'user accounts — GLOBAL' },
  // FYP — DECISION PENDING. Marked global for now (FYP spans a whole year).
  { name: 'cloud_fyp_groups', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_panels', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_meetings', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_viva', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_evaluations', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_submissions', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_ideas', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_allocations', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_proposals', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_meetinglogs', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_consents', scope: false, note: 'FYP (decision pending)' },
  { name: 'cloud_fyp_srs', scope: false, note: 'FYP (decision pending)' },
];

const base = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;

function withKey(url) {
  return `${url}${url.includes('?') ? '&' : '?'}key=${apiKey}`;
}

// GET only. This helper never sends a body and never uses a mutating method.
async function listCount(collectionPath) {
  let count = 0;
  let pageToken = '';
  do {
    const params = new URLSearchParams({ pageSize: '300' });
    // Ask for no fields back — we only need document names to count.
    params.append('mask.fieldPaths', '_none_');
    if (pageToken) params.set('pageToken', pageToken);
    const res = await fetch(withKey(`${base}/${collectionPath}?${params}`), {
      method: 'GET',
    });
    if (res.status === 404) return 0; // collection doesn't exist yet
    if (!res.ok) {
      throw new Error(`${res.status} ${res.statusText}: ${await res.text()}`);
    }
    const json = await res.json();
    count += (json.documents || []).length;
    pageToken = json.nextPageToken || '';
  } while (pageToken);
  return count;
}

console.log('══════════════════════════════════════════════════════════════');
console.log('  SESSION-SCOPING DRY RUN — READ ONLY, NO WRITES');
console.log(`  Project: ${projectId}`);
console.log(`  Legacy session id for existing data: "${legacySession}"`);
console.log('══════════════════════════════════════════════════════════════');

let scopedDocs = 0;
let globalDocs = 0;
const scopedCollections = [];

for (const entry of inventory) {
  const srcPath = `${namespaceCollection}/${namespaceDocument}/${entry.name}`;
  let count;
  try {
    count = await listCount(srcPath);
  } catch (err) {
    console.log(`  ✗ ${entry.name}: could not read (${err.message})`);
    continue;
  }
  if (entry.scope) {
    scopedDocs += count;
    if (count > 0) scopedCollections.push(entry.name);
    console.log(
      `  → SCOPE   ${entry.name.padEnd(22)} ${String(count).padStart(6)} docs` +
        `  →  aust_portal_v2/${legacySession}/${entry.name}   (${entry.note})`,
    );
  } else {
    globalDocs += count;
    console.log(
      `  · keep    ${entry.name.padEnd(22)} ${String(count).padStart(6)} docs` +
        `  (stays at aust_portal_v2/data)   (${entry.note})`,
    );
  }
}

console.log('──────────────────────────────────────────────────────────────');
console.log(`  Would COPY   ${scopedDocs} docs across ${scopedCollections.length} collection(s)`);
console.log(`  Would KEEP   ${globalDocs} docs global (untouched)`);
console.log('  Writes performed by this script: 0 (dry run)');
console.log('  Nothing was changed. Review, then approve the real migration.');
console.log('══════════════════════════════════════════════════════════════');
