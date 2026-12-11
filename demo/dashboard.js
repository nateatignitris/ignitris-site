/* Ignitris demo workspace. Renders sample_data.json (made by scripts/demo_data.py).
   Everything runs in this browser: the statistics, the policy simulator, approvals, overrides,
   the file check and the report. Visual language: DESIGN.md. All people and businesses are fictional. */

const VIEWS = [
    { id: 'overview', index: '0.1', name: 'Overview' },
    { id: 'programs', index: '0.2', name: 'Programs' },
    { id: 'people',   index: '0.3', name: 'People' },
    { id: 'actions',  index: '0.4', name: 'Actions' },
    { id: 'sources',  index: '0.5', name: 'Sources' },
    { id: 'report',   index: '0.6', name: 'Report' },
];
const STATUS = {
    draft:   { label: 'Draft',     step: 0 },
    pilot:   { label: 'Pilot',     step: 1 },
    proven:  { label: 'Proven',    step: 2 },
    always:  { label: 'Always on', step: 3 },
};
const STEPS = ['Draft', 'Pilot', 'Proven', 'Always on'];
const BUDGET = { intro: 40000, saves: 12000, winback: 65000 };
const DEST = { text: 'Text at 10:00', email: 'Email at 10:00', desk: 'Shown at the desk', phone: 'Offered on the phone', call: 'Call list, by 12:00' };
const ACT_LABEL = { approval: 'Needs approval', scheduled: 'Scheduled', delivered: 'Given', call: 'To call' };
const STORE = 'ignitris_demo_state';
const MINUS = '−';
const DAY = 864e5;

let data = null, meta = null, P = {}, PEOPLE = {}, ACTION_BY_PERSON = {};
let dayShift = 0;
let state = blankState();
const ui = {
    program: 'intro',
    people: { q: '', program: 'all', group: 'all', status: 'all', club: 'all' },
    actions: 'all',
    drawer: null,
    upload: null,
};
const charts = {};
const prevValues = {};

const $ = id => document.getElementById(id);
const css = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim();
const reduceMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ─── Formatting ───────────────────────────────────── */
const fmt = n => Math.round(n).toLocaleString('en-US');
/* Sign of a number as it will be shown at d decimals, so a value that rounds to zero carries none. */
const sgn = (n, d = 2) => { const r = Number(n.toFixed(d)); return r > 0 ? '+' : r < 0 ? MINUS : ''; };
const num = (n, d) => Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });
const usd = (n, d = 0) => (n < 0 && Math.abs(n) >= 0.5 * 10 ** -d ? MINUS : '') + '$' + num(n, d);
const usdS = (n, d = 0) => sgn(n, d) + '$' + num(n, d);
const price = c => (c % 1 ? usd(c, 2) : usd(c));
const pct = (x, d = 1) => (x * 100).toFixed(d) + '%';
const pts = (x, d = 1) => sgn(x * 100, d) + num(x * 100, d) + ' pts';
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const lc = s => s ? s[0].toLowerCase() + s.slice(1) : s;
const plural = (n, one, many) => `${fmt(n)} ${n === 1 ? one : many}`;

/* ─── Dates ────────────────────────────────────────────
   Dates in the file are local wall-clock times. The page moves them forward by whole days so the
   file's last moment lands on the most recent matching time today. Durations never change. */
function parseLocal(s) {
    const [d, t = '00:00:00'] = s.split('T');
    const [y, m, day] = d.split('-').map(Number);
    const [h, mi, sec] = t.split(':').map(Number);
    return new Date(y, m - 1, day, h, mi, sec || 0);
}
function at(s) {
    const d = parseLocal(s);
    d.setDate(d.getDate() + dayShift);
    return d;
}
function computeShift(asOfStr) {
    const asOf = parseLocal(asOfStr);
    const now = new Date();
    const target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), asOf.getHours(), asOf.getMinutes(), asOf.getSeconds());
    if (target > now) target.setDate(target.getDate() - 1);
    const a = new Date(asOf.getFullYear(), asOf.getMonth(), asOf.getDate());
    const b = new Date(target.getFullYear(), target.getMonth(), target.getDate());
    dayShift = Math.round((b - a) / DAY);
}
const addDays = (d, n) => { const x = new Date(d); x.setDate(x.getDate() + n); return x; };
const asOf = () => at(meta.as_of);
const dayLabel = d => d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
const dayYear = d => d.getFullYear() === asOf().getFullYear() ? dayLabel(d) : d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
const dateFull = d => d.toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' });
const clock = d => d.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit', hour12: false });
const sameDay = (a, b) => a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
function when(d) {
    const now = asOf();
    if (sameDay(d, now)) return `Today ${clock(d)}`;
    if (sameDay(d, addDays(now, -1))) return `Yesterday ${clock(d)}`;
    if (sameDay(d, addDays(now, 1))) return `Tomorrow ${clock(d)}`;
    return `${dayYear(d)}, ${clock(d)}`;
}
const daysBetween = (a, b) => Math.round((new Date(b.getFullYear(), b.getMonth(), b.getDate()) - new Date(a.getFullYear(), a.getMonth(), a.getDate())) / DAY);
/* The demo clock: the snapshot time plus however long this session has been open. */
function nowDemo() { return new Date(asOf().getTime() + Math.max(0, Date.now() - state.clock0)); }

/* ─── Session state (approvals, overrides, settings, log) ─ */
function blankState() { return { v: 2, clock0: Date.now(), approvals: {}, overrides: {}, policy: {}, status: {}, log: [] }; }
function loadState() {
    try {
        const s = JSON.parse(sessionStorage.getItem(STORE) || 'null');
        if (s && s.v === 2) state = { ...blankState(), ...s };
    } catch (e) { /* private mode: keep the blank state */ }
}
function saveState() { try { sessionStorage.setItem(STORE, JSON.stringify(state)); } catch (e) {} }
function addLog(program, what) {
    state.log.push({ t: nowDemo().getTime(), program, who: 'You', what });
    saveState();
}

/* ─── Statistics ───────────────────────────────────── */
function erf(x) {
    const s = Math.sign(x); x = Math.abs(x);
    const t = 1 / (1 + 0.3275911 * x);
    const y = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * Math.exp(-x * x);
    return s * y;
}
const normCdf = z => 0.5 * (1 + erf(z / Math.SQRT2));

/* How many standard errors a range has to reach either side of the estimate so that it stays right however
   often it is looked at. A range of 1.96 is right for a result looked at once; this one is worked out again
   every morning, and checked that often a 1.96 range calls a gain that isn't there far more than 1 time in 40.
   This is the always-valid range of Waudby-Smith, Arbour, Sinha, Kennedy and Ramdas (2021, normal mixture,
   5% in all): if Ignitris added nothing, the chance that the range is ever wholly above zero, however many
   mornings it is checked, is about 1 in 40 at most. The price is width: about 3.0 standard errors at 2,000
   people, 3.2 at 10,000 and 4.7 at 100. The Mac app's Stats.anytimeReach is the same. */
function anytimeReach(people, narrowestAt = 2000) {
    const alpha = 0.05;
    const tuned = -2 * Math.log(alpha) + Math.log(1 - 2 * Math.log(alpha));
    const r = tuned * Math.max(people, 1) / narrowestAt;
    return Math.sqrt(2 * (1 + 1 / r) * Math.log(Math.sqrt(1 + r) / alpha));
}

/* Net value per person, X = success × (value − offer cost), compared between the two groups.
   Only days whose deadline has passed are counted (r.mature), or those mature by `cutoff`. */
function groupStats(n, S, C, C2, V) {
    const mean = (S * V - C) / n;
    const ex2 = (V * V * S - 2 * V * C + C2) / n;
    return { n, S, C, mean, var: Math.max(0, ex2 - mean * mean), rate: S / n, given: S ? C / S : 0 };
}
function estimate(prog, cutoff = null) {
    if (!prog.daily) return null;
    const V = prog.value;
    const rows = prog.daily.filter(r => {
        if (!cutoff) return r.mature;
        const end = parseLocal(r.d); end.setDate(end.getDate() + 1 + prog.mature);
        return end <= cutoff;
    });
    const sum = (g, k) => rows.reduce((a, r) => a + r[k][g], 0);
    const t = groupStats(sum(0, 'n'), sum(0, 's'), sum(0, 'c'), sum(0, 'c2'), V);
    const c = groupStats(sum(1, 'n'), sum(1, 's'), sum(1, 'c'), sum(1, 'c2'), V);
    if (!t.n || !c.n) return null;
    const diff = t.mean - c.mean;
    const se = Math.sqrt(t.var / t.n + c.var / c.n);
    const reach = anytimeReach(t.n + c.n);
    return { t, c, nt: t.n, nc: c.n, diff, se, lo: diff - reach * se, hi: diff + reach * se, z: diff / se, p: 2 * (1 - normCdf(Math.abs(diff / se))) };
}
/* The estimate as it stood each morning, once at least 100 control people had finished. */
function runningSeries(prog) {
    const start = parseLocal(prog.start), end = parseLocal(meta.as_of);
    const out = [];
    for (let d = addDays(start, prog.mature + 1); d <= end; d = addDays(d, 1)) {
        const e = estimate(prog, d);
        if (e && e.nc >= 100) out.push({ d: addDays(d, dayShift), ...e });
    }
    const last = estimate(prog);
    if (last && (!out.length || last.nt !== out[out.length - 1].nt)) out.push({ d: asOf(), ...last });
    return out;
}
/* A difference in success rate, said plainly when it is within the noise. */
function rateGap(e) {
    const d = e.t.rate - e.c.rate;
    const se = Math.sqrt(e.t.rate * (1 - e.t.rate) / e.t.n + e.c.rate * (1 - e.c.rate) / e.c.n);
    return Math.abs(d) < 1.96 * se ? `${pts(d)}, within noise` : pts(d);
}
function feeFor(e) { return e && e.lo > 0 ? meta.fee_share * e.lo * e.nt : 0; }

/* ─── Policy simulator ─────────────────────────────────
   population: recent people, each with the model's chance (per mille) under every offer.
   Ignitris picks the offer with the most value after cost; a budget adds a price on spend (λ). */
function defaults(prog) {
    return {
        value: prog.value,
        maxRung: prog.rungs.length - 1,
        approval: meta.approval_over,
        budget: BUDGET[prog.id],
        control: progStatus(prog) === 'always' ? 10 : Math.round(prog.control_share * 100),
    };
}
const settingsOf = prog => ({ ...defaults(prog), ...(state.policy[prog.id] || {}) });

function simulate(prog, s) {
    const costs = prog.rungs.map(r => r.cost);
    const V = s.value, top = Math.min(s.maxRung, costs.length - 1), cur = prog.current;
    const pop = prog.population, n = pop.length;
    const share = Math.min(0.5, Math.max(0.05, s.control / 100));
    const perSend = prog.id === 'winback';
    const decided = prog.volume * (1 - share);
    function choose(lam) {
        let succ = 0, spend = 0, x = 0, x2 = 0, appr = 0;
        const mix = costs.map(() => 0);
        for (const row of pop) {
            let best = 0, bv = -Infinity;
            for (let k = 0; k <= top; k++) {
                const p = row[k] / 1000, v = p * (V - costs[k]) - lam * p * costs[k];
                if (v > bv + 1e-9) { bv = v; best = k; }
            }
            const p = row[best] / 1000, c = costs[best];
            succ += p; spend += p * c; x += p * (V - c); x2 += p * (V - c) ** 2; mix[best]++;
            if (c > s.approval) appr++;
        }
        return { succ: succ / n, spend: spend / n, x: x / n, x2: x2 / n, appr: appr / n, mix: mix.map(m => m / n), lam };
    }
    let r = choose(0), binding = false;
    if (s.budget > 0 && r.spend * decided > s.budget) {
        binding = true;
        let lo = 0, hi = 1;
        while (choose(hi).spend * decided > s.budget && hi < 1e5) hi *= 2;
        for (let i = 0; i < 36; i++) { const mid = (lo + hi) / 2; if (choose(mid).spend * decided > s.budget) lo = mid; else hi = mid; }
        r = choose(hi);
    }
    let bs = 0, bx = 0, bx2 = 0;
    for (const row of pop) { const p = row[cur] / 1000, c = costs[cur]; bs += p; bx += p * (V - c); bx2 += p * (V - c) ** 2; }
    bs /= n; bx /= n; bx2 /= n;
    const varT = r.x2 - r.x ** 2, varC = bx2 - bx ** 2;
    const gain = r.x - bx;
    // People needed for an 80% chance that the range clears zero by then: the gain has to sit 0.84 standard errors
    // beyond the range's reach, and the reach itself depends on how many people there are.
    let need = Infinity;
    if (gain > 0) {
        const per = (varT / (1 - share) + varC / share) / gain ** 2;
        need = 2.8 ** 2 * per;
        for (let i = 0; i < 40; i++) need = (anytimeReach(need) + 0.84) ** 2 * per;
    }
    return {
        ...r, binding, share, decided, gain, need, perSend,
        baseSucc: bs, baseGiven: costs[cur],
        givenPer: r.succ ? r.spend / r.succ : 0,
        totalGain: gain * decided, totalSpend: r.spend * decided,
        apprPerDay: perSend ? null : r.appr * decided / 30, apprPerSend: perSend ? r.appr * decided : null,
        days: perSend ? null : need / (prog.volume / 30),
        sends: perSend ? need / prog.volume : null,
    };
}

/* ─── Program, person and action state ─────────────── */
const progStatus = prog => state.status[prog.id] || (prog.status === 'running' ? 'pilot' : prog.status);
const progStart = prog => prog.start ? at(prog.start) : null;
const pilotDays = prog => prog.start ? daysBetween(parseLocal(prog.start), parseLocal(meta.as_of)) : 0;
function likelyClear(prog) {
    const sim = simulate(prog, settingsOf(prog));
    if (!isFinite(sim.need)) return null;
    if (sim.perSend) return { sends: Math.ceil(sim.sends) };
    return { date: addDays(progStart(prog) || asOf(), Math.ceil(sim.days)), days: Math.ceil(sim.days) };
}
function nextSend() {
    // Come-back emails go out on the first Tuesday of the month.
    const n = asOf();
    let d = new Date(n.getFullYear(), n.getMonth() + 1, 1, 10, 0);
    while (d.getDay() !== 2) d = addDays(d, 1);
    return d;
}

function approvalOf(p) {
    if (!p.approval) return null;
    if (p.approval.status !== 'pending') return p.approval.status;
    return state.approvals[p.id]?.status || 'pending';
}
function fallbackRung(p) {
    const prog = P[p.program];
    let best = 0, bv = -Infinity;
    prog.rungs.forEach((r, k) => {
        if (r.cost > meta.approval_over) return;
        const v = p.chances[k] / 100 * (prog.value - r.cost);
        if (v > bv + 1e-9) { bv = v; best = k; }
    });
    return best;
}
function givenOf(p) {
    const o = state.overrides[p.id];
    if (o) return o.given;
    if (approvalOf(p) === 'declined') return fallbackRung(p);
    return p.given;
}
function statusOf(p) {
    const intro = p.program === 'intro';
    switch (p.outcome) {
        case 'waiting': return { key: 'waiting', label: 'Not decided yet' };
        case 'open': {
            // Decided this morning but not sent yet: say what it is waiting for.
            const a = ACTION_BY_PERSON[p.id];
            if (a && a.status === 'approval' && approvalOf(p) === 'pending') return { key: 'open', label: 'Waiting for approval' };
            if (a && (a.status === 'approval' || a.status === 'scheduled')) return { key: 'open', label: `Goes out at 10:00` };
            if (intro) return { key: 'open', label: 'Offer out' };
            if (p.timeline.some(e => /Accepted the offer|Decided to stay/.test(e[2]))) return { key: 'open', label: 'Stayed so far' };
            return { key: 'open', label: p.channel === 'call' ? 'On the call list' : 'Offer made' };
        }
        case 'joined':  return { key: 'won', label: 'Joined' };
        case 'kept':    return { key: 'won', label: 'Stayed' };
        case 'lost':    return { key: 'lost', label: "Didn't join" };
        case 'left':    return { key: 'lost', label: 'Left' };
        default:        return { key: 'open', label: p.outcome };
    }
}
/* Staff can change an offer until it has gone out: not decided yet, waiting for approval or the 10:00 send, or on the call list. */
const canChange = p => {
    if (p.group !== 'ignitris') return false;
    if (p.outcome === 'waiting') return true;
    const a = ACTION_BY_PERSON[p.id];
    return !!a && ['approval', 'scheduled', 'call'].includes(a.status);
};

function actionRows() {
    return data.actions.map(a => {
        const p = PEOPLE[a.person];
        let status = a.status;
        const ap = approvalOf(p);
        if (a.status === 'approval' && ap !== 'pending') status = 'scheduled';
        return { a, p, prog: P[a.program], status, ap, given: givenOf(p), decidedBy: a.status === 'approval' && ap !== 'pending' ? state.approvals[p.id] : null };
    });
}
const pendingCount = () => actionRows().filter(r => r.status === 'approval').length;

/* ─── Init ─────────────────────────────────────────── */
document.addEventListener('DOMContentLoaded', () => {
    loadState();
    buildIndexRows();
    initNavigation();
    initPeople();
    initActions();
    initPolicy();
    initSources();
    initDrawer();
    $('btn-print').addEventListener('click', () => window.print());
    $('btn-reset-demo').addEventListener('click', resetDemo);
    loadData();

    const gate = $('gate');
    const gateOpen = gate && gate.style.display !== 'none';
    if (gateOpen) window.addEventListener('ignitris:unlocked', () => typeTitle(activeTitle()), { once: true });
    else typeTitle(activeTitle());
});

async function loadData() {
    try {
        const res = await fetch('sample_data.json');
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        data = await res.json();
        meta = data.meta;
        data.programs.forEach(p => { P[p.id] = p; });
        data.people.forEach(p => { PEOPLE[p.id] = p; });
        data.actions.forEach(a => { ACTION_BY_PERSON[a.person] = a; });
        computeShift(meta.as_of);
        fillClubSelect();
        renderAll();
        fillPolicyForm();
        const { view, sub } = fromHash();
        if (view === 'programs' && sub && P[sub]) selectProgram(sub, { type: false });
        if (view === 'actions' && sub && ACT_LABEL[sub]) setActionFilter(sub);
    } catch (err) {
        console.error('Failed to load sample_data.json', err);
    }
}

function renderAll() {
    if (!data) return;
    renderStatus();
    renderOverview();
    renderProgram();
    renderPeople();
    renderActions();
    renderSources();
    renderReport();
    if (ui.drawer) renderDrawer();
}

function resetDemo() {
    state = blankState();
    saveState();
    ui.upload = null;
    $('upload-result').innerHTML = '';
    Object.keys(prevValues).forEach(k => delete prevValues[k]);
    renderAll();
    fillPolicyForm();
    toast('Demo reset: approvals, overrides and settings are back to the sample.');
}

/* ─── Navigation: pills, index row, URL hash ───────── */
function buildIndexRows() {
    document.querySelectorAll('.view').forEach(view => {
        const row = view.querySelector('.index-row');
        if (!row) return;
        const here = view.dataset.index;
        row.innerHTML = VIEWS.map((v, i) => {
            const active = v.index === here;
            const label = active ? `[${v.index}]` : v.index;
            const rule = i < VIEWS.length - 1 ? `<span class="rule${active ? ' long' : ''}"></span>` : '';
            return `<button class="${active ? 'active' : ''}" data-view="${v.id}" title="${v.name}" aria-label="${v.index} ${v.name}">${label}</button>${rule}`;
        }).join('');
    });
}
function initNavigation() {
    document.addEventListener('click', e => {
        const btn = e.target.closest('[data-view]');
        if (!btn) return;
        e.preventDefault();
        goTo(btn.dataset.view, btn.dataset.sub);
    });
    window.addEventListener('hashchange', () => { const { view, sub } = fromHash(); switchView(view, sub); });
    const { view, sub } = fromHash();
    if (view !== 'overview') switchView(view, sub, { silent: true });
}
function fromHash() {
    const [v, sub] = location.hash.replace('#', '').split('/');
    return { view: VIEWS.some(x => x.id === v) ? v : 'overview', sub };
}
function goTo(view, sub) {
    const hash = `#${view}${sub ? '/' + sub : ''}`;
    if (location.hash === hash) switchView(view, sub);
    else location.hash = hash;
}
function switchView(viewId, sub, { silent = false } = {}) {
    if (!VIEWS.some(v => v.id === viewId)) viewId = 'overview';
    if (ui.drawer) closeDrawer();
    document.querySelectorAll('.tabs .pill').forEach(p => {
        const on = p.dataset.view === viewId;
        p.classList.toggle('active', on);
        if (on) p.setAttribute('aria-current', 'page'); else p.removeAttribute('aria-current');
    });
    document.querySelectorAll('.view').forEach(v => v.classList.toggle('active', v.id === `view-${viewId}`));
    if (data && viewId === 'programs' && sub && P[sub] && sub !== ui.program) selectProgram(sub, { type: false });
    if (data && viewId === 'actions' && sub && ACT_LABEL[sub]) setActionFilter(sub);
    window.scrollTo(0, 0);
    if (!silent) typeTitle(activeTitle());
    requestAnimationFrame(() => Object.values(charts).forEach(c => c.resize()));
}
const activeTitle = () => document.querySelector('.view.active .display');

/* Headline types itself in, one letter at a time. */
let typingTimer = null;
function typeTitle(el) {
    if (!el) return;
    if (!el.dataset.text) {
        el.dataset.text = el.textContent.trim();
        el.setAttribute('aria-label', el.dataset.text);
        el.innerHTML = el.dataset.text.split(' ').map(word =>
            `<span class="word" aria-hidden="true">${[...word].map(c => `<span class="ch">${esc(c)}</span>`).join('')}</span>`
        ).join(' ');
    }
    if (reduceMotion()) return;
    clearInterval(typingTimer);
    const chars = [...el.querySelectorAll('.ch')];
    chars.forEach(c => c.classList.remove('on', 'next'));
    el.classList.add('typing');
    let i = 0;
    typingTimer = setInterval(() => {
        if (i > 0) chars[i - 1].classList.replace('next', 'on');
        if (i < chars.length) chars[i].classList.add('next');
        i++;
        if (i > chars.length) { clearInterval(typingTimer); el.classList.remove('typing'); }
    }, 38);
}
function setDisplay(el, text, type) {
    if (el.dataset.text === text) return;
    delete el.dataset.text;
    el.classList.remove('typing');
    el.textContent = text;
    if (type) typeTitle(el);
    else { el.dataset.text = text; el.setAttribute('aria-label', text); el.innerHTML = text.split(' ').map(w => `<span class="word" aria-hidden="true">${[...w].map(c => `<span class="ch">${esc(c)}</span>`).join('')}</span>`).join(' '); }
}

/* ─── Shared bits ──────────────────────────────────── */
function renderStatus() {
    const d = asOf();
    $('status-asof').textContent = `${dayLabel(d)}, ${clock(d)}`;
    $('foot-updated').textContent = `Data as of ${dateFull(d)}, ${clock(d)}`;
    const n = pendingCount();
    $('tab-count-actions').textContent = n ? n : '';
}
function spec(id, columns) {
    const el = $(id);
    if (!el) return;
    el.innerHTML = columns.map(([k, ...vals]) =>
        `<div><span class="k">${esc(k)}</span>${vals.map(v => `<span>→ ${esc(v)}</span>`).join('')}</div>`
    ).join('');
}
function chip(status) {
    const s = STATUS[status] || { label: status };
    return `<span class="chip chip-${status}"><i></i>${s.label}</span>`;
}
let toastTimer = null;
function toast(msg) {
    const t = $('toast');
    t.textContent = msg;
    t.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove('show'), 3600);
}
function download(name, rows) {
    const csv = rows.map(r => r.map(v => {
        const s = String(v ?? '');
        return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
    }).join(',')).join('\n');
    const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv' }));
    const a = document.createElement('a');
    a.href = url; a.download = name;
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
}
const resultLine = (prog, e) => {
    if (!e) return 'No results yet';
    return `${usdS(e.diff, 2)} per ${prog.person}`;
};

/* ─── 0.1 Overview ─────────────────────────────────── */
function renderOverview() {
    const intro = P.intro, e = estimate(intro);
    const statuses = data.programs.map(progStatus);
    const count = k => statuses.filter(s => s === k).length;
    const pend = pendingCount();
    $('ov-lede').textContent = `${meta.workspace} runs ${meta.clubs.length} clubs. Ignitris decides who gets an intro offer or a save offer, and keeps a random 20% of people on the old rule so every result is measured against it.`;
    spec('spec-overview', [
        ['Workspace', meta.workspace, `${meta.clubs.length} clubs, ${fmt(meta.members)} members`],
        ['Programs', [count('proven') && `${count('proven')} proven`, count('always') && `${count('always')} always on`].filter(Boolean).join(', ') || 'None proven yet', [count('pilot') && `${count('pilot')} in pilot`, count('draft') && `${count('draft')} draft`].filter(Boolean).join(', ') || '—'],
        ['Today', `${fmt(data.actions.length)} decisions`, pend ? `${pend} for approval` : 'Nothing waiting'],
    ]);

    const fee = feeFor(e);
    const cards = [
        { k: 'Extra value from intro offers', v: e.diff * e.nt, f: v => usdS(v), sub: `95% range ${usdS(e.lo * e.nt)} to ${usdS(e.hi * e.nt)}` },
        { k: `Given per ${intro.success_noun}`, v: e.t.given, f: v => usd(v, 2), sub: `Today's rule ${usd(e.c.given, 2)} · ${pct(1 - e.t.given / e.c.given, 0)} less` },
        { k: 'Joined within 14 days', v: e.t.rate, f: v => pct(v), sub: `Today's rule ${pct(e.c.rate)} · ${rateGap(e)}` },
        { k: 'Ignitris fee to date', v: fee, f: v => usd(v), sub: '20% of the low end of the range' },
    ];
    const wrap = $('ov-cards');
    if (!wrap.children.length) {
        wrap.innerHTML = cards.map((c, i) => `
            <div class="card rise${i ? ' d' + i : ''}">
                <div class="card-top"><span class="card-idx">0${i + 1}/</span><span class="label">${esc(c.k)}</span></div>
                <div class="card-value" id="ov-card-${i}">—</div>
                <div class="card-sub" id="ov-card-sub-${i}"></div>
            </div>`).join('');
    }
    cards.forEach((c, i) => { countUp(`ov-card-${i}`, c.v, c.f); $(`ov-card-sub-${i}`).textContent = c.sub; });

    const clear = intro.clear_since ? at(intro.clear_since) : null;
    $('ov-proof-note').textContent = `Each point uses only leads whose 14 days were up by that morning, so nothing still in play counts. ${clear ? `The whole range has stayed above zero since ${dayLabel(clear)}.` : ''}`;
    $('ov-facts').innerHTML = `
        <div class="fact"><span class="label">Gain per lead</span><b>${usdS(e.diff, 2)}</b></div>
        <div class="fact"><span class="label">95% range</span><b>${usdS(e.lo, 2)} to ${usdS(e.hi, 2)}</b></div>
        <div class="fact"><span class="label">Result</span><b>${clear ? `Clear since ${dayLabel(clear)}` : 'Not clear yet'}</b></div>`;
    const series = runningSeries(intro);
    bandChart('ov', 'ov-chart', 'ov-tip', series, clear ? series.findIndex(s => sameDay(s.d, clear)) : -1, intro);

    $('ov-programs').innerHTML = data.programs.map((prog, i) => {
        const st = progStatus(prog), pe = estimate(prog);
        let result;
        if (pe) {
            const clearNow = pe.lo > 0;
            result = `<span><b>${usdS(pe.diff, 2)}</b> per ${prog.person}</span><small>${clearNow ? `Clear${prog.clear_since ? ' since ' + dayLabel(at(prog.clear_since)) : ''} · range ${usdS(pe.lo, 2)} to ${usdS(pe.hi, 2)}` : `Not clear yet · range ${usdS(pe.lo, 2)} to ${usdS(pe.hi, 2)}`}</small>`;
        } else {
            const sim = simulate(prog, settingsOf(prog));
            result = `<span><b>${usdS(sim.gain, 2)}</b> per ${prog.person}</span><small>Projected for ${fmt(prog.volume)} ${prog.people} on the next email</small>`;
        }
        return `
        <button class="prog-row" data-view="programs" data-sub="${prog.id}">
            <span class="card-idx">0${i + 1}/</span>
            <span class="prog-name">${esc(prog.name)}<small>${esc(prog.who)}</small></span>
            <span>${chip(st)}</span>
            <span class="prog-result">${result}</span>
            <span class="arrow" aria-hidden="true">→</span>
        </button>`;
    }).join('');

    renderTodo();
}

function renderTodo() {
    const items = [];
    const rows = actionRows();
    const pend = rows.filter(r => r.status === 'approval').length;
    const calls = rows.filter(r => r.status === 'call').length;
    if (pend) items.push({ text: `${plural(pend, 'offer is', 'offers are')} over $${meta.approval_over} and need${pend === 1 ? 's' : ''} a manager's yes before the 10:00 send. If nobody decides, the best offer under $${meta.approval_over} goes out instead.`, view: 'actions', sub: 'approval', cta: 'Review' });
    if (calls) items.push({ text: `${plural(calls, 'member', 'members')} asked to cancel online overnight. ${calls === 1 ? 'They are' : 'They are'} on this morning's call list with the offer to make.`, view: 'actions', sub: 'call', cta: 'Open list' });
    const intro = P.intro;
    if (progStatus(intro) === 'proven') items.push({ text: `Intro offers has been clear since ${dayLabel(at(intro.clear_since))}. Switch it to always on, with 10% of leads kept on today's rule so the result stays measured.`, view: 'programs', sub: 'intro', cta: 'Decide' });
    const wb = P.winback;
    if (progStatus(wb) === 'draft') {
        const sim = simulate(wb, settingsOf(wb));
        items.push({ text: `The win-backs draft is ready. Projected ${usdS(sim.gain, 2)} per former member on the next come-back email to ${fmt(wb.volume)} people.`, view: 'programs', sub: 'winback', cta: 'Review' });
    }
    const sv = P.saves, lc2 = likelyClear(sv), se = estimate(sv);
    if (se && se.lo <= 0) items.push({ text: `Cancel saves is ${pilotDays(sv)} days in and not clear yet. At ${fmt(sv.volume)} requests a month it is likely to clear by ${lc2 ? dayYear(lc2.date) : 'a later date'}.`, view: 'programs', sub: 'saves', cta: 'See why' });
    $('ov-todo').innerHTML = items.map((it, i) => `
        <div class="todo-row">
            <span class="card-idx">0${i + 1}/</span>
            <p>${esc(it.text)}</p>
            <button class="btn small ghost" data-view="${it.view}" data-sub="${it.sub}">${it.cta}</button>
        </div>`).join('') || '<p class="muted">Nothing is waiting on a person.</p>';
}

/* ─── 0.2 Programs ─────────────────────────────────── */
function selectProgram(id, { type = true } = {}) {
    ui.program = id;
    renderProgram(type);
}
function renderProgram(type = false) {
    const prog = P[ui.program];
    const st = progStatus(prog);
    const e = estimate(prog);

    $('prog-tabs').innerHTML = data.programs.map(p => `
        <button class="pill${p.id === prog.id ? ' active' : ''}" data-view="programs" data-sub="${p.id}" ${p.id === prog.id ? 'aria-current="true"' : ''}>
            <span class="dot st-${progStatus(p)}"></span>${esc(p.name)}
        </button>`).join('');

    setDisplay($('prog-title'), prog.name.replace(/(^|[\s-])\w/g, m => m.toUpperCase()), type && document.getElementById('view-programs').classList.contains('active'));
    $('prog-lede').textContent = `${prog.who}. Decided ${lc(prog.decides)}. Counted as a success: ${lc(prog.success)}.`;

    const split = `${100 - Math.round(settingsOf(prog).control)}% Ignitris`;
    if (prog.start) {
        const clear = prog.clear_since ? at(prog.clear_since) : null;
        spec('spec-program', [
            ['Status', STATUS[st].label, st === 'proven' || st === 'always' ? `Clear since ${dayLabel(clear)}` : e && e.lo > 0 ? 'Clear' : 'Not clear yet'],
            ['Started', dayLabel(progStart(prog)), `${pilotDays(prog)} days ago`],
            ['Split', split, `${Math.round(settingsOf(prog).control)}% today's rule`],
        ]);
    } else {
        spec('spec-program', [
            ['Status', STATUS[st].label, st === 'pilot' ? `First email ${dayLabel(nextSend())}` : 'Projection only'],
            ['Reach', `${fmt(prog.volume)} ${prog.people}`, prog.volume_label],
            ['Split', split, `${Math.round(settingsOf(prog).control)}% today's rule`],
        ]);
    }

    renderStepper(prog, st);

    // Result
    const hasResult = !!e;
    $('prog-result-block').hidden = !hasResult;
    $('prog-mix-block').hidden = !hasResult;
    $('prog-cal-block').hidden = !hasResult;
    $('prog-club-block').hidden = !hasResult;
    $('prog-fair-block').hidden = !prog.fairness;
    if (hasResult) renderResult(prog, e);
    if (hasResult) renderMix(prog);
    if (hasResult) renderCalibration(prog);
    if (hasResult) renderClubs(prog);
    if (prog.fairness) renderFairness(prog);
    // The form belongs to one program; refill it when the program changes, otherwise keep any unsaved edits.
    if ($('prog-settings').dataset.prog !== prog.id) fillPolicyForm();
    else renderProjection();
    renderLog(prog);
}

function renderStepper(prog, st) {
    const step = STATUS[st].step;
    const ch = prog.changes || [];
    const firstChange = ch.length ? at(ch[0].t) : null;
    const dates = [
        firstChange ? dayLabel(firstChange) : '',
        prog.start ? dayLabel(progStart(prog)) : st === 'pilot' ? dayLabel(nextSend()) : 'Needs your approval',
        prog.clear_since ? dayLabel(at(prog.clear_since)) : prog.start ? 'When the range clears zero' : '',
        st === 'always' ? sessionDate(prog.id, 'always on') : 'Keeps a 10% control',
    ];
    $('prog-stepper').innerHTML = STEPS.map((s, i) => `
        <li class="${i < step ? 'done' : i === step ? 'current' : ''}">
            <span class="step-dot"></span>
            <span class="step-name">${s}</span>
            <small>${esc(dates[i])}</small>
        </li>`).join('');

    const act = $('prog-stage-action');
    if (st === 'proven') {
        act.innerHTML = `<button class="btn" id="btn-stage">Switch to always on</button>`;
        $('btn-stage').addEventListener('click', () => confirmStage(prog, 'always'));
    } else if (st === 'draft') {
        act.innerHTML = `<button class="btn" id="btn-stage">Approve the pilot</button>`;
        $('btn-stage').addEventListener('click', () => confirmStage(prog, 'pilot'));
    } else if (st === 'pilot' && prog.start) {
        const lcl = likelyClear(prog);
        act.innerHTML = `<p class="stage-note">${lcl ? `Likely clear by <b>${dayYear(lcl.date)}</b> at today's volume.` : 'Not enough difference to prove at this volume.'} Change the control share below to see how it moves.</p>`;
    } else if (st === 'pilot') {
        act.innerHTML = `<p class="stage-note">Approved. The first email goes out <b>${dayLabel(nextSend())}</b>, with ${Math.round(settingsOf(prog).control)}% kept on today's email.</p>`;
    } else {
        act.innerHTML = `<p class="stage-note">Always on since <b>${esc(sessionDate(prog.id, 'always on'))}</b>. ${Math.round(settingsOf(prog).control)}% of ${prog.people} stay on today's rule.</p>`;
    }
}
function sessionDate(program, word) {
    const entry = [...state.log].reverse().find(l => l.program === program && l.what.toLowerCase().includes(word));
    return entry ? dayLabel(new Date(entry.t)) : '';
}
function confirmStage(prog, to) {
    const act = $('prog-stage-action');
    const text = to === 'always'
        ? `Keep 10% of ${prog.people} on today's rule from tomorrow, and bill monthly on the proven gain.`
        : `Start with the next come-back email on ${dayLabel(nextSend())}. 20% of ${prog.people} keep today's email. A ${prog.success_noun} counts as worth $${settingsOf(prog).value}.`;
    act.innerHTML = `<p class="stage-note">${esc(text)}</p><div class="confirm"><button class="btn" id="btn-stage-yes">Confirm</button><button class="link-btn" id="btn-stage-no">Cancel</button></div>`;
    $('btn-stage-no').addEventListener('click', () => renderStepper(prog, progStatus(prog)));
    $('btn-stage-yes').addEventListener('click', () => {
        state.status[prog.id] = to;
        if (to === 'always') {
            state.policy[prog.id] = { ...(state.policy[prog.id] || {}), control: 10 };
            addLog(prog.id, 'Switched to always on. 10% of leads stay on today\'s rule so the result stays measured.');
            toast('Intro offers is now always on, with a 10% control group.');
        } else {
            addLog(prog.id, `Approved the pilot for the next come-back email. A ${prog.success_noun} is worth $${settingsOf(prog).value}.`);
            toast(`Win-backs pilot approved. It starts with the ${dayLabel(nextSend())} email.`);
        }
        saveState();
        renderAll();
        fillPolicyForm();
    });
}

function renderResult(prog, e) {
    const st = progStatus(prog);
    const clear = prog.clear_since ? at(prog.clear_since) : null;
    const isClear = e.lo > 0;
    $('prog-result-title').textContent = isClear ? `${prog.name} beat today's rule` : `${prog.name} against today's rule`;
    $('prog-result-note').textContent = `${prog.people[0].toUpperCase() + prog.people.slice(1)} are counted once their ${prog.mature} days are up. Net value per ${prog.person} is the value of each ${prog.success_noun} ($${prog.value}) minus the offer given, so a cheaper offer that works as well counts as a gain. The line starts once 100 ${prog.people} in the control group had finished.`;
    $('prog-chart-label').textContent = `Gain per ${prog.person}, as results came in`;
    const lcl = !isClear ? likelyClear(prog) : null;
    $('prog-facts').innerHTML = `
        <div class="fact"><span class="label">Gain per ${prog.person}</span><b>${usdS(e.diff, 2)}</b></div>
        <div class="fact"><span class="label">95% range</span><b>${usdS(e.lo, 2)} to ${usdS(e.hi, 2)}</b></div>
        <div class="fact"><span class="label">${isClear ? 'Result' : 'Likely clear by'}</span><b>${isClear ? (clear ? `Clear since ${dayLabel(clear)}` : 'Clear') : lcl ? dayYear(lcl.date) : 'Not in sight'}</b></div>`;
    const series = runningSeries(prog);
    bandChart('prog', 'prog-chart', 'prog-tip', series, clear ? series.findIndex(s => sameDay(s.d, clear)) : -1, prog);

    const rows = [
        [`${prog.people[0].toUpperCase() + prog.people.slice(1)} counted`, fmt(e.t.n), fmt(e.c.n), ''],
        [prog.success, pct(e.t.rate), pct(e.c.rate), pts(e.t.rate - e.c.rate)],
        [`Given per ${prog.success_noun}`, usd(e.t.given, 2), usd(e.c.given, 2), usdS(e.t.given - e.c.given, 2)],
        [`Net value per ${prog.person}`, usd(e.t.mean, 2), usd(e.c.mean, 2), `<b>${usdS(e.diff, 2)}</b>`],
    ];
    const fee = feeFor(e);
    $('prog-compare').innerHTML = `
        <table class="table plain">
            <thead><tr><th></th><th class="num">Ignitris</th><th class="num">Today's rule</th><th class="num">Difference</th></tr></thead>
            <tbody>${rows.map(r => `<tr><td>${esc(r[0])}</td><td class="num mono">${r[1]}</td><td class="num mono muted">${r[2]}</td><td class="num mono">${r[3]}</td></tr>`).join('')}</tbody>
        </table>
        <p class="table-foot">${isClear
            ? `Extra value so far: ${usdS(e.diff * e.nt)} across ${fmt(e.nt)} ${prog.people} (95% range ${usdS(e.lo * e.nt)} to ${usdS(e.hi * e.nt)}). Fee: 20% of the low end, ${usd(fee)}.`
            : `The range still includes zero, so there is no fee for this program yet.`}</p>`;
}

function renderMix(prog) {
    const mi = prog.mix.ignitris, mc = prog.mix.control;
    const ti = mi.reduce((a, b) => a + b, 0), tc = mc.reduce((a, b) => a + b, 0);
    const rs = prog.rung_stats.ignitris;
    const none = mi[0] / ti, top = mi[mi.length - 1] / ti;
    $('prog-mix-note').textContent = `Today's rule gives every ${prog.person} the same offer: ${lc(prog.rungs[prog.current].label)}. Ignitris gave ${pct(none, 0)} no offer and ${pct(top, 0)} the biggest one.`;
    $('prog-mix').innerHTML = `
        <table class="table plain">
            <thead><tr><th>Offer</th><th class="num">Cost if they say yes</th><th>Ignitris</th><th>Today's rule</th><th class="num">${esc(prog.success)}, when given</th></tr></thead>
            <tbody>${prog.rungs.map((r, k) => `
                <tr>
                    <td>${esc(r.label)}${k === prog.current ? '<i class="flag">Today\'s rule</i>' : ''}<small class="sub">${esc(r.note)}</small></td>
                    <td class="num mono">${price(r.cost)}</td>
                    <td><span class="hbar"><i style="width:${(mi[k] / ti * 100).toFixed(1)}%"></i></span><span class="mono hbar-v">${pct(mi[k] / ti, 0)}</span></td>
                    <td><span class="hbar quiet"><i style="width:${(mc[k] / tc * 100).toFixed(1)}%"></i></span><span class="mono hbar-v muted">${pct(mc[k] / tc, 0)}</span></td>
                    <td class="num mono">${rs[k][0] ? `${pct(rs[k][1] / rs[k][0])} <span class="muted">of ${fmt(rs[k][0])}</span>` : '<span class="muted">—</span>'}</td>
                </tr>`).join('')}
            </tbody>
        </table>
        <p class="table-foot">Success rates differ by offer partly because Ignitris gives bigger offers to people who were less likely to say yes. The fair comparison is the whole group against today's rule, above.</p>`;
}

function renderCalibration(prog) {
    const pts2 = prog.calibration.map(([p, a, n]) => ({ x: p, y: a, n }));
    const n = pts2.reduce((a, b) => a + b.n, 0);
    const gap = pts2.reduce((a, b) => a + Math.abs(b.x - b.y) * b.n, 0) / n;
    $('prog-cal-note').textContent = `People decided by Ignitris, sorted by the chance it gave them and cut into ten equal groups. If the chances are honest, each dot sits on the line.`;
    $('prog-cal-facts').innerHTML = `
        <div class="fact"><span class="label">People checked</span><b>${fmt(n)}</b></div>
        <div class="fact"><span class="label">Average gap</span><b>${gap.toFixed(1)} pts</b></div>
        <div class="fact"><span class="label">Groups</span><b>10 of ${fmt(Math.round(n / 10))}</b></div>`;
    calChart(pts2, prog);
}

function renderClubs(prog) {
    const V = prog.value;
    const rows = prog.by_club.map(c => {
        const t = groupStats(c.n[0], c.s[0], c.c[0], c.c2[0], V), k = groupStats(c.n[1], c.s[1], c.c[1], c.c2[1], V);
        const diff = t.mean - k.mean, se = Math.sqrt(t.var / t.n + k.var / k.n), reach = anytimeReach(t.n + k.n);
        return { club: c.club, t, k, diff, lo: diff - reach * se, hi: diff + reach * se };
    });
    const lo = Math.min(...rows.map(r => r.lo), 0), hi = Math.max(...rows.map(r => r.hi), 0);
    const x = v => ((v - lo) / (hi - lo) * 100).toFixed(2);
    $('prog-clubs').innerHTML = `
        <table class="table plain">
            <thead><tr><th>Club</th><th class="num">${esc(prog.people[0].toUpperCase() + prog.people.slice(1))}</th><th class="num">${esc(prog.success_verb[0].toUpperCase() + prog.success_verb.slice(1))}</th><th class="num">Given per ${esc(prog.success_noun)}</th><th class="num">Gain per ${esc(prog.person)}</th><th class="range-col">95% range <span class="muted">${usdS(lo)} to ${usdS(hi)}</span></th></tr></thead>
            <tbody>${rows.map(r => `
                <tr>
                    <td>${esc(r.club)}</td>
                    <td class="num mono">${fmt(r.t.n)} <span class="muted">/ ${fmt(r.k.n)}</span></td>
                    <td class="num mono">${pct(r.t.rate)} <span class="muted">/ ${pct(r.k.rate)}</span></td>
                    <td class="num mono">${usd(r.t.given, 2)} <span class="muted">/ ${usd(r.k.given, 2)}</span></td>
                    <td class="num mono">${usdS(r.diff, 2)}</td>
                    <td class="range-col"><span class="range"><i class="zero" style="left:${x(0)}%"></i><i class="span" style="left:${x(r.lo)}%;width:${(x(r.hi) - x(r.lo)).toFixed(2)}%"></i><i class="mid" style="left:${x(r.diff)}%"></i></span></td>
                </tr>`).join('')}
            </tbody>
        </table>
        <p class="table-foot">Ignitris / today's rule. The bar shows each club's 95% range; the thin line is zero.</p>`;
}

function renderFairness(prog) {
    const avg = prog.fairness.reduce((a, r) => a + r[2] * r[1], 0) / prog.fairness.reduce((a, r) => a + r[1], 0);
    $('prog-fair').innerHTML = `
        <table class="table plain">
            <thead><tr><th>Age band</th><th class="num">${esc(prog.people[0].toUpperCase() + prog.people.slice(1))} decided</th><th class="num">Average offer</th><th class="num">Given no offer</th><th class="num">Against the average</th></tr></thead>
            <tbody>${prog.fairness.map(r => `
                <tr><td>${esc(r[0])}</td><td class="num mono">${fmt(r[1])}</td><td class="num mono">${usd(r[2], 2)}</td><td class="num mono">${pct(r[3])}</td><td class="num mono">${usdS(r[2] - avg, 2)}</td></tr>`).join('')}
            </tbody>
        </table>
        <p class="table-foot">Average offer across all bands: ${usd(avg, 2)}. A band more than $10 away from it would be flagged for review.</p>`;
}

function renderLog(prog) {
    const entries = [
        ...(prog.changes || []).map(c => ({ t: at(c.t), who: c.who, what: c.what })),
        ...state.log.filter(l => l.program === prog.id).map(l => ({ t: new Date(l.t), who: l.who, what: l.what, mine: true })),
    ].sort((a, b) => b.t - a.t);
    $('prog-log').innerHTML = entries.map(en => `
        <div class="log-row${en.mine ? ' mine' : ''}">
            <span class="time mono">${esc(when(en.t))}</span>
            <span class="who">${esc(en.who)}</span>
            <span class="what">${esc(en.what)}</span>
        </div>`).join('');
}

/* Settings form and projection */
function initPolicy() {
    $('prog-settings').addEventListener('input', () => renderProjection());
    $('prog-settings').addEventListener('change', () => renderProjection());
    $('prog-settings').addEventListener('submit', e => e.preventDefault());
    $('btn-save-policy').addEventListener('click', savePolicy);
    $('btn-reset-policy').addEventListener('click', fillPolicyForm);
}
function fillPolicyForm() {
    if (!data) return;
    const prog = P[ui.program], s = settingsOf(prog);
    $('prog-settings').dataset.prog = prog.id;
    $('policy-foot').textContent = prog.id === 'winback'
        ? 'Saved settings apply to the next come-back email. Emails already sent don\'t change.'
        : 'Saved settings apply from tomorrow\'s 06:00 run. Decisions already made don\'t change.';
    const perSend = prog.id === 'winback';
    $('prog-policy-title').textContent = prog.start ? 'Settings and projection' : 'Settings and projection';
    $('prog-policy-note').textContent = prog.start
        ? `Change a setting and the projection for the ${perSend ? 'next email' : 'next 30 days'} updates straight away, from ${fmt(prog.population.length)} recent ${prog.people} and the chances Ignitris gave them.`
        : `Built from ${fmt(prog.population.length)} former members and the last four come-back emails. Nothing has been sent yet.`;
    $('prog-settings').innerHTML = `
        <div class="field">
            <label for="pol-value">${esc(prog.value_label)}</label>
            <div class="input-pre"><span>$</span><input type="number" id="pol-value" min="1" step="1" value="${s.value}"></div>
            <small>${esc(prog.value_note)}</small>
        </div>
        <div class="field">
            <label for="pol-max">Biggest offer allowed</label>
            <select class="select" id="pol-max">${prog.rungs.map((r, k) => `<option value="${k}" ${k === s.maxRung ? 'selected' : ''}>${esc(r.label)} · ${price(r.cost)}</option>`).join('')}</select>
            <small>Ignitris never goes above this, whatever the numbers say.</small>
        </div>
        <div class="field">
            <label for="pol-approval">Ask a manager for offers over</label>
            <div class="input-pre"><span>$</span><input type="number" id="pol-approval" min="0" step="1" value="${s.approval}"></div>
            <small>Offers above this wait for a yes. If nobody answers, the best offer under it goes out.</small>
        </div>
        <div class="field">
            <label for="pol-budget">${perSend ? 'Budget per email' : 'Monthly budget for offers'}</label>
            <div class="input-pre"><span>$</span><input type="number" id="pol-budget" min="0" step="500" value="${s.budget}"></div>
            <small>Counts only offers people take up. Set 0 for no limit.</small>
        </div>
        <div class="field">
            <label for="pol-control">Control group</label>
            <div class="slider"><input type="range" id="pol-control" min="5" max="50" step="5" value="${s.control}"><output id="pol-control-out">${s.control}%</output></div>
            <small>Kept on today's rule so the result can be measured. A bigger share proves it sooner and costs more while it runs.</small>
        </div>`;
    renderProjection();
}
function readForm() {
    const prog = P[ui.program], d = settingsOf(prog);
    const v = id => { const el = $(id); return el ? Number(el.value) : NaN; };
    const s = {
        value: v('pol-value'), maxRung: v('pol-max'), approval: v('pol-approval'), budget: v('pol-budget'), control: v('pol-control'),
    };
    Object.keys(s).forEach(k => { if (!Number.isFinite(s[k])) s[k] = d[k]; });
    s.control = Math.min(50, Math.max(5, s.control));
    s.maxRung = Math.min(prog.rungs.length - 1, Math.max(0, Math.round(s.maxRung)));
    s.budget = Math.max(0, s.budget);
    s.approval = Math.max(0, s.approval);
    return s;
}
function renderProjection() {
    if (!data || !$('pol-value')) return;
    const prog = P[ui.program];
    const s = readForm(), saved = settingsOf(prog);
    const out = $('pol-control-out');
    if (out) out.textContent = `${s.control}%`;
    const maxCost = prog.rungs[s.maxRung].cost;
    const warn = s.value <= maxCost ? `A ${prog.success_noun} has to be worth more than the biggest offer (${price(maxCost)}).` : '';
    const sim = simulate(prog, s);
    const dirty = Object.keys(s).some(k => Number(s[k]) !== Number(saved[k]));
    const perSend = sim.perSend;
    const period = perSend ? `next email to ${fmt(prog.volume)} ${prog.people}` : 'next 30 days';
    const st = progStatus(prog);
    let clearRow;
    if (prog.clear_since && (st === 'proven' || st === 'always')) clearRow = ['Result', `Clear since ${dayLabel(at(prog.clear_since))}`];
    else if (!isFinite(sim.need)) clearRow = ['Likely clear', 'Not at this setting'];
    else if (perSend) clearRow = ['Likely clear', `After about ${plural(Math.ceil(sim.sends), 'email', 'emails')} (${Math.ceil(sim.sends) * 3} months)`];
    else clearRow = ['Likely clear by', `${dayYear(addDays(progStart(prog) || asOf(), Math.ceil(sim.days)))} · ${fmt(Math.ceil(sim.days))} days from the start`];
    const budgetLine = s.budget > 0 ? `${usd(sim.totalSpend)} of ${usd(s.budget)}${sim.binding ? ' · limit reached' : ''}` : `${usd(sim.totalSpend)} · no limit`;
    const appr = perSend ? `${fmt(sim.apprPerSend)} on this email` : `About ${fmt(sim.apprPerDay)} a day`;
    $('prog-projection').innerHTML = `
        <div class="proj-head"><span class="label">Projected, ${esc(period)}</span>${dirty ? '<span class="flag live">Unsaved</span>' : '<span class="flag">Saved settings</span>'}</div>
        <div class="proj-big">
            <span class="label">Extra value against today's rule</span>
            <b class="${sim.gain > 0 ? '' : 'neg'}">${usdS(sim.totalGain)}</b>
            <small>${usdS(sim.gain, 2)} per ${esc(prog.person)} · ${fmt(sim.decided)} ${esc(prog.people)} decided by Ignitris</small>
        </div>
        ${warn ? `<p class="warn">${esc(warn)}</p>` : ''}
        ${sim.binding ? `<p class="warn">The budget is the limit: Ignitris is holding back offers to stay under ${usd(s.budget)}.</p>` : ''}
        <div class="rows">
            <div class="row"><span>${esc(prog.success_plural[0].toUpperCase() + prog.success_plural.slice(1))}</span><span>${pct(sim.succ)} <em>today's rule ${pct(sim.baseSucc)}</em></span></div>
            <div class="row"><span>Given per ${esc(prog.success_noun)}</span><span>${usd(sim.givenPer, 2)} <em>today's rule ${price(sim.baseGiven)}</em></span></div>
            <div class="row"><span>Paid out in offers</span><span>${budgetLine}</span></div>
            <div class="row"><span>Offers waiting for a manager</span><span>${appr}</span></div>
            <div class="row"><span>${clearRow[0]}</span><span>${esc(clearRow[1])}</span></div>
        </div>
        <div class="mixbar" aria-label="Projected offer mix">
            ${prog.rungs.map((r, k) => sim.mix[k] > 0.004 ? `<i class="m${k}" style="flex:${sim.mix[k]}" title="${esc(r.label)}: ${pct(sim.mix[k], 0)}"></i>` : '').join('')}
        </div>
        <div class="mix-legend">${prog.rungs.map((r, k) => k <= s.maxRung ? `<span><i class="m${k}"></i>${esc(r.label)} <b class="mono">${pct(sim.mix[k], 0)}</b></span>` : '').join('')}</div>`;
    $('btn-save-policy').disabled = !dirty || !!warn;
}
function savePolicy() {
    const prog = P[ui.program], before = settingsOf(prog), s = readForm();
    const changes = [];
    if (s.value !== before.value) changes.push(`${lc(prog.value_label)} $${before.value} → $${s.value}`);
    if (s.maxRung !== before.maxRung) changes.push(`biggest offer ${lc(prog.rungs[before.maxRung].label)} → ${lc(prog.rungs[s.maxRung].label)}`);
    if (s.approval !== before.approval) changes.push(`approval over $${before.approval} → $${s.approval}`);
    if (s.budget !== before.budget) changes.push(`budget ${usd(before.budget)} → ${usd(s.budget)}`);
    if (s.control !== before.control) changes.push(`control group ${before.control}% → ${s.control}%`);
    if (!changes.length) return;
    state.policy[prog.id] = s;
    addLog(prog.id, `Changed ${changes.join(', ')}. Applies from tomorrow's 06:00 run.`);
    toast(`Saved. ${prog.name} uses the new settings from tomorrow's 06:00 run.`);
    renderAll();
    fillPolicyForm();
}

/* ─── 0.3 People ───────────────────────────────────── */
function initPeople() {
    $('people-q').addEventListener('input', e => { ui.people.q = e.target.value.trim().toLowerCase(); renderPeople(); });
    document.querySelectorAll('[data-pprog]').forEach(b => b.addEventListener('click', () => {
        ui.people.program = b.dataset.pprog;
        document.querySelectorAll('[data-pprog]').forEach(x => x.classList.toggle('active', x === b));
        renderPeople();
    }));
    ['group', 'status', 'club'].forEach(k => $(`people-${k}`).addEventListener('change', e => { ui.people[k] = e.target.value; renderPeople(); }));
}
function fillClubSelect() {
    $('people-club').innerHTML = `<option value="all">All clubs</option>` + meta.clubs.map(c => `<option value="${esc(c)}">${esc(c)}</option>`).join('');
}
function renderPeople() {
    if (!data) return;
    const all = data.people;
    const f = ui.people;
    const decided = data.programs.filter(p => p.daily).reduce((a, p) => a + p.daily.reduce((b, r) => b + r.n[0] + r.n[1], 0), 0);
    spec('spec-people', [
        ['Showing', `${all.length} people`, `of ${fmt(decided)} decided`],
        ['Today', `${all.filter(p => sameDay(at(p.decided), asOf()) && at(p.decided) <= asOf()).length} decided`, `${all.filter(p => p.outcome === 'waiting').length} still to decide`],
        ['Groups', `${all.filter(p => p.group === 'ignitris').length} Ignitris`, `${all.filter(p => p.group === 'control').length} control`],
    ]);
    let rows = all.filter(p =>
        (f.program === 'all' || p.program === f.program) &&
        (f.group === 'all' || p.group === f.group) &&
        (f.club === 'all' || p.club === f.club) &&
        (f.status === 'all' || statusOf(p).key === f.status) &&
        (!f.q || p.name.toLowerCase().includes(f.q) || p.club.toLowerCase().includes(f.q)));
    $('people-tbody').innerHTML = rows.length ? rows.map(p => {
        const prog = P[p.program], g = givenOf(p), st = statusOf(p);
        const changed = state.overrides[p.id] || approvalOf(p) === 'declined';
        return `
        <tr data-person="${p.id}" class="${ui.drawer?.id === p.id ? 'selected' : ''}" tabindex="0">
            <td><div class="who"><span>${esc(p.name)}${p.group === 'control' ? '<i class="flag">Control</i>' : ''}</span><small>${esc(p.contact)}</small></div></td>
            <td>${esc(p.club)}</td>
            <td>${esc(prog.name)}</td>
            <td><div class="who"><span>${esc(prog.rungs[g].label)}${changed ? '<i class="flag">Changed</i>' : ''}${approvalOf(p) === 'pending' ? '<i class="flag signal">Approval</i>' : ''}</span><small>${price(prog.rungs[g].cost)} if they say yes</small></div></td>
            <td class="num mono">${p.chances[g].toFixed(0)}%</td>
            <td><span class="state st-${st.key}"><i></i>${esc(st.label)}</span></td>
            <td class="num mono">${esc(when(at(p.last)))}</td>
        </tr>`;
    }).join('') : `<tr class="empty"><td colspan="7">No one matches these filters.</td></tr>`;
    $('people-foot').textContent = `${rows.length} of ${all.length} shown · chance is Ignitris's estimate under the offer given`;
    $('people-tbody').querySelectorAll('tr[data-person]').forEach(tr => {
        tr.addEventListener('click', () => openDrawer('person', tr.dataset.person));
        tr.addEventListener('keydown', e => { if (e.key === 'Enter') openDrawer('person', tr.dataset.person); });
    });
}

/* ─── 0.4 Actions ──────────────────────────────────── */
function initActions() {
    document.querySelectorAll('[data-astatus]').forEach(b => b.addEventListener('click', () => setActionFilter(b.dataset.astatus)));
    $('btn-approve-all').addEventListener('click', () => {
        const pend = actionRows().filter(r => r.status === 'approval');
        if (!pend.length) return;
        const t = nowDemo().getTime();
        pend.forEach(r => { state.approvals[r.p.id] = { status: 'approved', t }; });
        addLog('intro', `Approved ${plural(pend.length, 'offer', 'offers')} over $${meta.approval_over} for the 10:00 send.`);
        toast(`Approved ${plural(pend.length, 'offer', 'offers')}. They go out at 10:00.`);
        renderAll();
    });
    $('btn-export').addEventListener('click', () => {
        const rows = actionRows();
        download(`ignitris-actions-${isoDay(asOf())}.csv`, [
            ['Time', 'Person', 'Club', 'Program', 'Group', 'Offer', 'Cost if they say yes', 'Goes out', 'Status'],
            ...rows.map(r => [clock(at(r.a.t)), r.p.name, r.p.club, r.prog.name, r.p.group === 'control' ? 'Control' : 'Ignitris', r.prog.rungs[r.given].label, r.prog.rungs[r.given].cost, DEST[r.a.dest], ACT_LABEL[r.status]]),
        ]);
        toast(`Exported ${rows.length} actions as CSV.`);
    });
    $('btn-calls').addEventListener('click', () => {
        const rows = actionRows().filter(r => r.status === 'call');
        download(`ignitris-call-list-${isoDay(asOf())}.csv`, [
            ['Name', 'Phone (masked in the demo)', 'Club', 'Reason given', 'Offer to make', 'Call by'],
            ...rows.map(r => [r.p.name, r.p.contact, r.p.club, r.p.reason || '', r.given ? r.prog.rungs[r.given].label : 'None: ask why, then confirm the cancel', '12:00']),
        ]);
        toast(`Downloaded the call list: ${plural(rows.length, 'member', 'members')}.`);
    });
}
const isoDay = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
function setActionFilter(k) {
    ui.actions = k;
    document.querySelectorAll('[data-astatus]').forEach(b => b.classList.toggle('active', b.dataset.astatus === k));
    renderActions();
}
function decide(personId, status) {
    const p = PEOPLE[personId];
    if (!p || approvalOf(p) !== 'pending') return;
    state.approvals[personId] = { status, t: nowDemo().getTime() };
    const prog = P[p.program];
    if (status === 'approved') {
        addLog(p.program, `Approved ${lc(prog.rungs[p.given].label)} for ${p.name}.`);
        toast(`Approved for ${p.name}. It goes out at 10:00.`);
    } else {
        const fb = prog.rungs[fallbackRung(p)].label;
        addLog(p.program, `Declined ${lc(prog.rungs[p.given].label)} for ${p.name}. Sends ${lc(fb)} instead.`);
        toast(`Declined. ${p.name} gets ${lc(fb)} instead.`);
    }
    saveState();
    renderAll();
}
function renderActions() {
    if (!data) return;
    const rows = actionRows();
    const by = k => rows.filter(r => r.status === k).length;
    const counts = { all: rows.length, approval: by('approval'), scheduled: by('scheduled'), delivered: by('delivered'), call: by('call') };
    document.querySelectorAll('[data-count]').forEach(el => { el.textContent = counts[el.dataset.count] ?? ''; });
    $('btn-approve-all').textContent = counts.approval ? `Approve all ${counts.approval}` : 'All approved';
    $('btn-approve-all').disabled = !counts.approval;
    const first = rows.length ? at(rows[rows.length - 1].a.t) : asOf();
    $('act-lede').textContent = `Everything Ignitris decided since ${clock(first)} this morning and where it goes: a line on the desk screen, the 10:00 text and email send, or the call list. Offers over $${meta.approval_over} wait for a manager.`;
    const given = rows.filter(r => r.given > 0).length;
    spec('spec-actions', [
        ['Decided', `${rows.length} today`, `${given} with an offer`],
        ['Waiting', counts.approval ? `${counts.approval} for approval` : 'None', `${counts.call} to call`],
        ['Next send', 'Text and email', '10:00 today'],
    ]);
    const list = ui.actions === 'all' ? rows : rows.filter(r => r.status === ui.actions);
    $('actions-tbody').innerHTML = list.length ? list.map(r => {
        const rung = r.prog.rungs[r.given];
        let statusCell = `<span class="state st-${r.status}"><i></i>${ACT_LABEL[r.status]}</span>`;
        if (r.decidedBy) statusCell = `<span class="state st-scheduled"><i></i>${r.ap === 'approved' ? 'Approved by you' : 'Declined by you'}</span>`;
        else if (r.p.approval && r.p.approval.status === 'pending' && r.ap !== 'pending') statusCell = `<span class="state st-scheduled"><i></i>${r.ap === 'approved' ? 'Approved' : 'Declined'}</span>`;
        const btns = r.status === 'approval'
            ? `<button class="mini" data-approve="${r.p.id}">Approve</button><button class="mini ghost" data-decline="${r.p.id}">Decline</button>`
            : '';
        const was = r.ap === 'declined' ? `<small>Declined ${esc(lc(r.prog.rungs[r.p.given].label))}</small>` : r.status === 'approval' ? `<small>Over $${meta.approval_over}: needs a yes</small>` : `<small>${price(rung.cost)} if they say yes</small>`;
        return `
        <tr data-person="${r.p.id}">
            <td class="mono">${clock(at(r.a.t))}</td>
            <td><div class="who"><button class="linkish" data-open="${r.p.id}">${esc(r.p.name)}</button><small>${esc(r.p.club)}${r.p.group === 'control' ? ' · control' : ''}</small></div></td>
            <td>${esc(r.prog.name)}</td>
            <td><div class="who"><span>${esc(rung.label)}</span>${was}</div></td>
            <td>${esc(r.status === 'approval' ? DEST[r.a.dest] + ', once approved' : DEST[r.a.dest])}</td>
            <td>${statusCell}</td>
            <td class="num nowrap">${btns}</td>
        </tr>`;
    }).join('') : `<tr class="empty"><td colspan="7">Nothing here right now.</td></tr>`;
    $('actions-foot').textContent = `${list.length} of ${rows.length} shown · newest first`;
    $('actions-tbody').querySelectorAll('[data-approve]').forEach(b => b.addEventListener('click', e => { e.stopPropagation(); decide(b.dataset.approve, 'approved'); }));
    $('actions-tbody').querySelectorAll('[data-decline]').forEach(b => b.addEventListener('click', e => { e.stopPropagation(); decide(b.dataset.decline, 'declined'); }));
    $('actions-tbody').querySelectorAll('[data-open]').forEach(b => b.addEventListener('click', e => { e.stopPropagation(); openDrawer('person', b.dataset.open); }));
}

/* ─── 0.5 Sources ──────────────────────────────────── */
function initSources() {
    $('file-input').addEventListener('change', e => { const f = e.target.files[0]; if (f) readFile(f); e.target.value = ''; });
    const drop = $('drop');
    ['dragenter', 'dragover'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.add('over'); }));
    ['dragleave', 'drop'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.remove('over'); }));
    drop.addEventListener('drop', e => { const f = e.dataTransfer.files[0]; if (f) readFile(f); });
    $('btn-sample').addEventListener('click', () => loadCsv(sampleCsv(), 'larkhill-members-sample.csv'));
}
function spark(vals, h = 28) {
    const w = 112, n = vals.length, max = Math.max(...vals, 1), bw = w / n;
    return `<svg class="spark" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none" aria-hidden="true">${vals.map((v, i) =>
        `<rect x="${(i * bw + 1).toFixed(1)}" y="${(h - v / max * h).toFixed(1)}" width="${(bw - 2).toFixed(1)}" height="${(v / max * h).toFixed(1)}" class="${i === n - 1 ? 'today' : ''}"/>`).join('')}</svg>`;
}
function renderSources() {
    if (!data) return;
    const S = data.sources;
    spec('spec-sources', [
        ['Connected', `${S.length} sources`, 'All read-only but two'],
        ['Matched', `${S[0].checks[0][1]} of people`, 'across systems'],
        ['Writes', 'One offer field', 'One sending list'],
    ]);
    $('source-list').innerHTML = S.map((s, i) => `
        <button class="source-row" data-source="${s.id}">
            <span class="card-idx">0${i + 1}/</span>
            <span class="src-name">${esc(s.name)}<small>${esc(s.role)}</small></span>
            <span class="src-meta"><span class="label">Access</span>${esc(s.access)}</span>
            <span class="src-meta"><span class="label">Sync</span>${esc(s.sync)}<small>Last ${esc(when(at(s.last)))}</small></span>
            <span class="src-meta"><span class="label">Records</span><span class="mono">${fmt(s.records)}</span> ${esc(s.unit)}</span>
            <span class="src-spark">${spark(s.daily)}<small class="mono">14 days</small></span>
            <span class="src-ok"><span class="state st-won"><i></i>${s.checks.length} checks pass</span></span>
        </button>`).join('');
    $('source-list').querySelectorAll('[data-source]').forEach(b => b.addEventListener('click', () => openDrawer('source', b.dataset.source)));
}

/* Try a file: parse, map and check a CSV entirely in the browser. */
const NEVER = /card|iban|account.?(no|num)|routing|ssn|social.?sec|health|injur|medical|note|comment|photo|password|\bpin\b/i;
const TARGETS = [
    { id: 'pid',      label: 'Person ID',                        re: /^(member|person|customer|client|contact)?[ _-]?(id|number|no)$/i },
    { id: 'first',    label: 'First name',                       re: /first.?name|given.?name/i },
    { id: 'last',     label: 'Last name',                        re: /last.?name|surname|family.?name/i },
    { id: 'name',     label: 'Name',                             re: /^(full.?)?name$/i },
    { id: 'email',    label: 'Email (to match, then dropped)',   re: /e-?mail/i },
    { id: 'phone',    label: 'Phone (to match, then dropped)',   re: /phone|mobile|cell/i },
    { id: 'age',      label: 'Age band (fairness check only)',   re: /dob|birth/i },
    { id: 'reason',   label: 'Cancel reason',                    re: /cancel|reason/i },
    { id: 'tour',     label: 'Tour date',                        re: /tour/i },
    { id: 'club',     label: 'Club',                             re: /club|location|site|branch|gym/i },
    { id: 'stage',    label: 'Stage',                            re: /status|stage/i },
    { id: 'joined',   label: 'Joined date',                      re: /join|start|created|sign.?up|since/i },
    { id: 'distance', label: 'Distance band (code not kept)',    re: /zip|postal|post.?code/i },
];
function readFile(f) {
    if (f.size > 5 * 1024 * 1024) { toast('That file is over 5 MB. Try an export of one club.'); return; }
    const r = new FileReader();
    r.onload = () => loadCsv(String(r.result), f.name);
    r.readAsText(f);
}
function parseCsv(text) {
    const rows = []; let row = [], cell = '', q = false;
    for (let i = 0; i < text.length; i++) {
        const ch = text[i];
        if (q) {
            if (ch === '"' && text[i + 1] === '"') { cell += '"'; i++; }
            else if (ch === '"') q = false;
            else cell += ch;
        } else if (ch === '"') q = true;
        else if (ch === ',') { row.push(cell); cell = ''; }
        else if (ch === '\n' || ch === '\r') {
            if (ch === '\r' && text[i + 1] === '\n') i++;
            row.push(cell); cell = '';
            if (row.some(c => c !== '')) rows.push(row);
            row = [];
        } else cell += ch;
    }
    row.push(cell);
    if (row.some(c => c !== '')) rows.push(row);
    return rows;
}
function guessTarget(h) {
    if (NEVER.test(h)) return 'never';
    const t = TARGETS.find(t => t.re.test(h.replace(/\s+/g, '')) || t.re.test(h));
    return t ? t.id : 'ignore';
}
function loadCsv(text, name) {
    const rows = parseCsv(text.replace(/^﻿/, ''));
    if (rows.length < 2) { toast('That file has no rows under the header.'); return; }
    const head = rows[0].map(h => h.trim());
    const used = new Set();
    const map = head.map(h => { let t = guessTarget(h); if (t !== 'never' && t !== 'ignore' && used.has(t)) t = 'ignore'; used.add(t); return t; });
    ui.upload = { name, head, body: rows.slice(1), map };
    renderUpload();
}
function parseDate(s) {
    s = (s || '').trim();
    if (!s) return null;
    let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
    if (m) return new Date(+m[1], +m[2] - 1, +m[3]);
    m = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{2,4})$/);
    if (m) { const y = +m[3] < 100 ? 2000 + +m[3] : +m[3]; return new Date(y, +m[1] - 1, +m[2]); }
    return null;
}
function ageBand(d) {
    const now = asOf();
    let a = now.getFullYear() - d.getFullYear();
    if (now < new Date(now.getFullYear(), d.getMonth(), d.getDate())) a--;
    return a < 18 ? 'Under 18' : a < 25 ? '18–24' : a < 35 ? '25–34' : a < 45 ? '35–44' : a < 55 ? '45–54' : '55+';
}
function renderUpload() {
    const u = ui.upload;
    if (!u) { $('upload-result').innerHTML = ''; return; }
    const col = id => u.map.indexOf(id);
    const n = u.body.length;
    const val = (r, id) => { const i = col(id); return i < 0 ? '' : (r[i] || '').trim(); };
    const checks = [];
    const pid = col('pid');
    if (pid >= 0) {
        const seen = new Map();
        u.body.forEach(r => { const k = val(r, 'pid'); if (k) seen.set(k, (seen.get(k) || 0) + 1); });
        const dups = [...seen.values()].filter(v => v > 1).reduce((a, v) => a + v - 1, 0);
        checks.push(['Duplicate people', dups ? `${fmt(dups)} rows merged into the record above them` : 'None', dups ? 'warn' : 'ok']);
    } else checks.push(['Person ID', 'No column mapped: people would be matched on email and phone only', 'warn']);
    const missing = id => u.body.filter(r => !val(r, id)).length;
    if (col('phone') >= 0) { const m = missing('phone'); checks.push(['Missing phone numbers', m ? `${pct(m / n)} of rows · they can still get email` : 'None', m / n > 0.25 ? 'warn' : 'ok']); }
    if (col('email') >= 0) { const m = missing('email'); checks.push(['Missing emails', m ? `${pct(m / n)} of rows` : 'None', m / n > 0.25 ? 'warn' : 'ok']); }
    if (col('club') >= 0) {
        const known = new Set(meta.clubs.map(c => c.toLowerCase()));
        const bad = {};
        u.body.forEach(r => { const c = val(r, 'club'); if (c && !known.has(c.toLowerCase())) bad[c] = (bad[c] || 0) + 1; });
        const list = Object.entries(bad);
        checks.push(['Clubs not recognised', list.length ? list.map(([c, k]) => `“${c}” × ${k}`).join(', ') + ' · map them once and Ignitris remembers' : 'None', list.length ? 'warn' : 'ok']);
    } else checks.push(['Club', 'No column mapped: results by club will be missing', 'warn']);
    ['joined', 'tour'].forEach(id => {
        if (col(id) < 0) return;
        const filled = u.body.filter(r => val(r, id));
        const ok = filled.filter(r => parseDate(val(r, id))).length;
        checks.push([`${TARGETS.find(t => t.id === id).label}s readable`, filled.length ? `${pct(ok / filled.length)} of ${fmt(filled.length)} filled` : 'Column is empty', ok < filled.length ? 'warn' : 'ok']);
    });
    const dropped = u.head.filter((h, i) => u.map[i] === 'never');
    checks.push(['Never read', dropped.length ? `${dropped.join(', ')}: dropped before anything is stored` : 'Nothing sensitive found', 'ok']);
    const ignored = u.head.filter((h, i) => u.map[i] === 'ignore');
    if (ignored.length) checks.push(['Not used', ignored.join(', '), 'ok']);
    const warns = checks.filter(c => c[2] === 'warn').length;

    const opts = sel => [['ignore', 'Not used'], ['never', 'Never read (dropped)'], ...TARGETS.map(t => [t.id, t.label])]
        .map(([v, l]) => `<option value="${v}" ${v === sel ? 'selected' : ''}>${esc(l)}</option>`).join('');
    const preview = u.body.slice(0, 5).map(r => {
        const name = val(r, 'name') || [val(r, 'first'), val(r, 'last')].filter(Boolean).join(' ');
        const dob = parseDate(val(r, 'age'));
        const j = parseDate(val(r, 'joined'));
        return [val(r, 'pid') || '—', name || '—', val(r, 'club') || '—', val(r, 'stage') || '—', j ? dayYear(j) : '—', dob ? ageBand(dob) : '—'];
    });
    $('upload-result').innerHTML = `
        <div class="upload-head">
            <span class="mono">${esc(u.name)}</span>
            <span class="muted">${fmt(n)} rows · ${u.head.length} columns</span>
            <span class="state ${warns ? 'st-approval' : 'st-won'}"><i></i>${warns ? `${warns} to look at before connecting` : 'Ready to connect'}</span>
            <button class="link-btn quiet" type="button" id="btn-clear-upload">Clear</button>
        </div>
        <div class="upload-grid">
            <div>
                <span class="label">Column mapping</span>
                <div class="table-wrap map-wrap"><table class="table plain map-table">
                    <thead><tr><th>Their column</th><th>Ignitris field</th><th>First value</th></tr></thead>
                    <tbody>${u.head.map((h, i) => `
                        <tr class="${u.map[i] === 'never' ? 'never' : ''}"><td class="mono">${esc(h)}</td>
                        <td><label class="sr-only" for="map-${i}">Field for ${esc(h)}</label><select class="select" id="map-${i}" data-map="${i}">${opts(u.map[i])}</select></td>
                        <td class="mono muted">${u.map[i] === 'never' ? 'not shown' : esc((u.body[0][i] || '').slice(0, 28))}</td></tr>`).join('')}
                    </tbody>
                </table></div>
            </div>
            <div>
                <span class="label">Checks</span>
                <div class="rows checks">${checks.map(c => `<div class="row"><span><i class="ck ck-${c[2]}"></i>${esc(c[0])}</span><span class="wrap">${esc(c[1])}</span></div>`).join('')}</div>
                <span class="label" style="margin-top:28px;display:block">What Ignitris would keep, first five rows</span>
                <div class="table-wrap compact"><table class="table plain">
                    <thead><tr><th>Person ID</th><th>Name</th><th>Club</th><th>Stage</th><th>Joined</th><th>Age band</th></tr></thead>
                    <tbody>${preview.map(r => `<tr>${r.map(v => `<td>${esc(v)}</td>`).join('')}</tr>`).join('')}</tbody>
                </table></div>
            </div>
        </div>`;
    $('upload-result').querySelectorAll('[data-map]').forEach(s => s.addEventListener('change', () => {
        const i = +s.dataset.map, v = s.value;
        if (v !== 'ignore' && v !== 'never') u.map = u.map.map((m, j) => (j !== i && m === v ? 'ignore' : m));
        u.map[i] = v;
        renderUpload();
    }));
    $('btn-clear-upload').addEventListener('click', () => { ui.upload = null; renderUpload(); });
}
/* A small, deliberately imperfect export: duplicates, gaps, a typo and two columns Ignitris never reads. */
function sampleCsv() {
    let seed = 7;
    const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
    const pick = a => a[Math.floor(rnd() * a.length)];
    const first = 'Ava Ben Carmen Dmitri Esther Farid Grace Hugo Ines Jamal Keiko Liam Mona Nils Olu Paula Quinn Rosa Sami Tess'.split(' ');
    const last = 'Abbott Baker Castillo Dunn Ellis Flores Grant Hale Ito Jensen Kaur Lowe Mendez Nolan Ortiz Price Quist Reyes Shah Tran'.split(' ');
    const stages = ['Active', 'Active', 'Active', 'Prospect', 'Cancelled'];
    const reasons = ['', '', '', '', 'Too expensive', 'Moving away', 'Not using it', 'Schedule changed'];
    const out = [['MemberID', 'FirstName', 'LastName', 'Email', 'Mobile', 'HomeClub', 'Status', 'JoinDate', 'TourDate', 'CancelReason', 'PostalCode', 'DateOfBirth', 'CardLast4', 'StaffNotes']];
    for (let i = 0; i < 400; i++) {
        const f = pick(first), l = pick(last), st = pick(stages);
        const club = i % 131 === 7 ? 'Eastgte' : pick(meta.clubs);
        const jy = 2019 + Math.floor(rnd() * 7), jm = 1 + Math.floor(rnd() * 12), jd = 1 + Math.floor(rnd() * 28);
        const by = 1958 + Math.floor(rnd() * 46);
        out.push([
            `M-${204000 + i}`, f, l, rnd() < 0.08 ? '' : `${f}.${l}${Math.floor(rnd() * 90 + 10)}@example.com`.toLowerCase(),
            rnd() < 0.18 ? '' : `(555) 01${Math.floor(rnd() * 10)}-${String(Math.floor(rnd() * 10000)).padStart(4, '0')}`,
            club, st, st === 'Prospect' ? '' : `${jy}-${String(jm).padStart(2, '0')}-${String(jd).padStart(2, '0')}`,
            st === 'Prospect' ? `${jm}/${jd}/2026` : '', st === 'Cancelled' ? pick(reasons.filter(Boolean)) : '',
            String(10000 + Math.floor(rnd() * 89999)), `${by}-${String(1 + Math.floor(rnd() * 12)).padStart(2, '0')}-${String(1 + Math.floor(rnd() * 28)).padStart(2, '0')}`,
            String(Math.floor(rnd() * 9000 + 1000)), rnd() < 0.2 ? 'Prefers mornings' : '',
        ]);
        if (i % 80 === 5) out.push(out[out.length - 1].slice());
    }
    return out.map(r => r.map(v => (/[",]/.test(v) ? `"${v.replace(/"/g, '""')}"` : v)).join(',')).join('\n');
}

/* ─── 0.6 Report ───────────────────────────────────── */
function renderReport() {
    if (!data) return;
    const intro = P.intro, e = estimate(intro), fee = feeFor(e);
    const saves = P.saves, se = estimate(saves);
    const wb = P.winback, wsim = simulate(wb, settingsOf(wb));
    const start = progStart(intro), end = asOf();
    const clear = at(intro.clear_since);
    const lcl = likelyClear(saves);
    const next = {
        intro: progStatus(intro) === 'always' ? `Always on with ${settingsOf(intro).control}% control. Billed monthly.` : 'Switch to always on with a 10% control group.',
        saves: `Keep running. Likely clear by ${lcl ? dayYear(lcl.date) : 'a later date'} at today's volume.`,
        winback: progStatus(wb) === 'pilot' ? `Pilot approved. First email ${dayLabel(nextSend())}.` : 'Approve a pilot on the next come-back email.',
    };
    const changes = [
        ...data.programs.flatMap(p => (p.changes || []).map(c => ({ t: at(c.t), who: c.who, what: c.what, prog: p.name }))),
        ...state.log.map(l => ({ t: new Date(l.t), who: 'You (demo)', what: l.what, prog: P[l.program].name })),
    ].filter(c => c.t >= addDays(end, -35)).sort((a, b) => b.t - a.t).slice(0, 6);
    $('paper').innerHTML = `
        <header class="paper-head">
            <div class="paper-logo">${document.querySelector('.brand').innerHTML}</div>
            <div class="paper-meta mono">Monthly report · prepared ${esc(dateFull(end))}</div>
        </header>
        <p class="paper-kicker mono">${esc(meta.workspace)} · ${meta.clubs.length} clubs</p>
        <h1 class="paper-title">Intro offers earned ${usd(e.diff * e.nt)} more than the offer you used before.</h1>
        <p class="paper-lede">From ${esc(dayYear(start))} to ${esc(dayYear(end))}, Ignitris chose the intro offer for 80% of leads and a random 20% kept today's rule. Counting only leads whose 14 days are up, Ignitris's group was worth ${usd(e.diff, 2)} more per lead. The 95% range is ${usdS(e.lo, 2)} to ${usdS(e.hi, 2)}, entirely above zero since ${esc(dayLabel(clear))}.</p>
        <div class="paper-figs">
            <div><span>Extra value</span><b>${usdS(e.diff * e.nt)}</b><small>95% range ${usdS(e.lo * e.nt)} to ${usdS(e.hi * e.nt)}</small></div>
            <div><span>Given per new member</span><b>${usd(e.t.given, 2)}</b><small>Today's rule ${usd(e.c.given, 2)}</small></div>
            <div><span>Joined within 14 days</span><b>${pct(e.t.rate)}</b><small>Today's rule ${pct(e.c.rate)}</small></div>
            <div><span>Ignitris fee</span><b>${usd(fee)}</b><small>20% of the low end, ${usdS(e.lo * e.nt)}</small></div>
        </div>
        <h2>Ignitris against today's rule, intro offers</h2>
        <table class="paper-table">
            <thead><tr><th></th><th>Ignitris</th><th>Today's rule</th><th>Difference</th></tr></thead>
            <tbody>
                <tr><td>Leads counted</td><td>${fmt(e.t.n)}</td><td>${fmt(e.c.n)}</td><td></td></tr>
                <tr><td>Joined within 14 days</td><td>${pct(e.t.rate)}</td><td>${pct(e.c.rate)}</td><td>${pts(e.t.rate - e.c.rate)}</td></tr>
                <tr><td>Given per new member</td><td>${usd(e.t.given, 2)}</td><td>${usd(e.c.given, 2)}</td><td>${usdS(e.t.given - e.c.given, 2)}</td></tr>
                <tr><td>Net value per lead</td><td>${usd(e.t.mean, 2)}</td><td>${usd(e.c.mean, 2)}</td><td><b>${usdS(e.diff, 2)}</b></td></tr>
            </tbody>
        </table>
        <h2>Programs</h2>
        <table class="paper-table">
            <thead><tr><th>Program</th><th>Status</th><th>Result</th><th>Next step</th></tr></thead>
            <tbody>
                <tr><td>Intro offers</td><td>${STATUS[progStatus(intro)].label}</td><td>${usdS(e.diff, 2)} per lead, clear</td><td>${esc(next.intro)}</td></tr>
                <tr><td>Cancel saves</td><td>Pilot, day ${pilotDays(saves)}</td><td>${se ? `${usdS(se.diff, 2)} per request, range ${usdS(se.lo, 2)} to ${usdS(se.hi, 2)}: not clear yet` : 'No results yet'}</td><td>${esc(next.saves)}</td></tr>
                <tr><td>Win-backs</td><td>${STATUS[progStatus(wb)].label}</td><td>Projected ${usdS(wsim.gain, 2)} per former member</td><td>${esc(next.winback)}</td></tr>
            </tbody>
        </table>
        <h2>Changes in the last five weeks</h2>
        <table class="paper-table log">
            <tbody>${changes.map(c => `<tr><td class="nowrap">${esc(dayLabel(c.t))}</td><td>${esc(c.prog)}</td><td>${esc(c.what)} <span class="by">${esc(c.who)}</span></td></tr>`).join('')}</tbody>
        </table>
        <h2>How this is measured</h2>
        <p class="paper-note">Each lead is put in the Ignitris group or the control group at random before anything is decided. Both groups are scored the same way: a new member is worth $${intro.value} in the first year, minus whatever offer they were given. The range is the difference per lead plus or minus about three standard errors. A test looked at once would use two, but this result is worked out again every morning, and a range checked that often has to be wider to stay honest: if Ignitris added nothing, the chance of the range ever sitting wholly above zero is about 1 in 40. The fee is ${Math.round(meta.fee_share * 100)}% of the low end of that range, so if the range had included zero there would be no fee.</p>
        <footer class="paper-foot mono"><span>Ignitris</span><span>Sample report. ${esc(meta.workspace)} is fictional.</span></footer>`;
}

/* ─── Drawer: person and source records ────────────── */
function initDrawer() {
    $('drawer-close').addEventListener('click', closeDrawer);
    $('scrim').addEventListener('click', closeDrawer);
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && ui.drawer) closeDrawer(); });
}
let lastFocus = null;
function openDrawer(kind, id) {
    if (!ui.drawer) lastFocus = document.activeElement;
    ui.drawer = { kind, id };
    renderDrawer();
    $('drawer').classList.add('open');
    $('drawer').setAttribute('aria-hidden', 'false');
    $('scrim').classList.add('open');
    $('drawer').scrollTop = 0;
    document.querySelectorAll('#people-tbody tr').forEach(tr => tr.classList.toggle('selected', tr.dataset.person === id));
    $('drawer-close').focus();
}
function closeDrawer() {
    ui.drawer = null;
    $('drawer').classList.remove('open');
    $('drawer').setAttribute('aria-hidden', 'true');
    $('scrim').classList.remove('open');
    document.querySelectorAll('#people-tbody tr.selected').forEach(tr => tr.classList.remove('selected'));
    if (lastFocus && document.contains(lastFocus)) lastFocus.focus();
}
function renderDrawer() {
    if (!ui.drawer) return;
    if (ui.drawer.kind === 'person') renderPersonDrawer(PEOPLE[ui.drawer.id]);
    else renderSourceDrawer(data.sources.find(s => s.id === ui.drawer.id));
}

function renderPersonDrawer(p) {
    if (!p) return;
    const prog = P[p.program], V = prog.value;
    const g = givenOf(p), ap = approvalOf(p), st = statusOf(p);
    const ladder = prog.rungs.map((r, k) => ({ ...r, k, chance: p.chances[k], ev: p.chances[k] / 100 * (V - r.cost) }));
    const control = p.group === 'control';
    $('drawer-kind').textContent = `Record · ${prog.name}`;

    const sessionEvents = [];
    const o = state.overrides[p.id], a = state.approvals[p.id];
    if (a) sessionEvents.push([new Date(a.t), 'You', a.status === 'approved' ? `Approved: ${lc(prog.rungs[p.given].label)}` : `Declined. Sends ${lc(prog.rungs[fallbackRung(p)].label)} instead`]);
    if (o) sessionEvents.push([new Date(o.t), 'You', `Changed the offer to ${lc(prog.rungs[o.given].label)}`]);
    const timeline = [...p.timeline.map(([t, src, what]) => [at(t), src, what]), ...sessionEvents].sort((x, y) => x[0] - y[0]);

    const decided = at(p.decided);
    let decisionLine;
    if (p.outcome === 'waiting') decisionLine = `Ignitris decides ${when(decided).replace(/^Today/, 'today').replace(/^Tomorrow/, 'tomorrow')}. If nothing changes before then, this is the offer.`;
    else if (control) decisionLine = `Control group: given today's rule so the result can be measured. Ignitris would have chosen ${lc(prog.rungs[p.best].label)}.`;
    else decisionLine = `Chosen ${lc(when(decided))} · ${esc(DEST[p.channel] || p.channel)}.`;
    let approvalLine = '';
    if (ap === 'pending') approvalLine = `<div class="approval"><p>Over $${meta.approval_over}, so it waits for a manager. If nobody answers by 10:00, ${esc(lc(prog.rungs[fallbackRung(p)].label))} goes out.</p><div class="confirm"><button class="btn small" data-d-approve="${p.id}">Approve</button><button class="btn small ghost" data-d-decline="${p.id}">Decline</button></div></div>`;
    else if (ap === 'approved') approvalLine = `<p class="obj-note">Approved by ${esc(a ? 'you' : p.approval.by)}.</p>`;
    else if (ap === 'declined') approvalLine = `<p class="obj-note">The ${esc(lc(prog.rungs[p.given].label))} offer was declined, so the best offer under $${meta.approval_over} goes out.</p>`;

    const sumPts = p.signals.reduce((s, x) => s + x[1], 0);
    const changeable = canChange(p);
    $('drawer-body').innerHTML = `
        <span class="obj-id">${esc(p.id.replace('p', prog.id === 'intro' ? 'lead_' : 'req_'))}</span>
        <h2 class="obj-name">${esc(p.name)}</h2>
        <span class="obj-email">${esc(p.contact)} · ${esc(p.club)}</span>
        <div class="obj-tags">
            <span class="tag-box">${control ? 'Control group' : 'Decided by Ignitris'}</span>
            <span class="tag-box"><span class="state st-${st.key}"><i></i>${esc(st.label)}</span></span>
            <span class="tag-box">Price sensitivity: ${esc(p.sens.level)}</span>
            ${p.reason ? `<span class="tag-box">Reason: ${esc(p.reason)}</span>` : ''}
        </div>
        <div class="obj-score">
            <span class="label">${p.outcome === 'waiting' ? 'Planned offer' : 'Offer'}</span>
            <b>${esc(prog.rungs[g].label)}</b>
            <div class="obj-score-sub"><span class="mono">${price(prog.rungs[g].cost)} if they say yes</span><span class="mono">${p.chances[g].toFixed(1)}% chance</span></div>
            <p class="obj-note">${decisionLine}</p>
            ${approvalLine}
        </div>
        <div class="obj-section">
            <span class="label">Chance under each offer</span>
            <table class="table plain ladder">
                <thead><tr><th>Offer</th><th class="num">Cost</th><th class="num">Chance</th><th class="num">Value after cost</th></tr></thead>
                <tbody>${ladder.map(r => `
                    <tr class="${r.k === g ? 'given' : ''}">
                        <td>${esc(r.label)}${r.k === p.best ? '<i class="flag signal">Ignitris pick</i>' : ''}${r.k === prog.current ? '<i class="flag">Today\'s rule</i>' : ''}</td>
                        <td class="num mono">${price(r.cost)}</td>
                        <td class="num mono">${r.chance.toFixed(1)}%</td>
                        <td class="num mono">${usd(r.ev, 2)}</td>
                    </tr>`).join('')}
                </tbody>
            </table>
            <p class="table-foot">Value after cost = chance × (${esc(lc(prog.value_label))}, $${V}, minus the offer). The offer is only paid if they say yes.</p>
        </div>
        <div class="obj-section">
            <span class="label">Why a ${p.p0}% starting chance</span>
            <div class="rows why">
                ${p.signals.map(([k, v]) => `<div class="row"><span>${esc(k)}</span><span class="${v < 0 ? 'neg' : ''}">${k.startsWith('Typical') ? v : (v > 0 ? '+' : MINUS) + Math.abs(v)}</span></div>`).join('')}
                <div class="row total"><span>Chance with no offer</span><span>${sumPts}%</span></div>
            </div>
        </div>
        <div class="obj-section">
            <span class="label">Price sensitivity: ${esc(p.sens.level)}</span>
            <ul class="plain-list">${p.sens.why.map(w => `<li>${esc(w)}</li>`).join('') || '<li>Nothing unusual</li>'}</ul>
        </div>
        ${changeable ? `
        <div class="obj-section">
            <span class="label">Change the offer</span>
            <div class="override">
                <label class="sr-only" for="override-select">Offer</label>
                <select class="select" id="override-select">${prog.rungs.map((r, k) => `<option value="${k}" ${k === g ? 'selected' : ''}>${esc(r.label)} · ${price(r.cost)}</option>`).join('')}</select>
                <button class="btn small" id="override-apply">Change</button>
            </div>
            <p class="table-foot">Staff can always override. The change is logged with your name, and this person still counts in the Ignitris group.</p>
        </div>` : ''}
        <div class="obj-section">
            <span class="label">Timeline</span>
            <div class="timeline">${timeline.map(([t, src, what]) => `
                <div class="tl-row${src === 'You' ? ' mine' : src === 'Ignitris' ? ' ign' : ''}"><span class="mono">${esc(when(t))}</span><span><small>${esc(src)}</small>${esc(what)}</span></div>`).join('')}
            </div>
        </div>`;
    const ab = $('drawer-body').querySelector('[data-d-approve]');
    if (ab) ab.addEventListener('click', () => decide(p.id, 'approved'));
    const db = $('drawer-body').querySelector('[data-d-decline]');
    if (db) db.addEventListener('click', () => decide(p.id, 'declined'));
    const apply = $('override-apply');
    if (apply) apply.addEventListener('click', () => {
        const k = Number($('override-select').value);
        if (k === givenOf(p)) return;
        state.overrides[p.id] = { given: k, t: nowDemo().getTime() };
        addLog(p.program, `Changed ${p.name}'s offer to ${lc(prog.rungs[k].label)} (Ignitris chose ${lc(prog.rungs[p.best].label)}).`);
        toast(`${p.name} now gets ${lc(prog.rungs[k].label)}. Logged.`);
        renderAll();
    });
}

function renderSourceDrawer(s) {
    if (!s) return;
    $('drawer-kind').textContent = 'Source';
    const days = s.daily.map((v, i) => ({ v, d: addDays(asOf(), i - s.daily.length + 1) }));
    const max = Math.max(...s.daily, 1);
    $('drawer-body').innerHTML = `
        <span class="obj-id">src_${esc(s.id)}</span>
        <h2 class="obj-name">${esc(s.name)}</h2>
        <span class="obj-email">${esc(s.role)}</span>
        <div class="obj-tags">
            <span class="tag-box">${esc(s.access)}</span>
            <span class="tag-box">${esc(s.sync)}</span>
            <span class="tag-box"><span class="state st-won"><i></i>Last sync ${esc(when(at(s.last)))}</span></span>
        </div>
        <div class="obj-section">
            <span class="label">Records read, last 14 days</span>
            <div class="bars">${days.map((x, i) => `<div class="bar-col" title="${dayLabel(x.d)}: ${fmt(x.v)}"><i style="height:${(x.v / max * 100).toFixed(1)}%" class="${i === days.length - 1 ? 'today' : ''}"></i></div>`).join('')}</div>
            <div class="bars-axis mono"><span>${dayLabel(days[0].d)}</span><span>Today so far: ${fmt(s.daily[s.daily.length - 1])}</span></div>
        </div>
        <div class="obj-section">
            <span class="label">Reads</span>
            <ul class="plain-list">${s.reads.map(r => `<li>${esc(r)}</li>`).join('')}</ul>
        </div>
        <div class="obj-section">
            <span class="label">Never reads</span>
            <ul class="plain-list never">${s.never.map(r => `<li>${esc(r)}</li>`).join('')}</ul>
        </div>
        <div class="obj-section">
            <span class="label">Writes</span>
            <p class="obj-text">${esc(s.write || 'Nothing. Read only.')}</p>
        </div>
        <div class="obj-section">
            <span class="label">Data checks</span>
            <div class="rows">${s.checks.map(([k, v]) => `<div class="row"><span><i class="ck ck-ok"></i>${esc(k)}</span><span>${esc(v)}</span></div>`).join('')}</div>
        </div>
        <div class="obj-section">
            <span class="label">Field mapping</span>
            <table class="table plain">
                <thead><tr><th>Their field</th><th>Ignitris field</th><th>Example</th></tr></thead>
                <tbody>${s.mapping.map(m => `<tr><td class="mono">${esc(m[0])}</td><td>${esc(m[1])}</td><td class="muted">${esc(m[2])}</td></tr>`).join('')}</tbody>
            </table>
        </div>
        <div class="obj-section">
            <span class="label">Records held</span>
            <p class="obj-text"><span class="mono">${fmt(s.records)}</span> ${esc(s.unit)}</p>
        </div>`;
}

/* ─── Charts ───────────────────────────────────────── */
function baseScales(yFormat) {
    const mono = css('--mono') || 'monospace';
    const tickColor = css('--fg-3');
    return {
        y: {
            border: { display: false },
            grid: { color: 'rgba(255, 255, 255, 0.07)' },
            ticks: { color: tickColor, font: { family: mono, size: 10 }, maxTicksLimit: 6, padding: 10, callback: v => yFormat(v) },
        },
        x: {
            border: { color: 'rgba(255, 255, 255, 0.33)' },
            grid: { display: false },
            ticks: { color: tickColor, font: { family: mono, size: 10 }, maxTicksLimit: 8, maxRotation: 0, autoSkipPadding: 16, padding: 8 },
        },
    };
}
const zeroLine = {
    id: 'zeroLine',
    beforeDatasetsDraw(chart) {
        const y = chart.scales.y;
        if (!y || y.min > 0 || y.max < 0) return;
        const py = y.getPixelForValue(0), { ctx, chartArea: a } = chart;
        ctx.save();
        ctx.strokeStyle = 'rgba(255, 255, 255, 0.5)';
        ctx.lineWidth = 1;
        ctx.beginPath(); ctx.moveTo(a.left, py); ctx.lineTo(a.right, py); ctx.stroke();
        ctx.fillStyle = 'rgba(255, 255, 255, 0.55)';
        ctx.font = `10px ${css('--mono')}`;
        ctx.fillText('No gain', a.left + 6, py - 6);
        ctx.restore();
    },
};
const markLine = {
    id: 'markLine',
    afterDatasetsDraw(chart) {
        const i = chart.$mark;
        if (i == null || i < 0) return;
        const x = chart.scales.x.getPixelForValue(i), { ctx, chartArea: a } = chart;
        ctx.save();
        ctx.strokeStyle = css('--signal');
        ctx.setLineDash([3, 4]);
        ctx.beginPath(); ctx.moveTo(x, a.top + 14); ctx.lineTo(x, a.bottom); ctx.stroke();
        ctx.setLineDash([]);
        ctx.fillStyle = css('--signal');
        ctx.font = `10px ${css('--mono')}`;
        const label = 'CLEAR FROM HERE';
        const w = ctx.measureText(label).width;
        ctx.fillText(label, Math.min(x + 6, a.right - w), a.top + 9);
        ctx.restore();
    },
};
const crosshair = {
    id: 'crosshair',
    afterDraw(chart) {
        const t = chart.tooltip;
        if (!t || !t.getActiveElements().length) return;
        const { ctx, chartArea } = chart;
        ctx.save();
        ctx.setLineDash([3, 4]);
        ctx.strokeStyle = 'rgba(255, 255, 255, 0.35)';
        ctx.beginPath(); ctx.moveTo(t.caretX, chartArea.top); ctx.lineTo(t.caretX, chartArea.bottom); ctx.stroke();
        ctx.restore();
    },
};
function bandChart(key, canvasId, tipId, series, mark, prog) {
    const canvas = $(canvasId);
    if (!canvas || typeof Chart === 'undefined') return;
    const labels = series.map(s => dayLabel(s.d));
    const hi = series.map(s => s.hi), lo = series.map(s => s.lo), mid = series.map(s => s.diff);
    if (charts[key]) {
        const c = charts[key];
        c.$series = series; c.$mark = mark; c.$prog = prog;
        c.data.labels = labels;
        c.data.datasets[0].data = hi; c.data.datasets[1].data = lo; c.data.datasets[2].data = mid;
        c.update('none');
        return;
    }
    const fg = css('--fg');
    charts[key] = new Chart(canvas.getContext('2d'), {
        type: 'line',
        data: {
            labels,
            datasets: [
                { label: 'High', data: hi, borderWidth: 0, pointRadius: 0, pointHoverRadius: 0, fill: false, tension: 0.25 },
                { label: 'Low', data: lo, borderWidth: 0, pointRadius: 0, pointHoverRadius: 0, fill: '-1', backgroundColor: 'rgba(255, 255, 255, 0.11)', tension: 0.25 },
                { label: 'Gain', data: mid, borderColor: fg, borderWidth: 1.5, pointRadius: 0, pointHoverRadius: 3.5, pointHoverBackgroundColor: fg, pointHoverBorderColor: css('--bg'), pointHoverBorderWidth: 2, fill: false, tension: 0.25 },
            ],
        },
        plugins: [zeroLine, markLine, crosshair],
        options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: reduceMotion() ? false : { duration: 900, easing: 'easeInOutQuart' },
            interaction: { mode: 'index', intersect: false },
            plugins: {
                legend: { display: false },
                tooltip: {
                    enabled: false,
                    external: ctx => externalTip(ctx, tipId, pts => {
                        const s = charts[key].$series[pts[0].dataIndex];
                        return s.d.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' });
                    }, pts => {
                        const c = charts[key], s = c.$series[pts[0].dataIndex], pr = c.$prog;
                        return [[`Gain per ${pr.person}`, usdS(s.diff, 2)], ['95% range', `${usdS(s.lo, 2)} to ${usdS(s.hi, 2)}`], [`${pr.people[0].toUpperCase() + pr.people.slice(1)} counted`, fmt(s.nt + s.nc)]];
                    }),
                },
            },
            scales: baseScales(v => usdS(v)),
        },
    });
    charts[key].$series = series; charts[key].$mark = mark; charts[key].$prog = prog;
}
function calChart(points, prog) {
    const canvas = $('cal-chart');
    if (!canvas || typeof Chart === 'undefined') return;
    const max = Math.ceil(Math.max(...points.map(p => Math.max(p.x, p.y))) / 10) * 10;
    const diag = [{ x: 0, y: 0 }, { x: max, y: max }];
    if (charts.cal) {
        const c = charts.cal;
        c.$points = points;
        c.data.datasets[0].data = diag; c.data.datasets[1].data = points;
        c.options.scales.x.max = max; c.options.scales.y.max = max;
        c.update('none');
        return;
    }
    const sc = baseScales(v => v + '%');
    sc.x = { ...sc.x, type: 'linear', min: 0, max, ticks: { ...sc.x.ticks, callback: v => v + '%' } };
    sc.y = { ...sc.y, min: 0, max };
    charts.cal = new Chart(canvas.getContext('2d'), {
        type: 'scatter',
        data: {
            datasets: [
                { type: 'line', label: 'Perfect match', data: diag, borderColor: css('--fg-3'), borderDash: [5, 4], borderWidth: 1, pointRadius: 0, pointHoverRadius: 0 },
                { label: 'Groups', data: points, backgroundColor: css('--fg'), pointRadius: 4.5, pointHoverRadius: 6 },
            ],
        },
        options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: reduceMotion() ? false : { duration: 700 },
            interaction: { mode: 'nearest', intersect: false, axis: 'xy' },
            plugins: {
                legend: { display: false },
                tooltip: {
                    enabled: false,
                    filter: i => i.datasetIndex === 1,
                    external: ctx => externalTip(ctx, 'cal-tip', p => `Group ${p[0].dataIndex + 1} of 10`, p => {
                        const d = charts.cal.$points[p[0].dataIndex];
                        return [['Predicted', `${d.x.toFixed(1)}%`], ['Actually did it', `${d.y.toFixed(1)}%`], ['People', fmt(d.n)]];
                    }),
                },
            },
            scales: sc,
        },
    });
    charts.cal.$points = points;
}
function externalTip(context, tipId, titleFn, rowsFn) {
    const tip = $(tipId);
    const t = context.tooltip;
    if (!tip) return;
    if (t.opacity === 0) { tip.classList.remove('visible'); return; }
    const pts = (t.dataPoints || []).filter(p => p.datasetIndex !== undefined);
    if (!pts.length) return;
    tip.innerHTML = `<div class="t">${esc(titleFn(pts))}</div>` + rowsFn(pts).map(([k, v]) =>
        `<div class="r"><span>${esc(k)}</span><span>${esc(v)}</span></div>`).join('');
    const wrap = tip.parentElement;
    const w = tip.offsetWidth || 160;
    let left = t.caretX + 14;
    if (left + w > wrap.clientWidth) left = t.caretX - w - 14;
    tip.style.left = `${Math.max(0, left)}px`;
    tip.style.top = `${Math.max(0, Math.min(t.caretY - 24, wrap.clientHeight - tip.offsetHeight))}px`;
    tip.classList.add('visible');
}

/* ─── Count-up numbers ─────────────────────────────── */
function countUp(id, end, format) {
    const el = $(id);
    if (!el) return;
    const from = prevValues[id];
    if (from === end) { el.textContent = format(end); return; }
    prevValues[id] = end;
    if (from === undefined && reduceMotion()) { el.textContent = format(end); return; }
    const start = from ?? 0;
    const t0 = performance.now();
    const dur = 900;
    function frame(now) {
        const p = Math.min((now - t0) / dur, 1);
        const eased = 1 - Math.pow(1 - p, 3);
        el.textContent = format(start + (end - start) * eased);
        if (p < 1) requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
}
