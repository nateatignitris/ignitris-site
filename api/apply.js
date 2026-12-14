import { endpoint, fields, isBot, isEmail } from './_lib/http.js';
import { createPage, text } from './_lib/notion.js';

const APPLICATIONS_DB = process.env.NOTION_APPLICATIONS_DB_ID || 'f4ea013d5ac2463fa7e340d3df26fee4';
const SOURCES = {
  linkedin: 'LinkedIn',
  referral: 'Referral',
  website: 'Company Website',
  'job-board': 'Job Board',
  other: 'Other',
};
const NAMES = ['firstName', 'lastName', 'email', 'phone', 'location', 'role', 'linkedin', 'portfolio', 'coverLetter', 'source'];

// Notion's url and phone properties reject malformed values and fail the whole page, so drop them instead.
const asUrl = (v) => {
  if (!v) return null;
  try {
    const u = new URL(/^https?:\/\//i.test(v) ? v : `https://${v}`);
    return u.protocol === 'https:' || u.protocol === 'http:' ? u.href.slice(0, 2000) : null;
  } catch {
    return null;
  }
};

export default endpoint({ name: 'apply', methods: ['POST'], limit: 5 }, async (req, res) => {
  if (isBot(req.body)) return res.status(200).json({ success: true });
  const f = fields(req.body, NAMES);
  if (!f.firstName || !f.lastName || !isEmail(f.email)) {
    return res.status(400).json({ error: 'Missing required fields' });
  }

  const props = {
    Name: { title: text(`${f.firstName} ${f.lastName}`) },
    Email: { email: f.email },
    Status: { select: { name: 'New' } },
  };
  if (f.phone) props.Phone = { phone_number: f.phone.slice(0, 40) };
  if (f.location) props.Location = { rich_text: text(f.location) };
  if (f.role) props.Role = { rich_text: text(f.role) };
  const linkedin = asUrl(f.linkedin);
  if (linkedin) props.LinkedIn = { url: linkedin };
  const portfolio = asUrl(f.portfolio);
  if (portfolio) props.Portfolio = { url: portfolio };
  if (f.coverLetter) props['Cover Letter'] = { rich_text: text(f.coverLetter) };
  if (f.source) props.Source = { select: { name: SOURCES[f.source] || 'Other' } };

  await createPage(APPLICATIONS_DB, props);
  return res.status(200).json({ success: true });
});
