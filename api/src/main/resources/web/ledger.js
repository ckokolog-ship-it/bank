// ledger.js -- the pages of the general ledger (/ledger/): they speak to /api/ledger/ (bk-api) with the token of the
// login of the bank (the same users; what writes: MANAGER). No library; the rules are all in the database
// (GL_CORE): its errors (GL-4xx) are shown as they come.
'use strict';

const S = { token: null, me: null, company: null, filter: {} };
const ROLES = ['TELLER', 'MANAGER', 'ADMIN'];
const KIND = { A: 'Ενεργητικό', L: 'Υποχρεώσεις', Q: 'Καθαρή θέση', X: 'Έξοδα', R: 'Έσοδα', S: 'Αποτελέσματα', O: 'Τάξεως' };
const STATUS = { D: 'Πρόχειρο', P: 'Καταχωρημένο' };
const PERIOD = (p) => p === 0 ? '0 · Άνοιγμα' : p === 13 ? '13 · Κλείσιμο' : String(p).padStart(2, '0');
const LEVELS = { 1: '1 · Ομάδες', 2: '2 · Πρωτοβάθμιοι', 3: '3 · Δευτεροβάθμιοι', 4: '4 · Τριτοβάθμιοι', 99: 'Όλοι' };

// ---------------------------------------------------------------------------------------------
// the elements (as payroll.js)
function h(tag, attrs, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (k === 'value') e.value = v;
    else e.setAttribute(k, v === true ? '' : v);
  }
  for (const k of kids.flat(Infinity)) {
    if (k == null || k === false) continue;
    e.append(k instanceof Node ? k : document.createTextNode(String(k)));
  }
  return e;
}
const $ = (id) => document.getElementById(id);
const money = (v) => v == null ? '' : Number(v).toLocaleString('el-GR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const money0 = (v) => Number(v) ? money(v) : '';
const date = (v) => v ? v.slice(8, 10) + '/' + v.slice(5, 7) + '/' + v.slice(0, 4) : '';
const dateTime = (v) => v ? date(v) + ' ' + v.slice(11, 16) : '';
const can = (role) => S.me && ROLES.indexOf(S.me.role) >= ROLES.indexOf(role);
const td = (v, cls) => h('td', { class: cls }, v);
const tdn = (v) => h('td', { class: 'num' }, v);
const today = () => new Date().toISOString().slice(0, 10);
// an amount as typed: 1.234,56 or 1234.56
function amount(s) {
  s = String(s || '').replace(/\s/g, '');
  if (!s) return 0;
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.');
  const n = Number(s);
  return Number.isFinite(n) ? Math.round(n * 100) / 100 : NaN;
}

function toast(text, bad) {
  const t = $('toast');
  t.textContent = text;
  t.className = 'toast' + (bad ? ' bad' : '');
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => t.classList.add('hidden'), bad ? 6000 : 3000);
}

function table(heads, rows, foot, cls) {
  return h('div', { class: 'table-wrap' }, h('table', { class: cls || null },
    h('thead', null, h('tr', null, heads.map((x) => h('th', { class: x.startsWith('#') ? 'num' : null }, x.replace(/^#/, ''))))),
    h('tbody', null, rows.length ? rows : h('tr', null, h('td', { colspan: heads.length, class: 'muted' }, 'Τίποτα'))),
    foot ? h('tfoot', null, foot) : null));
}

function field(label, input) {
  return h('label', null, label, input);
}

function form(fields, onsubmit, button) {
  const f = h('form', { class: 'row' }, fields, h('button', { type: 'submit', class: 'primary' }, button || 'Αποθήκευση'));
  f.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const b = f.querySelector('button[type=submit]');
    b.disabled = true;
    try { await onsubmit(f); } catch (e) { toast(e.message, true); } finally { b.disabled = false; }
  });
  return f;
}

function values(f) {
  const o = {};
  for (const e of f.querySelectorAll('[name]')) {
    const v = e.value.trim();
    o[e.name] = v === '' ? null : (e.dataset.num ? Number(v.replace(',', '.')) : v);
  }
  return o;
}

function sel(name, options, value) {
  return h('select', { name }, Object.entries(options).map(([k, v]) => h('option', { value: k, selected: String(k) === String(value) }, v)));
}

function btn(text, cls, onclick) {
  const b = h('button', { type: 'button', class: cls || null }, text);
  b.addEventListener('click', async () => {
    b.disabled = true;
    try { await onclick(); } catch (e) { toast(e.message, true); } finally { b.disabled = false; }
  });
  return b;
}

// the second currency of the company (none: null): its columns in the books; a balance with Χ / Π
const cur2 = (C) => (C && C.c && C.c.currency2) || null;
const sided = (v) => Number(v) ? money(Math.abs(v)) + (Number(v) > 0 ? ' Χ' : ' Π') : '0,00';
const rateText = (v) => v == null ? '' : Number(v).toLocaleString('el-GR', { maximumFractionDigits: 8 });
// a line in a foreign currency: «USD 1.000,00 @ 1,085» (none: '')
const fxText = (l) => l && l.currency ? l.currency + ' ' + money(l.amount_cur) + ' @ ' + rateText(l.rate) : '';
const anyFx = (ls) => ls.some((l) => l.currency);
const numInput = (name, value, attrs) => h('input', Object.assign({ name, value, inputmode: 'decimal', 'data-num': '1' }, attrs || {}));

// ---------------------------------------------------------------------------------------------
// the service
async function api(path, body) {
  const opt = { method: body === undefined ? 'GET' : 'POST', headers: {} };
  if (S.token) opt.headers.Authorization = 'Bearer ' + S.token;
  if (body !== undefined) {
    opt.headers['Content-Type'] = 'application/json';
    opt.body = JSON.stringify(body);
  }
  const r = await fetch('/api/' + path, opt);
  const j = await r.json().catch(() => ({ message: 'Λάθος απάντηση (' + r.status + ')' }));
  if (r.status === 401 && S.token) logout(true);
  if (!r.ok) throw new Error(j.message || ('Λάθος ' + r.status));
  return j;
}
const gl = (path, body) => api('ledger/' + path, body);
const qs = (o) => Object.entries(o).filter(([, v]) => v != null && v !== '').map(([k, v]) => k + '=' + encodeURIComponent(v)).join('&');
// a report of the ledger on the Reports Server (GL_BALANCE, GL_TRIAL, GL_DAYBOOK, GL_LEDGER: reports/mkreports.py), its
// parameters P_*: a button when its rwservlet is set (bk_setting REPORTS_URL: db/SET_REPORTS_URL.sql), else none
let REPORTS = null;
async function reportBtn(name, params) {
  if (REPORTS == null) REPORTS = await gl('reports').catch(() => ({}));
  if (!REPORTS.url) return null;
  const href = REPORTS.url + '&report=' + name + '.rdf&destype=cache&desformat=' + (REPORTS.format || 'PDF') + '&' + qs(params);
  return btn('📄 Oracle Reports', null, () => window.open(href, '_blank', 'noopener'));
}

// ---------------------------------------------------------------------------------------------
// the login (the token of the bank: the same in its pages, in this tab)
function showLogin() {
  $('app').classList.add('hidden');
  $('login').classList.remove('hidden');
  $('login-user').focus();
}

async function start() {
  try { S.token = sessionStorage.getItem('bk-token'); } catch (e) { S.token = null; }
  try { S.company = Number(sessionStorage.getItem('gl-company')) || null; } catch (e) { S.company = null; }
  if (S.token) {
    try {
      S.me = await api('auth/me');
      return enter();
    } catch (e) { S.token = null; }
  }
  showLogin();
}

function enter() {
  $('login').classList.add('hidden');
  $('app').classList.remove('hidden');
  $('who').textContent = S.me.full_name + ' · ' + S.me.role;
  nav();
  route();
}

function logout(expired) {
  if (S.token && !expired) api('auth/logout', {}).catch(() => {});
  S.token = null;
  S.me = null;
  try { sessionStorage.removeItem('bk-token'); } catch (e) { /* none */ }
  showLogin();
  if (expired) $('login-msg').textContent = 'Η σύνδεση έληξε: ξανά είσοδος';
}

$('login-form').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  $('login-msg').textContent = '';
  try {
    const r = await api('auth/login', { username: $('login-user').value, password: $('login-pw').value });
    S.token = r.token;
    try { sessionStorage.setItem('bk-token', r.token); } catch (e) { /* none */ }
    $('login-pw').value = '';
    S.me = await api('auth/me');
    enter();
  } catch (e) { $('login-msg').textContent = e.message; }
});
$('logout').addEventListener('click', () => logout(false));

// ---------------------------------------------------------------------------------------------
// the menu (as payroll.js: an accordion, one group open)
const MENU = [
  { key: 'books', title: '📒 Βιβλία', items: [['entries', 'Άρθρα'], ['daybook', 'Ημερολόγιο'], ['trial', 'Ισοζύγιο'],
    ['card', 'Καθολικό - καρτέλα'], ['balance', 'Ισολογισμός'], ['results', 'Αποτελέσματα χρήσης'],
    ['fx', 'Συναλλαγματικές διαφορές'], ['vat', 'ΦΠΑ'], ['cctrial', 'Κέντρα κόστους'], ['check', 'Έλεγχος']] },
  { key: 'bank', title: '🏦 Τράπεζα', items: [['bank', 'Κινήσεις λογαριασμών'], ['bmap', 'Αντιστοίχιση κινήσεων']] },
  { key: 'payroll', title: '💼 Μισθοδοσία', items: [['payroll', 'Λογιστικοποίηση'], ['pmap', 'Αντιστοίχιση στοιχείων']] },
  { key: 'setup', title: '⚙️ Ρυθμίσεις', items: [['companies', 'Εταιρείες'], ['accounts', 'Λογιστικό σχέδιο'],
    ['years', 'Χρήσεις και περίοδοι'], ['journals', 'Ημερολόγια'], ['vatcodes', 'Κωδικοί ΦΠΑ'],
    ['centers', 'Κέντρα κόστους']] }];
const MENU_OF = { entry: 'entries' };

function nav() {
  const n = $('nav');
  n.replaceChildren(...MENU.map((g) => {
    const d = h('details', { class: 'grp', 'data-key': g.key }, h('summary', null, g.title),
      h('div', { class: 'grp-items' }, g.items.map(([href, text]) => h('a', { href: '#/' + href, 'data-page': href }, text))));
    d.addEventListener('toggle', () => {
      if (!d.open) return;
      for (const o of n.querySelectorAll('details.grp')) if (o !== d) o.open = false;
    });
    return d;
  }));
}

function menu(open) {
  $('side').classList.toggle('open', open);
  $('scrim').classList.toggle('open', open);
  $('menu-btn').setAttribute('aria-expanded', open ? 'true' : 'false');
}

function markMenu(page) {
  const here = MENU_OF[page] || page;
  for (const g of document.querySelectorAll('#nav details.grp')) {
    let on = false;
    for (const a of g.querySelectorAll('a')) {
      a.classList.toggle('on', a.dataset.page === here);
      on = on || a.dataset.page === here;
    }
    g.classList.toggle('has-on', on);
    if (on) g.open = true;
  }
}

document.body.append(h('div', { id: 'scrim', class: 'scrim', onclick: () => menu(false) }));
$('menu-btn').addEventListener('click', () => menu(!$('side').classList.contains('open')));
$('nav').addEventListener('click', (ev) => { if (ev.target.closest('a')) menu(false); });
document.addEventListener('keydown', (ev) => { if (ev.key === 'Escape') menu(false); });
window.addEventListener('hashchange', route);

async function route() {
  if (!S.me) return;
  const [page, id] = (location.hash.replace(/^#\/?/, '') || 'entries').split('/');
  markMenu(page);
  const m = $('main');
  m.replaceChildren(h('p', { class: 'muted' }, 'Φόρτωση…'));
  try {
    const f = { companies, accounts, years, journals, entries, entry, trial, card, daybook, balance, results, fx, vat, vatcodes, centers, cctrial, bank, bmap, payroll, pmap, check }[page] || entries;
    m.replaceChildren(await f(id));
  } catch (e) {
    m.replaceChildren(h('div', { class: 'card' }, h('p', { class: 'error' }, e.message)));
  }
}

// ---------------------------------------------------------------------------------------------
// the company of the books (one at a time: chosen here, kept in this tab)
async function company() {
  const list = await gl('companies');
  let c = list.find((x) => x.id === S.company);
  if (!c && list.length) {
    c = list[0];
    choose(c.id);
  }
  return { list, c, years: c && c.years ? String(c.years).split(',').map(Number) : [] };
}

function choose(id) {
  S.company = Number(id);
  try { sessionStorage.setItem('gl-company', String(id)); } catch (e) { /* none */ }
}

function companyBar(C) {
  if (!C.c) {
    return h('div', { class: 'card' }, h('p', null, 'Δεν υπάρχει εταιρεία ακόμη: ', h('a', { href: '#/companies' }, 'νέα εταιρεία'), '.'));
  }
  const s = sel('company', Object.fromEntries(C.list.map((x) => [x.id, x.name + (x.afm ? ' · ' + x.afm : '')])), C.c.id);
  s.addEventListener('change', () => { choose(s.value); route(); });
  return h('div', { class: 'card noprint' }, h('div', { class: 'row' }, field('Εταιρεία', s)));
}

// ---------------------------------------------------------------------------------------------
// the companies
async function companies() {
  const [C, employers, curs] = await Promise.all([company(), api('payroll/employers').catch(() => []), gl('currencies')]);
  const cur = Object.assign({ '': '— χωρίς' }, Object.fromEntries(curs.map((x) => [x.code, x.code + ' · ' + x.name])));
  const box = h('div');
  box.append(h('div', { class: 'card' }, h('h2', null, 'Εταιρείες'),
    h('p', { class: 'muted' }, 'Κάθε εταιρεία κρατά τα δικά της βιβλία. Το λογιστικό σχέδιο είναι κοινό. Κλικ: η εταιρεία των σελίδων.'),
    table(['#Κωδ.', 'Επωνυμία', 'ΑΦΜ', 'Εργοδότης μισθοδοσίας', '2ο νόμισμα', 'Χρήσεις', ''],
      C.list.map((x) => h('tr', { class: 'click', onclick: () => { choose(x.id); location.hash = '#/entries'; } },
        tdn(x.id), td(x.name), td(x.afm, 'mono'), td(x.employer), td(x.currency2, 'mono'), td(x.years),
        td(x.id === S.company ? '✓ επιλεγμένη' : '', 'muted'))))));
  const emp = Object.assign({ '': '—' }, Object.fromEntries(employers.map((e) => [e.id, e.name])));
  if (can('MANAGER') && C.c) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Η εταιρεία ' + C.c.name),
      h('p', { class: 'muted' }, 'Ο εργοδότης της μισθοδοσίας: οι πληρωμένες μισθοδοσίες του μπαίνουν στα βιβλία της (Μισθοδοσία → Λογιστικοποίηση). '
      + 'Δεύτερο νόμισμα: κάθε άρθρο κρατά την ισοτιμία της ημέρας του (της τράπεζας) και κάθε γραμμή το ποσό της και σε αυτό.'),
      form([
        field('Επωνυμία', h('input', { name: 'name', value: C.c.name, required: true })),
        field('ΑΦΜ', h('input', { name: 'afm', value: C.c.afm || '', inputmode: 'numeric', maxlength: 9 })),
        field('Εργοδότης μισθοδοσίας', sel('employer_id', emp, C.c.employer_id ?? '')),
        field('Δεύτερο νόμισμα', sel('currency2', cur, C.c.currency2 || ''))],
      async (f) => {
        const v = values(f);
        if ((v.currency2 || null) !== (C.c.currency2 || null)
          && !confirm('Δεύτερο νόμισμα ' + (v.currency2 || 'κανένα') + ';\nΌλα τα άρθρα της εταιρείας ξαναϋπολογίζονται, το καθένα με την ισοτιμία της ημέρας του.')) return;
        await gl('companies/' + C.c.id, v);
        toast('Αποθηκεύτηκε');
        route();
      })));
  }
  if (can('MANAGER')) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέα εταιρεία'), form([
      field('Επωνυμία', h('input', { name: 'name', required: true })),
      field('ΑΦΜ', h('input', { name: 'afm', inputmode: 'numeric', maxlength: 9 })),
      field('Εργοδότης μισθοδοσίας (για τη λογιστικοποίηση)', sel('employer_id', emp, '')),
      field('Δεύτερο νόμισμα', sel('currency2', cur, ''))],
    async (f) => {
      const v = values(f);
      const c = await gl('companies', v);
      choose(c.id);
      toast('Η εταιρεία ' + c.name + ' καταχωρίστηκε: τώρα άνοιγμα χρήσης');
      location.hash = '#/years';
    }, 'Καταχώριση')));
  }
  return box;
}

// ---------------------------------------------------------------------------------------------
// the chart of accounts
async function accounts() {
  const rows = await gl('accounts');
  const box = h('div');
  const find = h('input', { type: 'search', placeholder: 'Κωδικός ή περιγραφή' });
  const body = h('tbody');
  const edit = h('div');
  const show = () => {
    const t = find.value.trim().toLowerCase();
    body.replaceChildren(...rows.filter((a) => !t || a.code.startsWith(t) || a.descr.toLowerCase().includes(t)).map((a) =>
      h('tr', { class: (a.postable === 'Y' ? '' : 'grp-row ') + (can('MANAGER') ? 'click' : ''), onclick: () => editor(a) },
        td(a.code, 'mono lvl' + Math.min(a.lvl, 6)), td(a.descr), td(KIND[a.kind] || a.kind),
        td(a.active === 'Y' ? '' : 'ανενεργός', 'muted'), td(a.postable === 'Y' ? '✓' : ''), tdn(a.lines || ''))));
  };
  find.addEventListener('input', show);
  function editor(a) {
    if (!can('MANAGER')) return;
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, 'Λογαριασμός ' + a.code), form([
      field('Περιγραφή', h('input', { name: 'descr', value: a.descr, required: true })),
      field('Είδος', sel('kind', KIND, a.kind)),
      field('Ενεργός', sel('active', { Y: 'Ναι', N: 'Όχι' }, a.active))],
    async (f) => {
      await gl('accounts/' + a.code, values(f));
      toast('Αποθηκεύτηκε');
      route();
    })));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  show();
  box.append(h('div', { class: 'card' }, h('h2', null, 'Λογιστικό σχέδιο'),
    h('p', { class: 'muted' }, 'Ομάδα (1 ψηφίο), πρωτοβάθμιος (2 ψηφία), μετά τα μέρη με τελεία: 5 › 54 › 54.03 › 54.03.00. Κινούνται μόνο οι λογαριασμοί χωρίς αναλυτικούς (✓).'),
    h('div', { class: 'row noprint' }, field('Αναζήτηση', find)),
    h('div', { class: 'table-wrap' }, h('table', null,
      h('thead', null, h('tr', null, ['Κωδικός', 'Περιγραφή', 'Είδος', '', 'Κινείται'].map((x) => h('th', null, x)), h('th', { class: 'num' }, 'Γραμμές'))),
      body))));
  box.append(edit);
  if (can('MANAGER')) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέος λογαριασμός'),
      h('p', { class: 'muted' }, 'Ο γονέας του (ο κωδικός πριν από το τελευταίο μέρος) πρέπει να υπάρχει και να μην έχει κινήσεις. Είδος: κενό, του γονέα.'),
      form([
        field('Κωδικός', h('input', { name: 'code', required: true, placeholder: '38.03.01', class: 'mono' })),
        field('Περιγραφή', h('input', { name: 'descr', required: true })),
        field('Είδος', sel('kind', Object.assign({ '': '— του γονέα' }, KIND), ''))],
      async (f) => {
        await gl('accounts', values(f));
        toast('Ο λογαριασμός καταχωρίστηκε');
        route();
      }, 'Καταχώριση')));
  }
  return box;
}

// ---------------------------------------------------------------------------------------------
// the years and their periods
async function years() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const [rows, ys] = await Promise.all([gl('periods?company=' + C.c.id), gl('years?company=' + C.c.id)]);
  const yearOf = Object.fromEntries(ys.map((y) => [y.year, y]));
  const by = {};
  for (const r of rows) (by[r.year] = by[r.year] || []).push(r);
  const mgr = can('MANAGER');
  const card = h('div', { class: 'card' }, h('h2', null, 'Χρήσεις και περίοδοι · ' + C.c.name),
    h('p', { class: 'muted' }, 'Περίοδος 0: άνοιγμα (1/1), 1-12: οι μήνες, 13: κλείσιμο (31/12). Σε κλειστή περίοδο δεν καταχωρείται άρθρο.' + (mgr ? ' Κλικ: κλείνει ή ανοίγει.' : '')));
  for (const [y, ps] of Object.entries(by).sort((a, b) => b[0] - a[0])) {
    const Y = yearOf[y] || {};
    card.append(h('h3', null, 'Χρήση ' + y, Y.closed === 'Y' ? h('span', { class: 'badge' }, 'κλεισμένη') : null),
      h('div', { class: 'periods' }, ps.map((p) =>
      h('button', {
        type: 'button', class: 'period ' + (p.status === 'O' ? 'open' : 'closed'), disabled: !mgr,
        title: p.posted + ' καταχωρημένα, ' + p.drafts + ' πρόχειρα',
        onclick: async () => {
          const to = p.status === 'O' ? 'C' : 'O';
          if (!confirm((to === 'C' ? 'Κλείσιμο' : 'Άνοιγμα') + ' της περιόδου ' + PERIOD(p.period) + '/' + y + ';')) return;
          try {
            await gl('periods', { company_id: C.c.id, year: Number(y), period: p.period, status: to });
            route();
          } catch (e) { toast(e.message, true); }
        }
      }, h('b', null, PERIOD(p.period)), h('span', null, p.status === 'O' ? 'ανοιχτή' : 'κλειστή'),
      h('small', null, p.posted + (p.drafts ? ' + ' + p.drafts + ' πρόχ.' : ''))))));
    if (mgr) card.append(closing(C, Number(y), Y));
  }
  if (!rows.length) card.append(h('p', null, 'Καμία χρήση ακόμη.'));
  box.append(card);
  if (mgr) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Άνοιγμα χρήσης'), form([
      field('Έτος', numInput('year', new Date().getFullYear(), { required: true }))],
    async (f) => {
      await gl('years', { company_id: C.c.id, year: values(f).year });
      toast('Η χρήση άνοιξε');
      route();
    }, 'Άνοιγμα')));
  }
  return box;
}

// the closing of a year (its results to 42, its balance sheet, the next year opened), or its undoing
function closing(C, y, Y) {
  if (Y.closed === 'Y') {
    return h('div', { class: 'actions' }, btn('↩ Αναίρεση κλεισίματος ' + y, null, async () => {
      if (!confirm('Αναίρεση του κλεισίματος της χρήσης ' + y + ';\nΤα άρθρα του κλεισίματος και το άνοιγμα της ' + (y + 1) + ' αντιλογίζονται, οι περίοδοι ξανανοίγουν.')) return;
      try {
        const r = await gl('years/' + y + '/reopen', { company_id: C.c.id });
        toast('Αναίρεση: ' + r.made + ' αντιλογισμοί');
        route();
      } catch (e) { toast(e.message, true); }
    }));
  }
  return form([
    field('Απογραφή λήξης (εμπορεύματα, για το κόστος πωληθέντων · κενό: χωρίς)', numInput('stock', '', { placeholder: 'π.χ. 25000,00' }))],
  async (f) => {
    const v = values(f);
    if (!confirm('Κλείσιμο της χρήσης ' + y + ';\nΤα αποτελέσματα πηγαίνουν στο 42, ο ισολογισμός κλείνει στο 89.01 και ανοίγει η ' + (y + 1) + '. Οι περίοδοι κλείνουν.')) return;
    const r = await gl('years/' + y + '/close', { company_id: C.c.id, stock: v.stock === '' ? null : v.stock });
    toast('Η χρήση ' + y + ' έκλεισε: ' + r.made + ' άρθρα');
    route();
  }, 'Κλείσιμο χρήσης ' + y);
}

// ---------------------------------------------------------------------------------------------
// the journals
async function journals() {
  const rows = await gl('journals');
  const box = h('div');
  box.append(h('div', { class: 'card' }, h('h2', null, 'Ημερολόγια'),
    h('p', { class: 'muted' }, 'Κάθε ημερολόγιο αριθμεί τα άρθρα του ανά εταιρεία και χρήση (1, 2, 3 ...) όταν καταχωρούνται.'),
    table(['Κωδικός', 'Περιγραφή'], rows.map((j) => h('tr', null, td(j.code, 'mono'), td(j.descr))))));
  if (can('MANAGER')) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέο ημερολόγιο'), form([
      field('Κωδικός (έως 6 λατινικά)', h('input', { name: 'code', required: true, maxlength: 6, class: 'mono' })),
      field('Περιγραφή', h('input', { name: 'descr', required: true }))],
    async (f) => { await gl('journals', values(f)); toast('Καταχωρίστηκε'); route(); }, 'Καταχώριση')));
  }
  return box;
}

// ---------------------------------------------------------------------------------------------
// the entries
function statusOf(e) {
  return e.status === 'D' ? 'Πρόχειρο' : e.reversed_by ? 'Αντιλογίστηκε' : e.reverses_id ? 'Αντιλογισμός' : 'Καταχωρημένο';
}

async function entries() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const js = await gl('journals');
  const F = S.filter;
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const f = form([
    field('Χρήση', sel('year', Object.fromEntries((C.years.length ? C.years : [F.year]).map((y) => [y, y])), F.year)),
    field('Περίοδος', sel('period', Object.assign({ '': 'Όλες' }, Object.fromEntries([...Array(14).keys()].map((p) => [p, PERIOD(p)]))), F.period ?? '')),
    field('Ημερολόγιο', sel('journal', Object.assign({ '': 'Όλα' }, Object.fromEntries(js.map((j) => [j.code, j.code + ' · ' + j.descr]))), F.journal || '')),
    field('Κατάσταση', sel('status', { '': 'Όλα', D: 'Πρόχειρα', P: 'Καταχωρημένα' }, F.status || '')),
    field('Λογαριασμός', h('input', { name: 'account', value: F.account || '', class: 'mono', placeholder: '38 ή 38.03.00' }))],
  async (x) => { Object.assign(F, values(x)); route(); }, 'Αναζήτηση');
  const rows = await gl('entries?' + qs({ company: C.c.id, year: F.year, period: F.period, journal: F.journal, status: F.status, account: F.account }));
  box.append(h('div', { class: 'card' }, h('h2', null, 'Άρθρα · ' + C.c.name),
    f,
    can('MANAGER') ? h('div', { class: 'actions' }, h('a', { class: 'button primary', href: '#/entry/new' }, '+ Νέο άρθρο')) : null,
    table(['Ημερομηνία', 'Ημερολόγιο / αρ.', 'Περίοδος', 'Αιτιολογία', '#Ποσό', 'Κατάσταση'],
      rows.map((e) => h('tr', { class: 'click' + (e.status === 'D' ? ' draft' : ''), onclick: () => { location.hash = '#/entry/' + e.id; } },
        td(date(e.entry_date)), td(e.journal_code + (e.no ? ' / ' + e.no : ''), 'mono'), td(PERIOD(e.period)), td(e.descr),
        tdn(money(e.debit)), td(statusOf(e)))))));
  return box;
}

const newLine = () => ({ account: '', descr: '', debit: '', credit: '', currency: '', amount_cur: '', rate: '', vat_code: '', vat_amount: '', vatAuto: true, cc: '' });
// the VAT of a line: its code (the line of the VAT itself: «S24 · ΦΠΑ»)
const vatText = (l) => l.vat_code ? l.vat_code + (l.vat_role === 'V' ? ' · ΦΠΑ' : '') : '';
// the VAT of an amount at a rate, to the cent
const vatOf = (base, rate) => Math.round(Number((base * rate).toFixed(4))) / 100;

// one entry: a draft (written, posted) or posted (seen, reversed)
async function entry(id) {
  const C = await company();
  if (!C.c) return companyBar(C);
  const [js, accs, curs, vcs, ccs] = await Promise.all([gl('journals'), gl('accounts'), gl('currencies'), gl('vat-codes'),
    gl('cost-centers?company=' + C.c.id)]);
  const e = id && id !== 'new' ? await gl('entries/' + id) : null;
  const box = h('div');
  const title = e ? 'Άρθρο ' + (e.no ? e.journal_code + ' / ' + e.no : '#' + e.id + ' (πρόχειρο)') : 'Νέο άρθρο';
  const c2 = e && e.currency2;
  const fx = e && anyFx(e.lines_of);
  const hasVat = e && e.lines_of.some((l) => l.vat_code);
  // (the cost centers: a column only when the company has some, or the entry)
  const hasCc = (e && e.lines_of.some((l) => l.cost_center)) || ccs.centers.length > 0;
  if (e && (e.status === 'P' || !can('MANAGER'))) {
    box.append(h('div', { class: 'card' }, h('h2', null, title),
      h('p', null, date(e.entry_date) + ' · περίοδος ' + PERIOD(e.period) + ' · ' + statusOf(e)
        + (c2 ? ' · ισοτιμία 1 € = ' + rateText(e.rate2) + ' ' + c2 : '')),
      h('p', null, h('b', null, e.descr)),
      table(['Λογαριασμός', 'Περιγραφή', ...(hasVat ? ['ΦΠΑ'] : []), ...(hasCc ? ['Κέντρο'] : []), ...(fx ? ['#Σε νόμισμα'] : []), '#Χρέωση', '#Πίστωση', ...(c2 ? ['#Χρέωση ' + c2, '#Πίστωση ' + c2] : [])],
        e.lines_of.map((l) => h('tr', null, td(h('a', { href: '#/card', onclick: () => { S.card = { year: e.year, from: 0, to: 13, account: l.account_code }; } }, l.account_code), 'mono'),
          td(l.descr || l.account_descr), ...(hasVat ? [td(vatText(l), 'mono')] : []), ...(hasCc ? [td(l.cost_center || '', 'mono')] : []), ...(fx ? [tdn(fxText(l))] : []),
          tdn(money0(l.debit)), tdn(money0(l.credit)), ...(c2 ? [tdn(money0(l.debit2)), tdn(money0(l.credit2))] : []))),
        h('tr', { class: 'tot' }, td('Σύνολα'), td(''), ...(hasVat ? [td('')] : []), ...(hasCc ? [td('')] : []), ...(fx ? [td('')] : []), tdn(money(e.debit)), tdn(money(e.credit)),
          ...(c2 ? [tdn(money(e.debit2)), tdn(money(e.credit2))] : []))),
      h('p', { class: 'muted' }, 'Από ' + (e.created_by || '—') + ' ' + dateTime(e.created_at)
        + (e.posted_at ? ' · καταχωρίστηκε από ' + (e.posted_by || '—') + ' ' + dateTime(e.posted_at) : '')
        + (e.source ? ' · πηγή ' + e.source : '')),
      e.reverses_id ? h('p', null, 'Αντιλογίζει το ', h('a', { href: '#/entry/' + e.reverses_id }, 'άρθρο #' + e.reverses_id)) : null,
      e.reversed_by ? h('p', null, 'Αντιλογίστηκε από το ', h('a', { href: '#/entry/' + e.reversed_by }, 'άρθρο #' + e.reversed_by)) : null));
    if (e.status === 'P' && can('MANAGER') && !e.reversed_by && !e.reverses_id) {
      const d = h('input', { type: 'date', value: e.entry_date.slice(0, 10) });
      box.append(h('div', { class: 'card noprint' }, h('h3', null, 'Αντιλογισμός'),
        h('p', { class: 'muted' }, 'Ένα νέο άρθρο, καταχωρημένο, με τις γραμμές ανάποδα. Το καταχωρημένο άρθρο δεν αλλάζει ποτέ.'),
        h('div', { class: 'row' }, field('Ημερομηνία', d)),
        h('div', { class: 'actions' }, btn('↩ Αντιλογισμός', 'danger', async () => {
          if (!confirm('Αντιλογισμός του άρθρου ' + e.journal_code + ' / ' + e.no + ';')) return;
          const r = await gl('entries/' + e.id + '/reverse', { entry_date: d.value });
          toast('Αντιλογίστηκε: άρθρο ' + r.journal_code + ' / ' + r.no);
          location.hash = '#/entry/' + r.id;
        }))));
    }
    box.append(h('div', { class: 'actions noprint' }, h('a', { class: 'button', href: '#/entries' }, '← Άρθρα'),
      btn('🖨 Εκτύπωση', null, () => window.print())));
    return box;
  }
  // the editor
  const postable = accs.filter((a) => a.postable === 'Y');
  const name = Object.fromEntries(accs.map((a) => [a.code, a.descr]));
  const list = h('datalist', { id: 'acc-list' }, postable.map((a) => h('option', { value: a.code }, a.code + ' · ' + a.descr)));
  const journal = sel('journal', Object.fromEntries(js.map((j) => [j.code, j.code + ' · ' + j.descr])), e ? e.journal_code : 'GEN');
  if (e) journal.disabled = true;
  const day = h('input', { type: 'date', value: e ? e.entry_date.slice(0, 10) : today(), required: true });
  const per = sel('period', { '': 'Ο μήνας της ημερομηνίας', 0: '0 · Άνοιγμα (1/1)', 13: '13 · Κλείσιμο (31/12)' },
    e && (e.period === 0 || e.period === 13) ? e.period : '');
  const descr = h('input', { value: e ? e.descr : '', required: true, maxlength: 200 });
  // (the second currency: the rate of the day from the bank, or one given)
  const C2 = cur2(C);
  const rate = h('input', { value: e && e.rate2 ? rateText(e.rate2) : '', inputmode: 'decimal', placeholder: 'της ημέρας (τράπεζα)' });
  // (a line in a foreign currency: its currency, its amount in it, its rate; in € its amount / its rate)
  // (a line with a code of the VAT: its VAT on the next line, here with it again: its amount)
  const L = [];
  for (const l of e ? e.lines_of : []) {
    const prev = L[L.length - 1];
    if (l.vat_role === 'V' && prev && prev.vat_code === l.vat_code) {
      prev.vat_amount = money(Number(l.debit) || Number(l.credit));
      prev.vatAuto = false;
      continue;
    }
    L.push({ account: l.account_code, descr: l.descr || '', debit: money0(l.debit), credit: money0(l.credit),
      currency: l.currency || '', amount_cur: l.currency ? money(l.amount_cur) : '', rate: l.currency ? rateText(l.rate) : '',
      vat_code: l.vat_role === 'B' ? l.vat_code : '', vat_amount: '', vatAuto: l.vat_role !== 'B',
      cc: l.cost_center ? 'C:' + l.cost_center : '' });
  }
  if (!e) L.push(newLine(), newLine());
  const VC = Object.fromEntries(vcs.map((v) => [v.code, v]));
  // (the codes alone: the line is wide; their words in the title)
  const vatOptions = Object.assign({ '': '—' }, Object.fromEntries(vcs.filter((v) => v.active === 'Y').map((v) => [v.code, v.code])));
  const vatTitle = vcs.map((v) => v.code + ': ' + v.descr).join('\n');
  // (a cost center of the line, or a key of allocation: split into one line a center when saved)
  const ccOptions = Object.assign({ '': '—' }, Object.fromEntries(ccs.centers.filter((x) => x.active === 'Y').map((x) => ['C:' + x.code, x.code])),
    Object.fromEntries(ccs.keys.map((k) => ['K:' + k.code, '⚖ ' + k.code])));
  const ccTitle = ccs.centers.map((x) => x.code + ': ' + x.descr).concat(ccs.keys.map((k) => '⚖ ' + k.code + ': ' + k.descr + ' (' + (k.parts || '') + ')')).join('\n');
  // (the VAT of a line, on the side of its value: in the sums with it)
  const vatAmt = (l) => l.vat_code ? amount(l.vat_amount) || 0 : 0;
  const body = h('tbody');
  const foot = h('tfoot');
  const curOptions = Object.assign({ '': '€' }, Object.fromEntries(curs.map((x) => [x.code, x.code])));
  function sums() {
    let d = 0;
    let c = 0;
    for (const l of L) {
      d += (amount(l.debit) || 0) + (amount(l.debit) > 0 ? vatAmt(l) : 0);
      c += (amount(l.credit) || 0) + (amount(l.credit) > 0 ? vatAmt(l) : 0);
    }
    d = Math.round(d * 100) / 100;
    c = Math.round(c * 100) / 100;
    const diff = Math.round((d - c) * 100) / 100;
    foot.replaceChildren(h('tr', { class: 'tot' }, td('Σύνολα'), td(''), td(''), td(''), td(''), td(''), tdn(money(d)), tdn(money(c)), td(''), td(''), ...(hasCc ? [td('')] : []), td('')),
      h('tr', { class: diff ? 'bad' : 'ok' }, td(diff ? 'Διαφορά' : 'Ισοσκελίζεται ✓'), td(''), td(''), td(''), td(''), td(''),
        tdn(diff < 0 ? money(-diff) : ''), tdn(diff > 0 ? money(diff) : ''), td(''), td(''), ...(hasCc ? [td('')] : []), td('')));
    return diff;
  }
  function draw() {
    body.replaceChildren(...L.map((l, i) => {
      const acc = h('input', { value: l.account, list: 'acc-list', class: 'mono', size: 12 });
      const nm = h('span', { class: 'muted' }, name[l.account] || '');
      acc.addEventListener('input', () => { l.account = acc.value.trim(); nm.textContent = name[l.account] || ''; });
      const ds = h('input', { value: l.descr, maxlength: 200 });
      ds.addEventListener('input', () => { l.descr = ds.value; });
      const dr = h('input', { value: l.debit, inputmode: 'decimal', class: 'num', size: 10 });
      const cr = h('input', { value: l.credit, inputmode: 'decimal', class: 'num', size: 10 });
      // (its VAT: the code, the amount from the value x the rate, unless typed)
      const vc = sel('vat_code', vatOptions, l.vat_code);
      vc.title = vatTitle;
      const va = h('input', { value: l.vat_amount, inputmode: 'decimal', class: 'num', size: 8, disabled: !l.vat_code || !Number(VC[l.vat_code] && VC[l.vat_code].rate) });
      const autoVat = () => {
        if (!l.vat_code || !l.vatAuto) return;
        const base = amount(l.debit) || amount(l.credit) || 0;
        l.vat_amount = base ? money(vatOf(base, Number(VC[l.vat_code] ? VC[l.vat_code].rate : 0))) : '';
        va.value = l.vat_amount;
      };
      vc.addEventListener('change', () => {
        l.vat_code = vc.value;
        l.vatAuto = true;
        if (!l.vat_code) l.vat_amount = '';
        va.value = l.vat_amount;
        va.disabled = !l.vat_code || !Number(VC[l.vat_code] && VC[l.vat_code].rate);
        autoVat();
        sums();
      });
      va.addEventListener('input', () => { l.vat_amount = va.value; l.vatAuto = !va.value.trim(); sums(); });
      dr.addEventListener('input', () => { l.debit = dr.value; autoVat(); sums(); });
      cr.addEventListener('input', () => { l.credit = cr.value; autoVat(); sums(); });
      // (in a foreign currency: the amount in € from it, on the side the line has, else the debit)
      const cu = sel('currency', curOptions, l.currency);
      const am = h('input', { value: l.amount_cur, inputmode: 'decimal', class: 'num', size: 10, disabled: !l.currency });
      const rt = h('input', { value: l.rate, inputmode: 'decimal', class: 'num', size: 8, disabled: !l.currency, placeholder: 'της ημέρας' });
      const toEur = () => {
        const a = String(l.amount_cur).trim() ? amount(l.amount_cur) : NaN;
        const r = String(l.rate).trim() ? amount(l.rate) : NaN;
        if (!l.currency || !(a >= 0) || !(r > 0)) return;
        const v = money(Math.round(a / r * 100) / 100);
        if (amount(l.credit) > 0 && !(amount(l.debit) > 0)) { l.credit = v; cr.value = v; l.debit = ''; dr.value = ''; } else { l.debit = v; dr.value = v; l.credit = ''; cr.value = ''; }
        autoVat();
        sums();
      };
      cu.addEventListener('change', async () => {
        l.currency = cu.value;
        am.disabled = rt.disabled = !l.currency;
        if (!l.currency) { l.amount_cur = l.rate = ''; am.value = rt.value = ''; return; }
        const r = await gl('rate?' + qs({ currency: l.currency, day: day.value })).catch((x) => { toast(x.message, true); return null; });
        if (r && r.rate) { l.rate = rateText(r.rate); rt.value = l.rate; }
        toEur();
      });
      am.addEventListener('input', () => { l.amount_cur = am.value; toEur(); });
      rt.addEventListener('input', () => { l.rate = rt.value; toEur(); });
      // (the rest: the difference so far, on the side it is missing)
      const fill = h('button', { type: 'button', class: 'link', title: 'Η διαφορά σε αυτή τη γραμμή' }, '=');
      fill.addEventListener('click', () => {
        l.debit = '';
        l.credit = '';
        const diff = sums();
        if (diff > 0) l.credit = money(diff); else if (diff < 0) l.debit = money(-diff);
        draw();
      });
      const rm = h('button', { type: 'button', class: 'link', title: 'Διαγραφή γραμμής' }, '✕');
      rm.addEventListener('click', () => { L.splice(i, 1); draw(); });
      const cc = sel('cc', ccOptions, l.cc);
      cc.title = ccTitle;
      cc.addEventListener('change', () => { l.cc = cc.value; });
      return h('tr', null, td(acc), td(nm), td(ds), td(cu), td(am), td(rt), td(dr), td(cr), td(vc), td(va), ...(hasCc ? [td(cc)] : []), td([fill, ' ', rm]));
    }));
    sums();
  }
  draw();
  function payload(post) {
    const lines = [];
    for (const [i, l] of L.entries()) {
      if (!l.account && !l.debit && !l.credit) continue;
      const d = amount(l.debit);
      const c = amount(l.credit);
      if (Number.isNaN(d) || Number.isNaN(c)) throw new Error('Γραμμή ' + (i + 1) + ': λάθος ποσό');
      const x = { account: l.account, descr: l.descr || null, debit: d, credit: c };
      if (l.currency) {
        x.currency = l.currency;
        x.amount_cur = amount(l.amount_cur);
        x.rate = l.rate.trim() ? amount(l.rate) : null;
        if (Number.isNaN(x.amount_cur) || x.amount_cur == null) throw new Error('Γραμμή ' + (i + 1) + ': το ποσό σε ' + l.currency);
        if (x.rate != null && !(x.rate > 0)) throw new Error('Γραμμή ' + (i + 1) + ': ισοτιμία θετικός αριθμός (π.χ. 1,085)');
      }
      if (l.vat_code) {
        x.vat_code = l.vat_code;
        x.vat_amount = String(l.vat_amount).trim() ? amount(l.vat_amount) : null;
        if (Number.isNaN(x.vat_amount)) throw new Error('Γραμμή ' + (i + 1) + ': λάθος ποσό ΦΠΑ');
      }
      if (l.cc.startsWith('C:')) x.cost_center = l.cc.slice(2);
      if (l.cc.startsWith('K:')) x.cc_key = l.cc.slice(2);
      lines.push(x);
    }
    let r2 = null;
    if (C2 && rate.value.trim()) {
      r2 = Number(rate.value.trim().replace(/\./g, '').replace(',', '.'));
      if (!(r2 > 0)) throw new Error('Ισοτιμία: θετικός αριθμός (π.χ. 1,0850)');
    }
    return { company_id: C.c.id, journal: journal.value, entry_date: day.value, period: per.value === '' ? null : Number(per.value),
      descr: descr.value.trim(), lines, post, rate2: r2 };
  }
  async function save(post) {
    if (post && !confirm('Καταχώριση; Μετά δεν αλλάζει (μόνο αντιλογισμός).')) return;
    const b = payload(post);
    const r = e ? await gl('entries/' + e.id, b) : await gl('entries', b);
    toast(post ? 'Καταχωρίστηκε: ' + r.journal_code + ' / ' + r.no : 'Αποθηκεύτηκε ως πρόχειρο');
    if (location.hash === '#/entry/' + r.id) route(); else location.hash = '#/entry/' + r.id;
  }
  box.append(list, h('div', { class: 'card' }, h('h2', null, title + ' · ' + C.c.name),
    h('div', { class: 'row' }, field('Ημερολόγιο', journal), field('Ημερομηνία', day), field('Περίοδος', per),
      C2 ? field('Ισοτιμία: 1 € σε ' + C2, rate) : null),
    C2 && e ? h('p', { class: 'muted' }, 'Στο πρόχειρο σε ' + C2 + ': χρεώσεις ' + money(e.debit2 || 0) + ', πιστώσεις ' + money(e.credit2 || 0)
      + ' (με τη στρογγύλευση στην καταχώριση).') : null,
    field('Αιτιολογία', descr),
    h('p', { class: 'muted' }, 'Γραμμή σε ξένο νόμισμα: το νόμισμα, το ποσό σε αυτό και η ισοτιμία (της ημέρας από την τράπεζα, αλλάζει)· '
      + 'το ποσό σε € βγαίνει μόνο του, στη χρέωση ή στην πίστωση που έχει η γραμμή. Όταν ένα άρθρο μηδενίζει το υπόλοιπο ενός λογαριασμού στο νόμισμα, '
      + 'η συναλλαγματική διαφορά γράφεται μόνη της (81.00.00 / 81.02.00). '
      + 'Κωδικός ΦΠΑ στη γραμμή της καθαρής αξίας (π.χ. 70.00.00 με S24): η γραμμή του ΦΠΑ (54.00.70) γράφεται μόνη της, στην ίδια πλευρά· '
      + 'το ποσό του από τον συντελεστή, ή όπως το γράψεις.'
      + (hasCc ? ' Κέντρο κόστους σε γραμμή εξόδων ή εσόδων· με κλειδί κατανομής (⚖) η γραμμή γίνεται μία ανά κέντρο, με τα ποσοστά του.' : '')),
    h('div', { class: 'table-wrap' }, h('table', { class: 'lines' },
      h('thead', null, h('tr', null, h('th', null, 'Λογαριασμός'), h('th', null, ''), h('th', null, 'Περιγραφή γραμμής'),
        h('th', null, 'Νόμισμα'), h('th', { class: 'num' }, 'Ποσό σε νόμισμα'), h('th', { class: 'num' }, 'Ισοτιμία (1 €)'),
        h('th', { class: 'num' }, 'Χρέωση €'), h('th', { class: 'num' }, 'Πίστωση €'), h('th', null, 'ΦΠΑ'),
        h('th', { class: 'num' }, 'Ποσό ΦΠΑ'), ...(hasCc ? [h('th', null, 'Κέντρο')] : []), h('th', null, ''))),
      body, foot)),
    h('div', { class: 'actions' },
      btn('+ Γραμμή', null, async () => { L.push(newLine()); draw(); }),
      btn('Αποθήκευση πρόχειρου', null, () => save(false)),
      btn('✓ Καταχώριση', 'primary', () => save(true)),
      e ? btn('Διαγραφή πρόχειρου', 'danger', async () => {
        if (!confirm('Διαγραφή του πρόχειρου;')) return;
        await gl('entries/' + e.id + '/remove', {});
        toast('Διαγράφηκε');
        location.hash = '#/entries';
      }) : null,
      h('a', { class: 'button', href: '#/entries' }, '← Άρθρα'))));
  return box;
}

// ---------------------------------------------------------------------------------------------
// the trial balance
async function trial() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.trial = S.trial || {};
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const periods = Object.fromEntries([...Array(14).keys()].map((p) => [p, PERIOD(p)]));
  const f = form([
    field('Χρήση', sel('year', Object.fromEntries((C.years.length ? C.years : [F.year]).map((y) => [y, y])), F.year)),
    field('Από περίοδο', sel('from', periods, F.from ?? 1)),
    field('Έως περίοδο', sel('to', periods, F.to ?? 12)),
    field('Βαθμός', sel('level', LEVELS, F.level ?? 99))],
  async (x) => { Object.assign(F, values(x)); route(); }, 'Εμφάνιση');
  const r = await gl('trial?' + qs({ company: C.c.id, year: F.year, from: F.from ?? 1, to: F.to ?? 12, level: F.level ?? 99 }));
  const bal = (v) => Number(v) > 0 ? money(v) : '';
  const neg = (v) => Number(v) < 0 ? money(-v) : '';
  const t = r.total;
  const tb = Number(t.opening) + Number(t.debit) - Number(t.credit);
  const C2 = cur2(C);
  const two = (a) => C2 ? [tdn(money0(a.debit2)), tdn(money0(a.credit2)), tdn(Number(a.balance2) ? sided(a.balance2) : '')] : [];
  box.append(h('div', { class: 'card' },
    h('h2', null, 'Ισοζύγιο · ' + C.c.name),
    h('p', null, 'Χρήση ' + r.year + ' · περίοδοι ' + PERIOD(r.from) + ' έως ' + PERIOD(r.to) + ' · ' + (LEVELS[r.level] || r.level)
      + (r.company && r.company.afm ? ' · ΑΦΜ ' + r.company.afm : '')),
    h('div', { class: 'noprint' }, f),
    table(['Κωδικός', 'Περιγραφή', '#Από μεταφορά', '#Χρέωση', '#Πίστωση', '#Υπόλοιπο χρεωστικό', '#Υπόλοιπο πιστωτικό',
      ...(C2 ? ['#Χρέωση ' + C2, '#Πίστωση ' + C2, '#Υπόλ. ' + C2] : [])],
      r.rows.map((a) => h('tr', { class: (a.postable === 'Y' ? 'click' : 'grp-row click'),
        onclick: () => { S.card = { year: r.year, from: r.from, to: r.to, account: a.code }; location.hash = '#/card'; } },
      td(a.code, 'mono lvl' + Math.min(a.lvl, 6)), td(a.descr), tdn(money0(a.opening)),
      tdn(money0(a.debit)), tdn(money0(a.credit)), tdn(bal(a.balance)), tdn(neg(a.balance)), ...two(a))),
      h('tr', { class: 'tot' }, td('Σύνολα'), td(''), tdn(money(t.opening)), tdn(money(t.debit)), tdn(money(t.credit)),
        tdn(bal(tb)), tdn(neg(tb)), ...(C2 ? [tdn(money(t.debit2)), tdn(money(t.credit2)),
          tdn(sided(Number(t.opening2) + Number(t.debit2) - Number(t.credit2)))] : [])), 'trial'),
    h('p', { class: 'muted noprint' }, 'Από μεταφορά: το υπόλοιπο πριν από την περίοδο «από» (με το άνοιγμα, περίοδο 0). Μόνο καταχωρημένα άρθρα. Κλικ σε λογαριασμό: η καρτέλα του.'
      + (C2 ? ' Σε ' + C2 + ': τα ποσά των γραμμών όπως γράφτηκαν (η ισοτιμία της ημέρας κάθε άρθρου), το υπόλοιπο με την από μεταφορά.' : '')),
    h('div', { class: 'actions noprint' }, btn('🖨 Εκτύπωση / PDF', null, () => window.print()),
      await reportBtn('GL_TRIAL', { P_KIND: 'T', P_COMPANY: C.c.id, P_YEAR: r.year, P_FROM: r.from, P_TO: r.to,
        P_LEVEL: Number(r.level) < 99 ? r.level : null }))));
  return box;
}

// ---------------------------------------------------------------------------------------------
// the ledger (a card for each account: under the account given, or all) and the journal book
function periodsForm(C, F, extra, onsubmit, button) {
  const periods = Object.fromEntries([...Array(14).keys()].map((p) => [p, PERIOD(p)]));
  return form([
    field('Χρήση', sel('year', Object.fromEntries((C.years.length ? C.years : [F.year]).map((y) => [y, y])), F.year)),
    field('Από περίοδο', sel('from', periods, F.from ?? 1)),
    field('Έως περίοδο', sel('to', periods, F.to ?? 12)), extra],
  onsubmit, button || 'Εμφάνιση');
}

const entryLink = (id, text) => h('a', { href: '#/entry/' + id }, text);

async function card() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.card = S.card || {};
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const accs = await gl('accounts');
  const list = h('datalist', { id: 'acc-all' }, accs.map((a) => h('option', { value: a.code }, a.code + ' · ' + a.descr)));
  const f = periodsForm(C, F, field('Λογαριασμός (κενό: όλοι)', h('input', { name: 'account', value: F.account || '', list: 'acc-all', class: 'mono' })),
    async (x) => { Object.assign(F, values(x)); route(); });
  const r = await gl('card?' + qs({ company: C.c.id, year: F.year, from: F.from ?? 1, to: F.to ?? 12, account: F.account }));
  const side = (v, debit) => (debit ? Number(v) > 0 : Number(v) < 0) ? money(Math.abs(v)) : '';
  const bal = sided;
  const C2 = cur2(C);
  const heads2 = C2 ? ['#Χρέωση ' + C2, '#Πίστωση ' + C2, '#Υπόλοιπο ' + C2] : [];
  const head = h('div', { class: 'card' },
    h('h2', null, (r.account ? 'Καρτέλα ' + r.account + ' · ' + (r.account_descr || '') : 'Καθολικό') + ' · ' + C.c.name),
    h('p', null, 'Χρήση ' + r.year + ' · περίοδοι ' + PERIOD(r.from) + ' έως ' + PERIOD(r.to) + (r.company && r.company.afm ? ' · ΑΦΜ ' + r.company.afm : '')),
    list, h('div', { class: 'noprint' }, f),
    r.truncated ? h('p', { class: 'bad' }, 'Πάρα πολλές γραμμές: φαίνονται οι πρώτες 5.000 (στένεψε τον λογαριασμό ή τις περιόδους).') : null,
    r.cards.length ? null : h('p', null, 'Καμία κίνηση.'),
    h('div', { class: 'actions noprint' }, btn('🖨 Εκτύπωση / PDF', null, () => window.print()),
      await reportBtn('GL_LEDGER', { P_KIND: 'L', P_COMPANY: C.c.id, P_YEAR: r.year, P_FROM: r.from, P_TO: r.to, P_ACCOUNT: r.account })));
  box.append(head);
  for (const k of r.cards) {
    const fx = anyFx(k.lines);
    box.append(h('div', { class: 'card ledger-card' }, h('h3', null, h('span', { class: 'mono' }, k.code), ' · ', k.descr),
      table(['Ημερομηνία', 'Άρθρο', 'Αιτιολογία', ...(fx ? ['#Σε νόμισμα'] : []), '#Χρέωση', '#Πίστωση', '#Υπόλοιπο', ...heads2], [
        h('tr', { class: 'carry' }, td(''), td(''), td('Από μεταφορά'), ...(fx ? [td('')] : []), tdn(side(k.opening, true)), tdn(side(k.opening, false)), tdn(bal(k.opening)),
          ...(C2 ? [tdn(side(k.opening2, true)), tdn(side(k.opening2, false)), tdn(bal(k.opening2))] : [])),
        ...k.lines.map((l) => h('tr', null, td(date(l.entry_date)), td(entryLink(l.entry_id, l.journal_code + ' / ' + l.no), 'mono'),
          td(l.line_descr ? [l.descr, h('br'), h('span', { class: 'muted' }, l.line_descr)] : l.descr), ...(fx ? [tdn(fxText(l))] : []),
          tdn(money0(l.debit)), tdn(money0(l.credit)), tdn(bal(l.balance)),
          ...(C2 ? [tdn(money0(l.debit2)), tdn(money0(l.credit2)), tdn(bal(l.balance2))] : [])))],
      h('tr', { class: 'tot' }, td('Σύνολα περιόδων'), td(''), td(''), ...(fx ? [td('')] : []), tdn(money(k.debit)), tdn(money(k.credit)), tdn(bal(k.balance)),
        ...(C2 ? [tdn(money(k.debit2)), tdn(money(k.credit2)), tdn(bal(k.balance2))] : [])), C2 ? 'ledger two' : 'ledger')));
  }
  if (r.cards.length > 1) {
    const t = r.total;
    box.append(h('div', { class: 'card' }, table(['', '#Από μεταφορά', '#Χρέωση', '#Πίστωση', '#Υπόλοιπο'],
      [h('tr', { class: 'tot' }, td('Σύνολα (' + r.cards.length + ' λογαριασμοί)'), tdn(bal(t.opening)), tdn(money(t.debit)), tdn(money(t.credit)), tdn(bal(t.balance))),
        ...(C2 ? [h('tr', { class: 'tot' }, td('Σε ' + C2), tdn(bal(t.opening2)), tdn(money(t.debit2)), tdn(money(t.credit2)), tdn(bal(t.balance2)))] : [])])));
  }
  return box;
}

async function daybook() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.daybook = S.daybook || {};
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const js = await gl('journals');
  const f = periodsForm(C, F, field('Ημερολόγιο', sel('journal', Object.assign({ '': 'Όλα' }, Object.fromEntries(js.map((j) => [j.code, j.code + ' · ' + j.descr]))), F.journal || '')),
    async (x) => { Object.assign(F, values(x)); route(); });
  const r = await gl('daybook?' + qs({ company: C.c.id, year: F.year, from: F.from ?? 1, to: F.to ?? 12, journal: F.journal }));
  const C2 = cur2(C);
  const fx = r.entries.some((e) => anyFx(e.lines));
  const rows = [];
  for (const e of r.entries) {
    rows.push(h('tr', { class: 'entry-head' }, td(date(e.entry_date)), td(entryLink(e.id, e.journal_code + ' / ' + e.no), 'mono'),
      h('td', { colspan: (C2 ? 6 : 4) + (fx ? 1 : 0) }, h('b', null, e.descr), e.period === 0 || e.period === 13 ? h('span', { class: 'muted' }, ' · περίοδος ' + PERIOD(e.period)) : null,
        C2 && e.rate2 ? h('span', { class: 'muted' }, ' · 1 € = ' + rateText(e.rate2) + ' ' + C2) : null)));
    for (const l of e.lines) {
      rows.push(h('tr', null, td(''), td(''), td(l.account_code, 'mono'), td(l.line_descr || l.account_descr), ...(fx ? [tdn(fxText(l))] : []),
        tdn(money0(l.debit)), tdn(money0(l.credit)),
        ...(C2 ? [tdn(money0(l.debit2)), tdn(money0(l.credit2))] : [])));
    }
  }
  box.append(h('div', { class: 'card' },
    h('h2', null, 'Ημερολόγιο' + (r.journal ? ' ' + r.journal : '') + ' · ' + C.c.name),
    h('p', null, 'Χρήση ' + r.year + ' · περίοδοι ' + PERIOD(r.from) + ' έως ' + PERIOD(r.to) + ' · ' + r.entries.length + ' άρθρα' + (r.company && r.company.afm ? ' · ΑΦΜ ' + r.company.afm : '')),
    h('div', { class: 'noprint' }, f),
    r.truncated ? h('p', { class: 'bad' }, 'Πάρα πολλές γραμμές: φαίνονται οι πρώτες 5.000 (στένεψε τις περιόδους ή το ημερολόγιο).') : null,
    table(['Ημερομηνία', 'Άρθρο', 'Λογαριασμός', 'Αιτιολογία', ...(fx ? ['#Σε νόμισμα'] : []), '#Χρέωση', '#Πίστωση', ...(C2 ? ['#Χρέωση ' + C2, '#Πίστωση ' + C2] : [])], rows,
      h('tr', { class: 'tot' }, td('Σύνολα'), td(''), td(''), td(''), ...(fx ? [td('')] : []), tdn(money(r.total.debit)), tdn(money(r.total.credit)),
        ...(C2 ? [tdn(money(r.total.debit2)), tdn(money(r.total.credit2))] : [])), 'daybook'),
    h('div', { class: 'actions noprint' }, btn('🖨 Εκτύπωση / PDF', null, () => window.print()),
      await reportBtn('GL_DAYBOOK', { P_KIND: 'D', P_COMPANY: C.c.id, P_YEAR: r.year, P_FROM: r.from, P_TO: r.to, P_JOURNAL: r.journal }))));
  return box;
}

// ---------------------------------------------------------------------------------------------
// the balance sheet and the results of a year, the year before beside
async function statement(kind) {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S['st' + kind] = S['st' + kind] || {};
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const periods = Object.fromEntries([...Array(13).keys()].map((p) => [p + 1, p + 1 === 13 ? '13 · Όλη η χρήση' : PERIOD(p + 1)]));
  const f = form([
    field('Χρήση', sel('year', Object.fromEntries((C.years.length ? C.years : [F.year]).map((y) => [y, y])), F.year)),
    field('Έως περίοδο', sel('to', periods, F.to ?? 13))],
  async (x) => { Object.assign(F, values(x)); route(); }, 'Εμφάνιση');
  const r = await gl('statement?' + qs({ company: C.c.id, year: F.year, kind, to: F.to ?? 13 }));
  const amt = (v) => v == null ? '' : money(v);
  const C2 = cur2(C);
  const tr = (x) => h('tr', { class: { H: 'st-head', G: 'grp-row', T: 'tot', A: '' }[x.style] },
    td(x.style === 'A' || x.style === 'G' ? x.code : '', 'mono'), td(x.descr, x.style === 'A' && x.lvl > 1 ? 'lvl2' : null),
    tdn(amt(x.amount)), tdn(amt(x.prior_amount)), ...(C2 ? [tdn(amt(x.amount2)), tdn(amt(x.prior2))] : []));
  const heads = ['Κωδ.', '', '#Χρήση ' + r.year, '#Χρήση ' + (r.year - 1),
    ...(C2 ? ['#' + r.year + ' σε ' + C2, '#' + (r.year - 1) + ' σε ' + C2] : [])];
  const tables = [table(heads, r.rows.map(tr), null, 'statement')];
  box.append(h('div', { class: 'card' },
    h('h2', null, (kind === 'B' ? 'Ισολογισμός' : 'Αποτελέσματα χρήσης') + ' · ' + C.c.name),
    h('p', null, 'Χρήση ' + r.year + (Number(r.to) < 13 ? ' · έως την περίοδο ' + PERIOD(Number(r.to)) : '') + (r.closed === 'Y' ? ' · κλεισμένη' : ' · δεν έχει κλείσει')
      + (r.company && r.company.afm ? ' · ΑΦΜ ' + r.company.afm : '')),
    h('div', { class: 'noprint' }, f), ...tables,
    h('p', { class: 'muted noprint' }, kind === 'B'
      ? 'Χωρίς τον ισολογισμό κλεισίματος (89.01). Πριν από το κλείσιμο, τα αποτελέσματα της χρήσης φαίνονται στην καθαρή θέση.'
      : 'Χωρίς τα άρθρα κλεισίματος 2-5. Το κόστος πωληθέντων φαίνεται όταν το κλείσιμο έχει απογραφή λήξης.'),
    h('div', { class: 'actions noprint' }, btn('🖨 Εκτύπωση / PDF', null, () => window.print()),
      await reportBtn('GL_BALANCE', { P_KIND: kind, P_COMPANY: C.c.id, P_YEAR: r.year, P_TO: r.to }))));
  return box;
}
const balance = () => statement('B');

// ---------------------------------------------------------------------------------------------
// the balances in the foreign currencies on a day, at its rates: their exchange differences written (MANAGER)
async function fx() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.fx = S.fx || { day: today() };
  const f = form([field('Ημερομηνία', h('input', { type: 'date', name: 'day', value: F.day, required: true })),
    field('Λογαριασμός (κενό: όλοι)', h('input', { name: 'account', value: F.account || '', class: 'mono' }))],
  async (x) => { Object.assign(F, values(x)); route(); }, 'Εμφάνιση');
  const r = await gl('fx?' + qs({ company: C.c.id, day: F.day, account: F.account }));
  const diff = r.rows.reduce((a, x) => a + Number(x.diff), 0);
  box.append(h('div', { class: 'card' },
    h('h2', null, 'Συναλλαγματικές διαφορές · ' + C.c.name),
    h('p', null, 'Τα υπόλοιπα των λογαριασμών 0-5 σε ξένο νόμισμα στις ' + date(r.day) + ', με τις ισοτιμίες της τράπεζας εκείνης της ημέρας.'),
    h('div', { class: 'noprint' }, f),
    r.rows.length ? table(['Λογαριασμός', 'Περιγραφή', 'Νόμισμα', '#Υπόλοιπο σε νόμισμα', '#Υπόλοιπο €', '#Ισοτιμία', '#Στην ισοτιμία €', '#Διαφορά'],
      r.rows.map((x) => h('tr', null, td(x.account_code, 'mono'), td(x.descr), td(x.currency), tdn(sided(x.balance_cur)), tdn(sided(x.balance)),
        tdn(rateText(x.rate)), tdn(sided(x.at_rate)), tdn(Number(x.diff) ? (Number(x.diff) > 0 ? '+' : '−') + money(Math.abs(x.diff)) : ''))),
      h('tr', { class: 'tot' }, td('Σύνολο'), td(''), td(''), td(''), td(''), td(''), td(''),
        tdn(diff ? (diff > 0 ? '+' : '−') + money(Math.abs(diff)) : '0,00')))
      : h('p', null, 'Κανένα υπόλοιπο σε ξένο νόμισμα.'),
    h('p', { class: 'muted' }, 'Θετική διαφορά: κέρδος (81.02.00), αρνητική: ζημιά (81.00.00). Οι πραγματοποιημένες (όταν ένα άρθρο μηδενίζει το υπόλοιπο στο νόμισμα) γράφονται μόνες τους με το άρθρο· '
      + 'της αποτίμησης στις 31/12 γράφονται με το κλείσιμο της χρήσης.'),
    can('MANAGER') && r.rows.some((x) => Number(x.diff)) ? h('div', { class: 'actions noprint' }, btn('✓ Καταχώριση διαφορών', 'primary', async () => {
      if (!confirm('Καταχώριση των συναλλαγματικών διαφορών της ' + date(r.day) + ';')) return;
      const x = await gl('fx', { company_id: C.c.id, day: F.day, account: F.account || null });
      toast(x.made ? 'Καταχωρίστηκε το άρθρο #' + x.made : 'Καμία διαφορά');
      if (x.made) location.hash = '#/entry/' + x.made; else route();
    })) : null));
  return box;
}
const results = () => statement('R');

// ---------------------------------------------------------------------------------------------
// the VAT of the periods: by code (sales, purchases), what is to pay; its settlement to 54.00.99 (MANAGER)
const VAT_SIDE = { S: 'Εκροές (πωλήσεις)', P: 'Εισροές (αγορές - δαπάνες)' };
const MONTHS = Object.fromEntries([...Array(12).keys()].map((p) => [p + 1, PERIOD(p + 1)]));

async function vat() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.vat = S.vat || {};
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const f = form([
    field('Χρήση', sel('year', Object.fromEntries((C.years.length ? C.years : [F.year]).map((y) => [y, y])), F.year)),
    field('Από περίοδο', sel('from', MONTHS, F.from ?? 1)),
    field('Έως περίοδο', sel('to', MONTHS, F.to ?? 12))],
  async (x) => { Object.assign(F, values(x)); route(); }, 'Εμφάνιση');
  const r = await gl('vat?' + qs({ company: C.c.id, year: F.year, from: F.from ?? 1, to: F.to ?? 12 }));
  const sum = { S: 0, P: 0 };
  const rows = [];
  for (const side of ['S', 'P']) {
    rows.push(h('tr', { class: 'st-head' }, h('td', { colspan: 5 }, VAT_SIDE[side])));
    let base = 0;
    for (const x of r.rows.filter((v) => v.side === side)) {
      base += Number(x.base || 0);
      sum[side] += Number(x.vat || 0);
      rows.push(x.code
        ? h('tr', null, td(x.code, 'mono'), td(x.descr), tdn(Number(x.rate).toLocaleString('el-GR') + '%'), tdn(money0(x.base)), tdn(money0(x.vat)))
        : h('tr', { class: 'click', onclick: () => { S.card = { year: r.year, from: r.from, to: r.to, account: x.account_code }; location.hash = '#/card'; } },
          td(x.account_code, 'mono'), td(['Χωρίς κωδικό ΦΠΑ · ', x.descr]), td(''), td(''), tdn(money0(x.vat))));
    }
    rows.push(h('tr', { class: 'tot' }, td(''), td(side === 'S' ? 'Σύνολο εκροών' : 'Σύνολο εισροών'), td(''), tdn(money(base)), tdn(money(sum[side]))));
  }
  const due = Math.round((sum.S - sum.P) * 100) / 100;
  rows.push(h('tr', { class: 'tot' }, td(''), td(due >= 0 ? 'ΦΠΑ για απόδοση (εκροές - εισροές)' : 'Πιστωτικό υπόλοιπο (εισροές - εκροές)'),
    td(''), td(''), tdn(money(Math.abs(due)))));
  box.append(h('div', { class: 'card' },
    h('h2', null, 'ΦΠΑ · ' + C.c.name),
    h('p', null, 'Χρήση ' + r.year + ' · περίοδοι ' + PERIOD(r.from) + ' έως ' + PERIOD(r.to)
      + ' · εκκαθαρισμένος ' + (r.settled_to ? 'έως την περίοδο ' + PERIOD(r.settled_to) : 'σε καμία περίοδο')
      + (r.company && r.company.afm ? ' · ΑΦΜ ' + r.company.afm : '')),
    h('div', { class: 'noprint' }, f),
    table(['Κωδικός', 'Περιγραφή', '#Συντελεστής', '#Καθαρή αξία', '#ΦΠΑ'], rows, null, 'statement'),
    h('p', { class: 'muted noprint' }, 'Μόνο καταχωρημένα άρθρα. Οι πωλήσεις: πίστωση - χρέωση· οι αγορές: χρέωση - πίστωση (ένα πιστωτικό, ένας αντιλογισμός: αρνητικά). '
      + '«Χωρίς κωδικό»: γραμμές στους λογαριασμούς του ΦΠΑ γραμμένες με το χέρι (κλικ: η καρτέλα τους)· όχι οι εκκαθαρίσεις, το κλείσιμο και το άνοιγμα.'),
    h('div', { class: 'actions noprint' }, btn('🖨 Εκτύπωση / PDF', null, () => window.print()),
      await reportBtn('GL_VAT', { P_KIND: 'V', P_COMPANY: C.c.id, P_YEAR: r.year, P_FROM: r.from, P_TO: r.to }))));
  // the settlement
  const settle = h('div', { class: 'card noprint' }, h('h3', null, 'Εκκαθάριση ΦΠΑ'),
    h('p', { class: 'muted' }, 'Το υπόλοιπο κάθε λογαριασμού ΦΠΑ στο τέλος της περιόδου μηδενίζεται στον λογαριασμό εκκαθάρισης (54.00.99): '
      + 'πίστωση ο ΦΠΑ για απόδοση, χρέωση το πιστωτικό υπόλοιπο που μεταφέρεται. Ένα άρθρο GEN την τελευταία ημέρα της περιόδου. '
      + 'Η απόδοση στο Δημόσιο: άρθρο τράπεζας (54.00.99 / 38.03.00). Μετά την τελευταία εκκαθάριση μόνο· ξανά: πρώτα αντιλογισμός της.'));
  if (can('MANAGER') && Number(r.settled_to) < 12) {
    const next = Number(r.settled_to) + 1;
    const from = sel('from', MONTHS, next);
    const to = sel('to', MONTHS, next);
    const acc = h('input', { value: '54.00.99', class: 'mono', size: 10 });
    settle.append(h('div', { class: 'row' }, field('Από περίοδο', from), field('Έως περίοδο', to), field('Λογαριασμός εκκαθάρισης', acc)),
      h('div', { class: 'actions' }, btn('✓ Εκκαθάριση ΦΠΑ', 'primary', async () => {
        if (!confirm('Εκκαθάριση ΦΠΑ ' + r.year + ' έως την περίοδο ' + PERIOD(Number(to.value)) + ';')) return;
        const x = await gl('vat/settle', { company_id: C.c.id, year: r.year, from: Number(from.value), to: Number(to.value), account: acc.value.trim() || null });
        toast(x.made ? 'Καταχωρίστηκε το άρθρο #' + x.made : 'Τίποτα για εκκαθάριση');
        if (x.made) location.hash = '#/entry/' + x.made; else route();
      })));
  }
  settle.append(table(['Ημερομηνία', 'Άρθρο', 'Αιτιολογία', 'Κατάσταση'],
    r.settlements.map((x) => h('tr', null, td(date(x.entry_date)), td(entryLink(x.id, x.journal_code + ' / ' + x.no), 'mono'), td(x.descr),
      td(x.reversed_by ? h('span', { class: 'muted' }, 'Αντιλογίστηκε') : 'Ισχύει')))));
  box.append(settle);
  return box;
}

// the codes of the VAT (of all the companies)
async function vatcodes() {
  const [rows, accs] = await Promise.all([gl('vat-codes'), gl('accounts')]);
  const mgr = can('MANAGER');
  const list = h('datalist', { id: 'acc-vat' }, accs.filter((a) => a.postable === 'Y' && a.code.startsWith('54')).map((a) => h('option', { value: a.code }, a.code + ' · ' + a.descr)));
  const edit = h('div');
  function editor(v) {
    const code = h('input', { name: 'code', value: v ? v.code : '', class: 'mono', maxlength: 6, required: true, readonly: v ? true : null });
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, v ? 'Κωδικός ' + v.code : 'Νέος κωδικός ΦΠΑ'),
      form([field('Κωδικός', code),
        field('Περιγραφή', h('input', { name: 'descr', value: v ? v.descr : '', required: true, maxlength: 100 })),
        field('Πλευρά', sel('side', { S: 'S · Πωλήσεις (εκροές)', P: 'P · Αγορές - δαπάνες (εισροές)' }, v ? v.side : 'S')),
        field('Συντελεστής %', h('input', { name: 'rate', value: v ? v.rate : '', inputmode: 'decimal', 'data-num': '1', required: true, size: 6 })),
        field('Λογαριασμός ΦΠΑ', h('input', { name: 'account', value: v ? v.account_code || '' : '', list: 'acc-vat', class: 'mono', placeholder: '54.00.70' })),
        field('Ενεργός', sel('active', { Y: 'Ναι', N: 'Όχι' }, v ? v.active : 'Y'))],
      async (f) => {
        await gl('vat-codes', values(f));
        toast('Αποθηκεύτηκε');
        route();
      })));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  return h('div', null, list, h('div', { class: 'card' }, h('h2', null, 'Κωδικοί ΦΠΑ'),
    h('p', { class: 'muted' }, 'Κοινοί για όλες τις εταιρείες. Ο κωδικός μπαίνει στη γραμμή της καθαρής αξίας ενός άρθρου· η γραμμή του ΦΠΑ πηγαίνει στον λογαριασμό του κωδικού. '
      + 'Ο συντελεστής αλλάζει χωρίς να πειράξει τα παλιά άρθρα (κρατούν το ποσό τους).' + (mgr ? ' Κλικ σε κωδικό: αλλαγή.' : '')),
    mgr ? h('div', { class: 'actions' }, btn('+ Νέος κωδικός', 'primary', async () => editor(null))) : null,
    table(['Κωδικός', 'Περιγραφή', 'Πλευρά', '#Συντελεστής', 'Λογαριασμός ΦΠΑ', 'Ενεργός', '#Γραμμές'],
      rows.map((v) => h('tr', { class: mgr ? 'click' : null, onclick: () => mgr && editor(v) }, td(v.code, 'mono'), td(v.descr),
        td(v.side === 'S' ? 'Πωλήσεις' : 'Αγορές - δαπάνες'), tdn(Number(v.rate).toLocaleString('el-GR') + '%'),
        td(v.account_code ? [h('span', { class: 'mono' }, v.account_code), ' ', h('span', { class: 'muted' }, v.account_descr || '')] : '—'),
        td(v.active === 'Y' ? 'Ναι' : 'Όχι'), tdn(v.lines))))), edit);
}

// ---------------------------------------------------------------------------------------------
// the cost centers of the company and its keys of allocation
async function centers() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const r = await gl('cost-centers?company=' + C.c.id);
  const mgr = can('MANAGER');
  const edit = h('div');
  function editor(x) {
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, x ? 'Κέντρο ' + x.code : 'Νέο κέντρο κόστους'),
      form([field('Κωδικός', h('input', { name: 'code', value: x ? x.code : '', class: 'mono', maxlength: 10, required: true, readonly: x ? true : null, placeholder: 'ADM' })),
        field('Περιγραφή', h('input', { name: 'descr', value: x ? x.descr : '', required: true, maxlength: 100 })),
        field('Ενεργό', sel('active', { Y: 'Ναι', N: 'Όχι' }, x ? x.active : 'Y'))],
      async (f) => {
        await gl('cost-centers', Object.assign({ company_id: C.c.id }, values(f)));
        toast('Αποθηκεύτηκε');
        route();
      })));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  function keyEditor(k) {
    const act = r.centers.filter((x) => x.active === 'Y');
    const had = Object.fromEntries((k && k.parts ? k.parts.split(';') : []).map((p) => p.split('=')));
    const pcts = act.map((x) => h('input', { value: had[x.code] ? String(had[x.code]).replace('.', ',') : '', inputmode: 'decimal', class: 'num', size: 6, 'data-cc': x.code }));
    const tot = h('b');
    const sum = () => {
      const t = pcts.reduce((a, i) => a + (amount(i.value) || 0), 0);
      tot.textContent = t.toLocaleString('el-GR', { maximumFractionDigits: 4 }) + '%';
      tot.className = Math.abs(t - 100) < 0.00005 ? 'ok' : 'error';
    };
    pcts.forEach((i) => i.addEventListener('input', sum));
    sum();
    const code = h('input', { value: k ? k.code : '', class: 'mono', maxlength: 10, required: true, readonly: k ? true : null, placeholder: 'GEN' });
    const descr = h('input', { value: k ? k.descr : '', maxlength: 100 });
    const parts = () => pcts.filter((i) => amount(i.value) > 0).map((i) => i.dataset.cc + '=' + amount(i.value)).join(';');
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, k ? 'Κλειδί κατανομής ' + k.code : 'Νέο κλειδί κατανομής'),
      h('div', { class: 'row' }, field('Κωδικός', code), field('Περιγραφή', descr)),
      act.length ? table(['Κέντρο', 'Περιγραφή', '#Ποσοστό %'], act.map((x, i) => h('tr', null, td(x.code, 'mono'), td(x.descr), td(pcts[i], 'num'))),
        h('tr', { class: 'tot' }, td('Σύνολο'), td(''), h('td', { class: 'num' }, tot))) : h('p', { class: 'muted' }, 'Πρώτα κέντρα κόστους.'),
      h('div', { class: 'actions' },
        btn('Αποθήκευση', 'primary', async () => {
          await gl('cost-centers/keys', { company_id: C.c.id, code: code.value.trim(), descr: descr.value.trim(), parts: parts() });
          toast('Αποθηκεύτηκε');
          route();
        }),
        k ? btn('Αφαίρεση', 'danger', async () => {
          if (!confirm('Αφαίρεση του κλειδιού ' + k.code + '; (οι γραμμές που μοιράστηκαν μένουν)')) return;
          await gl('cost-centers/keys', { company_id: C.c.id, code: k.code, parts: null });
          toast('Αφαιρέθηκε');
          route();
        }) : null)));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  box.append(h('div', { class: 'card' }, h('h2', null, 'Κέντρα κόστους · ' + C.c.name),
    h('p', { class: 'muted' }, 'Ένα κέντρο κόστους (τμήμα, κατάστημα, έργο) μπαίνει σε γραμμή άρθρου ενός λογαριασμού εξόδων ή εσόδων (ομάδες 6, 7). '
      + 'Τα αποτελέσματα ανά κέντρο: Βιβλία → Κέντρα κόστους.' + (mgr ? ' Κλικ: αλλαγή.' : '')),
    mgr ? h('div', { class: 'actions' }, btn('+ Νέο κέντρο', 'primary', async () => editor(null))) : null,
    r.centers.length ? table(['Κωδικός', 'Περιγραφή', 'Ενεργό', '#Γραμμές'],
      r.centers.map((x) => h('tr', { class: mgr ? 'click' : null, onclick: () => mgr && editor(x) }, td(x.code, 'mono'), td(x.descr),
        td(x.active === 'Y' ? 'Ναι' : 'Όχι'), tdn(x.lines)))) : h('p', null, 'Κανένα κέντρο κόστους ακόμη.')),
  h('div', { class: 'card' }, h('h2', null, 'Κλειδιά κατανομής'),
    h('p', { class: 'muted' }, 'Ένα κλειδί μοιράζει μια γραμμή στα κέντρα του με ποσοστά (σύνολο 100%). Στο άρθρο η γραμμή με κλειδί (⚖) γίνεται μία γραμμή ανά κέντρο· '
      + 'η στρογγύλευση πηγαίνει στο μεγαλύτερο. Το κλειδί αλλάζει χωρίς να πειράξει τα άρθρα που έγιναν.'),
    mgr && r.centers.length ? h('div', { class: 'actions' }, btn('+ Νέο κλειδί', 'primary', async () => keyEditor(null))) : null,
    r.keys.length ? table(['Κωδικός', 'Περιγραφή', 'Κατανομή'],
      r.keys.map((k) => h('tr', { class: mgr ? 'click' : null, onclick: () => mgr && keyEditor(k) }, td(k.code, 'mono'), td(k.descr),
        td((k.parts || '').split(';').map((p) => p.replace('=', ' ') + '%').join(' · '), 'mono')))) : h('p', null, 'Κανένα κλειδί ακόμη.')), edit);
  return box;
}

// the results by cost center: each center its revenues and its expenses by account, its result; a click: its lines
const PERIODS = Object.fromEntries([...Array(14).keys()].map((p) => [p, PERIOD(p)]));

async function cctrial() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.cc = S.cc || {};
  if (F.year == null) F.year = C.years.length ? C.years[C.years.length - 1] : new Date().getFullYear();
  const cc = await gl('cost-centers?company=' + C.c.id);
  const f = form([
    field('Χρήση', sel('year', Object.fromEntries((C.years.length ? C.years : [F.year]).map((y) => [y, y])), F.year)),
    field('Από περίοδο', sel('from', PERIODS, F.from ?? 1)),
    field('Έως περίοδο', sel('to', PERIODS, F.to ?? 12)),
    field('Κέντρο', sel('center', Object.assign({ '': 'Όλα', none: 'Χωρίς κέντρο' }, Object.fromEntries(cc.centers.map((x) => [x.id, x.code + ' · ' + x.descr]))), F.center || ''))],
  async (x) => { Object.assign(F, values(x)); F.lines = null; route(); }, 'Εμφάνιση');
  const q = { company: C.c.id, year: F.year, from: F.from ?? 1, to: F.to ?? 12, center: F.center };
  const r = await gl('cost-centers/trial?' + qs(q));
  const groups = [];
  for (const x of r.rows) {
    const k = x.center_id == null ? 'none' : String(x.center_id);
    let g = groups.find((y) => y.k === k);
    if (!g) groups.push(g = { k, title: x.center_code ? x.center_code + ' · ' + x.center_descr : 'Χωρίς κέντρο κόστους', rows: [], R: 0, X: 0 });
    g.rows.push(x);
    g[x.kind] += Number(x.amount);
  }
  const lines = h('div');
  async function show(center, account, what) {
    const l = await gl('cost-centers/lines?' + qs(Object.assign({}, q, { center, account })));
    lines.replaceChildren(h('div', { class: 'card' }, h('h3', null, what),
      table(['Ημερομηνία', 'Άρθρο', 'Αιτιολογία', 'Λογαριασμός', 'Κέντρο', '#Χρέωση', '#Πίστωση'],
        l.lines.map((x) => h('tr', null, td(date(x.entry_date)), td(entryLink(x.entry_id, x.journal_code + ' / ' + x.no), 'mono'),
          td(x.descr || x.entry_descr), td(x.account_code, 'mono'), td(x.center_code || '—', 'mono'), tdn(money0(x.debit)), tdn(money0(x.credit)))),
        h('tr', { class: 'tot' }, td('Σύνολο'), td(''), td(''), td(''), td(''),
          tdn(money(l.lines.reduce((a, x) => a + Number(x.debit), 0))), tdn(money(l.lines.reduce((a, x) => a + Number(x.credit), 0)))))));
    lines.scrollIntoView({ behavior: 'smooth' });
  }
  const rows = [];
  const all = { R: 0, X: 0 };
  for (const g of groups) {
    all.R += g.R;
    all.X += g.X;
    rows.push(h('tr', { class: 'st-head click', onclick: () => show(g.k, null, g.title) }, h('td', { colspan: 5 }, g.title)));
    for (const x of g.rows) {
      rows.push(h('tr', { class: 'click', onclick: () => show(g.k, x.account_code, g.title + ' · ' + x.account_code + ' ' + x.account_descr) },
        td(x.account_code, 'mono'), td([x.account_descr, ' ', h('span', { class: 'muted' }, x.kind === 'R' ? '(έσοδο)' : '(έξοδο)')]),
        tdn(money0(x.debit)), tdn(money0(x.credit)), tdn(money(x.amount))));
    }
    const res = Math.round((g.R - g.X) * 100) / 100;
    rows.push(h('tr', { class: 'tot' }, td(''), td('Έσοδα ' + money(g.R) + ' · έξοδα ' + money(g.X) + ' · ' + (res >= 0 ? 'κέρδος' : 'ζημιά')), td(''), td(''), tdn(money(Math.abs(res)))));
  }
  const res = Math.round((all.R - all.X) * 100) / 100;
  box.append(h('div', { class: 'card' }, h('h2', null, 'Κέντρα κόστους · ' + C.c.name),
    h('p', null, 'Χρήση ' + r.year + ' · περίοδοι ' + PERIOD(r.from) + ' έως ' + PERIOD(r.to)),
    h('div', { class: 'noprint' }, f),
    rows.length ? table(['Λογαριασμός', 'Περιγραφή', '#Χρεώσεις', '#Πιστώσεις', '#Ποσό'], rows,
      groups.length > 1 ? h('tr', { class: 'tot' }, td(''), td('Όλα: έσοδα ' + money(all.R) + ' · έξοδα ' + money(all.X) + ' · ' + (res >= 0 ? 'κέρδος' : 'ζημιά')),
        td(''), td(''), tdn(money(Math.abs(res)))) : null, 'statement') : h('p', null, 'Καμία γραμμή εξόδων ή εσόδων.'),
    h('p', { class: 'muted noprint' }, 'Μόνο καταχωρημένα άρθρα, λογαριασμοί εξόδων και εσόδων. Ποσό: του εξόδου χρέωση - πίστωση, του εσόδου πίστωση - χρέωση. '
      + 'Κλικ σε κέντρο ή λογαριασμό: οι γραμμές του.'),
    h('div', { class: 'actions noprint' }, btn('🖨 Εκτύπωση / PDF', null, () => window.print()))), lines);
  return box;
}

// ---------------------------------------------------------------------------------------------
// the bank into the books: the accounts of the bank of the company, their movements not yet in the books (each entry
// of the bank an entry BNK), the account against each kind of movement
const BANK_OP = { DEP: 'Κατάθεση μετρητών', WDR: 'Ανάληψη μετρητών', TRI: 'Μεταφορά προς τον λογαριασμό', TRO: 'Μεταφορά από τον λογαριασμό',
  INC: 'Εισερχόμενο έμβασμα', OUT: 'Εξερχόμενο έμβασμα', PUR: 'Αγορά με κάρτα', FEE: 'Προμήθεια τράπεζας', INT: 'Πιστωτικοί τόκοι',
  TAX: 'Φόρος τόκων', IEX: 'Χρεωστικοί τόκοι' };
const PRODUCT = { CUR: 'Όψεως', SAV: 'Ταμιευτηρίου' };

async function bank() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  const F = S.bank = S.bank || {};
  const [r, accs] = await Promise.all([gl('bank?' + qs({ company: C.c.id, to: F.to })), gl('accounts')]);
  const mgr = can('MANAGER');
  const list = h('datalist', { id: 'acc-bank' }, accs.filter((a) => a.postable === 'Y' && a.code.startsWith('38')).map((a) => h('option', { value: a.code }, a.code + ' · ' + a.descr)));
  const edit = h('div');
  function editor(a) {
    const iban = h('input', { name: 'iban', value: a ? a.iban : '', class: 'mono', required: true, readonly: a && a.gl_code ? true : null, size: 30 });
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, a && a.gl_code ? 'Λογαριασμός ' + a.iban : 'Νέος λογαριασμός τράπεζας'),
      form([field('IBAN', iban),
        field('Λογαριασμός λογιστικής', h('input', { name: 'gl_code', value: a ? a.gl_code || '38.03.00' : '38.03.00', list: 'acc-bank', class: 'mono', required: true, size: 10 })),
        field('Κινήσεις από (κενό: αρχή της πρώτης χρήσης)', h('input', { type: 'date', name: 'from_date', value: a && a.from_date ? a.from_date.slice(0, 10) : '' })),
        field('Ενεργός', sel('active', { Y: 'Ναι', N: 'Όχι' }, a && a.active ? a.active : 'Y'))],
      async (f) => {
        await gl('bank/accounts', Object.assign({ company_id: C.c.id }, values(f)));
        toast('Αποθηκεύτηκε');
        route();
      }),
      a && a.gl_code ? h('div', { class: 'actions' }, btn('Αφαίρεση', 'danger', async () => {
        if (!confirm('Αφαίρεση του ' + a.iban + '; (τα άρθρα που έγιναν μένουν)')) return;
        await gl('bank/accounts', { company_id: C.c.id, account_id: a.account_id, gl_code: null });
        toast('Αφαιρέθηκε');
        route();
      })) : null));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  box.append(list, h('div', { class: 'card' }, h('h2', null, 'Λογαριασμοί τράπεζας · ' + C.c.name),
    h('p', { class: 'muted' }, 'Οι λογαριασμοί καταθέσεων της εταιρείας στην τράπεζα και ο λογαριασμός τους στο λογιστικό σχέδιο. '
      + 'Κάθε κίνησή τους (από την ημερομηνία έναρξης) γίνεται ένα άρθρο BNK, με αντίθετο λογαριασμό από την αντιστοίχιση κινήσεων. '
      + 'Οι πληρωμές της μισθοδοσίας δεν μπαίνουν από εδώ (τις γράφει η λογιστικοποίηση της μισθοδοσίας).' + (mgr ? ' Κλικ σε λογαριασμό: αλλαγή.' : '')),
    mgr ? h('div', { class: 'actions' }, btn('+ Λογαριασμός τράπεζας', 'primary', async () => editor(null))) : null,
    r.accounts.length ? table(['IBAN', 'Είδος', 'Νόμισμα', '#Υπόλοιπο τράπεζας', 'Λογαριασμός', 'Από', 'Ενεργός'],
      r.accounts.map((a) => h('tr', { class: mgr ? 'click' : null, onclick: () => mgr && editor(a) }, td(a.iban, 'mono'),
        td(PRODUCT[a.product_kind] || a.product_kind), td(a.currency), tdn(money(a.balance)),
        td([h('span', { class: 'mono' }, a.gl_code), ' ', h('span', { class: 'muted' }, a.gl_descr || '')]), td(date(a.from_date)),
        td(a.active === 'Y' ? 'Ναι' : 'Όχι')))) : h('p', null, 'Κανένας λογαριασμός τράπεζας ακόμη.'),
    mgr && r.candidates.length ? [h('h3', null, 'Λογαριασμοί που μπορούν να προστεθούν'),
      h('p', { class: 'muted' }, 'Του εργοδότη της μισθοδοσίας ή πελατών της τράπεζας με τον ΑΦΜ της εταιρείας. Κλικ: προσθήκη.'),
      table(['IBAN', 'Όνομα', 'Είδος', 'Νόμισμα', '#Υπόλοιπο'],
        r.candidates.map((a) => h('tr', { class: 'click', onclick: () => editor(a) }, td(a.iban, 'mono'), td(a.name || ''),
          td(PRODUCT[a.product_kind] || a.product_kind), td(a.currency), tdn(money(a.balance)))))] : null), edit);
  // the movements not yet in the books
  const f = form([field('Έως ημερομηνία (κενό: όλες)', h('input', { type: 'date', name: 'to', value: F.to || '' }))],
    async (x) => { F.to = values(x).to || null; route(); }, 'Εμφάνιση');
  const missing = r.pending.filter((x) => x.internal === 'N' && !x.contra_code).length;
  const post = (asDraft) => async () => {
    if (!confirm((asDraft ? 'Πρόχειρα άρθρα' : 'Καταχώριση') + ' για ' + r.pending_entries + ' κινήσεις της τράπεζας' + (F.to ? ' έως ' + date(F.to) : '') + ';')) return;
    const x = await gl('bank/post', { company_id: C.c.id, to: F.to || null, post: !asDraft });
    toast(x.made + (asDraft ? ' πρόχειρα άρθρα' : ' άρθρα καταχωρίστηκαν'));
    route();
  };
  box.append(h('div', { class: 'card' }, h('h2', null, 'Κινήσεις που δεν έχουν λογιστικοποιηθεί'),
    h('p', null, r.pending_entries ? r.pending_entries + ' κινήσεις της τράπεζας (' + r.pending_lines + ' γραμμές)' + (r.pending_lines > r.pending.length ? ' · φαίνονται οι πρώτες ' + r.pending.length : '') : 'Καμία: όλες οι κινήσεις είναι στα βιβλία.'),
    h('div', { class: 'noprint' }, f),
    r.pending.length ? table(['Ημερομηνία', '#Κίνηση', 'Αιτιολογία', 'IBAN', 'Είδος', '#Χρέωση', '#Πίστωση', 'Λογαριασμός', 'Αντίθετος'],
      r.pending.map((x) => h('tr', null, td(date(x.book_date)), tdn(x.entry_id), td(x.descr || ''), td(x.iban, 'mono'), td(BANK_OP[x.op] || x.op),
        tdn(money0(x.debit)), tdn(money0(x.credit)), td(x.gl_code, 'mono'),
        td(x.internal === 'Y' ? h('span', { class: 'muted' }, 'μεταφορά μεταξύ των λογαριασμών της') : x.contra_code ? h('span', { class: 'mono' }, x.contra_code) : h('span', { class: 'error' }, 'χωρίς λογαριασμό'))))) : null,
    h('p', { class: 'muted' }, 'Όπως τα βλέπει η εταιρεία: χρέωση ο λογαριασμός της τράπεζας όταν μπαίνουν χρήματα, πίστωση όταν βγαίνουν. '
      + 'Ποσά σε ευρώ (λογαριασμός σε ξένο νόμισμα: με το ποσό του νομίσματος στη γραμμή). Μεταφορά μεταξύ δύο λογαριασμών της: μόνο αυτοί, η διαφορά ισοτιμίας στο 81. '
      + 'Ένα άρθρο ανά κίνηση· ξανά μόνο αν αντιλογιστεί.'),
    missing ? h('p', { class: 'error' }, missing + ' γραμμές χωρίς αντίθετο λογαριασμό: ', h('a', { href: '#/bmap' }, 'Αντιστοίχιση κινήσεων'), '.') : null,
    mgr && r.pending_entries ? h('div', { class: 'actions noprint' }, btn('✓ Καταχώριση (' + r.pending_entries + ')', 'primary', post(false)),
      btn('Πρόχειρα άρθρα', null, post(true))) : null));
  box.append(h('div', { class: 'card' }, h('h3', null, 'Τελευταία άρθρα από την τράπεζα'),
    r.entries.length ? table(['Ημερομηνία', 'Άρθρο', 'Αιτιολογία', '#Ποσό', 'Κατάσταση'],
      r.entries.map((x) => h('tr', null, td(date(x.entry_date)), td(entryLink(x.id, x.no ? x.journal_code + ' / ' + x.no : 'πρόχειρο #' + x.id), 'mono'), td(x.descr),
        tdn(money(x.amount)), td(x.reversed_by ? h('span', { class: 'muted' }, 'Αντιλογίστηκε') : STATUS[x.status])))) : h('p', { class: 'muted' }, 'Κανένα ακόμη.')));
  return box;
}

// the account against each kind of movement of the bank: of all the companies, of this one
async function bmap() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  const cid = C.c ? C.c.id : 0;
  const [r, accs] = await Promise.all([gl('bank?company=' + cid), gl('accounts')]);
  const list = h('datalist', { id: 'acc-post' }, accs.filter((a) => a.postable === 'Y').map((a) => h('option', { value: a.code }, a.code + ' · ' + a.descr)));
  const name = Object.fromEntries(accs.map((a) => [a.code, a.descr]));
  const mgr = can('MANAGER');
  const edit = h('div');
  function editor(m, own) {
    if (!mgr || (own && !C.c)) return;
    const acc = h('input', { value: (own ? m.own_code : m.all_code) || m.gl_code || '', list: 'acc-post', class: 'mono' });
    const body = (code) => ({ company_id: own ? C.c.id : null, op: m.op, gl_code: code });
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, m.descr + ' (' + m.op + ')'),
      h('p', { class: 'muted' }, own ? 'Μόνο για την εταιρεία ' + C.c.name + '.' : 'Για όλες τις εταιρείες (όσες δεν έχουν δική τους).'),
      h('div', { class: 'row' }, field('Αντίθετος λογαριασμός', acc)),
      h('div', { class: 'actions' },
        btn('Αποθήκευση', 'primary', async () => {
          await gl('bank/map', body(acc.value.trim()));
          toast('Αποθηκεύτηκε');
          route();
        }),
        (own ? m.own_code : m.all_code) ? btn(own ? 'Χωρίς δική της' : 'Αφαίρεση', 'danger', async () => {
          await gl('bank/map', body(null));
          toast('Αφαιρέθηκε');
          route();
        }) : null)));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  const acc = (code) => code ? [h('span', { class: 'mono' }, code), ' ', h('span', { class: 'muted' }, name[code] || '')] : h('span', { class: 'error' }, 'κανένας');
  box.append(list, h('div', { class: 'card' }, h('h2', null, 'Αντιστοίχιση κινήσεων τράπεζας'),
    h('p', { class: 'muted' }, 'Ο αντίθετος λογαριασμός κάθε είδους κίνησης ενός λογαριασμού της τράπεζας. Ισχύει της εταιρείας, αλλιώς για όλες. '
      + 'Ένα πρόχειρο άρθρο αλλάζει πριν την καταχώριση (π.χ. μια μεταφορά προς συγκεκριμένο προμηθευτή).' + (mgr ? ' Κλικ στη στήλη «Όλες» ή «Της εταιρείας»: αλλαγή.' : '')),
    table(['Κίνηση', 'Όλες οι εταιρείες', C.c ? 'Της εταιρείας' : '', 'Ισχύει'],
      r.map.map((m) => h('tr', null, td([h('span', { class: 'mono' }, m.op), ' ', m.descr]),
        h('td', { class: mgr ? 'click' : null, onclick: () => editor(m, false) }, m.all_code ? h('span', { class: 'mono' }, m.all_code) : h('span', { class: 'muted' }, '—')),
        h('td', { class: mgr && C.c ? 'click' : null, onclick: () => editor(m, true) }, C.c ? (m.own_code ? h('span', { class: 'mono' }, m.own_code) : h('span', { class: 'muted' }, '—')) : ''),
        td(acc(m.gl_code)))))));
  box.append(edit);
  return box;
}

// ---------------------------------------------------------------------------------------------
// the payroll into the books: its paid runs (an accrual, a payment each), the accounts of its items
const RUN_STATUS = { O: 'Ανοιχτή', C: 'Υπολογισμένη', P: 'Πληρωμένη' };
const PY_KIND = { E: 'Αποδοχή', D: 'Κράτηση', C: 'Εισφορά εργοδότη', N: 'Καθαρά' };

async function payroll() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  if (!C.c) return box;
  if (!C.c.employer_id) {
    box.append(h('div', { class: 'card' }, h('h2', null, 'Λογιστικοποίηση μισθοδοσίας'),
      h('p', null, 'Η εταιρεία ' + C.c.name + ' δεν έχει εργοδότη της μισθοδοσίας: ', h('a', { href: '#/companies' }, 'Εταιρείες'), ' → εργοδότης.')));
    return box;
  }
  const rows = await gl('payroll?company=' + C.c.id);
  const mgr = can('MANAGER');
  const missing = rows.filter((r) => r.status === 'P' && (!r.accrual_id || !r.payment_id));
  box.append(h('div', { class: 'card' }, h('h2', null, 'Λογιστικοποίηση μισθοδοσίας · ' + C.c.name),
    h('p', { class: 'muted' }, 'Κάθε πληρωμένη μισθοδοσία του εργοδότη ' + (C.c.employer || '') + ' γίνεται δύο άρθρα: '
      + 'τα δεδουλευμένα (ημερολόγιο PAY, τελευταία ημέρα του μήνα της: κάθε στοιχείο στους λογαριασμούς του) και η πληρωμή '
      + '(ημερολόγιο BNK, την ημέρα της πληρωμής στην τράπεζα: τα καθαρά). Μία φορά η καθεμία· ξανά μόνο αν αντιλογιστεί.'),
    mgr && missing.length ? h('div', { class: 'actions' }, btn('Λογιστικοποίηση όλων (' + missing.length + ')', 'primary', async () => {
      const r = await gl('payroll/post', { company_id: C.c.id });
      toast(r.made + ' άρθρα καταχωρίστηκαν');
      route();
    })) : null,
    table(['#Μισθοδοσία', 'Μήνας', 'Τύπος', 'Κατάσταση', '#Καθαρά', 'Δεδουλευμένα', 'Πληρωμή', ''],
      rows.map((r) => h('tr', null, tdn(r.run_id), td(String(r.month).padStart(2, '0') + '/' + r.year), td(r.type_descr),
        td(RUN_STATUS[r.status] || r.status), tdn(money(r.net)),
        td(r.accrual_id ? entryLink(r.accrual_id, r.accrual_no) : '—', 'mono'),
        td(r.payment_id ? entryLink(r.payment_id, r.payment_no) : '—', 'mono'),
        td(mgr && r.status === 'P' && (!r.accrual_id || !r.payment_id) ? btn('Λογιστικοποίηση', null, async () => {
          const x = await gl('payroll/' + r.run_id + '/post', {});
          toast(x.made + ' άρθρα καταχωρίστηκαν');
          route();
        }) : r.status !== 'P' ? h('span', { class: 'muted' }, 'μετά την πληρωμή') : ''))))));
  return box;
}

async function pmap() {
  const C = await company();
  const box = h('div', null, companyBar(C));
  const cid = C.c ? C.c.id : 0;
  const [rows, accs] = await Promise.all([gl('payroll-map?company=' + cid), gl('accounts')]);
  const list = h('datalist', { id: 'acc-post' }, accs.filter((a) => a.postable === 'Y').map((a) => h('option', { value: a.code }, a.code + ' · ' + a.descr)));
  const name = Object.fromEntries(accs.map((a) => [a.code, a.descr]));
  const acc = (code) => code ? [h('span', { class: 'mono' }, code), ' ', h('span', { class: 'muted' }, name[code] || '')] : '';
  const mgr = can('MANAGER');
  const edit = h('div');
  function editor(r, own) {
    if (!mgr) return;
    const scope = own && C.c ? C.c.id : '';
    const dr = h('input', { name: 'debit', value: (own ? r.own_debit : r.all_debit) || r.debit || '', list: 'acc-post', class: 'mono' });
    const cr = h('input', { name: 'credit', value: (own ? r.own_credit : r.all_credit) || r.credit || '', list: 'acc-post', class: 'mono' });
    const what = r.item_code ? 'Στοιχείο ' + r.item_code + ' · ' + r.descr : r.descr + ' (είδος ' + r.kind + ')';
    const body = (d, c) => ({ company_id: scope || null, item_code: r.item_code, kind: r.kind, debit: d, credit: c });
    edit.replaceChildren(h('div', { class: 'card' }, h('h3', null, what),
      h('p', { class: 'muted' }, own ? 'Μόνο για την εταιρεία ' + C.c.name + '.' : 'Για όλες τις εταιρείες (όσες δεν έχουν δική τους).'),
      h('div', { class: 'row' }, field('Χρέωση', dr), field('Πίστωση', cr)),
      h('div', { class: 'actions' },
        btn('Αποθήκευση', 'primary', async () => {
          await gl('payroll-map', body(dr.value.trim(), cr.value.trim()));
          toast('Αποθηκεύτηκε');
          route();
        }),
        (own ? r.own_debit : r.all_debit) ? btn(own ? 'Χωρίς δική της' : 'Αφαίρεση', 'danger', async () => {
          await gl('payroll-map', body(null, null));
          toast('Αφαιρέθηκε');
          route();
        }) : null)));
    edit.scrollIntoView({ behavior: 'smooth' });
  }
  box.append(list, h('div', { class: 'card' }, h('h2', null, 'Αντιστοίχιση στοιχείων μισθοδοσίας'),
    h('p', { class: 'muted' }, 'Σε ποιον λογαριασμό χρεώνεται και σε ποιον πιστώνεται κάθε στοιχείο της μισθοδοσίας. '
      + 'Ισχύει της εταιρείας, αλλιώς για όλες· του στοιχείου, αλλιώς του είδους του (οι πρώτες γραμμές). '
      + 'Αρνητικό ποσό (π.χ. αφαίρεση ημερών): ανάποδα.' + (mgr ? ' Κλικ στη στήλη «Όλες» ή «Της εταιρείας»: αλλαγή.' : '')),
    table(['Στοιχείο', 'Είδος', 'Όλες οι εταιρείες', C.c ? 'Της εταιρείας' : '', 'Ισχύει: χρέωση', 'Ισχύει: πίστωση'],
      rows.map((r) => h('tr', { class: r.item_code ? '' : 'grp-row' },
        td(r.item_code ? [h('span', { class: 'mono' }, r.item_code), ' ', r.descr] : r.descr), td(PY_KIND[r.of_kind] || r.of_kind),
        h('td', { class: mgr ? 'click' : null, onclick: () => editor(r, false) }, r.all_debit ? [h('span', { class: 'mono' }, r.all_debit + ' / ' + r.all_credit)] : h('span', { class: 'muted' }, '—')),
        h('td', { class: mgr && C.c ? 'click' : null, onclick: () => C.c && editor(r, true) }, C.c ? (r.own_debit ? h('span', { class: 'mono' }, r.own_debit + ' / ' + r.own_credit) : h('span', { class: 'muted' }, '—')) : ''),
        td(acc(r.debit)), td(acc(r.credit)))), null, 'pmap')));
  box.append(edit);
  return box;
}

// ---------------------------------------------------------------------------------------------
// the check (GL_CHECK)
async function check() {
  const rows = await gl('check');
  return h('div', { class: 'card' }, h('h2', null, 'Έλεγχος'),
    h('p', { class: 'muted' }, rows.length ? 'Κάτι δεν είναι σωστό:' : 'Όλα σωστά: κάθε καταχωρημένο άρθρο ισοσκελίζεται, η αρίθμηση είναι συνεχής, κάθε γραμμή είναι σε λογαριασμό που κινείται.'),
    rows.length ? table(['Τι', 'Πού', 'Λεπτομέρειες'], rows.map((r) => h('tr', null, td(r.what), td(r.ref, 'mono'), td(r.detail)))) : null);
}

start();
