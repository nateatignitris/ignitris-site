import { endpoint, fields, isBot, isEmail } from './_lib/http.js';
import { createPage, text } from './_lib/notion.js';

const ADSOPS_DB = process.env.NOTION_ADSOPS_DB_ID || '7d78e5130e544fa3a96c1a1d063d9605';

// Posted from the adsops landing page on another host, hence the open CORS policy.
export default endpoint({ name: 'adsops', methods: ['POST'], origins: '*', limit: 5 }, async (req, res) => {
  if (isBot(req.body)) return res.status(200).json({ ok: true });
  const f = fields(req.body, ['name', 'email', 'company', 'budget', 'message']);
  if (!f.name || !isEmail(f.email)) return res.status(400).json({ error: 'Name and email required' });

  const props = {
    Name: { title: text(f.name) },
    Email: { email: f.email },
    Company: { rich_text: text(f.company) },
    Status: { select: { name: 'New' } },
    Source: { rich_text: text('adsops page') },
  };
  if (f.message) props.Message = { rich_text: text(f.message) };
  // Notion caps select names at 100 chars and rejects commas.
  if (f.budget) props.Budget = { select: { name: f.budget.replace(/,/g, ' ').slice(0, 100) } };

  await createPage(ADSOPS_DB, props);
  return res.status(200).json({ ok: true });
});
