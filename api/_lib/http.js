const ALLOWED_ORIGINS = new Set([
  'https://useignitris.com',
  'https://www.useignitris.com',
]);

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MAX_EMAIL = 254;

export function log(level, event, fields = {}) {
  const line = JSON.stringify({ level, event, ...fields });
  (level === 'error' ? console.error : console.log)(line);
}

// `origins: '*'` is for endpoints embedded on third-party pages; everything else is same-site only.
export function cors(req, res, { methods, origins = ALLOWED_ORIGINS }) {
  const origin = req.headers?.origin;
  if (origins === '*') res.setHeader('Access-Control-Allow-Origin', '*');
  else if (origin && origins.has(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', [...methods, 'OPTIONS'].join(', '));
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Access-Control-Max-Age', '86400');
}

export function isEmail(v) {
  return typeof v === 'string' && v.length <= MAX_EMAIL && EMAIL.test(v);
}

// Coerces untrusted JSON fields to trimmed strings; non-strings (objects, arrays, numbers) become ''.
export function fields(body, names) {
  const src = body && typeof body === 'object' && !Array.isArray(body) ? body : {};
  const out = {};
  for (const n of names) out[n] = typeof src[n] === 'string' ? src[n].trim() : '';
  return out;
}

// Hidden form field that humans never fill. Bots that do get a 200 so they don't retry.
export const isBot = (body) => Boolean(body && typeof body === 'object' && body.company_website);

// Per-instance fixed window. Serverless instances don't share memory, so this caps bursts against one warm
// instance rather than enforcing a global quota; move to Vercel KV or the firewall for a hard limit.
const buckets = new Map();
export function rateLimited(req, { limit = 5, windowMs = 60_000, now = Date.now() } = {}) {
  const fwd = req.headers?.['x-forwarded-for'];
  const ip = (typeof fwd === 'string' ? fwd.split(',')[0].trim() : '') || req.socket?.remoteAddress || 'unknown';
  const b = buckets.get(ip);
  if (!b || now - b.start >= windowMs) {
    buckets.set(ip, { start: now, count: 1 });
    if (buckets.size > 10_000) buckets.clear();
    return false;
  }
  b.count += 1;
  return b.count > limit;
}

export function _resetRateLimits() {
  buckets.clear();
}

// Wraps a handler with method checks, CORS, rate limiting and a catch-all so a thrown error never leaks a stack.
export function endpoint({ methods, origins, limit, name }, handler) {
  return async function (req, res) {
    cors(req, res, { methods, origins });
    if (req.method === 'OPTIONS') return res.status(204).end();
    if (!methods.includes(req.method)) return res.status(405).json({ error: 'Method not allowed' });
    if (limit && rateLimited(req, { limit })) {
      res.setHeader('Retry-After', '60');
      return res.status(429).json({ error: 'Too many requests' });
    }
    try {
      return await handler(req, res);
    } catch (err) {
      log('error', `${name}.failed`, { status: err.status, message: err.message, detail: err.body?.slice?.(0, 500) });
      return res.status(500).json({ error: 'Internal error' });
    }
  };
}
