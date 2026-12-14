const NOTION_API = 'https://api.notion.com/v1';
const NOTION_VERSION = '2022-06-28';
// Notion rejects rich_text and title content over 2000 characters.
export const TEXT_LIMIT = 2000;
const TIMEOUT_MS = 8000;
const RETRIES = 2;

export class NotionError extends Error {
  constructor(status, body) {
    super(`Notion ${status}`);
    this.status = status;
    this.body = body;
  }
}

export const text = (s) => [{ text: { content: String(s).slice(0, TEXT_LIMIT) } }];

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

// Retries only 429 and 5xx; Notion's 4xx validation errors won't succeed on a second try.
export async function notion(path, body, { token = process.env.NOTION_TOKEN, fetchImpl = fetch } = {}) {
  if (!token) throw new NotionError(0, 'NOTION_TOKEN is not set');
  let last;
  for (let attempt = 0; attempt <= RETRIES; attempt++) {
    const res = await fetchImpl(`${NOTION_API}${path}`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'Notion-Version': NOTION_VERSION,
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (res.ok) return res.json();
    last = new NotionError(res.status, await res.text());
    if (res.status !== 429 && res.status < 500) break;
    const retryAfter = Number(res.headers.get('retry-after'));
    await sleep(Number.isFinite(retryAfter) && retryAfter > 0 ? retryAfter * 1000 : 250 * 2 ** attempt);
  }
  throw last;
}

export const createPage = (databaseId, properties, opts) =>
  notion('/pages', { parent: { database_id: databaseId }, properties }, opts);

export const queryDatabase = (databaseId, body, opts) => notion(`/databases/${databaseId}/query`, body, opts);

export const WAITLIST_DB = process.env.NOTION_WAITLIST_DB_ID || 'a6cc514f81fd475a8c846df5a13a432b';
