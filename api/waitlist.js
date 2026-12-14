import { endpoint, fields, isBot, isEmail, log } from './_lib/http.js';
import { WAITLIST_DB, createPage, queryDatabase, text } from './_lib/notion.js';

export default endpoint({ name: 'waitlist', methods: ['POST'], limit: 5 }, async (req, res) => {
  if (isBot(req.body)) return res.status(200).json({ success: true });
  const { email: raw } = fields(req.body, ['email']);
  const email = raw.toLowerCase();
  if (!isEmail(email)) return res.status(400).json({ error: 'Invalid email' });

  // Resubmits are common (double clicks, return visits); keep one row per address so the count stays honest.
  const existing = await queryDatabase(WAITLIST_DB, {
    filter: { property: 'Email', title: { equals: email } },
    page_size: 1,
  });
  if (existing.results?.length) return res.status(200).json({ success: true });

  await createPage(WAITLIST_DB, {
    Email: { title: text(email) },
    Source: { rich_text: text('Homepage') },
  });
  log('info', 'waitlist.joined');
  return res.status(200).json({ success: true });
});
