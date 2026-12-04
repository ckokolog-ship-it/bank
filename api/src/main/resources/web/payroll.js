// payroll.js -- the pages of the payroll (/payroll/): they speak to /api/payroll/ (bk-api) with the token of the
// login of the bank (the same users; what writes: MANAGER). No library; the rules are all in the database
// (PY_CORE): its errors (PY-3xx) are shown as they come.
'use strict';

const S = { token: null, me: null };
const ROLES = ['TELLER', 'MANAGER', 'ADMIN'];
const RUN_STATUS = { O: 'Ανοιχτή', C: 'Υπολογισμένη', P: 'Πληρωμένη' };
const KIND = { E: 'Αποδοχή', D: 'Κράτηση', C: 'Εισφορά εργοδότη', I: 'Πληροφοριακό' };
const MONTHS = ['Ιανουάριος', 'Φεβρουάριος', 'Μάρτιος', 'Απρίλιος', 'Μάιος', 'Ιούνιος', 'Ιούλιος', 'Αύγουστος',
  'Σεπτέμβριος', 'Οκτώβριος', 'Νοέμβριος', 'Δεκέμβριος'];
// (the inputs of a month the formulas of the base read: IN('...'))
const INPUTS = { HOURS: 'Ώρες υπερωρίας', HOURS_UE: 'Ώρες υπερεργασίας', AMOUNT: 'Ποσό (bonus)', RATIO: 'Αναλογία (δώρα)' };

// ---------------------------------------------------------------------------------------------
// the elements (as app.js)
function h(tag, attrs, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (k === 'value') e.value = v;
    else e.setAttribute(k, v === true ? '' : v);
  }
  for (const k of kids.flat()) {
    if (k == null || k === false) continue;
    e.append(k instanceof Node ? k : document.createTextNode(String(k)));
  }
  return e;
}
const $ = (id) => document.getElementById(id);
const money = (v) => v == null ? '' : Number(v).toLocaleString('el-GR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const num = (v, d = 2) => v == null ? '' : Number(v).toLocaleString('el-GR', { maximumFractionDigits: d });
const date = (v) => v ? v.slice(8, 10) + '/' + v.slice(5, 7) + '/' + v.slice(0, 4) : '';
const dateTime = (v) => v ? date(v) + ' ' + v.slice(11, 16) : '';
const iban = (v) => v ? v.replace(/(.{4})/g, '$1 ').trim() : '';
const can = (role) => S.me && ROLES.indexOf(S.me.role) >= ROLES.indexOf(role);
const td = (v, cls) => h('td', { class: cls }, v);
const tdn = (v) => h('td', { class: 'num' }, v);
const period = (y, m) => String(m).padStart(2, '0') + '/' + y;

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
const py = (path, body) => api('payroll/' + path, body);

// the lists of the selects (once a page)
async function lists() {
  const [models, employers, types] = await Promise.all([py('models'), py('employers'), py('types')]);
  return {
    models, employers, types,
    modelOpts: Object.fromEntries(models.map((m) => [m.code, m.code + ' · ' + m.descr])),
    employerOpts: Object.fromEntries(employers.map((e) => [e.id, e.name])),
    modelOf: (code) => (models.find((m) => String(m.code) === String(code)) || {}).descr || code
  };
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
// the menu (as app.js: an accordion, one group open)
const MENU = [
  { key: 'people', title: '👥 Εργοδότες και εργαζόμενοι', items: [['employers', 'Εργοδότες'], ['employees', 'Εργαζόμενοι']] },
  { key: 'runs', title: '🧾 Μισθοδοσίες', items: [['runs', 'Μισθοδοσίες'], ['check', 'Έλεγχος']] }];
const MENU_OF = { employer: 'employers', employee: 'employees', run: 'runs' };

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
  const [page, id] = (location.hash.replace(/^#\/?/, '') || 'runs').split('/');
  markMenu(page);
  const m = $('main');
  m.replaceChildren(h('p', { class: 'muted' }, 'Φόρτωση…'));
  try {
    const f = { employers, employees, employee, runs, run, check }[page] || runs;
    m.replaceChildren(await f(id));
  } catch (e) {
    m.replaceChildren(h('div', { class: 'card' }, h('p', { class: 'error' }, e.message)));
  }
}

// ---------------------------------------------------------------------------------------------
// the employers
async function employers() {
  const L = await lists();
  const box = h('div');
  box.append(h('div', { class: 'card' }, h('h2', null, 'Εργοδότες'),
    table(['Κωδ.', 'Επωνυμία', 'ΑΦΜ', 'Μοντέλο', 'Λογαριασμός', '#Υπόλοιπο', '#Εργαζόμενοι'],
      L.employers.map((e) => h('tr', { class: 'click', onclick: () => { location.hash = '#/employees/' + e.id; } },
        tdn(e.id), td(e.name), td(e.afm, 'mono'), td(L.modelOf(e.model_code)), td(iban(e.iban), 'mono'),
        tdn(money(e.balance)), tdn(e.employees))))));
  if (can('MANAGER')) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέος εργοδότης'),
      h('p', { class: 'muted' }, 'Πελάτης της τράπεζας: από τον λογαριασμό του πληρώνει τα καθαρά.'),
      form([
        field('Επωνυμία', h('input', { name: 'name', required: true })),
        field('ΑΦΜ', h('input', { name: 'afm', inputmode: 'numeric', maxlength: 9 })),
        field('Λογαριασμός (IBAN ή αριθμός)', h('input', { name: 'account', required: true })),
        field('Μοντέλο μισθοδοσίας', sel('model', L.modelOpts, 1))],
      async (f) => {
        const v = values(f);
        v.model = Number(v.model);
        const e = await py('employers', v);
        toast('Ο εργοδότης ' + e.name + ' καταχωρίστηκε');
        route();
      }, 'Καταχώριση')));
  }
  return box;
}

// ---------------------------------------------------------------------------------------------
// the employees (of an employer: #/employees/{employer})
async function employees(er) {
  const L = await lists();
  const box = h('div');
  const pick = sel('employer', Object.assign({ '': 'Όλοι οι εργοδότες' }, L.employerOpts), er || '');
  pick.addEventListener('change', () => { location.hash = '#/employees' + (pick.value ? '/' + pick.value : ''); });
  const rows = await py('employees' + (er ? '?employer=' + encodeURIComponent(er) : ''));
  box.append(h('div', { class: 'card' }, h('div', { class: 'row' }, h('h2', null, 'Εργαζόμενοι'), pick),
    table(['Κωδ.', 'Ονοματεπώνυμο', 'Εργοδότης', 'ΑΦΜ', 'ΑΜΚΑ', '#Παιδιά', '#Μισθός', 'Λογαριασμός'],
      rows.map((e) => h('tr', { class: 'click', onclick: () => { location.hash = '#/employee/' + e.id; } },
        tdn(e.id), td(e.name), td(L.employerOpts[e.employer_id] || e.employer_id), td(e.afm, 'mono'), td(e.amka, 'mono'),
        tdn(e.children), tdn(money(e.salary)), td(iban(e.iban), 'mono'))))));
  if (can('MANAGER') && L.employers.length) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέος εργαζόμενος'),
      h('p', { class: 'muted' }, 'Πελάτης της τράπεζας: στον λογαριασμό του μπαίνουν τα καθαρά. Μοντέλο: κενό, του εργοδότη του.'),
      form([
        field('Εργοδότης', sel('employer_id', L.employerOpts, er)),
        field('Ονοματεπώνυμο', h('input', { name: 'name', required: true })),
        field('ΑΦΜ', h('input', { name: 'afm', inputmode: 'numeric', maxlength: 9 })),
        field('ΑΜΚΑ', h('input', { name: 'amka', inputmode: 'numeric', maxlength: 11 })),
        field('Παιδιά', numInput('children', 0)),
        field('Λογαριασμός (IBAN ή αριθμός)', h('input', { name: 'account', required: true })),
        field('Μοντέλο', sel('model', Object.assign({ '': '(του εργοδότη)' }, L.modelOpts), ''))],
      async (f) => {
        const v = values(f);
        v.employer_id = Number(v.employer_id);
        if (v.model) v.model = Number(v.model);
        const e = await py('employees', v);
        toast('Ο εργαζόμενος ' + e.name + ' καταχωρίστηκε');
        location.hash = '#/employee/' + e.id;
      }, 'Καταχώριση')));
  }
  return box;
}

// one employee: its data, its contracts (their values: C('...')), its hours in and out
async function employee(id) {
  const [e, L] = await Promise.all([py('employees/' + id), lists()]);
  const box = h('div');
  const m = can('MANAGER');
  box.append(h('div', { class: 'card' }, h('h2', null, e.name),
    h('div', { class: 'kv' },
      h('div', null, h('b', null, 'Εργοδότης'), h('span', null, L.employerOpts[e.employer_id] || e.employer_id)),
      h('div', null, h('b', null, 'Μοντέλο'), h('span', null, e.model_code ? L.modelOf(e.model_code) : '(του εργοδότη)')),
      h('div', null, h('b', null, 'Παιδιά'), h('span', null, e.children)),
      h('div', null, h('b', null, 'Λογαριασμός'), h('span', { class: 'mono' }, iban(e.iban)))),
    m ? h('details', { class: 'src' }, h('summary', null, 'Αλλαγή στοιχείων'),
      form([
        field('Ονοματεπώνυμο', h('input', { name: 'name', value: e.name, required: true })),
        field('ΑΦΜ', h('input', { name: 'afm', value: e.afm, maxlength: 9 })),
        field('ΑΜΚΑ', h('input', { name: 'amka', value: e.amka, maxlength: 11 })),
        field('Παιδιά', numInput('children', e.children))],
      async (f) => { await py('employees/' + id, values(f)); toast('Αποθηκεύτηκε'); route(); })) : null));

  // the contracts
  const varForm = (c) => h('details', null, h('summary', { class: 'muted' }, 'τιμή'),
    form([field('Όνομα', h('input', { name: 'name', required: true, placeholder: 'π.χ. MK' })),
      field('Τιμή (κενό: αφαιρείται)', numInput('value', null))],
    async (f) => { await py('contracts/' + c.id + '/vars', values(f)); toast('Αποθηκεύτηκε'); route(); }, 'OK'));
  const contractRows = e.contracts.map((c) => h('tr', null, td(date(c.valid_from)), td(date(c.valid_to) || '—'),
    tdn(money(c.salary)), tdn(num(c.weekly_hours, 1)),
    td(h('div', null, c.vars.map((v) => h('span', { class: 'badge mono' }, v.name + ' = ' + num(v.value, 4))),
      m ? varForm(c) : null))));
  const cards = h('div', { class: 'card' }, h('h3', null, 'Συμβάσεις'),
    h('p', { class: 'muted' }, 'Η συμφωνία για την αμοιβή. Οι τιμές της (κατηγορία, ΜΚ, ...) τις διαβάζουν οι φόρμουλες: C(\'ΟΝΟΜΑ\').'),
    table(['Από', 'Έως', '#Μισθός', '#Ώρες εβδ.', 'Τιμές'], contractRows));
  if (m) {
    cards.append(h('h3', null, 'Νέα σύμβαση'),
      h('p', { class: 'muted' }, 'Από μια ημέρα και μετά: η προηγούμενη λήγει την προηγούμενη ημέρα. Μισθός: κενός αν τον βρίσκει το μοντέλο (π.χ. από πίνακα).'),
      form([
        field('Από', h('input', { name: 'valid_from', type: 'date', required: true })),
        field('Μισθός μήνα', numInput('salary', null)),
        field('Ώρες εβδομάδας', numInput('weekly_hours', 40))],
      async (f) => { await py('employees/' + id + '/contracts', values(f)); toast('Η σύμβαση καταχωρίστηκε'); route(); }));
  }
  box.append(cards);
  box.append(await timeCard(id, m));
  return box;
}

// the hours in and out of a month: a date and a time each (a night: in today 23:00, out tomorrow 06:00)
async function timeCard(id, m) {
  const card = h('div', { class: 'card' });
  const now = new Date();
  const month = h('input', { type: 'month', value: now.getFullYear() + '-' + String(now.getMonth() + 1).padStart(2, '0') });
  const list = h('div');
  async function load() {
    const [y, mo] = month.value.split('-').map(Number);
    const from = y + '-' + String(mo).padStart(2, '0') + '-01';
    const to = (mo === 12 ? y + 1 : y) + '-' + String(mo === 12 ? 1 : mo + 1).padStart(2, '0') + '-01';
    const r = await py('employees/' + id + '/time?from=' + from + '&to=' + to);
    const remove = (t) => h('button', { class: 'link', onclick: async () => {
      if (!confirm('Αφαίρεση της βάρδιας ' + dateTime(t.time_in) + ';')) return;
      try { await py('time/' + t.id + '/remove', {}); await load(); } catch (e) { toast(e.message, true); }
    } }, 'αφαίρεση');
    const rows = r.rows.map((t) => h('tr', null, td(dateTime(t.time_in)), td(dateTime(t.time_out)), tdn(num(t.hours)),
      tdn(num(t.night_hours)), tdn(num(t.sunday_hours)), td(m ? remove(t) : null)));
    const foot = h('tr', null, td('Σύνολο μήνα'), td(''), tdn(num(r.sums.hours)), tdn(num(r.sums.night_hours)),
      tdn(num(r.sums.sunday_hours)), td(''));
    list.replaceChildren(table(['Είσοδος', 'Έξοδος', '#Ώρες', '#Νυχτερινές', '#Κυριακής', ''], rows, foot));
  }
  month.addEventListener('change', () => load().catch((e) => toast(e.message, true)));
  card.append(h('div', { class: 'row' }, h('h3', null, 'Ώρες εισόδου και εξόδου'), field('Μήνας', month)), list);
  if (m) {
    card.append(form([
      field('Είσοδος', h('input', { name: 'time_in', type: 'datetime-local', required: true })),
      field('Έξοδος', h('input', { name: 'time_out', type: 'datetime-local', required: true }))],
    async (f) => { await py('employees/' + id + '/time', values(f)); toast('Η βάρδια καταχωρίστηκε'); f.reset(); load(); },
    'Προσθήκη'));
  }
  await load();
  return card;
}

// ---------------------------------------------------------------------------------------------
// the runs
async function runs() {
  const L = await lists();
  const box = h('div');
  const now = new Date();
  const er = sel('employer', Object.assign({ '': 'Όλοι οι εργοδότες' }, L.employerOpts), '');
  const year = numInput('year', now.getFullYear());
  const list = h('div');
  async function load() {
    const q = [];
    if (er.value) q.push('employer=' + er.value);
    if (year.value.trim()) q.push('year=' + year.value.trim());
    const rows = await py('runs' + (q.length ? '?' + q.join('&') : ''));
    list.replaceChildren(table(['Κωδ.', 'Περίοδος', 'Τύπος', 'Εργοδότης', 'Κατάσταση', '#Εργαζόμενοι', '#Καθαρά'],
      rows.map((r) => h('tr', { class: 'click', onclick: () => { location.hash = '#/run/' + r.id; } },
        tdn(r.id), td(period(r.year, r.month)), td(r.type), td(r.employer),
        td(h('span', { class: 'badge' }, RUN_STATUS[r.status] || r.status)), tdn(r.employees), tdn(money(r.net))))));
  }
  er.addEventListener('change', () => load().catch((e) => toast(e.message, true)));
  year.addEventListener('change', () => load().catch((e) => toast(e.message, true)));
  box.append(h('div', { class: 'card' }, h('div', { class: 'row' }, h('h2', null, 'Μισθοδοσίες'), er, field('Έτος', year)), list));
  if (can('MANAGER') && L.employers.length) {
    // the types of the model of the employer chosen
    const pickEr = sel('employer_id', L.employerOpts, '');
    const pickType = h('select', { name: 'type' });
    const fill = () => {
      const e = L.employers.find((x) => String(x.id) === pickEr.value) || {};
      pickType.replaceChildren(...L.types.filter((t) => String(t.model_code) === String(e.model_code))
        .map((t) => h('option', { value: t.code }, t.code + ' · ' + t.descr)));
    };
    pickEr.addEventListener('change', fill);
    fill();
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέα μισθοδοσία'),
      h('p', { class: 'muted' }, 'Παίρνει τους εργαζόμενους του εργοδότη με σύμβαση τον μήνα, του μοντέλου του τύπου. Σε έναν μήνα: όσες χρειάζονται (τακτική, υπερωρίες, bonus, ...).'),
      form([
        field('Εργοδότης', pickEr),
        field('Έτος', numInput('year', now.getFullYear())),
        field('Μήνας', sel('month', Object.fromEntries(MONTHS.map((n, i) => [i + 1, n])), now.getMonth() + 1)),
        field('Τύπος μισθοδοσίας', pickType)],
      async (f) => {
        const v = values(f);
        v.employer_id = Number(v.employer_id);
        v.month = Number(v.month);
        v.type = Number(v.type);
        const r = await py('runs', v);
        toast('Η μισθοδοσία ' + r.id + ' άνοιξε');
        location.hash = '#/run/' + r.id;
      }, 'Άνοιγμα')));
  }
  await load();
  return box;
}

// one run: its employees, their inputs, calculated, their payslips, paid
async function run(id) {
  const r = await py('runs/' + id);
  const box = h('div');
  const m = can('MANAGER');
  const paid = r.status === 'P';
  async function act(what, body, msg) {
    try { await py('runs/' + id + '/' + what, body); toast(msg); route(); } catch (e) { toast(e.message, true); }
  }
  // the totals of the run: each item, all its employees
  const tot = {};
  for (const e of r.employees) {
    for (const p of e.payslip) {
      const t = tot[p.item_code] || (tot[p.item_code] = { descr: p.item_descr, kind: p.kind, amount: 0, order: Object.keys(tot).length });
      t.amount += Number(p.amount);
    }
  }
  box.append(h('div', { class: 'card' },
    h('h2', null, 'Μισθοδοσία ' + r.id + ' · ' + r.type + ' · ' + period(r.year, r.month)),
    h('div', { class: 'kv' },
      h('div', null, h('b', null, 'Εργοδότης'), h('span', null, r.employer)),
      h('div', null, h('b', null, 'Κατάσταση'), h('span', null, RUN_STATUS[r.status] || r.status)),
      h('div', null, h('b', null, 'Εργαζόμενοι'), h('span', null, r.employees.length)),
      h('div', null, h('b', null, 'Καθαρά'), h('span', null, money(r.net)))),
    h('div', { class: 'actions' },
      !paid ? h('button', { class: 'primary', onclick: () => act('calculate', {}, 'Υπολογίστηκε') }, r.status === 'C' ? 'Υπολογισμός ξανά' : 'Υπολογισμός') : null,
      m && r.status === 'C' ? h('button', { onclick: () => {
        if (confirm('Πληρωμή: τα καθαρά (' + money(r.net) + ') από τον λογαριασμό του εργοδότη στους λογαριασμούς των εργαζομένων. Μετά δεν αλλάζει.')) act('pay', {}, 'Πληρώθηκε');
      } }, 'Πληρωμή') : null),
    Object.keys(tot).length ? h('div', null, h('h3', null, 'Σύνολα'),
      table(['Στοιχείο', 'Είδος', '#Ποσό'], Object.entries(tot).sort((a, b) => a[1].order - b[1].order)
        .map(([code, t]) => h('tr', null, td(code + ' ' + t.descr), td(KIND[t.kind] || t.kind), tdn(money(t.amount)))))) : null));

  // the inputs of the month (IN('...') of the formulas): while not paid
  if (!paid && r.employees.length) {
    const list = h('datalist', { id: 'inputs' }, Object.entries(INPUTS).map(([k, v]) => h('option', { value: k }, v)));
    box.append(h('div', { class: 'card' }, h('h3', null, 'Είσοδοι του μήνα'),
      h('p', { class: 'muted' }, 'Ό,τι δίνει ο μήνας σε έναν εργαζόμενο: ώρες υπερωρίας (HOURS), υπερεργασίας (HOURS_UE), ποσό bonus (AMOUNT), αναλογία δώρου (RATIO) ή όποιο άλλο διαβάζουν οι φόρμουλες. Μετά: υπολογισμός.'),
      list,
      form([
        field('Εργαζόμενος', sel('employee_id', Object.fromEntries(r.employees.map((e) => [e.employee_id, e.name])))),
        field('Όνομα', h('input', { name: 'name', list: 'inputs', required: true, placeholder: 'HOURS' })),
        field('Τιμή', numInput('value', null, { required: true }))],
      async (f) => {
        const v = values(f);
        v.employee_id = Number(v.employee_id);
        await py('runs/' + id + '/inputs', v);
        toast('Αποθηκεύτηκε: τώρα υπολογισμός');
        route();
      }, 'Προσθήκη')));
  }

  // each employee: its inputs, its payslip
  for (const e of r.employees) {
    const net = e.payslip.find((p) => String(p.item_code) === String(r.net_item));
    box.append(h('div', { class: 'card' },
      h('div', { class: 'row' }, h('h3', null, e.name), h('span', { class: 'muted' }, net ? 'Καθαρά ' + money(net.amount) : ''),
        e.entry_id ? h('span', { class: 'badge O' }, 'πληρώθηκε · εγγραφή ' + e.entry_id) : null),
      e.inputs.length ? h('p', null, e.inputs.map((i) => h('span', { class: 'badge mono' }, (INPUTS[i.name] || i.name) + ': ' + num(i.value, 4)))) : null,
      e.payslip.length ? table(['Στοιχείο', 'Είδος', '#Ποσό', 'Φόρμουλα'],
        e.payslip.map((p) => h('tr', { class: p.kind === 'I' ? 'muted' : null }, td(p.item_code + ' ' + p.item_descr),
          td(KIND[p.kind] || p.kind), tdn(money(p.amount)), td(p.formula, 'mono'))), null, 'tight')
        : h('p', { class: 'muted' }, 'Δεν έχει υπολογιστεί')));
  }
  return box;
}

// ---------------------------------------------------------------------------------------------
// the check (PY_CHECK): none, all is right
async function check() {
  const rows = await py('check');
  return h('div', { class: 'card' }, h('h2', null, 'Έλεγχος μισθοδοσίας'),
    rows.length ? h('p', { class: 'bad' }, rows.length + ' διαφορές') : h('p', { class: 'ok' }, '✓ Όλα συμφωνούν'),
    table(['Έλεγχος', 'Αναφορά', 'Τι'], rows.map((c) => h('tr', null, td(c.what), td(c.ref, 'mono'), td(c.detail)))));
}

start();
