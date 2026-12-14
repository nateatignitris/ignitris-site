import { endpoint, fields, isBot, isEmail } from './_lib/http.js';
import { createPage, text } from './_lib/notion.js';

const PERSONAL_DOMAINS = new Set(['gmail.com', 'yahoo.com', 'hotmail.com', 'outlook.com', 'icloud.com']);

export default endpoint({ name: 'contact', methods: ['POST'], limit: 5 }, async (req, res) => {
  if (isBot(req.body)) return res.status(200).json({ success: true });
  const f = fields(req.body, ['name', 'title', 'email', 'company', 'size', 'message']);
  if (!f.name || !f.company || !f.message || !isEmail(f.email)) {
    return res.status(400).json({ error: 'Missing required fields' });
  }
  if (PERSONAL_DOMAINS.has(f.email.split('@')[1].toLowerCase())) {
    return res.status(400).json({ error: 'Work email required' });
  }

  const dbId = process.env.NOTION_CONTACTS_DB_ID;
  if (!dbId) throw new Error('NOTION_CONTACTS_DB_ID is not set');

  await createPage(dbId, {
    Name: { title: text(f.name) },
    Email: { email: f.email },
    Company: { rich_text: text(f.company) },
    Title: { rich_text: text(f.title) },
    Size: { rich_text: text(f.size) },
    Message: { rich_text: text(f.message) },
    Status: { select: { name: 'New' } },
  });
  return res.status(200).json({ success: true });
});
