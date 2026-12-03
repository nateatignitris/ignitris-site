// Runs the web demo's own statistics and policy code (demo/dashboard.js) on the sample data
// and writes the results to Tests/reference.json. The Mac app's checks compare against this file,
// so both apps are held to the same numbers.
// Usage: node mac/Tools/make_reference.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..', '..');
const src = fs.readFileSync(path.join(root, 'demo/dashboard.js'), 'utf8');
const data = JSON.parse(fs.readFileSync(path.join(root, 'demo/sample_data.json'), 'utf8'));

// Pull out the pure parts of the web code: constants, date helpers, statistics, simulator.
const pick = (from, to) => {
  const a = src.indexOf(from), b = src.indexOf(to, a);
  if (a < 0 || b < 0) throw new Error(`markers not found: ${from} … ${to}`);
  return src.slice(a, b);
};
const code = [
  pick('const BUDGET', 'const DEST'),
  pick('function parseLocal', 'function at('),
  'let dayShift = 0; function at(s) { return parseLocal(s); }',
  pick('const addDays', 'const asOf'),
  pick('const daysBetween', '/* The demo clock'),
  pick('function erf', '/* ─── Program, person'),
  pick('const progStatus', 'function nextSend'),
].join('\n');

const meta = data.meta;
const asOf = () => parseLocal(meta.as_of);
const state = { policy: {}, status: {} };
const fn = new Function('meta', 'state', 'asOf', 'MINUS', 'DAY', code + `
  return { estimate, runningSeries, simulate, settingsOf, likelyClear, feeFor, parseLocal, rateGapRaw: e => {
    const d = e.t.rate - e.c.rate;
    const se = Math.sqrt(e.t.rate * (1 - e.t.rate) / e.t.n + e.c.rate * (1 - e.c.rate) / e.c.n);
    return { d, se, withinNoise: Math.abs(d) < 1.96 * se };
  } };`);
const lib = fn(meta, state, asOf, '−', 864e5);

const iso = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const strip = e => e && ({ nt: e.nt, nc: e.nc, diff: e.diff, se: e.se, lo: e.lo, hi: e.hi, z: e.z, p: e.p,
  t: { n: e.t.n, S: e.t.S, C: e.t.C, mean: e.t.mean, var: e.t.var, rate: e.t.rate, given: e.t.given },
  c: { n: e.c.n, S: e.c.S, C: e.c.C, mean: e.c.mean, var: e.c.var, rate: e.c.rate, given: e.c.given } });

const out = { generated_from: 'demo/dashboard.js + demo/sample_data.json', as_of: meta.as_of, programs: {} };
for (const prog of data.programs) {
  const e = lib.estimate(prog);
  const s = lib.settingsOf(prog);
  const sim = lib.simulate(prog, s);
  const lc = lib.likelyClear(prog);
  const series = prog.daily ? lib.runningSeries(prog).map(x => ({ d: iso(x.d), diff: x.diff, lo: x.lo, hi: x.hi, nt: x.nt, nc: x.nc })) : [];
  // A few other settings, to pin the budget search and the approval count.
  const variants = [
    { ...s, budget: 0 },
    { ...s, budget: Math.round(s.budget / 4) },
    { ...s, maxRung: 1, control: 30 },
    { ...s, value: Math.round(s.value * 1.5), approval: 50 },
  ].map(v => { const r = lib.simulate(prog, v); return { settings: v, gain: r.gain, need: isFinite(r.need) ? r.need : null, spend: r.spend, succ: r.succ, lam: r.lam, binding: r.binding, mix: r.mix, appr: r.appr }; });
  out.programs[prog.id] = {
    estimate: strip(e),
    rate_gap: e ? lib.rateGapRaw(e) : null,
    fee: lib.feeFor(e),
    settings: s,
    simulate: { gain: sim.gain, need: isFinite(sim.need) ? sim.need : null, spend: sim.spend, succ: sim.succ, x: sim.x, lam: sim.lam, binding: sim.binding,
      mix: sim.mix, appr: sim.appr, baseSucc: sim.baseSucc, totalGain: sim.totalGain, totalSpend: sim.totalSpend,
      days: sim.days, sends: sim.sends, apprPerDay: sim.apprPerDay, apprPerSend: sim.apprPerSend },
    likely_clear: lc ? (lc.date ? { date: iso(lc.date), days: lc.days } : lc) : null,
    series,
    variants,
  };
}
fs.mkdirSync(path.join(here, '..', 'Tests'), { recursive: true });
fs.writeFileSync(path.join(here, '..', 'Tests', 'reference.json'), JSON.stringify(out, null, 1));
const i = out.programs.intro, sv = out.programs.saves;
console.log('intro', i.estimate.diff.toFixed(2), i.estimate.lo.toFixed(2), i.estimate.hi.toFixed(2), 'total', Math.round(i.estimate.diff * i.estimate.nt), 'fee', Math.round(i.fee));
console.log('saves', sv.estimate.diff.toFixed(2), sv.estimate.lo.toFixed(2), sv.estimate.hi.toFixed(2), 'sim gain', sv.simulate.gain.toFixed(2), 'clear', JSON.stringify(sv.likely_clear));
console.log('winback sim gain', out.programs.winback.simulate.gain.toFixed(2), 'sends', out.programs.winback.simulate.sends);
console.log('intro series', i.series.length, 'first', i.series[0]?.d, 'last', i.series.at(-1)?.d);
