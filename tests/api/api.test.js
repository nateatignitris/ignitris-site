import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { mockRes, req, mockNotion } from './helpers.js';
import { _resetRateLimits, fields, isEmail } from '../../api/_lib/http.js';
import { TEXT_LIMIT } from '../../api/_lib/notion.js';
import waitlist from '../../api/waitlist.js';
import apply from '../../api/apply.js';
import contact from '../../api/contact.js';
import count, { _resetCache } from '../../api/count.js';
import adsops from '../../api/adsops-contact.js';

process.env.NOTION_TOKEN = 'test-token';
process.env.NOTION_CONTACTS_DB_ID = 'contacts-db';

beforeEach(() => {
  _resetRateLimits();
  _resetCache();
});

test('fields coerces non-strings to empty', () => {
  assert.deepEqual(fields({ a: ' x ', b: { $gt: '' }, c: 3 }, ['a', 'b', 'c', 'd']), { a: 'x', b: '', c: '', d: '' });
  assert.deepEqual(fields(null, ['a']), { a: '' });
  assert.deepEqual(fields(['x'], ['0']), { 0: '' });
});

test('isEmail', () => {
  assert.ok(isEmail('a@b.co'));
  assert.ok(!isEmail('a@b'));
  assert.ok(!isEmail({}));
  assert.ok(!isEmail(`${'a'.repeat(250)}@b.co`));
});

test('rejects wrong method and answers preflight', async () => {
  const r1 = mockRes();
  await waitlist(req('GET'), r1);
  assert.equal(r1.statusCode, 405);
  const r2 = mockRes();
  await waitlist(req('OPTIONS', undefined, { origin: 'https://useignitris.com' }), r2);
  assert.equal(r2.statusCode, 204);
  assert.equal(r2.headers['access-control-allow-origin'], 'https://useignitris.com');
});

test('does not reflect unknown origins', async () => {
  const r = mockRes();
  await waitlist(req('OPTIONS', undefined, { origin: 'https://evil.example' }), r);
  assert.equal(r.headers['access-control-allow-origin'], undefined);
});

test('waitlist validates, normalizes and dedupes', async () => {
  let r = mockRes();
  mockNotion();
  await waitlist(req('POST', { email: 'nope' }), r);
  assert.equal(r.statusCode, 400);

  const calls = mockNotion({ json: { results: [] } }, { json: { id: 'p' } });
  r = mockRes();
  await waitlist(req('POST', { email: ' Ana@Gym.COM ' }), r);
  assert.equal(r.statusCode, 200);
  assert.equal(calls.length, 2);
  assert.equal(calls[0].body.filter.title.equals, 'ana@gym.com');
  assert.equal(calls[1].body.properties.Email.title[0].text.content, 'ana@gym.com');

  const again = mockNotion({ json: { results: [{ id: 'p' }] } });
  r = mockRes();
  await waitlist(req('POST', { email: 'ana@gym.com' }), r);
  assert.equal(r.statusCode, 200);
  assert.equal(again.length, 1, 'existing address is not inserted twice');
});

test('honeypot submissions are accepted and dropped', async () => {
  const calls = mockNotion();
  const r = mockRes();
  await waitlist(req('POST', { email: 'a@b.co', company_website: 'x' }), r);
  assert.equal(r.statusCode, 200);
  assert.equal(calls.length, 0);
});

test('rate limits a burst from one address', async () => {
  mockNotion();
  const headers = { 'x-forwarded-for': '203.0.113.9' };
  const codes = [];
  for (let i = 0; i < 7; i++) {
    const r = mockRes();
    await waitlist({ method: 'POST', body: { email: 'bad' }, headers }, r);
    codes.push(r.statusCode);
  }
  assert.deepEqual(codes, [400, 400, 400, 400, 400, 429, 429]);
});

test('apply truncates long text and drops malformed URLs', async () => {
  const calls = mockNotion({ json: { id: 'p' } });
  const r = mockRes();
  await apply(req('POST', {
    firstName: 'Ana', lastName: 'Ruiz', email: 'ana@gym.com',
    linkedin: 'linkedin.com/in/ana', portfolio: 'not a url ::', coverLetter: 'x'.repeat(5000), source: 'linkedin',
  }), r);
  assert.equal(r.statusCode, 200);
  const p = calls[0].body.properties;
  assert.equal(p.LinkedIn.url, 'https://linkedin.com/in/ana');
  assert.equal(p.Portfolio, undefined);
  assert.equal(p['Cover Letter'].rich_text[0].text.content.length, TEXT_LIMIT);
  assert.equal(p.Source.select.name, 'LinkedIn');
});

test('apply survives a non-string cover letter', async () => {
  mockNotion({ json: { id: 'p' } });
  const r = mockRes();
  await apply(req('POST', { firstName: 'A', lastName: 'B', email: 'a@b.co', coverLetter: { x: 1 } }), r);
  assert.equal(r.statusCode, 200);
});

test('contact requires a work email and caps message length', async () => {
  let r = mockRes();
  mockNotion();
  await contact(req('POST', { name: 'A', email: 'a@gmail.com', company: 'C', message: 'hi' }), r);
  assert.equal(r.body.error, 'Work email required');

  const calls = mockNotion({ json: { id: 'p' } });
  r = mockRes();
  await contact(req('POST', { name: 'A', email: 'a@gym.com', company: 'C', message: 'm'.repeat(3000) }), r);
  assert.equal(r.statusCode, 200);
  assert.equal(calls[0].body.properties.Message.rich_text[0].text.content.length, TEXT_LIMIT);
});

test('Notion 5xx is retried, 4xx is not, and errors return a clean 500', async () => {
  let calls = mockNotion({ status: 502 }, { json: { id: 'p' } });
  let r = mockRes();
  await adsops(req('POST', { name: 'A', email: 'a@b.co' }), r);
  assert.equal(r.statusCode, 200);
  assert.equal(calls.length, 2);

  calls = mockNotion({ status: 400, json: { message: 'bad' } });
  r = mockRes();
  await adsops(req('POST', { name: 'A', email: 'a@b.co' }), r);
  assert.equal(r.statusCode, 500);
  assert.deepEqual(r.body, { error: 'Internal error' });
  assert.equal(calls.length, 1);
});

test('count paginates and applies the floor', async () => {
  const page = (n, more) => ({ json: { results: Array(n).fill({}), has_more: more, next_cursor: more ? 'c' : null } });
  mockNotion(page(100, true), page(50, false));
  let r = mockRes();
  await count(req('GET'), r);
  assert.equal(r.body.count, 150);

  _resetCache();
  mockNotion(page(3, false));
  r = mockRes();
  await count(req('GET'), r);
  assert.equal(r.body.count, 100);
});
