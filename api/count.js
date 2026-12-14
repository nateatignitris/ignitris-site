import { endpoint, log } from './_lib/http.js';
import { WAITLIST_DB, queryDatabase } from './_lib/notion.js';

const CACHE_TTL_MS = 5 * 60 * 1000;
// Marketing baseline: the page never shows fewer than this.
const FLOOR = 100;

let cached = null;
let cachedAt = 0;

async function countRows() {
  let count = 0;
  let cursor;
  do {
    const data = await queryDatabase(WAITLIST_DB, cursor ? { page_size: 100, start_cursor: cursor } : { page_size: 100 });
    count += data.results.length;
    cursor = data.has_more ? data.next_cursor : undefined;
  } while (cursor);
  return count;
}

export default endpoint({ name: 'count', methods: ['GET'] }, async (req, res) => {
  res.setHeader('Cache-Control', 'public, s-maxage=300, stale-while-revalidate=600');
  if (cached !== null && Date.now() - cachedAt < CACHE_TTL_MS) return res.status(200).json({ count: cached });
  try {
    cached = Math.max(await countRows(), FLOOR);
    cachedAt = Date.now();
  } catch (err) {
    log('error', 'count.failed', { status: err.status, message: err.message });
    // Serve the last good value rather than dropping to the floor on a transient Notion error.
    return res.status(200).json({ count: cached ?? FLOOR });
  }
  return res.status(200).json({ count: cached });
});

export function _resetCache() {
  cached = null;
  cachedAt = 0;
}
