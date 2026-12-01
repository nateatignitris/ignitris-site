/* Ignitris demo console. Renders simulation_results.json; see DESIGN.md for the visual language. */

const CREDIT_PRICE = 0.005;
const VIEWS = [
    { id: 'overview', index: '0.1', name: 'Overview' },
    { id: 'users',    index: '0.2', name: 'Users' },
    { id: 'events',   index: '0.3', name: 'Live feed' },
    { id: 'tiers',    index: '0.4', name: 'Distribution' },
    { id: 'policy',   index: '0.5', name: 'Parameters' },
];
const TIERS = [
    { key: 'high', label: 'High intent', varName: '--tier-high' },
    { key: 'mid',  label: 'Mid intent',  varName: '--tier-mid' },
    { key: 'low',  label: 'Low intent',  varName: '--tier-low' },
];
const ACTION_LABELS = {
    low_intent_drip:   'Low-intent drip credit',
    low_drip:          'Low-intent drip credit',
    progressive_topup: 'Progressive top-up issued',
    usage_bonus:       'Usage bonus triggered',
    initial_grant:     'Initial credit grant',
    credit_topup:      'Credit top-up issued',
};

let data = null;
let currentView = 'overview';
let currentFilter = 'all';
let currentSort = 'intent_score';
let openUserId = null;
const charts = {};
const prevValues = {};

const $ = id => document.getElementById(id);
const css = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim();
const fmt = n => Math.round(n).toLocaleString('en-US');
const pretty = s => (s ?? '').replace(/_/g, ' ');
const cap = s => s ? s[0].toUpperCase() + s.slice(1) : s;
const reduceMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;

function getTier(score) {
    const high = parseFloat($('policy-high-min')?.value) || 0.67;
    const lowMax = parseFloat($('policy-low-max')?.value) || 0.33;
    if (score >= high) return 'high';
    if (score > lowMax) return 'mid';
    return 'low';
}

/* ─── Init ─────────────────────────────────────────── */
document.addEventListener('DOMContentLoaded', () => {
    buildIndexRows();
    initNavigation();
    initFilters();
    initPolicy();
    initDrawer();
    loadData();
    setInterval(loadData, 8000);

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
    const id = location.hash.replace('#', '');
    return VIEWS.some(v => v.id === id) ? id : 'overview';
}

function goTo(viewId) {
    if (location.hash === `#${viewId}`) switchView(viewId);
    else location.hash = viewId;
}

function switchView(viewId, { silent = false } = {}) {
    if (!VIEWS.some(v => v.id === viewId)) viewId = 'overview';
    currentView = viewId;
    document.querySelectorAll('.tabs .pill').forEach(p => p.classList.toggle('active', p.dataset.view === viewId));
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
        const res = await fetch('simulation_results.json', { cache: 'no-store' });
        data = await res.json();
        renderAll();
    } catch (err) {
        console.error('Failed to load simulation_results.json', err);
    }
}

function renderAll() {
    if (!data) return;
    renderStatus();
    renderOverview();
    renderUsers();
    renderEvents();
    renderTiers();
    renderPolicySpec();
    if (openUserId) renderDrawer(openUserId);
}

function renderStatus() {
    $('status-tick').textContent = `Tick ${data.summary.current_tick}`;
    const last = data.history?.[data.history.length - 1];
    if (last) $('foot-updated').textContent = `Simulation clock ${new Date(last.timestamp).toLocaleString('en-US', { month: 'short', day: 'numeric', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false })}`;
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
    const s = data.summary;
    const users = data.users;
    const pool = data.pool ?? { total_allocated: 1000000, total_remaining: 1000000 - s.total_credits_dispersed, utilization_pct: s.total_credits_dispersed / 10000 };

    spec('spec-overview', [
        ['Dataset', 'Simulation', `${fmt(s.total_users)} users`],
        ['Clock', `Tick ${s.current_tick}`, `${fmt(s.total_events)} events`],
        ['Pool', `${fmt(pool.total_allocated)} credits`, `${pool.utilization_pct.toFixed(1)}% used`],
    ]);

    countUp('today-total', s.total_credits_dispersed * CREDIT_PRICE, v => '$' + fmt(v));
    const avgIntent = users.reduce((a, u) => a + u.intent_score, 0) / users.length;
    countUp('agg-intent-score', avgIntent, v => v.toFixed(3));
    $('agg-intent-sub').textContent = `Mean across ${users.length} sampled users`;
    countUp('kpi-credits-dispersed', s.total_credits_dispersed, fmt);
    countUp('pool-remaining', pool.total_remaining, fmt);
    $('pool-used').textContent = `${pool.utilization_pct.toFixed(1)}% of the pool used`;
    $('pool-total').textContent = `Of ${fmt(pool.total_allocated)} allocated`;
    requestAnimationFrame(() => { $('pool-bar-fill').style.width = `${Math.min(100, pool.utilization_pct)}%`; });

    const counts = tierCounts(users);
    $('cohorts').innerHTML = TIERS.map(t =>
        `<button class="tag-box" data-goto-filter="${t.key}"><span class="dot ${t.key}"></span>${t.label}<span class="n">${counts[t.key]}</span></button>`
    ).join('');
    $('cohorts').querySelectorAll('[data-goto-filter]').forEach(b => b.addEventListener('click', () => {
        setFilter(b.dataset.gotoFilter);
        goTo('users');
    }));

    const hist = data.history ?? [];
    if (hist.length) {
        const vals = hist.map(h => h.credits_dispersed);
        const peak = Math.max(...vals);
        const peakTick = hist[vals.indexOf(peak)].tick;
        $('fact-peak').textContent = `${fmt(peak)}`;
        $('fact-peak').title = `Tick ${peakTick}`;
        $('fact-avg').textContent = fmt(vals.reduce((a, b) => a + b, 0) / vals.length);
        $('fact-latest').textContent = fmt(vals[vals.length - 1]);
        $('velocity-range').textContent = `Ticks ${hist[0].tick}–${hist[hist.length - 1].tick}`;
        lineChart('velocity', 'timeline-chart', 'velocity-tip', hist.map(h => h.tick), [
            { label: 'Credits', data: vals, color: css('--fg'), fill: true },
        ]);
    }

    const gross = s.total_credits_dispersed * CREDIT_PRICE;
    countUp('rev-gross', gross, v => '$' + fmt(v));
    countUp('rev-mrr', gross, v => '$' + fmt(v));
    countUp('rev-arr', gross * 12, v => '$' + fmt(v));
    countUp('rev-arpu', s.total_users ? gross / s.total_users : 0, v => '$' + v.toFixed(2));
}

function tierCounts(users) {
    const c = { high: 0, mid: 0, low: 0 };
    users.forEach(u => c[getTier(u.intent_score)]++);
    return c;
}

/* ─── Users ────────────────────────────────────────── */
function initFilters() {
    document.querySelectorAll('[data-filter]').forEach(btn => btn.addEventListener('click', () => setFilter(btn.dataset.filter)));
    $('sort-select').addEventListener('change', e => { currentSort = e.target.value; renderUsers(); });
}

function setFilter(key) {
    currentFilter = key;
    document.querySelectorAll('[data-filter]').forEach(b => b.classList.toggle('active', b.dataset.filter === key));
    renderUsers();
}

function renderUsers() {
    if (!data) return;
    const all = data.users;
    const personas = {};
    all.forEach(u => { personas[u.persona] = (personas[u.persona] || 0) + 1; });
    const topPersonas = Object.entries(personas).sort((a, b) => b[1] - a[1]).slice(0, 2);
    spec('spec-users', [
        ['Sample', `${all.length} users shown`, `of ${fmt(data.summary.total_users)} simulated`],
        ['Tiers', `High ≥ ${$('policy-high-min').value}`, `Low ≤ ${$('policy-low-max').value}`],
        ['Top personas', ...topPersonas.map(([p, n]) => `${pretty(p)} ${n}`)],
    ]);

    let users = currentFilter === 'all' ? [...all] : all.filter(u => getTier(u.intent_score) === currentFilter);
    users.sort((a, b) => (b[currentSort] ?? 0) - (a[currentSort] ?? 0));

    $('users-tbody').innerHTML = users.map(u => {
        const tier = getTier(u.intent_score);
        const depth = Math.round((u.feature_depth ?? 0) * 100);
        return `
        <tr data-user="${u.id}" class="${u.id === openUserId ? 'selected' : ''}" tabindex="0">
            <td><div class="who"><span>${pretty(u.name)}</span><small>${pretty(u.persona)}</small></div></td>
            <td class="num mono ${tier === 'high' ? 'score-high' : ''}">${u.intent_score.toFixed(3)}</td>
            <td><span class="tier"><span class="dot ${tier}"></span>${tier[0].toUpperCase() + tier.slice(1)}</span></td>
            <td class="num mono">${fmt(u.credit_balance)}</td>
            <td class="num mono">${fmt(u.total_credits_received ?? 0)}</td>
            <td class="num mono">${u.total_sessions}</td>
            <td><div class="bar" title="${depth}%"><i style="width:${depth}%"></i></div></td>
            <td class="num mono">${shortDate(u.last_active)}</td>
        </tr>`;
    }).join('');

    $('users-tbody').querySelectorAll('tr').forEach(tr => {
        tr.addEventListener('click', () => openDrawer(tr.dataset.user));
        tr.addEventListener('keydown', e => { if (e.key === 'Enter') openDrawer(tr.dataset.user); });
    });
}

function shortDate(iso) {
    return new Date(iso).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false });
}

/* ─── Live feed ────────────────────────────────────── */
function renderEvents() {
    const list = $('events-list');
    const events = (data.events ?? []).slice(0, 80);
    const byId = Object.fromEntries(data.users.map(u => [u.id, u]));
    const actions = [...new Set(events.map(e => ACTION_LABELS[e.action] ?? pretty(e.action)))];

    spec('spec-events', [
        ['Showing', `${events.length} latest`, `${fmt(data.summary.total_events)} in total`],
        ['Credits in view', `${fmt(events.reduce((a, e) => a + (e.amount || 0), 0))}`],
        ['Actions', ...actions.slice(0, 2)],
    ]);
    $('feed-count').textContent = `${events.length} decisions · newest first`;

    if (!events.length) {
        list.innerHTML = `<div class="feed-row"><span class="act">No credit decisions recorded yet.</span></div>`;
        return;
    }
    list.innerHTML = events.map(e => {
        const u = byId[e.user_id];
        const who = u
            ? `<button data-open-user="${u.id}">${pretty(u.name)}</button>`
            : `<span class="mono">usr_${e.user_id}</span>`;
        return `
        <div class="feed-row">
            <span class="time">${new Date(e.timestamp).toLocaleTimeString('en-US', { hour12: false })}</span>
            <span>${who}</span>
            <span class="act">${ACTION_LABELS[e.action] ?? pretty(e.action)} <span class="tier"><span class="dot ${e.tier}"></span></span></span>
            <span class="amt">${e.amount ? '+' + fmt(e.amount) : ''}</span>
        </div>`;
    }).join('');
    list.querySelectorAll('[data-open-user]').forEach(b => b.addEventListener('click', () => openDrawer(b.dataset.openUser)));
}

/* ─── Distribution ─────────────────────────────────── */
function renderTiers() {
    const users = data.users;
    const total = users.length;
    const groups = { high: [], mid: [], low: [] };
    users.forEach(u => groups[getTier(u.intent_score)].push(u));
    const avg = (g, f) => g.length ? g.reduce((a, u) => a + (u[f] ?? 0), 0) / g.length : 0;

    const last = data.history?.[data.history.length - 1]?.tier_counts;
    spec('spec-tiers', [
        ['Sample now', `${groups.high.length} high`, `${groups.low.length} low`],
        ['Simulation now', last ? `${fmt(last.high)} high` : '—', last ? `${fmt(last.low)} low` : '—'],
        ['Converted', last ? `${fmt(last.paid)} paid` : '—'],
    ]);

    $('tier-analysis-grid').innerHTML = TIERS.map((t, i) => {
        const g = groups[t.key];
        const pct = total ? (g.length / total) * 100 : 0;
        return `
        <div class="card tier-card">
            <div class="card-top"><span class="card-idx">0${i + 1}/</span><span class="tier label"><span class="dot ${t.key}"></span>${t.label}</span></div>
            <div class="card-value">${g.length}</div>
            <div class="meter${t.key === 'high' ? ' signal' : ''}"><i style="width:${pct}%"></i></div>
            <div class="card-sub">${pct.toFixed(1)}% of sampled users</div>
            <div class="rows">
                <div class="row"><span>Avg intent score</span><span>${avg(g, 'intent_score').toFixed(3)}</span></div>
                <div class="row"><span>Avg credit balance</span><span>${fmt(avg(g, 'credit_balance'))}</span></div>
                <div class="row"><span>Avg credits received</span><span>${fmt(avg(g, 'total_credits_received'))}</span></div>
            </div>
        </div>`;
    }).join('');

    const hist = data.history ?? [];
    if (hist.length) {
        lineChart('cohort', 'cohort-chart', 'cohort-tip', hist.map(h => h.tick), [
            { label: 'High', data: hist.map(h => h.tier_counts.high), color: css('--tier-high') },
            { label: 'Mid',  data: hist.map(h => h.tier_counts.mid),  color: css('--tier-mid') },
            { label: 'Low',  data: hist.map(h => h.tier_counts.low),  color: css('--tier-low') },
            { label: 'Paid', data: hist.map(h => h.tier_counts.paid), color: css('--tier-paid'), dash: [4, 4] },
        ]);
    }
}

/* ─── Parameters ───────────────────────────────────── */
const POLICY_DEFAULTS = {
    'policy-low-max': '0.33', 'policy-mid-min': '0.34', 'policy-high-min': '0.67',
    'policy-low-credit': '10', 'policy-mid-credit': '25', 'policy-high-credit': '40',
    'policy-multiplier': '1.2', 'policy-max-topup': '100', 'policy-max-daily': '200',
};

function initPolicy() {
    $('btn-save-policy').addEventListener('click', () => {
        const btn = $('btn-save-policy');
        const low = parseFloat($('policy-low-max').value);
        $('policy-mid-min').value = (low + 0.01).toFixed(2);
        renderAll();
        btn.textContent = 'Applied';
        btn.classList.add('done');
        setTimeout(() => { btn.textContent = 'Apply changes'; btn.classList.remove('done'); }, 1800);
    });
    $('btn-reset-policy').addEventListener('click', () => {
        Object.entries(POLICY_DEFAULTS).forEach(([id, v]) => { $(id).value = v; });
        renderAll();
    });
    document.querySelectorAll('.policy input').forEach(i => i.addEventListener('input', renderPolicySpec));
}

function renderPolicySpec() {
    const v = id => $(id).value;
    const changed = Object.entries(POLICY_DEFAULTS).filter(([id, d]) => $(id).value !== d).length;
    spec('spec-policy', [
        ['Thresholds', `Low ≤ ${v('policy-low-max')}`, `High ≥ ${v('policy-high-min')}`],
        ['Ceilings', `${v('policy-max-topup')} per top-up`, `${v('policy-max-daily')} per day`],
        ['Status', changed ? `${changed} edited` : 'Simulation defaults'],
    ]);
}

/* ─── Object drawer ────────────────────────────────── */
function initDrawer() {
    $('drawer-close').addEventListener('click', closeDrawer);
    $('scrim').addEventListener('click', closeDrawer);
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && openUserId) closeDrawer(); });
}

function openDrawer(userId) {
    if (!data?.users.some(u => u.id === userId)) return;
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
}

function renderDrawer(userId) {
    const u = data.users.find(x => x.id === userId);
    if (!u) return;
    const tier = getTier(u.intent_score);
    const tierLabel = TIERS.find(t => t.key === tier).label;
    const mine = (data.events ?? []).filter(e => e.user_id === u.id).slice(0, 6);
    const rows = [
        ['Credit balance', fmt(u.credit_balance)],
        ['Total received', fmt(u.total_credits_received ?? 0)],
        ['Sessions', u.total_sessions],
        ['Feature depth', `${((u.feature_depth ?? 0) * 100).toFixed(1)}%`],
        ['API usage volume', fmt(u.api_usage_vol ?? 0)],
        ['Seats invited', u.seats_invited ?? 0],
        ['Friction proximity', (u.friction_proximity ?? 0).toFixed(2)],
        ['Last active', shortDate(u.last_active)],
    ];
    $('drawer-body').innerHTML = `
        <span class="obj-id">usr_${u.id}</span>
        <h2 class="obj-name">${pretty(u.name)}</h2>
        <div class="obj-tags">
            <span class="tag-box"><span class="dot ${tier}"></span>${tierLabel}</span>
            <span class="tag-box">${cap(pretty(u.persona))}</span>
            ${u.current_state ? `<span class="tag-box">${cap(pretty(u.current_state))}</span>` : ''}
        </div>
        <div class="obj-score">
            <span class="label">Intent score</span>
            <b class="mono ${tier === 'high' ? 'score-high' : ''}">${u.intent_score.toFixed(3)}</b>
            <div class="meter${tier === 'high' ? ' signal' : ''}"><i style="width:${Math.min(100, u.intent_score * 100)}%"></i></div>
        </div>
        <div class="obj-section">
            <span class="label">Properties</span>
            <div class="rows">${rows.map(([k, v]) => `<div class="row"><span>${k}</span><span>${v}</span></div>`).join('')}</div>
        </div>
        <div class="obj-section">
            <span class="label">Credit decisions</span>
            <div class="rows">${mine.length
                ? mine.map(e => `<div class="row"><span>${ACTION_LABELS[e.action] ?? pretty(e.action)}</span><span>+${fmt(e.amount || 0)}</span></div>`).join('')
                : `<div class="row"><span>None in the latest feed</span><span></span></div>`}
            </div>
        </div>`;
    requestAnimationFrame(() => {
        const bar = $('drawer-body').querySelector('.meter i');
        if (bar) bar.style.width = `${Math.min(100, u.intent_score * 100)}%`;
    });
}

/* ─── Charts ───────────────────────────────────────── */
function lineChart(key, canvasId, tipId, labels, series) {
    const canvas = $(canvasId);
    if (!canvas || typeof Chart === 'undefined') return;

    if (charts[key]) {
        const c = charts[key];
        c.data.labels = labels;
        series.forEach((s, i) => { c.data.datasets[i].data = s.data; });
        c.update('none');
        return;
    }

    const mono = css('--mono') || 'monospace';
    const tickColor = css('--fg-3');
    const grid = 'rgba(255, 255, 255, 0.07)';
    const ctx = canvas.getContext('2d');

    const datasets = series.map(s => {
        let background = 'transparent';
        if (s.fill) {
            const g = ctx.createLinearGradient(0, 0, 0, canvas.parentElement.offsetHeight || 300);
            g.addColorStop(0, 'rgba(255, 255, 255, 0.16)');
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
            tension: 0.35,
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
            animation: reduceMotion() ? false : { duration: 1200, easing: 'easeInOutQuart' },
            interaction: { mode: 'index', intersect: false },
            plugins: {
                legend: { display: false },
                tooltip: { enabled: false, external: ctxTip => externalTip(ctxTip, tipId) },
            },
            scales: {
                y: {
                    beginAtZero: true,
                    border: { display: false },
                    grid: { color: grid },
                    ticks: { color: tickColor, font: { family: mono, size: 10 }, maxTicksLimit: 5, padding: 10, callback: v => fmt(v) },
                },
                x: {
                    border: { color: 'rgba(255, 255, 255, 0.33)' },
                    grid: { display: false },
                    ticks: { color: tickColor, font: { family: mono, size: 10 }, maxTicksLimit: 8, maxRotation: 0, padding: 8 },
                },
            },
        },
    });
}

function externalTip(context, tipId) {
    const tip = $(tipId);
    const t = context.tooltip;
    if (!tip) return;
    if (t.opacity === 0) { tip.classList.remove('visible'); return; }
    const pts = t.dataPoints || [];
    if (!pts.length) return;
    tip.innerHTML = `<div class="t">Tick ${pts[0].label}</div>` + pts.map(p =>
        `<div class="r"><span>${p.dataset.label}</span><span>${fmt(p.raw)}</span></div>`
    ).join('');
    const wrap = tip.parentElement;
    const w = tip.offsetWidth || 160;
    let left = t.caretX + 14;
    if (left + w > wrap.clientWidth) left = t.caretX - w - 14;
    tip.style.left = `${Math.max(0, left)}px`;
    tip.style.top = `${Math.max(0, t.caretY - 24)}px`;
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
