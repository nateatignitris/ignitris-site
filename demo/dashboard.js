/* Ignitris demo console. Renders sample_data.json (made by scripts/demo_data.py).
   See DESIGN.md for the visual language. All data is fictional. */

const VIEWS = [
    { id: 'overview',  index: '0.1', name: 'Overview' },
    { id: 'users',     index: '0.2', name: 'Users' },
    { id: 'decisions', index: '0.3', name: 'Decisions' },
    { id: 'tiers',     index: '0.4', name: 'Distribution' },
    { id: 'policy',    index: '0.5', name: 'Parameters' },
];
const TIERS = [
    { key: 'high', label: 'High intent' },
    { key: 'mid',  label: 'Mid intent' },
    { key: 'low',  label: 'Low intent' },
];
const ACTIONS = {
    starter:       { label: 'Starter credits',        kind: 'signup' },
    control_grant: { label: 'Standard grant',         kind: 'signup' },
    topup_mid:     { label: 'Top-up, mid intent',     kind: 'topup' },
    topup_high:    { label: 'Top-up, high intent',    kind: 'topup' },
    skipped:       { label: 'No top-up',              kind: 'none' },
    held:          { label: 'Held, repeat account',   kind: 'none' },
    upgraded:      { label: 'Upgraded to Pro',        kind: 'upgraded' },
};
const MINUS = '−';

let data = null;
let meta = null;
let dayShift = 0;
let currentFilter = 'all';
let currentGroup = 'all';
let currentSort = 'last_active';
let currentKind = 'all';
let openUserId = null;
const charts = {};
const prevValues = {};

const $ = id => document.getElementById(id);
const css = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim();
const reduceMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ─── Formatting ───────────────────────────────────── */
const fmt = n => Math.round(n).toLocaleString('en-US');
const signed = (n, f = fmt) => (n > 0 ? '+' : n < 0 ? MINUS : '') + f(Math.abs(n));
const pct = (x, d = 1) => (x * 100).toFixed(d) + '%';
const signedPct = (x, d = 0) => signed(x * 100, v => v.toFixed(d)) + '%';
const money = n => n >= 100 ? '$' + fmt(n) : '$' + n.toFixed(2);
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

/* Dates in the file are local wall-clock times. The page moves them forward by whole days so the
   file's last moment lands on the most recent matching time today, keeping the sample current. */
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
    dayShift = Math.round((b - a) / 864e5);
}
const dayLabel = d => d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
const clock = d => d.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit', hour12: false });
function sameDay(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate(); }
function when(d) {
    const now = at(meta.as_of);
    const y = new Date(now); y.setDate(y.getDate() - 1);
    if (sameDay(d, now)) return `Today ${clock(d)}`;
    if (sameDay(d, y)) return `Yesterday ${clock(d)}`;
    return `${dayLabel(d)}, ${clock(d)}`;
}
function periodDays() {
    const start = at(meta.start);
    return Array.from({ length: meta.days }, (_, i) => { const d = new Date(start); d.setDate(d.getDate() + i); return d; });
}
function periodLabel() {
    const days = periodDays();
    return `${dayLabel(days[0])} – ${dayLabel(days[days.length - 1])}`;
}

/* ─── Statistics ───────────────────────────────────── */
function erf(x) {
    const s = Math.sign(x); x = Math.abs(x);
    const t = 1 / (1 + 0.3275911 * x);
    const y = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * Math.exp(-x * x);
    return s * y;
}
const normCdf = z => 0.5 * (1 + erf(z / Math.SQRT2));

function groupTotals(group, lo = 0, hi = 100) {
    const t = { users: 0, matured: 0, paid: 0, used: 0, repeat: 0, scoreSum: 0 };
    data.buckets[group].forEach((b, score) => {
        if (score < lo || score > hi) return;
        t.users += b[0]; t.matured += b[1]; t.paid += b[2]; t.used += b[3]; t.repeat += b[4]; t.scoreSum += score * b[0];
    });
    return t;
}

function experiment() {
    const T = groupTotals('ignitris'), C = groupTotals('control');
    const pt = T.paid / T.matured, pc = C.paid / C.matured;
    const diff = pt - pc;
    const se = Math.sqrt(pt * (1 - pt) / T.matured + pc * (1 - pc) / C.matured);
    const z = diff / se;
    const p = 2 * (1 - normCdf(Math.abs(z)));
    // Relative lift and its 95% range, from the log of the ratio of the two rates.
    const seLog = Math.sqrt((1 - pt) / (pt * T.matured) + (1 - pc) / (pc * C.matured));
    const ratio = pt / pc;
    const costT = T.used * meta.credit_cost, costC = C.used * meta.credit_cost;
    return {
        T, C, pt, pc, p,
        lift: ratio - 1,
        liftLo: ratio * Math.exp(-1.96 * seLog) - 1,
        liftHi: ratio * Math.exp(1.96 * seLog) - 1,
        extra: diff * T.matured,
        extraLo: (diff - 1.96 * se) * T.matured,
        extraHi: (diff + 1.96 * se) * T.matured,
        cpsT: costT / T.users, cpsC: costC / C.users,
        cppT: (costT / T.users) / pt, cppC: (costC / C.users) / pc,
    };
}

/* ─── Tiers (driven by Parameters) ─────────────────── */
function thresholds() {
    let lowMax = parseInt($('policy-low-max').value, 10);
    let highMin = parseInt($('policy-high-min').value, 10);
    if (!Number.isFinite(lowMax)) lowMax = meta.policy.low_max;
    if (!Number.isFinite(highMin)) highMin = meta.policy.high_min;
    lowMax = Math.min(98, Math.max(1, lowMax));
    highMin = Math.min(99, Math.max(lowMax + 1, highMin));
    return { lowMax, highMin };
}
function tierOf(score) {
    const { lowMax, highMin } = thresholds();
    return score >= highMin ? 'high' : score > lowMax ? 'mid' : 'low';
}
function tierRange(key) {
    const { lowMax, highMin } = thresholds();
    return key === 'high' ? [highMin, 99] : key === 'mid' ? [lowMax + 1, highMin - 1] : [1, lowMax];
}
const cap = s => s ? s[0].toUpperCase() + s.slice(1) : s;

/* ─── Init ─────────────────────────────────────────── */
document.addEventListener('DOMContentLoaded', () => {
    buildIndexRows();
    initNavigation();
    initFilters();
    initPolicy();
    initDrawer();
    loadData();

    const gate = $('gate');
    const gateOpen = gate && gate.style.display !== 'none';
    if (gateOpen) window.addEventListener('ignitris:unlocked', () => typeTitle(activeTitle()), { once: true });
    else typeTitle(activeTitle());
});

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
        goTo(btn.dataset.view);
    });
    window.addEventListener('hashchange', () => switchView(viewFromHash()));
    const initial = viewFromHash();
    if (initial !== 'overview') switchView(initial, { silent: true });
}

function viewFromHash() {
    let id = location.hash.replace('#', '');
    if (id === 'events') id = 'decisions';
    return VIEWS.some(v => v.id === id) ? id : 'overview';
}

function goTo(viewId) {
    if (location.hash === `#${viewId}`) switchView(viewId);
    else location.hash = viewId;
}

function switchView(viewId, { silent = false } = {}) {
    if (!VIEWS.some(v => v.id === viewId)) viewId = 'overview';
    document.querySelectorAll('.tabs .pill').forEach(p => {
        const on = p.dataset.view === viewId;
        p.classList.toggle('active', on);
        if (on) p.setAttribute('aria-current', 'page'); else p.removeAttribute('aria-current');
    });
    document.querySelectorAll('.view').forEach(v => v.classList.toggle('active', v.id === `view-${viewId}`));
    window.scrollTo(0, 0);
    if (!silent) typeTitle(activeTitle());
    Object.values(charts).forEach(c => c.resize());
}

function activeTitle() {
    return document.querySelector('.view.active .display');
}

/* Headline types itself in, one letter at a time. */
let typingTimer = null;
function typeTitle(el) {
    if (!el) return;
    if (!el.dataset.text) {
        el.dataset.text = el.textContent.trim();
        el.setAttribute('aria-label', el.dataset.text);
        el.innerHTML = el.dataset.text.split(' ').map(word =>
            `<span class="word" aria-hidden="true">${[...word].map(c => `<span class="ch">${c}</span>`).join('')}</span>`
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
        if (i > chars.length) {
            clearInterval(typingTimer);
            el.classList.remove('typing');
        }
    }, 38);
}

/* ─── Data ─────────────────────────────────────────── */
async function loadData() {
    try {
        const res = await fetch('sample_data.json');
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        data = await res.json();
        meta = data.meta;
        computeShift(meta.as_of);
        renderAll();
    } catch (err) {
        console.error('Failed to load sample_data.json', err);
    }
}

function renderAll() {
    if (!data) return;
    renderStatus();
    renderOverview();
    renderUsers();
    renderDecisions();
    renderTiers();
    renderPolicySpec();
    if (openUserId) renderDrawer(openUserId);
}

function renderStatus() {
    const asOf = at(meta.as_of);
    $('status-asof').textContent = `${dayLabel(asOf)}, ${clock(asOf)}`;
    $('foot-updated').textContent = `Data as of ${dayLabel(asOf)}, ${asOf.getFullYear()}, ${clock(asOf)}`;
}

function spec(id, columns) {
    const el = $(id);
    if (!el) return;
    el.innerHTML = columns.map(([k, ...vals]) =>
        `<div><span class="k">${k}</span>${vals.map(v => `<span>→ ${v}</span>`).join('')}</div>`
    ).join('');
}

/* ─── Overview ─────────────────────────────────────── */
function renderOverview() {
    const x = experiment();
    const controlPct = Math.round(meta.control_share * 100);

    spec('spec-overview', [
        ['Workspace', meta.workspace, `${meta.plan.name} plan, $${meta.plan.price}/mo`],
        ['Pilot', periodLabel(), `${meta.days} days`],
        ['Split', `${100 - controlPct}% Ignitris`, `${controlPct}% control`],
    ]);

    countUp('kpi-conv', x.pt, v => pct(v));
    $('kpi-conv-sub').textContent = `Control ${pct(x.pc)} · ${signedPct(x.lift)}`;
    countUp('kpi-extra', x.extra, v => signed(v));
    $('kpi-extra-sub').textContent = `95% range ${signed(x.extraLo)} to ${signed(x.extraHi)}`;
    countUp('kpi-cps', x.cpsT, money);
    $('kpi-cps-sub').textContent = `Control ${money(x.cpsC)} · ${signedPct(x.cpsT / x.cpsC - 1)}`;
    countUp('kpi-cpp', x.cppT, money);
    $('kpi-cpp-sub').textContent = `Control ${money(x.cppC)} · ${signedPct(x.cppT / x.cppC - 1)}`;

    $('fact-lift').textContent = signedPct(x.lift);
    $('fact-ci').textContent = `${signedPct(x.liftLo)} to ${signedPct(x.liftHi)}`;
    $('fact-p').textContent = x.p < 0.001 ? '< 0.001' : x.p.toFixed(3);
    $('n-ignitris').textContent = `n = ${fmt(x.T.matured)}`;
    $('n-control').textContent = `n = ${fmt(x.C.matured)}`;

    const curveT = data.curve.ignitris.map(v => v / x.T.matured);
    const curveC = data.curve.control.map(v => v / x.C.matured);
    lineChart('curve', 'curve-chart', 'curve-tip', curveT.map((_, i) => i), [
        { label: 'Ignitris', data: curveT, color: css('--fg') },
        { label: 'Control', data: curveC, color: css('--fg-3'), dash: [5, 4] },
    ], {
        y: v => pct(v, 1),
        tick: v => `Day ${v}`,
        title: i => i === 0 ? 'Signup day' : `Day ${i} after signup`,
        value: v => pct(v, 2),
    });

    // Spend: the Ignitris group, and the control group's spend per user scaled to the Ignitris group's size.
    const days = periodDays();
    let cumT = 0, cumC = 0;
    const actual = [], estimate = [];
    data.daily.forEach(r => {
        cumT += r.signups[0]; cumC += r.signups[1];
        actual.push(r.credits[0] * meta.credit_cost);
        estimate.push(cumC ? r.credits[1] * meta.credit_cost * (cumT / cumC) : null);
    });
    const saved = estimate.reduce((a, v, i) => a + (v ?? actual[i]) - actual[i], 0);
    const held = data.daily.reduce((a, r) => a + r.held, 0);
    const peak = Math.max(...actual);
    const peakDay = days[actual.indexOf(peak)];
    $('fact-saved').textContent = money(saved);
    $('fact-held').textContent = fmt(held);
    $('fact-peak').textContent = money(peak);
    $('fact-peak').title = dayLabel(peakDay);
    lineChart('spend', 'spend-chart', 'spend-tip', days.map(dayLabel), [
        { label: 'Ignitris', data: actual, color: css('--fg'), fill: true },
        { label: 'Old rule, est.', data: estimate, color: css('--fg-3'), dash: [5, 4] },
    ], {
        y: v => '$' + fmt(v),
        title: i => days[i].toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' }),
        value: v => money(v),
    });

    const signups = data.daily.reduce((a, r) => a + r.signups[0] + r.signups[1], 0);
    const paid = data.daily.reduce((a, r) => a + r.paid[0] + r.paid[1], 0);
    const cost = data.daily.reduce((a, r) => a + r.credits[0] + r.credits[1], 0) * meta.credit_cost;
    $('totals-note').textContent = `Both groups combined, ${periodLabel()}. One credit costs $${meta.credit_cost} in model usage.`;
    countUp('tot-signups', signups, fmt);
    countUp('tot-paid', paid, fmt);
    countUp('tot-mrr', paid * meta.plan.price, v => '$' + fmt(v));
    countUp('tot-cost', cost, v => '$' + fmt(v));
}

/* ─── Users ────────────────────────────────────────── */
function initFilters() {
    document.querySelectorAll('[data-filter]').forEach(btn => btn.addEventListener('click', () => setFilter(btn.dataset.filter)));
    document.querySelectorAll('[data-kind]').forEach(btn => btn.addEventListener('click', () => {
        currentKind = btn.dataset.kind;
        document.querySelectorAll('[data-kind]').forEach(b => b.classList.toggle('active', b === btn));
        renderDecisions();
    }));
    $('sort-select').addEventListener('change', e => { currentSort = e.target.value; renderUsers(); });
    $('group-select').addEventListener('change', e => { currentGroup = e.target.value; renderUsers(); });
}

function setFilter(key) {
    currentFilter = key;
    document.querySelectorAll('[data-filter]').forEach(b => b.classList.toggle('active', b.dataset.filter === key));
    renderUsers();
}

function renderUsers() {
    if (!data) return;
    const all = data.users;
    const { lowMax, highMin } = thresholds();
    const paying = all.filter(u => u.status === 'paid').length;
    spec('spec-users', [
        ['Showing', `${all.length} most recent`, `of ${fmt(meta.total_users)} users`],
        ['Tiers', `High ≥ ${highMin}`, `Low ≤ ${lowMax}`],
        ['In view', `${paying} paying`, `${all.filter(u => u.repeat).length} repeat accounts`],
    ]);

    let users = all.filter(u => currentGroup === 'all' || u.group === currentGroup);
    if (currentFilter === 'paid') users = users.filter(u => u.status === 'paid');
    else if (currentFilter !== 'all') users = users.filter(u => tierOf(u.score) === currentFilter);
    const key = currentSort;
    const val = u => key === 'last_active' || key === 'signed_up' ? parseLocal(u[key]).getTime() : (u[key] ?? 0);
    users.sort((a, b) => val(b) - val(a));

    $('users-tbody').innerHTML = users.length ? users.map(u => {
        const tier = tierOf(u.score);
        return `
        <tr data-user="${u.id}" class="${u.id === openUserId ? 'selected' : ''}" tabindex="0">
            <td><div class="who"><span>${esc(u.name)}${u.repeat ? '<i class="flag" title="Repeat account">Repeat</i>' : ''}</span><small>${esc(u.email)}</small></div></td>
            <td class="${u.group === 'control' ? 'muted' : ''}">${u.group === 'control' ? 'Control' : 'Ignitris'}</td>
            <td class="num mono ${tier === 'high' ? 'score-high' : ''}">${u.score}</td>
            <td><span class="tier"><span class="dot ${u.status === 'paid' ? 'paid' : tier}"></span>${u.status === 'paid' ? 'Paying' : cap(tier)}</span></td>
            <td class="num mono">${fmt(u.credits_used)}</td>
            <td class="num mono">${u.credits_left == null ? '<span class="muted">Pro</span>' : fmt(u.credits_left)}</td>
            <td class="num mono">${u.sessions}</td>
            <td class="num mono">${dayLabel(at(u.signed_up))}</td>
            <td class="num mono">${when(at(u.last_active))}</td>
        </tr>`;
    }).join('') : `<tr class="empty"><td colspan="9">No users match these filters.</td></tr>`;
    $('users-foot').textContent = `${users.length} of ${all.length} shown`;

    $('users-tbody').querySelectorAll('tr[data-user]').forEach(tr => {
        tr.addEventListener('click', () => openDrawer(tr.dataset.user));
        tr.addEventListener('keydown', e => { if (e.key === 'Enter') openDrawer(tr.dataset.user); });
    });
}

/* ─── Decisions ────────────────────────────────────── */
function renderDecisions() {
    if (!data) return;
    const list = $('events-list');
    const all = data.events;
    const byId = Object.fromEntries(data.users.map(u => [u.id, u]));
    const given = all.filter(e => ACTIONS[e.action].kind !== 'upgraded').reduce((a, e) => a + e.amount, 0);
    const oldest = at(all[all.length - 1].t);
    spec('spec-decisions', [
        ['Showing', `${all.length} latest`, `since ${clock(oldest)}`],
        ['Credits given', fmt(given), `${all.filter(e => ACTIONS[e.action].kind === 'topup').length} top-ups`],
        ['Held back', `${all.filter(e => ACTIONS[e.action].kind === 'none').length} decisions`, `${all.filter(e => e.action === 'upgraded').length} upgrades`],
    ]);

    const events = currentKind === 'all' ? all : all.filter(e => ACTIONS[e.action].kind === currentKind);
    $('feed-count').textContent = `${events.length} decisions · newest first`;
    if (!events.length) {
        list.innerHTML = `<div class="feed-row empty"><span class="act">No decisions of this kind in view.</span></div>`;
        return;
    }
    list.innerHTML = events.map(e => {
        const u = byId[e.user];
        const a = ACTIONS[e.action];
        const showTier = a.kind === 'topup' || a.kind === 'none';
        const amt = e.action === 'upgraded' ? `$${e.amount}/mo` : e.amount ? '+' + fmt(e.amount) : '<span class="muted">0</span>';
        return `
        <div class="feed-row">
            <span class="time">${clock(at(e.t))}</span>
            <span><button data-open-user="${u.id}">${esc(u.name)}</button></span>
            <span class="act">${showTier ? `<span class="dot ${e.tier}"></span>` : '<span class="dot none"></span>'}<span class="what">${a.label}<small>${esc(e.reason)}</small></span></span>
            <span class="amt">${amt}</span>
        </div>`;
    }).join('');
    list.querySelectorAll('[data-open-user]').forEach(b => b.addEventListener('click', () => openDrawer(b.dataset.openUser)));
}

/* ─── Distribution ─────────────────────────────────── */
function renderTiers() {
    const T = groupTotals('ignitris');
    const stats = TIERS.map(t => {
        const [lo, hi] = tierRange(t.key);
        const g = groupTotals('ignitris', lo, hi);
        return { ...t, lo, hi, ...g, rate: g.matured ? g.paid / g.matured : 0 };
    });
    const { lowMax, highMin } = thresholds();
    spec('spec-tiers', [
        ['Group', 'Ignitris', `${fmt(T.users)} users`],
        ['Tiers', `High ≥ ${highMin}`, `Low ≤ ${lowMax}`],
        ['Paid in 14 days', `High ${pct(stats[0].rate)}`, `Low ${pct(stats[2].rate)}`],
    ]);

    $('tier-analysis-grid').innerHTML = stats.map((s, i) => {
        const share = T.users ? s.users / T.users : 0;
        return `
        <div class="card tier-card">
            <div class="card-top"><span class="card-idx">0${i + 1}/</span><span class="tier label"><span class="dot ${s.key}"></span>${s.label} · ${s.lo}–${s.hi}</span></div>
            <div class="card-value">${fmt(s.users)}</div>
            <div class="meter${s.key === 'high' ? ' signal' : ''}"><i style="width:${(share * 100).toFixed(1)}%"></i></div>
            <div class="card-sub">${pct(share)} of users</div>
            <div class="rows">
                <div class="row"><span>Paid within 14 days</span><span class="${s.key === 'high' ? 'score-high' : ''}">${pct(s.rate)}</span></div>
                <div class="row"><span>Average credits used</span><span>${s.users ? fmt(s.used / s.users) : '—'}</span></div>
                <div class="row"><span>Average score</span><span>${s.users ? Math.round(s.scoreSum / s.users) : '—'}</span></div>
            </div>
        </div>`;
    }).join('');

    const bands = Array.from({ length: 10 }, (_, i) => {
        const lo = i * 10, hi = i * 10 + 9;
        const g = groupTotals('ignitris', lo, hi);
        return { label: `${lo}–${hi}`, lo, hi, users: g.users, matured: g.matured, rate: g.matured ? g.paid / g.matured : 0 };
    });
    // A band takes the colour of the tier that holds most of its scores.
    const colorFor = b => css(`--tier-${tierOf(b.lo + 5)}`);
    barChart('score', 'score-chart', 'score-tip', bands);
    const chart = charts.score;
    chart.data.datasets[0].backgroundColor = bands.map(colorFor);
    chart.update('none');
}

/* ─── Parameters ───────────────────────────────────── */
const POLICY_INPUTS = ['policy-low-max', 'policy-high-min', 'policy-starter', 'policy-mid-topup', 'policy-high-topup', 'policy-user-cap'];
let policyDefaults = {};

function initPolicy() {
    POLICY_INPUTS.forEach(id => { policyDefaults[id] = $(id).value; });
    $('btn-save-policy').addEventListener('click', () => {
        const btn = $('btn-save-policy');
        const { lowMax, highMin } = thresholds();
        $('policy-low-max').value = lowMax;
        $('policy-high-min').value = highMin;
        renderAll();
        btn.textContent = 'Applied';
        btn.classList.add('done');
        setTimeout(() => { btn.textContent = 'Apply changes'; btn.classList.remove('done'); }, 1800);
    });
    $('btn-reset-policy').addEventListener('click', () => {
        POLICY_INPUTS.forEach(id => { $(id).value = policyDefaults[id]; });
        renderAll();
    });
    document.querySelectorAll('.policy input').forEach(i => i.addEventListener('input', renderPolicySpec));
}

function renderPolicySpec() {
    const v = id => $(id).value;
    const { lowMax, highMin } = thresholds();
    $('policy-mid-range').value = `${lowMax + 1} – ${highMin - 1}`;
    const changed = POLICY_INPUTS.filter(id => $(id).value !== policyDefaults[id]).length;
    spec('spec-policy', [
        ['Tiers', `Low ≤ ${lowMax}`, `High ≥ ${highMin}`],
        ['Top-ups', `+${v('policy-mid-topup')} mid`, `+${v('policy-high-topup')} high`],
        ['Status', changed ? `${changed} edited` : 'Pilot defaults'],
    ]);
}

/* ─── Record drawer ────────────────────────────────── */
function initDrawer() {
    $('drawer-close').addEventListener('click', closeDrawer);
    $('scrim').addEventListener('click', closeDrawer);
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && openUserId) closeDrawer(); });
}

let lastFocus = null;
function openDrawer(userId) {
    if (!data?.users.some(u => u.id === userId)) return;
    if (!openUserId) lastFocus = document.activeElement;
    openUserId = userId;
    renderDrawer(userId);
    $('drawer').classList.add('open');
    $('drawer').setAttribute('aria-hidden', 'false');
    $('scrim').classList.add('open');
    document.querySelectorAll('#users-tbody tr').forEach(tr => tr.classList.toggle('selected', tr.dataset.user === userId));
    $('drawer-close').focus();
}

function closeDrawer() {
    openUserId = null;
    $('drawer').classList.remove('open');
    $('drawer').setAttribute('aria-hidden', 'true');
    $('scrim').classList.remove('open');
    document.querySelectorAll('#users-tbody tr.selected').forEach(tr => tr.classList.remove('selected'));
    if (lastFocus && document.contains(lastFocus)) lastFocus.focus();
}

function renderDrawer(userId) {
    const u = data.users.find(x => x.id === userId);
    if (!u) return;
    const tier = tierOf(u.score);
    const tierLabel = TIERS.find(t => t.key === tier).label;
    const paid = u.status === 'paid';
    $('drawer-kind').textContent = paid ? 'Record · Paying customer' : 'Record · Free user';

    const why = [['Baseline', meta.baseline], ...u.reasons];
    const props = [
        ['Signed up', when(at(u.signed_up))],
        ['Last active', when(at(u.last_active))],
        ['Sessions', u.sessions],
        ['Active on', `${u.days_active} ${u.days_active === 1 ? 'day' : 'days'}`],
        ['Free credits used', fmt(u.credits_used)],
        ['Free credits left', u.credits_left == null ? 'On Pro plan' : fmt(u.credits_left)],
        ['Teammates invited', u.teammates],
        ['API connected', u.api ? 'Yes' : 'No'],
    ];
    const decisions = [...u.decisions].reverse();

    $('drawer-body').innerHTML = `
        <span class="obj-id">usr_${u.id}</span>
        <h2 class="obj-name">${esc(u.name)}</h2>
        <span class="obj-email">${esc(u.email)}</span>
        <div class="obj-tags">
            <span class="tag-box"><span class="dot ${tier}"></span>${tierLabel}</span>
            <span class="tag-box">${u.group === 'control' ? 'Control group' : 'Ignitris group'}</span>
            ${paid ? `<span class="tag-box"><span class="dot paid"></span>Pro since ${dayLabel(at(u.paid_at))}</span>` : ''}
            ${u.repeat ? '<span class="tag-box">Repeat account</span>' : ''}
        </div>
        <div class="obj-score">
            <span class="label">Intent score</span>
            <b class="mono ${tier === 'high' ? 'score-high' : ''}">${u.score}<small>/100</small></b>
            <div class="meter${tier === 'high' ? ' signal' : ''}"><i></i></div>
            ${u.group === 'control' ? '<p class="obj-note">Scored, but not acted on: the control group keeps the old rule.</p>' : ''}
        </div>
        <div class="obj-section">
            <span class="label">Why this score</span>
            <div class="rows why">
                ${why.map(([k, v]) => `<div class="row"><span>${esc(k)}</span><span class="${v < 0 ? 'neg' : ''}">${k === 'Baseline' ? v : signed(v)}</span></div>`).join('')}
                <div class="row total"><span>Score</span><span>${u.score}</span></div>
            </div>
        </div>
        <div class="obj-section">
            <span class="label">Properties</span>
            <div class="rows">${props.map(([k, v]) => `<div class="row"><span>${k}</span><span>${v}</span></div>`).join('')}</div>
        </div>
        <div class="obj-section">
            <span class="label">Credit decisions</span>
            <div class="rows">${decisions.map(d => `
                <div class="row"><span>${ACTIONS[d.action].label}<small>${when(at(d.t))}</small></span><span>${d.action === 'upgraded' ? `$${d.amount}/mo` : d.amount ? '+' + fmt(d.amount) : '0'}</span></div>`).join('')}
            </div>
        </div>`;
    requestAnimationFrame(() => {
        const bar = $('drawer-body').querySelector('.meter i');
        if (bar) bar.style.width = `${Math.min(100, u.score)}%`;
    });
}

/* ─── Charts ───────────────────────────────────────── */
function baseScales(yFormat, xTick) {
    const mono = css('--mono') || 'monospace';
    const tickColor = css('--fg-3');
    return {
        y: {
            beginAtZero: true,
            border: { display: false },
            grid: { color: 'rgba(255, 255, 255, 0.07)' },
            ticks: { color: tickColor, font: { family: mono, size: 10 }, maxTicksLimit: 5, padding: 10, callback: v => yFormat(v) },
        },
        x: {
            border: { color: 'rgba(255, 255, 255, 0.33)' },
            grid: { display: false },
            ticks: {
                color: tickColor, font: { family: mono, size: 10 }, maxTicksLimit: 8, maxRotation: 0, autoSkipPadding: 16, padding: 8,
                ...(xTick ? { callback(v) { return xTick(this.getLabelForValue(v)); } } : {}),
            },
        },
    };
}

function lineChart(key, canvasId, tipId, labels, series, fmtr) {
    const canvas = $(canvasId);
    if (!canvas || typeof Chart === 'undefined') return;

    if (charts[key]) {
        const c = charts[key];
        c.data.labels = labels;
        series.forEach((s, i) => { c.data.datasets[i].data = s.data; });
        c.update('none');
        return;
    }

    const ctx = canvas.getContext('2d');
    const datasets = series.map(s => {
        let background = 'transparent';
        if (s.fill) {
            const g = ctx.createLinearGradient(0, 0, 0, canvas.parentElement.offsetHeight || 300);
            g.addColorStop(0, 'rgba(255, 255, 255, 0.14)');
            g.addColorStop(1, 'rgba(255, 255, 255, 0)');
            background = g;
        }
        return {
            label: s.label,
            data: s.data,
            borderColor: s.color,
            backgroundColor: background,
            fill: !!s.fill,
            borderWidth: 1.5,
            borderDash: s.dash || [],
            tension: 0.3,
            spanGaps: true,
            pointRadius: 0,
            pointHoverRadius: 3.5,
            pointHoverBackgroundColor: s.color,
            pointHoverBorderColor: css('--bg'),
            pointHoverBorderWidth: 2,
        };
    });

    const crosshair = {
        id: 'crosshair',
        afterDraw(chart) {
            const t = chart.tooltip;
            if (!t || !t.getActiveElements().length) return;
            const { ctx: c, chartArea } = chart;
            c.save();
            c.setLineDash([3, 4]);
            c.strokeStyle = 'rgba(255, 255, 255, 0.35)';
            c.lineWidth = 1;
            c.beginPath();
            c.moveTo(t.caretX, chartArea.top);
            c.lineTo(t.caretX, chartArea.bottom);
            c.stroke();
            c.restore();
        },
    };

    charts[key] = new Chart(ctx, {
        type: 'line',
        data: { labels, datasets },
        plugins: [crosshair],
        options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: reduceMotion() ? false : { duration: 1000, easing: 'easeInOutQuart' },
            interaction: { mode: 'index', intersect: false },
            plugins: {
                legend: { display: false },
                tooltip: {
                    enabled: false,
                    external: c => externalTip(c, tipId, p => fmtr.title(p[0].dataIndex), p => p.map(pt => [pt.dataset.label, pt.raw == null ? '—' : fmtr.value(pt.raw)])),
                },
            },
            scales: baseScales(fmtr.y, fmtr.tick),
        },
    });
}

function barChart(key, canvasId, tipId, bands) {
    const canvas = $(canvasId);
    if (!canvas || typeof Chart === 'undefined') return;
    const labels = bands.map(b => b.label);
    const values = bands.map(b => b.rate);
    if (charts[key]) {
        const c = charts[key];
        c.$bands = bands;
        c.data.datasets[0].data = values;
        c.update('none');
        return;
    }
    charts[key] = new Chart(canvas.getContext('2d'), {
        type: 'bar',
        data: { labels, datasets: [{ label: 'Paid within 14 days', data: values, backgroundColor: css('--fg-3'), borderWidth: 0, borderRadius: 0, barPercentage: 0.72, categoryPercentage: 0.9 }] },
        options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: reduceMotion() ? false : { duration: 900, easing: 'easeOutQuart' },
            interaction: { mode: 'index', intersect: false },
            plugins: {
                legend: { display: false },
                tooltip: {
                    enabled: false,
                    external: c => externalTip(c, tipId, p => `Score ${p[0].label}`, p => {
                        const b = charts[key].$bands[p[0].dataIndex];
                        return [['Paid within 14 days', pct(b.rate)], ['Users', fmt(b.users)]];
                    }),
                },
            },
            scales: (() => {
                const sc = baseScales(v => pct(v, 0));
                sc.x.ticks.maxTicksLimit = bands.length;
                sc.x.ticks.autoSkipPadding = 6;
                return sc;
            })(),
        },
    });
    charts[key].$bands = bands;
}

function externalTip(context, tipId, titleFn, rowsFn) {
    const tip = $(tipId);
    const t = context.tooltip;
    if (!tip) return;
    if (t.opacity === 0) { tip.classList.remove('visible'); return; }
    const pts = t.dataPoints || [];
    if (!pts.length) return;
    tip.innerHTML = `<div class="t">${titleFn(pts)}</div>` + rowsFn(pts).map(([k, v]) =>
        `<div class="r"><span>${k}</span><span>${v}</span></div>`
    ).join('');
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
    if (from === end) return;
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
