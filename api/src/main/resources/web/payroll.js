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
const INPUTS = { HOURS: 'Ώρες υπερωρίας', HOURS_UE: 'Ώρες υπερεργασίας', AMOUNT: 'Ποσό (bonus)', RATIO: 'Αναλογία (δώρα)',
  SICK_D3: 'Ασθένεια: ημέρες 1η-3η', SICK_D: 'Ασθένεια: ημέρες 4η-15η', SICK_D16: 'Ασθένεια: ημέρες από 16η',
  LEAVE_D: 'Κανονική άδεια: ημέρες που πάρθηκαν',
  LEAVE_END: 'Αποχώρηση: αποζημίωση αδείας (1)', LEAVE_CARRY: 'Αποχώρηση: ημέρες προηγούμενου έτους που οφείλονται',
  LEAVE_ALW_PAID: 'Αποχώρηση: επίδομα αδείας που πληρώθηκε ήδη', MAT_D: 'Άδεια μητρότητας: ημέρες (του 30)', UNPAID_D: 'Ημέρες χωρίς αποδοχές (του 30)',
  RETRO_OLD: 'Αναδρομικά: μισθός που πληρώθηκε', OWED_BACK: 'Οφειλή αναδρομικών κρατήσεων προς συμψηφισμό', RETRO_DIFF: 'Αναδρομικά: διαφορά μηνός',
  RETRO_MONTHS: 'Αναδρομικά: μήνες', RETRO_GIFTS: 'Αναδρομικά: μισθοί δώρων/επιδόματος (π.χ. 0,5)',
  SEV: 'Απόλυση χωρίς προειδοποίηση (1)', SEV_NOTICE: 'Απόλυση με προειδοποίηση (1)',
  SEV_EXTRA: 'Αποζημίωση: άλλες τακτικές αποδοχές μήνα', SEV_OLD_MONTHS: 'Πρόσθετη αποζημίωση: μισθοί',
  SEV_OLD_SALARY: 'Πρόσθετη αποζημίωση: μισθός 12/11/2012' };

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
  { key: 'runs', title: '🧾 Μισθοδοσίες', items: [['runs', 'Μισθοδοσίες'], ['check', 'Έλεγχος'], ['calc', 'Υπολογιστής μισθού'], ['sim', 'Υπολογιστής ανά τύπο']] },
  { key: 'models', title: '🧩 Μοντέλα και φόρμουλες', items: [['models', 'Μοντέλα'], ['items', 'Στοιχεία'],
    ['params', 'Γενικές παράμετροι']] }];
const MENU_OF = { employer: 'employers', employee: 'employees', run: 'runs', model: 'models', type: 'models' };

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
    const f = { employers, employees, employee, runs, run, check, calc, sim, models, model, type, items, params }[page] || runs;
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
  box.append(h('div', { class: 'card noprint' },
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
      } }, 'Πληρωμή') : null,
      r.status !== 'O' && r.employees.some((e) => e.payslip.length)
        ? h('button', { onclick: () => printSlips(), title: 'Εκτύπωση ή «Αποθήκευση ως PDF»: ένα εκκαθαριστικό ανά σελίδα' }, '🖨 PDF εκκαθαριστικών') : null),
    Object.keys(tot).length ? h('div', null, h('h3', null, 'Σύνολα'),
      table(['Στοιχείο', 'Είδος', '#Ποσό'], Object.entries(tot).sort((a, b) => a[1].order - b[1].order)
        .map(([code, t]) => h('tr', null, td(code + ' ' + t.descr), td(KIND[t.kind] || t.kind), tdn(money(t.amount)))))) : null));

  // the inputs of the month (IN('...') of the formulas): while not paid
  if (!paid && r.employees.length) {
    const list = h('datalist', { id: 'inputs' }, Object.entries(INPUTS).map(([k, v]) => h('option', { value: k }, v)));
    box.append(h('div', { class: 'card noprint' }, h('h3', null, 'Είσοδοι του μήνα'),
      h('p', { class: 'muted' }, 'Ό,τι δίνει ο μήνας σε έναν εργαζόμενο: ώρες υπερωρίας (HOURS), υπερεργασίας (HOURS_UE), ποσό bonus (AMOUNT), αναλογία δώρου (RATIO), ημέρες ασθένειας (SICK_D3, SICK_D, SICK_D16) ή όποιο άλλο διαβάζουν οι φόρμουλες. Μετά: υπολογισμός.'),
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
    const card = h('div', { class: 'card slip' + (e.payslip.length ? '' : ' noprint') });
    card.append(...[
      h('div', { class: 'row noprint' }, h('h3', null, e.name), h('span', { class: 'muted' }, net ? 'Καθαρά ' + money(net.amount) : ''),
        e.entry_id ? h('span', { class: 'badge O' }, 'πληρώθηκε · εγγραφή ' + e.entry_id) : null,
        e.payslip.length && r.status !== 'O' ? h('button', { class: 'link', onclick: () => printSlips(card) }, '🖨 εκκαθαριστικό') : null),
      e.inputs.length ? h('p', { class: 'noprint' }, e.inputs.map((i) => h('span', { class: 'badge mono' }, (INPUTS[i.name] || i.name) + ': ' + num(i.value, 4)))) : null,
      e.payslip.length ? h('div', { class: 'noprint' }, table(['Στοιχείο', 'Είδος', '#Ποσό', 'Φόρμουλα'],
        e.payslip.map((p) => h('tr', { class: p.kind === 'I' ? 'muted' : null }, td(p.item_code + ' ' + p.item_descr),
          td(KIND[p.kind] || p.kind), tdn(money(p.amount)), td(p.formula, 'mono'))), null, 'tight'))
        : h('p', { class: 'muted' }, 'Δεν έχει υπολογιστεί'),
      e.payslip.length ? slip(r, e) : null].filter((x) => x != null));
    box.append(card);
  }
  return box;
}

// the payslip of an employee as it is printed: the employer, the employee, the month; its earnings and its
// deductions (not those of 0), the employer's contributions, the net -- not the items of information, no formulas
function slip(r, e) {
  const rows = (kind) => e.payslip.filter((p) => p.kind === kind && Number(p.amount) !== 0);
  const sum = (list) => list.reduce((a, p) => a + Number(p.amount), 0);
  const earn = rows('E');
  const ded = rows('D');
  const con = rows('C');
  const net = e.payslip.find((p) => String(p.item_code) === String(r.net_item));
  const part = (title, list) => list.length ? [h('tr', { class: 'sec' }, h('th', { colspan: 2 }, title)),
    ...list.map((p) => h('tr', null, td(p.item_code + ' ' + p.item_descr), tdn(money(p.amount))))] : [];
  return h('div', { class: 'printonly payslip' },
    h('div', { class: 'ps-head' },
      h('div', null, h('b', null, r.employer), r.employer_afm ? h('div', null, 'ΑΦΜ ' + r.employer_afm) : null),
      h('div', { class: 'ps-title' }, h('b', null, 'ΕΚΚΑΘΑΡΙΣΤΙΚΟ ΑΠΟΔΟΧΩΝ'), h('div', null, r.type + ' · ' + period(r.year, r.month)))),
    h('table', { class: 'ps-who' }, h('tbody', null,
      h('tr', null, h('th', null, 'Εργαζόμενος'), td(e.name), h('th', null, 'Κωδικός'), td(String(e.employee_id))),
      h('tr', null, h('th', null, 'ΑΦΜ'), td(e.afm || ''), h('th', null, 'ΑΜΚΑ'), td(e.amka || '')),
      h('tr', null, h('th', null, 'Μισθός σύμβασης'), td(money(e.salary)), h('th', null, 'Ώρες εβδομάδας'), td(num(e.weekly_hours))))),
    h('table', { class: 'ps-items' }, h('tbody', null,
      part('Αποδοχές', earn),
      h('tr', { class: 'tot' }, td('Σύνολο αποδοχών'), tdn(money(sum(earn)))),
      part('Κρατήσεις', ded),
      h('tr', { class: 'tot' }, td('Σύνολο κρατήσεων'), tdn(money(sum(ded)))),
      h('tr', { class: 'net' }, td('ΚΑΘΑΡΑ ΠΛΗΡΩΤΕΑ'), tdn(money(net ? net.amount : sum(earn) - sum(ded)))))),
    con.length ? h('p', { class: 'ps-note' }, 'Εισφορές εργοδότη: ' + con.map((p) => p.item_descr + ' ' + money(p.amount)).join(' · ')) : null,
    e.entry_id ? h('p', { class: 'ps-note' }, 'Πληρώθηκε στον λογαριασμό του εργαζομένου (εγγραφή ' + e.entry_id + ').') : null);
}

// print: all the payslips of the run, or one (its card)
function printSlips(card) {
  document.body.classList.toggle('print-one', !!card);
  if (card) card.classList.add('only');
  const done = () => {
    document.body.classList.remove('print-one');
    if (card) card.classList.remove('only');
    window.removeEventListener('afterprint', done);
  };
  window.addEventListener('afterprint', done);
  window.print();
}

// ---------------------------------------------------------------------------------------------
// the calculator: a gross to its net, or a net to its gross (ΕΦΚΑ, tax by the scale of the year)
async function calc() {
  const y = new Date().getFullYear();
  const out = h('div', { class: 'calc-res' }, h('p', { class: 'muted' }, 'Συμπλήρωσε τα στοιχεία και πάτα «Υπολογισμός».'));
  const branch = sel('branch', { ika: 'ΙΚΑ (κοινών επιχειρήσεων, παροχής υπηρεσιών)', other: 'ΑΛΛΟ' }, 'ika');
  const rateIn = numInput('rate', null, { placeholder: 'π.χ. 16,37' });
  const rateBox = h('div', { class: 'hidden' }, field('Ποσοστό εισφορών εργαζομένου (%)', rateIn));
  branch.addEventListener('change', () => {
    const other = branch.value === 'other';
    rateBox.classList.toggle('hidden', !other);
    rateIn.required = other;
    if (other) rateIn.focus();
  });
  const radio = (name, value, text, on) => h('label', { class: 'pick' }, h('input', { type: 'radio', name, value, checked: on }), h('span', null, text));
  const f = h('form', { class: 'calc' },
    field('Έτος', sel('year', Object.fromEntries([y - 1, y, y + 1].map((x) => [x, x])), y)),
    h('div', { class: 'picks' }, radio('from', 'gross', 'Από τα μικτά', true), radio('from', 'net', 'Από τα καθαρά', false)),
    field('Ποσό του μήνα', numInput('amount', null, { required: true, placeholder: '1.200,00' })),
    field('Κλάδος ασφάλισης', branch),
    rateBox,
    field('Περίοδοι απασχόλησης', sel('periods', { 14: '14 (με δώρα και επίδομα αδείας)', 12: '12' }, 14)),
    field('Αριθμός παιδιών', sel('children', Object.fromEntries([...Array(11).keys()].map((x) => [x, x])), 0)),
    field('Ηλικία', sel('age', { 25: 'Έως 25 ετών', 30: 'Από 26 έως 30 ετών', '': 'Από 31 ετών και άνω' }, '')),
    h('button', { type: 'submit', class: 'primary' }, 'Υπολογισμός'));
  f.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const v = values(f);
    const from = f.querySelector('input[name=from]:checked').value;
    const raw = String(f.amount.value).trim();
    const amount = raw.includes(',') ? raw.replace(/\./g, '').replace(',', '.') : raw;
    const qs = new URLSearchParams({ year: v.year, amount, from, periods: v.periods, children: v.children, age: v.age || '',
      rate: branch.value === 'other' ? String(rateIn.value).trim().replace(',', '.') : '' });
    try {
      const r = await py('calc?' + qs);
      const row = (k, val, cls) => h('tr', { class: cls }, td(k), tdn(money(val)));
      out.replaceChildren(h('h3', null, 'Αποτέλεσμα ' + r.year),
        h('table', { class: 'calc-out' }, h('tbody', null,
          row('Μικτές αποδοχές', r.gross),
          row('Ασφαλιστικές εισφορές' + (r.rate != null ? ' (' + num(r.rate, 4) + '%)' : ' (ΕΦΚΑ εργαζομένου)'), r.efka),
          row('Φόρος (ΦΜΥ)', r.tax),
          row('Εισφορά αλληλεγγύης', r.solidarity),
          row('Καθαρές αποδοχές', r.net, 'tot'))),
        h('p', { class: 'muted' }, 'Ο φόρος: το φορολογητέο του μήνα × ' + r.periods + ', ο φόρος του έτους με την κλίμακα και τη μείωση για '
          + r.children + ' παιδιά' + (r.age ? ', με τον συντελεστή των νέων' : '') + ', / ' + r.periods
          + '. Οι εισφορές έως το πλαφόν (EFKA_CEIL). Οι παράμετροι του έτους: Μοντέλα → Γενικές παράμετροι. Ενδεικτικό.'));
    } catch (e) { toast(e.message, true); }
  });
  return h('div', null, h('div', { class: 'card' }, h('h2', null, 'Υπολογισμός καθαρού ή μικτού μισθού'),
    h('p', { class: 'muted' }, 'Ο καθαρός μισθός από τον μικτό ή αντίστροφα: εισφορές, φόρος, εισφορά αλληλεγγύης, με τις παραμέτρους της μισθοδοσίας.'),
    h('div', { class: 'calc-grid' }, f, out)));
}

// ---------------------------------------------------------------------------------------------
// the check (PY_CHECK): none, all is right
// ---------------------------------------------------------------------------------------------
// the calculator by a type: its payslip with the formulas of the type (as a payroll of it, of an employee that is
// not: nothing saved), from the gross or the net; with a bonus, with back pay (new and old salary: less than
// before, back deductions)
const SIM_KEY = [200, 310, 400, 910];
async function sim() {
  const y = new Date().getFullYear();
  const types = await py('types');
  const out = h('div', { class: 'calc-res', id: 'sim-out' }, h('p', { class: 'muted' }, 'Διάλεξε τύπο, συμπλήρωσε και πάτα «Υπολογισμός».'));
  const typeSel = sel('type', Object.fromEntries(types.map((t) => [t.code, t.code + ' · ' + t.descr])), 1);
  const radio = (name, value, text, on) => h('label', { class: 'pick' }, h('input', { type: 'radio', name, value, checked: on }), h('span', null, text));
  const amountLabel = h('span', null, 'Μισθός μήνα');
  const salaryBox = h('div', { class: 'hidden' }, field('Μισθός μήνα (μικτός: ο φόρος του πάνω στο ετήσιο εισόδημα)', numInput('salary', null, { placeholder: '1.200,00' })));
  const inputsBox = h('div', { class: 'sim-inputs' });
  const bonusOn = h('input', { type: 'checkbox', name: 'bonus_on' });
  const bonusBox = h('div', { class: 'hidden sim-sub' }, field('Ποσό bonus', numInput('bonus', null, { placeholder: '500,00' })));
  const extraOn = h('input', { type: 'checkbox', name: 'extra_on' });
  const extraBox = h('div', { class: 'hidden sim-sub' }, field('Ποσό έκτακτων παροχών (φόρος με την κλίμακα, πάνω στο ετήσιο)', numInput('extra', null, { placeholder: '1.000,00' })));
  extraOn.addEventListener('change', () => extraBox.classList.toggle('hidden', !extraOn.checked));
  const retroOn = h('input', { type: 'checkbox', name: 'retro_on' });
  const retroBox = h('div', { class: 'hidden sim-sub' },
    field('Νέος μισθός (κενό: ο μισθός πάνω)', numInput('retro_new', null)),
    field('Παλιός μισθός (που πληρώθηκε)', numInput('retro_old', null)),
    field('Μήνες αναδρομικών', numInput('retro_months', null, { placeholder: '6' })),
    field('Μισθοί δώρων/επιδόματος αδείας της περιόδου (π.χ. 0,5)', numInput('retro_gifts', null, { placeholder: '0' })));
  bonusOn.addEventListener('change', () => bonusBox.classList.toggle('hidden', !bonusOn.checked));
  retroOn.addEventListener('change', () => retroBox.classList.toggle('hidden', !retroOn.checked));
  // the inputs of the type: what its formulas read (IN('X'), C('X'))
  const showInputs = () => {
    const t = types.find((x) => String(x.code) === typeSel.value) || { items: [] };
    const text = t.items.map((i) => i.formula || '').join(' ').toUpperCase();
    const byAmount = /IN\('AMOUNT'/.test(text);
    amountLabel.textContent = byAmount ? 'Ποσό (' + t.descr + ')' : 'Μισθός μήνα';
    salaryBox.classList.toggle('hidden', !byAmount);
    const ins = [...new Set([...text.matchAll(/(^|[^A-Z0-9_])IN\('([A-Z][A-Z0-9_]*)'/g)].map((m) => m[2]))].filter((n) => !(byAmount && n === 'AMOUNT'));
    if (/(^|[^A-Z0-9_])OWED_BACK([^A-Z0-9_]|$)/.test(text)) ins.push('OWED_BACK');
    const cs = {};
    for (const m of text.matchAll(/(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]*)'(\s*,\s*([0-9.]+))?\)/g)) cs[m[2]] = m[4] ?? cs[m[2]] ?? '';
    const n = ins.length + Object.keys(cs).length;
    inputsBox.replaceChildren(!n ? h('p', { class: 'muted' }, 'Ο τύπος δεν θέλει άλλα δεδομένα.') : h('details', null,
      h('summary', null, 'Δεδομένα του μήνα του τύπου (' + n + ': υπερωρίες, ασθένεια, άδειες…)'),
      ...ins.map((n) => field(INPUTS[n] || n, numInput('in_' + n, null, { 'data-in': n }))),
      ...Object.entries(cs).map(([n, d]) => field('Σύμβαση: ' + n + (d !== '' ? ' (κενό: ' + d + ')' : ''), numInput('c_' + n, null, { 'data-c': n, placeholder: d })))));
  };
  typeSel.addEventListener('change', showInputs);
  const f = h('form', { class: 'calc', id: 'sim-form' },
    field('Τύπος μισθοδοσίας', typeSel),
    h('div', { class: 'row2' }, field('Έτος', sel('year', Object.fromEntries([y - 1, y, y + 1].map((x) => [x, x])), y)),
      field('Μήνας', sel('month', Object.fromEntries(MONTHS.map((m, i) => [i + 1, m])), new Date().getMonth() + 1))),
    h('div', { class: 'picks' }, radio('from', 'gross', 'Δίνω μικτά', true), radio('from', 'net', 'Δίνω καθαρά', false)),
    h('label', null, amountLabel, numInput('amount', null, { placeholder: '1.200,00' })),
    salaryBox,
    h('div', { class: 'row2' }, field('Ώρες εβδομάδας', numInput('hours', 40)), field('Παιδιά', sel('children', Object.fromEntries([...Array(11).keys()].map((x) => [x, x])), 0)),
      field('Έτη υπηρεσίας', numInput('years', 5))),
    inputsBox,
    h('label', { class: 'pick' }, bonusOn, h('span', null, '+ Bonus (φόρος 25%)')), bonusBox,
    h('label', { class: 'pick' }, extraOn, h('span', null, '+ Έκτακτες παροχές')), extraBox,
    h('label', { class: 'pick' }, retroOn, h('span', null, '+ Αναδρομικά (νέος και παλιός μισθός)')), retroBox,
    h('button', { type: 'submit', class: 'primary' }, 'Υπολογισμός'));
  showInputs();
  const amt = (v) => { const r = String(v || '').trim(); return r.includes(',') ? r.replace(/\./g, '').replace(',', '.') : r; };
  f.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const from = f.querySelector('input[name=from]:checked').value;
    const inputs = [...f.querySelectorAll('[data-in]')].filter((e) => e.value.trim()).map((e) => e.dataset.in + '=' + amt(e.value))
      .concat([...f.querySelectorAll('[data-c]')].filter((e) => e.value.trim()).map((e) => 'C.' + e.dataset.c + '=' + amt(e.value)));
    const q = { type: typeSel.value, year: f.year.value, month: f.month.value, from, amount: amt(f.amount.value),
      salary: amt(f.salary.value), hours: amt(f.hours.value), children: f.children.value, years: amt(f.years.value), inputs: inputs.join(';') };
    if (bonusOn.checked) q.bonus = amt(f.bonus.value);
    if (extraOn.checked) q.extra = amt(f.extra.value);
    if (retroOn.checked) Object.assign(q, { retro_new: amt(f.retro_new.value), retro_old: amt(f.retro_old.value),
      retro_months: amt(f.retro_months.value), retro_gifts: amt(f.retro_gifts.value) });
    for (const k of Object.keys(q)) if (q[k] === '' || q[k] == null) delete q[k];
    try {
      showSim(out, await py('simulate?' + new URLSearchParams(q)));
    } catch (e) { toast(e.message, true); }
  });
  return h('div', null, h('div', { class: 'card' }, h('h2', null, 'Υπολογιστής ανά τύπο μισθοδοσίας'),
    h('p', { class: 'muted' }, 'Τα ποσά ενός τύπου (τακτική, δώρα, επίδομα αδείας, bonus, αποζημιώσεις, αναδρομικά…) με τις φόρμουλές του, '
      + 'από τα μικτά ή από τα καθαρά. Τίποτα δεν σώζεται.'),
    h('div', { class: 'calc-grid sim-grid' }, f, out)));
}

function showSim(out, r) {
  const parts = r.parts;
  const codes = [];
  const descr = {};
  for (const p of parts) for (const i of p.payslip) {
    if (!(i.item_code in descr)) { codes.push(i.item_code); descr[i.item_code] = i; }
  }
  // the order of a payslip: earnings, gross, deductions, contributions, taxable, net and cost, the rest
  const rank = (c) => { const k = descr[c].kind;
    return k === 'E' ? 0 : c === 200 || c === 210 ? 1 : k === 'D' ? 2 : k === 'C' ? 3 : c === 350 ? 4
      : c === 910 || parts.some((p) => p.net_item === c) ? 5 : 6; };
  codes.sort((a, b) => rank(a) - rank(b) || a - b);
  const amountOf = (p, c) => (p.payslip.find((i) => i.item_code === c) || {}).amount;
  const nets = parts.map((p) => amountOf(p, p.net_item) || 0);
  const all = h('input', { type: 'checkbox' });
  const many = parts.length > 1;
  // (with three parts and more, no room for the kind: the bold rows say it)
  const kinds = parts.length < 3;
  const sum = (c) => parts.reduce((a, p) => a + (amountOf(p, c) || 0), 0);
  const body = h('tbody');
  const fill = () => body.replaceChildren(...codes.filter((c) => all.checked || SIM_KEY.includes(c) || parts.some((p) => c === p.net_item)
      || parts.some((p) => Number(amountOf(p, c) || 0) !== 0 && descr[c].kind !== 'I'))
    .map((c) => h('tr', { class: SIM_KEY.includes(c) || parts.some((p) => c === p.net_item) ? 'key' : null },
      td(c + ' ' + descr[c].descr), kinds ? td(KIND[descr[c].kind] || descr[c].kind, 'muted') : null,
      parts.map((p) => tdn(amountOf(p, c) == null ? '' : money(amountOf(p, c)))), many ? tdn(money(sum(c))) : null)));
  all.addEventListener('change', fill);
  fill();
  const chip = (k, v) => h('div', { class: 'sim-chip' }, h('span', null, k), h('b', null, money(v) + ' €'));
  // (a net below 0 is not paid: the regular keeps it, 260)
  const net = nets.reduce((a, b) => a + Math.max(0, b), 0);
  const notes = [];
  if (r.from === 'net' && !r.by_amount) notes.push('Ο μικτός μισθός που δίνει τα καθαρά (τύπος ' + r.regular_type + '): ' + money(r.salary) + ' €.');
  for (const p of parts) {
    if (p.key === 'bonus' || p.key === 'extra' || (p.key === 'main' && r.by_amount)) notes.push(p.title + ': μικτό ' + money(amountOf(p, 200)) + ' € (' + p.type_descr + ').');
    if (p.key === 'retro') {
      notes.push('Αναδρομικά: μικτός μισθός νέος ' + money(p.new_salary) + ' €, παλιός ' + money(p.old_salary) + ' € (διαφορά '
        + money(p.new_salary - p.old_salary) + ' € × ' + num(amountOf(p, 705)) + ' μισθοί). Φόρος παρακράτησης του τύπου· ο τελικός στο έτος που αφορούν.');
    }
    if ((amountOf(p, p.net_item) || 0) < 0) notes.push(p.title + ': αρνητικό καθαρό, αναδρομικές κρατήσεις (ο εργαζόμενος επιστρέφει '
      + money(-amountOf(p, p.net_item)) + ' €· οι εισφορές και ο φόρος του γυρίζουν πίσω). Δεν πληρώνεται: το κρατά η τακτική μισθοδοσία '
      + '(260 Συμψηφισμός αναδρομικών) έως τα καθαρά της, το υπόλοιπο τον επόμενο μήνα.');
    if (p.owed_back != null) notes.push(p.title + ': κρατούνται ' + money(amountOf(p, 260)) + ' € από ' + money(p.owed_back)
      + ' € αναδρομικών κρατήσεων' + (amountOf(p, 260) < p.owed_back ? ' (μένουν ' + money(p.owed_back - amountOf(p, 260)) + ' € για τον επόμενο μήνα).' : '.'));
  }
  out.replaceChildren(h('h3', null, 'Αποτέλεσμα ' + String(r.month).padStart(2, '0') + '/' + r.year),
    h('div', { class: 'sim-chips' }, chip('Μικτά', sum(200)), chip('Κρατήσεις', sum(310) + sum(400) + sum(260)), chip('Καθαρά', net), chip('Κόστος εργοδότη', sum(910))),
    h('div', { class: 'table-wrap' }, h('table', { class: 'sim-out' },
      h('thead', null, h('tr', null, h('th', null, 'Στοιχείο'), kinds ? h('th', null, 'Είδος') : null, parts.map((p) => h('th', { class: 'num' }, p.title)),
        many ? h('th', { class: 'num' }, 'Σύνολο') : null)),
      body,
      h('tfoot', null, h('tr', { class: 'tot' }, td('Καθαρά πληρωτέα'), kinds ? td('') : null, nets.map((n) => tdn(money(n))), many ? tdn(money(net)) : null)))),
    h('label', { class: 'pick' }, all, h('span', null, 'Όλα τα στοιχεία (και τα μηδενικά, τα πληροφοριακά)')),
    ...notes.map((n) => h('p', { class: 'muted' }, n)),
    h('p', { class: 'muted' }, 'Με τις φόρμουλες και τις παραμέτρους του έτους (Μοντέλα και φόρμουλες). Ενδεικτικό.'));
}

async function check() {
  const rows = await py('check');
  return h('div', { class: 'card' }, h('h2', null, 'Έλεγχος μισθοδοσίας'),
    rows.length ? h('p', { class: 'bad' }, rows.length + ' διαφορές') : h('p', { class: 'ok' }, '✓ Όλα συμφωνούν'),
    table(['Έλεγχος', 'Αναφορά', 'Τι'], rows.map((c) => h('tr', null, td(c.what), td(c.ref, 'mono'), td(c.detail)))));
}

// ---------------------------------------------------------------------------------------------
// the models: a whole payroll as data (its types and their formulas, its parameters, tables, scales)
function tabs(names, show) {
  const bar = h('div', { class: 'tabs' });
  const body = h('div');
  const go = async (k) => {
    for (const b of bar.children) b.classList.toggle('on', b.dataset.k === k);
    body.replaceChildren(h('p', { class: 'muted' }, 'Φόρτωση…'));
    try { body.replaceChildren(await show(k)); } catch (e) { body.replaceChildren(h('p', { class: 'error' }, e.message)); }
  };
  for (const [k, v] of Object.entries(names)) bar.append(h('button', { 'data-k': k, onclick: () => go(k) }, v));
  go(Object.keys(names)[0]);
  return h('div', null, bar, body);
}

// a file to save (the export of a model)
function download(name, text) {
  const a = h('a', { href: URL.createObjectURL(new Blob([text], { type: 'application/json' })), download: name });
  document.body.append(a);
  a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
}

async function models() {
  const L = await lists();
  const box = h('div');
  box.append(h('div', { class: 'card' }, h('h2', null, 'Μοντέλα μισθοδοσίας'),
    h('p', { class: 'muted' }, 'Ένα μοντέλο είναι μια ολόκληρη μισθοδοσία ως δεδομένα: οι τύποι της με τις φόρμουλές τους, οι παράμετροι, οι πίνακες και οι κλίμακές της. Ο ιδιωτικός τομέας, το Δημόσιο, μια εταιρεία με τη δική της ΣΣΕ.'),
    table(['Κωδ.', 'Περιγραφή', '#Τύποι', '#Εργοδότες'],
      L.models.map((m) => h('tr', { class: 'click', onclick: () => { location.hash = '#/model/' + m.code; } },
        tdn(m.code), td(m.descr), tdn(m.types), tdn(m.employers))))));
  if (!can('MANAGER')) return box;
  box.append(h('div', { class: 'card' }, h('h3', null, 'Νέο μοντέλο (κενό)'),
    form([field('Κωδικός', numInput('code', null, { required: true })),
      field('Περιγραφή', h('input', { name: 'descr', required: true }))],
    async (f) => { const v = values(f); await py('models', v); toast('Το μοντέλο ' + v.code + ' δημιουργήθηκε'); location.hash = '#/model/' + v.code; },
    'Δημιουργία')));
  box.append(h('div', { class: 'card' }, h('h3', null, 'Αντιγραφή μοντέλου'),
    h('p', { class: 'muted' }, 'Όλο το μοντέλο σε ένα νέο: παράμετροι, πίνακες, κλίμακες, τύποι με όλες τις φόρμουλές τους. Οι κωδικοί των τύπων + μετατόπιση (π.χ. 20: οι 1–6 γίνονται 21–26). Μετά αλλάζεις μόνο τις διαφορές.'),
    form([field('Από το μοντέλο', sel('from', L.modelOpts, 1)),
      field('Νέος κωδικός', numInput('code', null, { required: true })),
      field('Περιγραφή', h('input', { name: 'descr', required: true })),
      field('Μετατόπιση τύπων', numInput('type_offset', null, { required: true }))],
    async (f) => {
      const v = values(f);
      await py('models/' + v.from + '/copy', { code: v.code, descr: v.descr, type_offset: v.type_offset });
      toast('Αντιγράφηκε στο ' + v.code);
      location.hash = '#/model/' + v.code;
    }, 'Αντιγραφή')));
  const file = h('input', { type: 'file', accept: '.json,application/json' });
  box.append(h('div', { class: 'card' }, h('h3', null, 'Εισαγωγή μοντέλου (JSON)'),
    h('p', { class: 'muted' }, 'Ένα αρχείο από «Εξαγωγή» (και άλλης βάσης). Γίνεται νέο μοντέλο, όλο ή τίποτα. Τα στοιχεία που λείπουν προστίθενται.'),
    form([field('Αρχείο', file),
      field('Ως κωδικός (κενό: ο δικός του)', numInput('as_code', null)),
      field('Περιγραφή (κενό: η δική του)', h('input', { name: 'as_descr' })),
      field('Μετατόπιση τύπων', numInput('type_offset', 0))],
    async (f) => {
      if (!file.files.length) throw new Error('Διάλεξε το αρχείο');
      let j;
      try { j = JSON.parse(await file.files[0].text()); } catch (e) { throw new Error('Δεν είναι JSON'); }
      const v = values(f);
      for (const k of ['as_code', 'as_descr', 'type_offset']) if (v[k] != null) j[k] = v[k];
      const r = await py('models/import', j);
      toast('Εισήχθη το μοντέλο ' + r.model.code);
      location.hash = '#/model/' + r.model.code;
    }, 'Εισαγωγή')));
  return box;
}

async function model(code) {
  const L = await lists();
  const m = L.models.find((x) => String(x.code) === String(code));
  if (!m) throw new Error('Δεν υπάρχει μοντέλο ' + code);
  const mgr = can('MANAGER');
  const head = h('div', { class: 'card' }, h('h2', null, 'Μοντέλο ' + m.code + ' · ' + m.descr),
    h('div', { class: 'actions' }, h('button', { onclick: async () => {
      try { download('model-' + m.code + '.json', JSON.stringify(await py('models/' + m.code + '/export'), null, 2)); }
      catch (e) { toast(e.message, true); }
    } }, '⬇ Εξαγωγή (JSON)')));
  const body = tabs({ types: 'Τύποι μισθοδοσίας', params: 'Παράμετροι', lookups: 'Πίνακες τιμών', scales: 'Κλίμακες' },
    (k) => ({ types: modelTypes, params: modelParams, lookups: modelLookups, scales: modelScales })[k](m, L, mgr));
  return h('div', null, head, h('div', { class: 'card' }, body));
}

async function modelTypes(m, L, mgr) {
  const types = L.types.filter((t) => String(t.model_code) === String(m.code));
  const box = h('div', null, h('p', { class: 'muted' }, 'Κάθε τύπος (τακτική, υπερωρίες, bonus, δώρα ...) έχει τη δική του φόρμουλα για κάθε στοιχείο. Πάτα έναν για τις φόρμουλές του.'),
    table(['Κωδ.', 'Τύπος', '#Στοιχεία', 'Καθαρά (στοιχείο)'],
      types.map((t) => h('tr', { class: 'click', onclick: () => { location.hash = '#/type/' + t.code; } },
        tdn(t.code), td(t.descr), tdn(new Set(t.items.map((i) => i.code)).size), td(t.net_item)))));
  if (mgr) {
    box.append(h('h3', null, 'Νέος τύπος'), form([
      field('Κωδικός (1–99)', numInput('code', null, { required: true })),
      field('Περιγραφή', h('input', { name: 'descr', required: true })),
      field('Στοιχείο καθαρών', numInput('net_item', 900))],
    async (f) => { const v = values(f); v.model = m.code; await py('types', v); toast('Ο τύπος ' + v.code + ' δημιουργήθηκε'); location.hash = '#/type/' + v.code; },
    'Δημιουργία'));
  }
  return box;
}

async function modelParams(m, L, mgr) {
  const rows = await py('models/' + m.code + '/params');
  const box = h('div', null, h('p', { class: 'muted' }, 'Οι δικές του τιμές: υπερισχύουν των γενικών με το ίδιο όνομα. Στις φόρμουλες: P(\'ΟΝΟΜΑ\'). Ανά έτος (ισχύει η τελευταία έως το έτος της μισθοδοσίας).'),
    table(['Όνομα', '#Έτος', '#Τιμή', 'Περιγραφή', 'Πηγή'], rows.map((r) => h('tr', null, td(r.name, 'mono'), tdn(r.year),
      tdn(num(r.value, 6)), td(r.descr), td(r.source, 'muted')))));
  if (mgr) {
    box.append(h('h3', null, 'Τιμή παραμέτρου'), form([
      field('Όνομα', h('input', { name: 'name', required: true, placeholder: 'π.χ. EFKA_ERG' })),
      field('Έτος', numInput('year', new Date().getFullYear(), { required: true })),
      field('Τιμή', numInput('value', null, { required: true })),
      field('Περιγραφή', h('input', { name: 'descr' })), field('Πηγή', h('input', { name: 'source' }))],
    async (f) => { await py('models/' + m.code + '/params', values(f)); toast('Αποθηκεύτηκε'); route(); }));
  }
  return box;
}

async function modelLookups(m, L, mgr) {
  const rows = await py('models/' + m.code + '/lookups');
  const box = h('div', null, h('p', { class: 'muted' }, 'Μια τιμή ανά ένα ή δύο κλειδιά (αριθμοί) και έτος: π.χ. βασικός μισθός ανά κατηγορία και ΜΚ. Στις φόρμουλες: T(\'ΟΝΟΜΑ\', κλειδί1, κλειδί2), π.χ. T(\'BASIKOS\', C(\'KAT\'), C(\'MK\')).'),
    table(['Πίνακας', '#Έτος', '#Κλειδί 1', '#Κλειδί 2', '#Τιμή', 'Περιγραφή'], rows.map((r) => h('tr', null,
      td(r.name, 'mono'), tdn(r.year), tdn(num(r.key1, 4)), tdn(num(r.key2, 4)), tdn(num(r.value, 6)), td(r.descr)))));
  if (mgr) {
    box.append(h('h3', null, 'Τιμή πίνακα'), h('p', { class: 'muted' }, 'Τιμή κενή: η γραμμή αφαιρείται.'), form([
      field('Πίνακας', h('input', { name: 'name', required: true, placeholder: 'π.χ. BASIKOS' })),
      field('Έτος', numInput('year', new Date().getFullYear(), { required: true })),
      field('Κλειδί 1', numInput('key1', null, { required: true })), field('Κλειδί 2', numInput('key2', 0)),
      field('Τιμή', numInput('value', null)), field('Περιγραφή', h('input', { name: 'descr' }))],
    async (f) => { await py('models/' + m.code + '/lookups', values(f)); toast('Αποθηκεύτηκε'); route(); }));
  }
  return box;
}

async function modelScales(m, L, mgr) {
  const rows = await py('models/' + m.code + '/scales');
  const box = h('div', null, h('p', { class: 'muted' }, 'Κλιμάκια: από ένα ποσό έως το επόμενο, με τον συντελεστή τους. SCALE(\'ΟΝΟΜΑ\', x[, κλειδί]): κάθε κλιμάκιο ο συντελεστής του στο κομμάτι του x (φόρος, εισφορά). BAND(\'ΟΝΟΜΑ\', x[, κλειδί]): ο συντελεστής του κλιμακίου όπου πέφτει το x. Κλειδί (π.χ. παιδιά): το τελευταίο έως την τιμή.'),
    table(['Κλίμακα', '#Έτος', '#Κλειδί', '#Από', '#Συντελεστής', 'Περιγραφή'], rows.map((r) => h('tr', null,
      td(r.name, 'mono'), tdn(r.year), tdn(num(r.key, 4)), tdn(money(r.band_from)), tdn(num(r.rate, 6)), td(r.descr)))));
  if (mgr) {
    box.append(h('h3', null, 'Κλιμάκιο'), h('p', { class: 'muted' }, 'Συντελεστής κενός: το κλιμάκιο αφαιρείται.'), form([
      field('Κλίμακα', h('input', { name: 'name', required: true, placeholder: 'π.χ. SOL' })),
      field('Έτος', numInput('year', new Date().getFullYear(), { required: true })),
      field('Κλειδί', numInput('key', 0)), field('Από ποσό', numInput('band_from', null, { required: true })),
      field('Συντελεστής', numInput('rate', null)), field('Περιγραφή', h('input', { name: 'descr' }))],
    async (f) => { await py('models/' + m.code + '/scales', values(f)); toast('Αποθηκεύτηκε'); route(); }));
  }
  return box;
}

// ---------------------------------------------------------------------------------------------
// a type: its formulas by their day; one written, tried on an employee in a month (nothing kept), saved
const HELP = [
  ['[100]', 'το ποσό του στοιχείου 100 του ίδιου τύπου'],
  ['SALARY, HOURS_WEEK, CHILDREN', 'της σύμβασης και του εργαζομένου'],
  ["C('MK'), C('MK', 1)", 'τιμή της σύμβασης (λείπει: λάθος, ή ο αριθμός)'],
  ["P('EFKA_ERG')", 'παράμετρος του έτους (του μοντέλου, αλλιώς γενική)'],
  ["IN('HOURS'), IN('RATIO', 1)", 'είσοδος του μήνα (λείπει: 0, ή ο αριθμός)'],
  ["IN_WY('SICK_D')", 'η είσοδος στις προηγούμενες μισθοδοσίες του εργασιακού έτους'],
  ["IN_12M('MAT_D')", 'η είσοδος στις μισθοδοσίες των 12 προηγούμενων μηνών'],
  ['SERVICE_DAYS, SERVICE_YEARS', 'ημέρες, συμπληρωμένα έτη υπηρεσίας στο τέλος του μήνα ή της σύμβασης'],
  ['SERVICE_CY, CY_MONTHS', 'ημερολογιακό έτος υπηρεσίας (1, 2, …), μήνες υπηρεσίας μέσα στο έτος'],
  ["IN_Y('LEAVE_D'), IN_Y('LEAVE_D', 3)", 'η είσοδος στις προηγούμενες μισθοδοσίες του ημερολογιακού έτους (έως τον μήνα)'],
  ['LAST_Y(615)', 'το στοιχείο στην τελευταία μισθοδοσία του ίδιου τύπου του προηγούμενου έτους'],
  ['MONTH', 'ο μήνας της μισθοδοσίας'],
  ["T('BASIKOS', k1, k2)", 'τιμή πίνακα του μοντέλου'],
  ["SCALE('X', x[, k]), BAND('X', x[, k])", 'κλίμακα του μοντέλου: κατά κλιμάκιο, ή ο συντελεστής του κλιμακίου του x'],
  ['FMY(x), FMY_AVG(x)', 'ο φόρος της κλίμακας σε ετήσιο ποσό, ο μέσος συντελεστής'],
  ['WORKED_HOURS, NIGHT_HOURS, SUNDAY_HOURS, OVT_HOURS_YEAR', 'ώρες του μήνα (PY_TIME), υπερωρίες του έτους πριν'],
  ['OWED_BACK', 'όσα χρωστά από πριν: αρνητικά καθαρά (αναδρομικές κρατήσεις) μείον όσα κρατήθηκαν (260)'],
  ['+ - * / ( ), ROUND LEAST GREATEST ABS TRUNC NVL, CASE WHEN ... THEN ... ELSE ... END', '']];

async function type(code) {
  const [L, allItems, emps] = await Promise.all([lists(), py('items'), py('employees')]);
  const t = L.types.find((x) => String(x.code) === String(code));
  if (!t) throw new Error('Δεν υπάρχει τύπος ' + code);
  const mgr = can('MANAGER');
  const box = h('div');
  // its formulas, each day of them
  const days = [...new Set(t.items.map((i) => i.valid_from))].sort();
  const fill = (i) => {
    ed.item.value = i.code;
    ed.day.value = i.valid_from === '2000-01-01' ? '' : i.valid_from;
    ed.formula.value = i.formula || '';
    ed.formula.focus();
  };
  box.append(h('div', { class: 'card' }, h('h2', null, 'Τύπος ' + t.code + ' · ' + t.descr),
    h('p', { class: 'muted' }, 'Μοντέλο ' + t.model_code + ' · ' + L.modelOf(t.model_code) + '. Κάθε μήνας υπολογίζεται με τις φόρμουλες που ίσχυαν την 1η του. Πάτα μια γραμμή για να την αλλάξεις.'),
    days.map((d) => h('div', null, h('h3', null, d === '2000-01-01' ? 'Από πάντα' : 'Από ' + date(d)),
      table(['#Σειρά', 'Στοιχείο', 'Είδος', 'Φόρμουλα'], t.items.filter((i) => i.valid_from === d).map((i) =>
        h('tr', { class: mgr ? 'click' : null, onclick: mgr ? () => fill(i) : null }, tdn(i.seq), td(i.code + ' ' + i.descr),
          td(KIND[i.kind] || i.kind), td(i.formula == null ? '(βγαίνει από τον τύπο)' : i.formula, 'mono'))), null, 'tight')))));
  if (!mgr) return box;

  // the editor: an item, a day (none: its last one), the formula; tried, saved
  const ed = {
    item: sel('item', Object.fromEntries(allItems.map((i) => [i.code, i.code + ' · ' + i.descr + ' (' + i.kind + ')']))),
    day: h('input', { type: 'date' }),
    formula: h('textarea', { rows: 3, class: 'mono', spellcheck: 'false' }),
    // (those of the model of the type: their own, else that of their employer)
    emp: sel('emp', Object.fromEntries(emps.filter((e) => String(e.model_code
      || (L.employers.find((x) => x.id === e.employer_id) || {}).model_code) === String(t.model_code))
      .map((e) => [e.id, e.name + ' (' + (L.employerOpts[e.employer_id] || e.employer_id) + ')']))),
    ym: h('input', { type: 'month', value: new Date().getFullYear() + '-' + String(new Date().getMonth() + 1).padStart(2, '0') }),
    inputs: h('input', { placeholder: 'π.χ. HOURS=10, AMOUNT=500' })
  };
  const out = h('div');
  const body = () => ({ formula: ed.formula.value.trim() || null, valid_from: ed.day.value || null });
  async function tryIt() {
    const [y, mo] = ed.ym.value.split('-').map(Number);
    const inputs = {};
    for (const p of ed.inputs.value.split(',').map((x) => x.trim()).filter(Boolean)) {
      const [k, v] = p.split('=').map((x) => x.trim());
      if (!k || v == null || isNaN(Number(v.replace(',', '.')))) throw new Error('Είσοδοι: ΟΝΟΜΑ=τιμή, χωρισμένα με κόμμα');
      inputs[k.toUpperCase()] = Number(v.replace(',', '.'));
    }
    const r = await py('types/' + t.code + '/items/' + ed.item.value + '/try',
      Object.assign(body(), { employee_id: Number(ed.emp.value), year: y, month: mo, inputs }));
    out.replaceChildren(h('h3', null, 'Δοκιμή: ' + (ed.emp.selectedOptions[0] || {}).textContent + ', ' + period(y, mo) + ' (δεν αποθηκεύτηκε τίποτα)'),
      table(['Στοιχείο', 'Είδος', '#Ποσό', 'Φόρμουλα'], r.payslip.map((p) => h('tr', { class: String(p.item_code) === String(ed.item.value) ? 'rowon' : (p.kind === 'I' ? 'muted' : null) },
        td(p.item_code + ' ' + p.item_descr), td(KIND[p.kind] || p.kind), tdn(money(p.amount)), td(p.formula, 'mono'))), null, 'tight'));
  }
  const btn = (text, cls, fn) => h('button', { type: 'button', class: cls, onclick: async (ev) => {
    ev.target.disabled = true;
    try { await fn(); } catch (e) { toast(e.message, true); } finally { ev.target.disabled = false; }
  } }, text);
  box.append(h('div', { class: 'card' }, h('h3', null, 'Φόρμουλα'),
    h('div', { class: 'row' }, field('Στοιχείο', ed.item), field('Ισχύει από (κενό: αλλάζει η τελευταία του)', ed.day)),
    field('Φόρμουλα (κενή: το στοιχείο βγαίνει από τον τύπο — από την ημέρα, ή εντελώς)', ed.formula),
    h('div', { class: 'row' }, field('Δοκιμή σε', ed.emp), field('Μήνας', ed.ym), field('Είσοδοι του μήνα', ed.inputs)),
    h('div', { class: 'actions' },
      btn('▶ Δοκιμή', null, tryIt),
      btn('Αποθήκευση', 'primary', async () => {
        const b = body();
        if (b.formula == null && !confirm(b.valid_from ? 'Το στοιχείο ' + ed.item.value + ' βγαίνει από τον τύπο από ' + date(b.valid_from) + ';'
          : 'Το στοιχείο ' + ed.item.value + ' βγαίνει εντελώς από τον τύπο (όλες οι φόρμουλές του);')) return;
        await py('types/' + t.code + '/items/' + ed.item.value, b);
        toast('Αποθηκεύτηκε: ο τύπος ελέγχθηκε');
        route();
      })),
    out,
    h('details', { class: 'src' }, h('summary', null, 'Τι μπορεί να γράφει μια φόρμουλα'),
      table(['Γράφεις', 'Σημαίνει'], HELP.map(([a, b]) => h('tr', null, td(a, 'mono'), td(b)))))));
  return box;
}

// ---------------------------------------------------------------------------------------------
// the items (a number, a description, a kind) and the parameters of all the models
const ROUNDING = { T: 'Αποκοπή', R: 'Στρογγυλοποίηση' };
// the rounding of an item: a select for a manager, else its name
function rounding(i) {
  if (!can('MANAGER')) return ROUNDING[i.rounding] || i.rounding;
  const s = sel('rounding', ROUNDING, i.rounding || 'T');
  s.addEventListener('change', async () => {
    try { await py('items/' + i.code + '/rounding', { rounding: s.value }); toast(i.code + ': ' + ROUNDING[s.value]); }
    catch (e) { s.value = i.rounding; throw e; }
    i.rounding = s.value;
  });
  return s;
}

async function items() {
  const rows = await py('items');
  const box = h('div');
  box.append(h('div', { class: 'card' }, h('h2', null, 'Στοιχεία'),
    h('p', { class: 'muted' }, 'Ο κατάλογος των στοιχείων όλων των μοντέλων: αποδοχές (E), κρατήσεις (D), εισφορές εργοδότη (C), πληροφοριακά (I). Καθαρά = αποδοχές − κρατήσεις.'),
    h('p', { class: 'muted' }, 'Στρογγυλοποίηση: πώς πάει στο λεπτό το ποσό του στοιχείου και κάθε ROUND των φορμουλών του. Αποκοπή (προεπιλογή, όπως τα λογιστήρια): 691,9264 → 691,92. Στρογγυλοποίηση: 691,9264 → 691,93.'),
    table(['#Κωδ.', 'Περιγραφή', 'Είδος', 'Στρογγυλοποίηση'], rows.map((i) => h('tr', null, tdn(i.code), td(i.descr), td(KIND[i.kind] || i.kind),
      h('td', null, rounding(i)))))));
  if (can('MANAGER')) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Νέο στοιχείο'), form([
      field('Κωδικός', numInput('code', null, { required: true })),
      field('Περιγραφή', h('input', { name: 'descr', required: true })),
      field('Είδος', sel('kind', KIND, 'E'))],
    async (f) => { await py('items', values(f)); toast('Το στοιχείο καταχωρίστηκε'); route(); }, 'Καταχώριση')));
  }
  return box;
}

async function params() {
  const year = new Date().getFullYear();
  const rows = await py('params?year=' + year);
  const box = h('div');
  box.append(h('div', { class: 'card' }, h('h2', null, 'Γενικές παράμετροι ' + year),
    h('p', { class: 'muted' }, 'Ισχύουν για όλα τα μοντέλα, εκτός αν ένα μοντέλο έχει δική του με το ίδιο όνομα. Ανά έτος: η τελευταία έως το έτος. Πηγή: από πού πάρθηκε (να επιβεβαιωθεί).'),
    table(['Όνομα', '#Έτος', '#Τιμή', 'Περιγραφή', 'Πηγή'], rows.map((r) => h('tr', null, td(r.name, 'mono'), tdn(r.year),
      tdn(num(r.value, 6)), td(r.descr), td(r.source, 'muted'))))));
  if (can('MANAGER')) {
    box.append(h('div', { class: 'card' }, h('h3', null, 'Τιμή παραμέτρου'),
      h('p', { class: 'muted' }, 'Νέο έτος: η ίδια παράμετρος με το νέο έτος (π.χ. οι εισφορές του 2027). Τα προηγούμενα έτη μένουν.'),
      form([
        field('Όνομα', h('input', { name: 'name', required: true })),
        field('Έτος', numInput('year', year, { required: true })),
        field('Τιμή', numInput('value', null, { required: true })),
        field('Περιγραφή', h('input', { name: 'descr' })), field('Πηγή', h('input', { name: 'source' }))],
      async (f) => { await py('params', values(f)); toast('Αποθηκεύτηκε'); route(); })));
  }
  return box;
}

start();
