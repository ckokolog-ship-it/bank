"""test_ledger.py -- the general ledger (db/GL_*.sql): installed and uninstalled, its chart of accounts (each code
its parent, as gl_core.parent_of), its REST and its pages; with BANK_DSN, in the database: an account under a
missing one refused, an entry that does not balance refused, posted its number, never changed again (whoever
tries it), reversed, a closed period refused, GL_CHECK empty."""
import datetime
import os
import re

import pytest

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, '..', 'db')
SRC = os.path.join(HERE, '..', 'api', 'src', 'main')


def read(name):
    return open(os.path.join(DB, name), encoding='utf-8').read()


def src(*path):
    return open(os.path.join(SRC, *path), encoding='utf-8').read()


def parent_of(code):
    """gl_core.parent_of: 5 > 54 > 54.03 > 54.03.00"""
    if len(code) == 1:
        return None
    if '.' not in code:
        return code[0]
    return code[:code.rindex('.')]


def level_of(code):
    return 1 if len(code) == 1 else 2 + code.count('.')


CODE = re.compile(r'^([0-9]|[0-9]{2}(\.[0-9]{1,6})*)$')


def base_accounts():
    return re.findall(r"^  a\('([0-9.]+)', '((?:[^']|'')+)'(?:, '([A-Z])')?\);", read('GL_BASE.sql'), re.M)


def test_the_parent_and_the_level():
    assert [parent_of(c) for c in ('5', '54', '54.03', '54.03.00')] == [None, '5', '54', '54.03']
    assert [level_of(c) for c in ('5', '54', '54.03', '54.03.00')] == [1, 2, 3, 4]
    for c in ('5', '54', '54.03', '54.03.00', '38.03.000001'):
        assert CODE.match(c), c
    for c in ('540', '5.4', '54.', '54..03', 'Α1', '54.0000000'):
        assert not CODE.match(c), c
    c = read('GL_CORE.sql')
    assert "'^([0-9]|[0-9]{2}(\\.[0-9]{1,6})*)$'" in c
    assert "'^([0-9]|[0-9]{2}(\\.[0-9]{1,6})*)$'" in read('GL_TABLES.sql')


def test_the_chart_of_the_base():
    """each code valid, once, after its parent; the groups 0-8; the accounts the payroll will need"""
    s = read('GL_BASE.sql')
    rows = base_accounts()
    codes = [r[0] for r in rows]
    assert len(codes) == len(set(codes)) > 100
    seen = set()
    for c in codes:
        assert CODE.match(c), c
        assert parent_of(c) is None or parent_of(c) in seen, c
        seen.add(c)
    assert {c for c in codes if len(c) == 1} == set('012345678')
    # (the whole chart: every account of the first degree of the ΕΓΛΣ)
    first = {c for c in codes if len(c) == 2}
    for c in ('10 11 12 13 14 15 16 18 20 21 22 23 24 25 26 28 30 31 32 33 34 35 36 38 40 41 42 43 44 45 50 51 52 53 '
              '54 55 56 60 61 62 63 64 65 66 68 70 71 72 73 74 75 76 78 80 81 82 83 84 85 86 88 89 01 02 03 04 05 '
              '06 07 08').split():
        assert c in first, c
    assert len(codes) > 280
    # (the parents first, by their level; none under an account with lines)
    assert 'for lv in 1 .. 6 loop' in s and 'and not exists (select 1 from gl_line where account_code = gl_core.parent_of(r(i).code))' in s
    for c in ('38.00.00', '38.03.00', '53.00.00', '54.03.00', '55.00.00', '55.00.01', '60.00.00', '60.03.00',
              '42.00.00', '86.99.00', '54.00.70', '54.00.29'):
        assert c in seen, c
    for j in ('GEN', 'BNK', 'PAY', 'SAL', 'PUR', 'OPN', 'CLS'):
        assert "'%s'" % j in s, j
    # (no name of a real bank)
    assert 'τράπεζα του lab' in s


def test_installed_and_uninstalled():
    i = read('INSTALL.sql')
    assert i.index('@PY_BASE.sql') < i.index('@GL_TABLES.sql') < i.index('@GL_CORE.sql') < i.index('@GL_REPORT.sql') \
        < i.index('@GL_BASE.sql') < i.index('@&auth_file')
    assert "where name in ('GL_CORE', 'GL_REPORT', 'GL_ENTRY_POSTED', 'GL_LINE_POSTED')" in i
    u = read('UNINSTALL.sql')
    for t in ('gl_line', 'gl_entry', 'gl_vat', 'gl_counter', 'gl_period', 'gl_journal', 'gl_account', 'gl_company'):
        assert 'drop table if exists %s purge;' % t in u, t
    # (before the payroll: its companies read its employers; the lines before their entries)
    assert u.index('gl_company purge') < u.index('drop package if exists py_core')
    assert u.index('gl_line purge') < u.index('gl_entry purge') < u.index('gl_company purge')
    # (the codes of the VAT: after the lines that read them, before the chart they read)
    assert u.index('gl_line purge') < u.index('gl_vat purge') < u.index('gl_account purge')
    for v in ('gl_check', 'gl_entry_v', 'gl_year_v'):
        assert 'drop view if exists %s;' % v in u
    assert u.index('drop package if exists gl_report;') < u.index('drop package if exists gl_core;')
    t = read('GL_TABLES.sql')
    assert 'create unique index if not exists gl_entry_no_ux on gl_entry (' in t and 'gl_entry_no_uk unique' not in t
    # a posted entry and its lines: never changed, whoever tries it
    assert 'before update or delete on gl_entry for each row\nwhen (old.status = \'P\')' in t
    assert 'before insert or update or delete on gl_line for each row' in t
    assert 'on delete cascade' not in t
    c = read('GL_CORE.sql')
    for f in ('function new_company(', 'procedure new_account(', 'procedure set_account(', 'procedure new_journal(',
              'procedure open_year(', 'procedure set_period(', 'function new_entry(', 'procedure set_entry(',
              'procedure add_line(', 'procedure post(', 'procedure remove_entry(', 'function reverse(',
              'function close_year(', 'function reopen_year(', 'function year_closed(', 'function rate2_of(',
              'procedure set_currency2(', 'function fx_balances(', 'function fx_differences(', 'procedure set_vat(',
              'function vat_rows(', 'function vat_settle(', 'function vat_settled('):
        assert c.count(f) == 2, f          # (in the spec and in the body)
    assert "raise_application_error(-20400 - p_no, 'GL-' || to_char(400 + p_no) || ': ' || p_text);" in c


def test_the_rest_of_the_ledger():
    j = src('java', 'bk', 'api', 'Ledger.java')
    a = src('java', 'bk', 'api', 'Api.java')
    h = src('java', 'bk', 'api', 'Http.java')
    assert 'case "ledger" -> {\n                return Ledger.route(c, u, get, p, q, in);' in a
    assert 'Pattern.compile("((?:BK-1|PY-3|GL-4)\\\\d\\\\d): ([^\\\\n]*)")' in h
    for call in ('gl_core.new_company', 'gl_core.new_account', 'gl_core.set_account', 'gl_core.new_journal',
                 'gl_core.open_year', 'gl_core.set_period', 'gl_core.new_entry', 'gl_core.set_entry',
                 'gl_core.add_line', 'gl_core.post', 'gl_core.remove_entry', 'gl_core.reverse', 'from gl_check',
                 'from gl_entry_v', 'case "card" -> {', 'case "daybook" -> {', 'gl_core.close_year',
                 'gl_core.reopen_year', 'from gl_year_v', 'gl_report.statement', 'gl_core.set_currency2',
                 'case "currencies" -> {', 'l.debit2, l.credit2', 'opening2', 'amount2, prior2',
                 'case "reports" -> {', "where name = 'REPORTS_URL'", 'case "rate" -> {', 'case "fx" -> {',
                 'gl_core.fx_differences', 'gl_core.fx_balances',
                 'gl_core.add_line(?, ?, ?, ?, ?, null, null, ?, ?, ?, ?, ?, ?, ?)', 'l.currency, l.amount_cur, l.rate',
                 'case "vat-codes" -> {', 'gl_core.set_vat', 'case "vat" -> {', 'gl_core.vat_rows', 'gl_core.vat_settle',
                 'gl_core.vat_settled', 'l.vat_code, l.vat_role', 'Http.text(line, "vat_code", false)',
                 'Http.text(in, "source", false)', 'gl_core.next_source(?, ?)', 'r.put("existing", true)',
                 "(source = ? or source like ? || '#%')"):
        assert call in j, call
    # what writes: MANAGER, each one
    assert j.count('need(u);') == 25


def test_the_pages_of_the_ledger():
    w = src('java', 'bk', 'api', 'Web.java')
    assert '"ledger.html", "text/html; charset=utf-8"' in w and '"ledger.js", "text/javascript; charset=utf-8"' in w
    assert 'path.startsWith("/ledger/") ? "ledger"' in w
    assert '&& !name.startsWith("ledger.")' in w
    html = src('resources', 'web', 'ledger.html')
    js = src('resources', 'web', 'ledger.js')
    assert '<link rel="stylesheet" href="/web/app.css">' in html and '<script src="ledger.js" defer></script>' in html
    assert '<script>' not in html and 'style=' not in html and 'style:' not in js
    assert "const gl = (path, body) => api('ledger/' + path, body);" in js
    for call in ("gl('companies'", "gl('accounts'", "gl('journals'", "gl('periods'", "gl('years'", "gl('entries?",
                 "'/reverse'", "'/remove'", "gl('trial?", "gl('card?", "gl('daybook?", "gl('check')",
                 "gl('statement?", "'/close'", "'/reopen'", "gl('years?company=", "gl('currencies')", 'rate2: r2',
                 "gl('reports')", "await reportBtn('GL_TRIAL'", "await reportBtn('GL_LEDGER'",
                 "await reportBtn('GL_DAYBOOK'", "await reportBtn('GL_BALANCE'", ".rdf&destype=cache&desformat=",
                 "gl('rate?", "gl('fx?", "gl('fx', {", 'x.amount_cur = amount(l.amount_cur)', 'fxText(',
                 "gl('vat-codes')", "gl('vat-codes', values(f))", "gl('vat?", "gl('vat/settle', {",
                 "await reportBtn('GL_VAT'", 'x.vat_code = l.vat_code', "['vat', 'ΦΠΑ']", "['vatcodes', 'Κωδικοί ΦΠΑ']"):
        assert call in js, call
    assert 'href="/ledger/"' in src('resources', 'web', 'index.html')


def test_the_closing_of_a_year():
    """its accounts in the chart, postable; its steps in their order; the statement without what it says"""
    codes = {r[0] for r in base_accounts()}
    for a in ('80.00', '86.99.00', '88.00.00', '42.00.00', '42.01.00', '89.00', '89.01', '20.00.00'):
        assert a in codes, a
        assert not any(c.startswith(a + '.') for c in codes), a
    c = read('GL_CORE.sql')
    body = c[c.index('function close_year(', c.index('package body')):]
    steps = [body.index("'%s'" % k) for k in ('2', '3', '4', '5', 'B')]
    assert steps == sorted(steps)
    assert "update gl_period set status = 'C' where company_id = p_company_id and year = p_year;" in body
    r = read('GL_REPORT.sql')
    assert "'^CLOSE:[0-9]+:B'" in r and "'^CLOSE:[0-9]+:[2-5B]'" in r
    # (a reversal goes with what it reverses)
    assert '(select o.source from gl_entry o where o.id = e.reverses_id)' in r


def test_the_second_currency():
    """its columns added to the tables of before; a posted entry: only its second currency changes; the rates of the
    bank"""
    t = read('GL_TABLES.sql')
    for tc in ("'gl_company', 'currency2'", "'gl_entry', 'currency2'", "'gl_entry', 'rate2'", "'gl_line', 'debit2'",
               "'gl_line', 'credit2'"):
        assert "col(%s" % tc in t, tc
    assert 'references bk_currency' in t
    assert 'if deleting or not (:new.company_id = :old.company_id' in t
    assert ':new.debit = :old.debit' in t and ':new.credit = :old.credit' in t
    c = read('GL_CORE.sql')
    assert 'from bk_fx_rate where currency = upper(p_currency) and day <= trunc(p_day)' in c
    assert 'even2(p_id);' in c          # (posted: equal in the second currency too)
    # the closing carries the balances in it as they are
    assert 'nvl(sum(l.debit2), 0) - nvl(sum(l.credit2), 0) bal2' in c
    assert "select 'CURRENCY2'" in c
    d = read('GL_DEMO.sql')
    # (not used: the demo without it, its lines in foreign currencies instead)
    assert 'gl_core.set_currency2(co, null);' in d and "set_currency2(co, 'USD')" not in d
    assert "gl_core.add_line(e, '50.01', null, null, null, null, null, 'USD', -net);" in d


# --- in the database (BANK_DSN) ---

oracledb = pytest.importorskip('oracledb') if os.environ.get('BANK_DSN') else None


@pytest.fixture(scope='module')
def cur():
    if not os.environ.get('BANK_DSN'):
        pytest.skip('BANK_DSN not set')
    conn = oracledb.connect(os.environ['BANK_DSN'])
    if not conn.cursor().execute("select count(*) from user_objects where object_name = 'GL_CORE'").fetchone()[0]:
        pytest.skip('INSTALL.sql first (GL_CORE)')
    c = conn.cursor()
    yield c
    conn.rollback()


def fails(cur, code, call, *args, fn=None):
    with pytest.raises(oracledb.DatabaseError) as e:
        if fn:
            cur.callfunc(call, fn, list(args))
        else:
            cur.callproc(call, list(args))
    assert code in str(e.value), str(e.value)


@pytest.fixture()
def books(cur):
    """a company, its year 2026 open"""
    cid = cur.callfunc('gl_core.new_company', int, ['Δοκιμή ΑΕ', '123456789', None])
    cur.callproc('gl_core.open_year', [cid, 2026])
    yield cid
    cur.connection.rollback()


def entry(cur, cid, day, lines, journal='GEN', period=None, post=True):
    e = cur.callfunc('gl_core.new_entry', int, [cid, journal, day, 'δοκιμή', period, 'test', None])
    for acc, d, c in lines:
        cur.callproc('gl_core.add_line', [e, acc, d, c, None])
    if post:
        cur.callproc('gl_core.post', [e, 'test'])
    return e


def test_db_the_parent_of_the_package(cur):
    for c in ('5', '54', '54.03', '54.03.00'):
        assert cur.callfunc('gl_core.parent_of', str, [c]) == parent_of(c)
        assert cur.callfunc('gl_core.level_of', int, [c]) == level_of(c)


def test_db_an_account(cur, books):
    fails(cur, 'GL-413', 'gl_core.new_account', '99.01', 'χωρίς γονέα')
    fails(cur, 'GL-410', 'gl_core.new_account', '540', 'λάθος')
    fails(cur, 'GL-412', 'gl_core.new_account', '38.00.00', 'υπάρχει')
    cur.callproc('gl_core.new_account', ['38.03.01', 'Δεύτερη τράπεζα', None])
    assert cur.execute("select kind, parent_code from gl_account where code = '38.03.01'").fetchone() == ('A', '38.03')
    # (a parent with lines: no child under it)
    entry(cur, books, datetime.date(2026, 2, 1), [('38.03.01', 100, 0), ('40.00.00', 0, 100)])
    fails(cur, 'GL-414', 'gl_core.new_account', '38.03.01.01', 'υπό κινημένο')
    # (an account with children: no line on it)
    e = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', datetime.date(2026, 2, 1), 'x', None, 'test', None])
    fails(cur, 'GL-451', 'gl_core.add_line', e, '38.03', 10, 0, None)


def test_db_an_entry_posted_numbered_reversed(cur, books):
    day = datetime.date(2026, 3, 15)
    e = entry(cur, books, day, [('38.03.00', 1000, 0), ('70.00.00', 0, 806.45), ('54.00.70', 0, 193.54)], post=False)
    fails(cur, 'GL-455', 'gl_core.post', e, 'test')
    cur.callproc('gl_core.add_line', [e, '75.98.00', 0, 0.01, None])
    cur.callproc('gl_core.post', [e, 'test'])
    e2 = entry(cur, books, day, [('64.98.00', 50, 0), ('38.00.00', 0, 50)])
    nos = cur.execute('select no from gl_entry where id in (:1, :2) order by id', [e, e2]).fetchall()
    assert nos == [(1,), (2,)]
    # posted: never changed, by GL_CORE or by hand
    fails(cur, 'GL-445', 'gl_core.add_line', e, '38.00.00', 1, 0, None)
    fails(cur, 'GL-445', 'gl_core.remove_entry', e)
    with pytest.raises(oracledb.DatabaseError) as x:
        cur.execute('update gl_line set debit = 1 where entry_id = :1', [e])
    assert 'GL-499' in str(x.value)
    with pytest.raises(oracledb.DatabaseError) as x:
        cur.execute('delete from gl_entry where id = :1', [e])
    assert 'GL-499' in str(x.value)
    # one line: a debit or a credit
    d = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', day, 'x', None, 'test', None])
    fails(cur, 'GL-453', 'gl_core.add_line', d, '38.00.00', 10, 10, None)
    fails(cur, 'GL-452', 'gl_core.add_line', d, '38.00.00', -10, 0, None)
    fails(cur, 'GL-454', 'gl_core.post', d, 'test')
    cur.callproc('gl_core.remove_entry', [d])
    # a reversal: the lines the other way, posted, its number the next one; once
    r = cur.callfunc('gl_core.reverse', int, [e, datetime.date(2026, 3, 31), 'test'])
    got = cur.execute('select account_code, debit, credit from gl_line where entry_id = :1 order by line_no', [r]).fetchall()
    assert got == [('38.03.00', 0, 1000), ('70.00.00', 806.45, 0), ('54.00.70', 193.54, 0), ('75.98.00', 0.01, 0)]
    assert cur.execute('select status, no, reverses_id from gl_entry where id = :1', [r]).fetchone() == ('P', 3, e)
    fails(cur, 'GL-457', 'gl_core.reverse', e, None, 'test', fn=int)
    fails(cur, 'GL-458', 'gl_core.reverse', r, None, 'test', fn=int)
    sums = cur.execute("select sum(l.debit), sum(l.credit) from gl_line l join gl_entry e on e.id = l.entry_id "
                       "where e.company_id = :1 and l.account_code like '38%'", [books]).fetchone()
    assert sums == (1000, 1050)          # (1000 in, 50 out, the 1000 back)
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_db_the_periods(cur, books):
    fails(cur, 'GL-441', 'gl_core.new_entry', books, 'GEN', datetime.date(2026, 3, 15), 'x', 0, 'test', None, fn=int)
    fails(cur, 'GL-441', 'gl_core.new_entry', books, 'GEN', datetime.date(2026, 3, 15), 'x', 4, 'test', None, fn=int)
    fails(cur, 'GL-442', 'gl_core.new_entry', books, 'GEN', datetime.date(2027, 1, 5), 'x', None, 'test', None, fn=int)
    o = entry(cur, books, datetime.date(2026, 1, 1), [('38.00.00', 500, 0), ('40.00.00', 0, 500)], journal='OPN',
              period=0)
    assert cur.execute('select period from gl_entry where id = :1', [o]).fetchone() == (0,)
    d = entry(cur, books, datetime.date(2026, 4, 2), [('38.00.00', 5, 0), ('75.98.00', 0, 5)], post=False)
    fails(cur, 'GL-433', 'gl_core.set_period', books, 2026, 4, 'C')
    cur.callproc('gl_core.remove_entry', [d])
    cur.callproc('gl_core.set_period', [books, 2026, 4, 'C'])
    fails(cur, 'GL-443', 'gl_core.new_entry', books, 'GEN', datetime.date(2026, 4, 2), 'x', None, 'test', None, fn=int)
    cur.callproc('gl_core.set_period', [books, 2026, 4, 'O'])
    entry(cur, books, datetime.date(2026, 4, 2), [('38.00.00', 5, 0), ('75.98.00', 0, 5)])
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def running(opening, lines):
    """the card of an account: the balance after each line (debit +, credit -)"""
    out = []
    b = opening
    for d, c in lines:
        b = round(b + d - c, 2)
        out.append(b)
    return out


def test_the_card_of_an_account():
    assert running(10000, [(1240, 0), (0, 1500), (1500, 0)]) == [11240, 9740, 11240]
    j = src('java', 'bk', 'api', 'Ledger.java')
    # (the balance before: the periods before from, the opening with them; only posted entries; at most 5000 lines)
    assert "e.status = 'P' and e.period < ? and \" + UNDER" in j
    assert "e.status = 'P' and e.period between ? and ? and \" + UNDER" in j
    assert 'private static final int MAX_LINES = 5000;' in j
    # (in the base currency and in the second one: "" and "2")
    assert 'bal = bal.add(dec(l.get("debit" + x))).subtract(dec(l.get("credit" + x)));' in j
    assert 'String[] sfx = {"", "2"};' in j


# --- the payroll into the books (C) ---

def base_py_map():
    return re.findall(r"select (null|[0-9]+)(?: item)?, (?:'([EDCN])'(?: kind)?|null), '([0-9.]+)'(?: dr)?, '([0-9.]+)'(?: cr)? "
                      r"from dual", read('GL_BASE.sql'))


def test_the_payroll_map_of_the_base():
    """each kind once; each account of it in the chart and with no children; each item one of PY_BASE"""
    rows = base_py_map()
    codes = {r[0] for r in base_accounts()}
    kinds = [r[1] for r in rows if r[0] == 'null']
    assert sorted(kinds) == ['C', 'D', 'E', 'N']
    items = set(re.findall(r"^  \(([0-9]+), '", read('PY_BASE.sql'), re.M))
    for item, kind, dr, cr in rows:
        for a in (dr, cr):
            assert a in codes, a
            assert not any(c.startswith(a + '.') for c in codes), a
        assert item == 'null' or item in items, item
    # (the earnings to the expense and the payable, the deductions out of it, the net paid from the bank)
    by = {(r[0], r[1]): (r[2], r[3]) for r in rows}
    assert by[('null', 'E')] == ('60.00.00', '53.00.00') and by[('null', 'N')] == ('53.00.00', '38.03.00')
    assert by[('310', '')] == ('53.00.00', '55.00.00') and by[('400', '')] == ('53.00.00', '54.03.00')
    assert by[('null', 'C')] == ('60.03.00', '55.00.01')


def test_the_demo_of_the_ledger():
    """GL_DEMO: each account it writes to in the chart and with no children; its journals of the base; no real names"""
    t = read('GL_DEMO.sql')
    codes = {r[0] for r in base_accounts()}
    used = set(re.findall(r"'([0-9]{2}(?:\.[0-9]{2})+)'", t))
    assert len(used) > 15
    for a in used:
        assert a in codes, a
        assert not any(c.startswith(a + '.') for c in codes), a
    journals = set(re.findall(r"(?:entry_|invoice_)\('([A-Z]{3})'", t))
    assert journals == {'OPN', 'SAL', 'BNK', 'PUR', 'GEN'}
    base = read('GL_BASE.sql')
    for j in journals:
        assert "'" + j + "'" in base, j
    names = re.findall(r"'([^']*\(lab\))'", t)
    assert names and all(n.endswith('(lab)') for n in names)
    assert re.findall(r"'([0-9]{9})'", t) == ['999999990']
    assert 'gl_core.post(e' in t and 'gl_core.reverse(e' in t and 'gl_core.post_payroll(' in t
    assert 'from gl_check' in t


def test_the_payroll_into_the_books():
    t = read('GL_TABLES.sql')
    assert 'create table if not exists gl_py_map (' in t
    assert "create unique index if not exists gl_py_map_ux on gl_py_map (nvl(company_id, 0), nvl(item_code, -1), nvl(kind, '-'));" in t
    u = read('UNINSTALL.sql')
    assert u.index('gl_py_map purge') < u.index('gl_company purge') and 'drop view if exists gl_py_run_v;' in u
    c = read('GL_CORE.sql')
    for f in ('function post_payroll(', 'procedure set_py_map(', 'function py_account(', 'procedure set_company(',
              'function source_entry('):
        assert c.count(f) == 2, f
    # (only a paid run: its amounts do not change after; its accrual in PAY, its payment in BNK; once each)
    assert "if r.status <> 'P' then" in c
    assert "e := new_entry(co, 'PAY', last_day(" in c and "e := new_entry(co, 'BNK', day_," in c
    assert "if source_entry(co, 'PY:' || p_run_id) is null then" in c
    assert "if source_entry(co, 'PYPAY:' || p_run_id) is null then" in c
    j = src('java', 'bk', 'api', 'Ledger.java')
    for call in ('gl_core.post_payroll', 'gl_core.set_py_map', 'gl_core.set_company', 'from gl_py_run_v',
                 'gl_core.py_account(?, w.item_code, w.of_kind'):
        assert call in j, call
    js = src('resources', 'web', 'ledger.js')
    for call in ("gl('payroll?company=", "gl('payroll/post'", "'/post', {})", "gl('payroll-map?company=",
                 "gl('payroll-map', body(", "gl('companies/' + C.c.id"):
        assert call in js, call


def test_db_a_paid_run_into_the_books(cur):
    """a paid run (PY_DEMO.sql): its accrual and its payment; the payable back to 0, each account its items"""
    run = cur.execute("select id, employer_id from py_run where status = 'P' order by id fetch first 1 rows only").fetchone()
    if not run:
        pytest.skip('no paid run (PY_DEMO.sql)')
    rid, er = run
    co = cur.execute('select max(id) from gl_company where employer_id = :1', [er]).fetchone()[0]
    if co is None:
        co = cur.callfunc('gl_core.new_company', int, ['Εργοδότης δοκιμής', None, er])
    year = cur.execute('select year from py_run where id = :1', [rid]).fetchone()[0]
    cur.callproc('gl_core.open_year', [co, year])
    # (the standing ones reversed: in this transaction only)
    for src_ in ('PY:', 'PYPAY:'):
        e = cur.callfunc('gl_core.source_entry', int, [co, src_ + str(rid)])
        if e:
            cur.callfunc('gl_core.reverse', int, [e, None, 'test'])
    assert cur.callfunc('gl_core.post_payroll', int, [rid, 'test']) == 2
    assert cur.callfunc('gl_core.post_payroll', int, [rid, 'test']) == 0
    acc = cur.callfunc('gl_core.source_entry', int, [co, 'PY:' + str(rid)])
    pay = cur.callfunc('gl_core.source_entry', int, [co, 'PYPAY:' + str(rid)])

    def side(entry, account):
        return cur.execute('select nvl(sum(debit), 0) - nvl(sum(credit), 0) from gl_line where entry_id = :1 '
                           'and account_code = :2', [entry, account]).fetchone()[0]

    def item(code):
        return cur.execute('select nvl(sum(amount), 0) from py_result where run_id = :1 and item_code = :2',
                           [rid, code]).fetchone()[0]

    net = item(900)
    assert side(acc, '53.00.00') == -net and side(pay, '53.00.00') == net and side(pay, '38.03.00') == -net
    assert side(acc, '55.00.00') == -item(310) and side(acc, '54.03.00') == -item(400)
    assert side(acc, '55.00.01') == -item(320) and side(acc, '60.03.00') == item(320)
    assert cur.execute("select count(*) from gl_entry where id in (:1, :2) and status = 'P'", [acc, pay]).fetchone()[0] == 2
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0
    # (an account that does not take lines: refused)
    with pytest.raises(oracledb.DatabaseError) as x:
        cur.callproc('gl_core.set_py_map', [co, 100, None, '60.00', '53.00.00'])
    assert 'GL-465' in str(x.value)


def test_db_a_year_closed_and_opened_again(cur, books):
    d = datetime.date
    entry(cur, books, d(2026, 1, 1), [('38.03.00', 5000, 0), ('20.00.00', 2000, 0), ('40.00.00', 0, 7000)], 'OPN', 0)
    entry(cur, books, d(2026, 2, 10), [('20.01', 3000, 0), ('54.00.29', 720, 0), ('50.00.00', 0, 3720)], 'PUR')
    entry(cur, books, d(2026, 3, 10), [('30.00.00', 6200, 0), ('70.00.00', 0, 5000), ('54.00.70', 0, 1200)], 'SAL')
    entry(cur, books, d(2026, 4, 5), [('62.04.00', 800, 0), ('38.03.00', 0, 800)], 'PUR')
    def st(kind, y=2026):
        return {(r[0], r[1]): r[2:] for r in cur.execute(
            'select style, descr, amount, prior_amount from table(gl_report.statement(:1, :2, :3)) order by seq',
            [books, y, kind])}
    b = st('B')
    assert b[('T', 'Σύνολο ενεργητικού')] == b[('T', 'Σύνολο παθητικού')] == (4200 + 5000 + 6200, 0)    # (the VAT 54.00.29: group 5)
    assert st('R')[('T', 'Καθαρά αποτελέσματα χρήσης')] == (5000 - 800, 0)
    # a draft, the year before not closed, a negative stock: no closing
    e = entry(cur, books, d(2026, 5, 5), [('64.98.00', 1, 0), ('38.00.00', 0, 1)], post=False)
    fails(cur, 'GL-471', 'gl_core.close_year', books, 2026, None, 'test', fn=int)
    cur.callproc('gl_core.remove_entry', [e])
    fails(cur, 'GL-473', 'gl_core.close_year', books, 2026, -1, 'test', fn=int)
    # the stock of the end 1500: the cost of the goods sold 2000 + 3000 - 1500
    assert cur.callfunc('gl_core.close_year', int, [books, 2026, 1500, 'test']) == 7
    assert cur.callfunc('gl_core.year_closed', str, [books, 2026]) == 'Y'
    r = st('R')
    assert r[('A', 'Κόστος πωληθέντων')] == (3500, 0)
    assert r[('T', 'Καθαρά αποτελέσματα χρήσης')] == (5000 - 3500 - 800, 0)
    def bal(code, y):
        return cur.execute('select nvl(sum(l.debit - l.credit), 0) from gl_line l join gl_entry e on e.id = l.entry_id '
                           'where e.company_id = :1 and e.year = :2 and l.account_code like :3',
                           [books, y, code + '%']).fetchone()[0]
    # 2026: every account at zero (its balance sheet closed); 2027: opened, the profit in 42
    assert cur.execute('select count(*) from (select l.account_code from gl_line l join gl_entry e on e.id = l.entry_id '
                       'where e.company_id = :1 and e.year = 2026 group by l.account_code '
                       'having sum(l.debit - l.credit) <> 0)', [books]).fetchone()[0] == 0
    assert bal('42.00.00', 2027) == -700 and bal('20.00.00', 2027) == 1500 and bal('89', 2027) == 0
    b27 = st('B', 2027)
    assert b27[('T', 'Σύνολο ενεργητικού')] == b27[('T', 'Σύνολο παθητικού')] == (4200 + 1500 + 6200,) * 2
    fails(cur, 'GL-470', 'gl_core.close_year', books, 2026, None, 'test', fn=int)
    fails(cur, 'GL-443', 'gl_core.new_entry', books, 'GEN', d(2026, 6, 1), 'x', None, 'test', None, fn=int)
    # undone: the same balances again, the periods open; closed again (its sources #2)
    assert cur.callfunc('gl_core.reopen_year', int, [books, 2026, 'test']) == 7
    assert cur.callfunc('gl_core.year_closed', str, [books, 2026]) == 'N'
    assert st('B') == b and bal('42', 2027) == 0
    fails(cur, 'GL-476', 'gl_core.reopen_year', books, 2026, 'test', fn=int)
    fails(cur, 'GL-472', 'gl_core.close_year', books, 2027, None, 'test', fn=int)
    assert cur.callfunc('gl_core.close_year', int, [books, 2026, None, 'test']) == 6
    assert cur.execute("select count(*) from gl_entry where company_id = :1 and source like 'CLOSE:2026:B#2'",
                       [books]).fetchone()[0] == 1
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_db_two_drafts_in_a_journal(cur, books):
    """drafts have no number: many in a journal and year (a unique key with their NO null let only one); a number
    once among the posted"""
    d = datetime.date
    a = entry(cur, books, d(2026, 3, 1), [('64.98.00', 10, 0), ('38.00.00', 0, 10)], post=False)
    b = entry(cur, books, d(2026, 3, 2), [('64.98.00', 20, 0), ('38.00.00', 0, 20)], post=False)
    for e in (a, b):
        cur.callproc('gl_core.post', [e, 'test'])
    assert [r[0] for r in cur.execute('select no from gl_entry where id in (:1, :2) order by id', [a, b])] == [1, 2]
    with pytest.raises(oracledb.DatabaseError) as x:
        cur.execute('update gl_counter set last_no = 0 where company_id = :1', [books])
        entry(cur, books, d(2026, 3, 3), [('64.98.00', 5, 0), ('38.00.00', 0, 5)])
    assert 'GL_ENTRY_NO_UX' in str(x.value)


def test_db_a_line_in_a_foreign_currency(cur, books):
    """an invoice in USD, paid at another rate: the realized difference by itself (and reversed with the payment);
    the valuation on a day; the closing: the difference at 31/12, the balance in USD carried to the next year"""
    d = datetime.date
    if not cur.execute("select count(*) from bk_fx_rate where currency = 'USD'").fetchone()[0]:
        pytest.skip('no rates of USD (BK_BASE)')
    add = lambda e, acc, dr, cr, c=None, a=None, r=None: cur.callproc(  # noqa: E731
        'gl_core.add_line', [e, acc, dr, cr, None, None, None, c, a, r])
    new = lambda day, j='PUR': cur.callfunc('gl_core.new_entry', int, [books, j, day, 'x', None, 'test', None])  # noqa: E731
    entry(cur, books, d(2026, 1, 1), [('38.03.00', 5000, 0), ('40.00.00', 0, 5000)], 'OPN', 0)
    # the invoice: 1.000 USD at 1,085 on the supplier, in € 921,66 (its side by the sign)
    e1 = new(d(2026, 3, 2))
    add(e1, '50.00.00', None, None, 'USD', -1000, 1.085)
    add(e1, '64.98.00', 921.66, 0)
    cur.callproc('gl_core.post', [e1, 'test'])
    assert cur.execute('select debit, credit, currency, amount_cur, rate from gl_line where entry_id = :1 and line_no = 1',
                       [e1]).fetchone() == (0, 921.66, 'USD', 1000, 1.085)
    # errors: no amount in it, no such currency
    e = new(d(2026, 3, 3))
    fails(cur, 'GL-486', 'gl_core.add_line', e, '50.00.00', None, None, None, None, None, 'USD', None, None)
    fails(cur, 'GL-487', 'gl_core.add_line', e, '50.00.00', None, None, None, None, None, 'XYZ', 5, 1)
    cur.callproc('gl_core.remove_entry', [e])
    # the payment at 1,10: 909,09 €; the supplier at zero in USD, its 12,57 € a gain (81.02.00) by themselves
    e2 = new(d(2026, 4, 1), 'BNK')
    add(e2, '50.00.00', None, None, 'USD', 1000, 1.10)
    add(e2, '38.03.00', 0, 909.09)
    cur.callproc('gl_core.post', [e2, 'test'])
    bal = lambda acc: cur.execute(  # noqa: E731
        'select nvl(sum(l.debit - l.credit), 0) from gl_line l join gl_entry e on e.id = l.entry_id '
        "where e.company_id = :1 and e.status = 'P' and e.year = 2026 and l.account_code = :2", [books, acc]).fetchone()[0]
    fxp = cur.execute("select id from gl_entry where company_id = :1 and source = 'FXP:' || :2", [books, e2]).fetchone()
    assert fxp and bal('50.00.00') == 0 and bal('81.02.00') == -12.57
    assert cur.execute('select account_code, debit, credit, currency, amount_cur from gl_line where entry_id = :1 '
                       'order by line_no', [fxp[0]]).fetchall() == [('50.00.00', 12.57, 0, 'USD', 0),
                                                                    ('81.02.00', 0, 12.57, None, None)]
    # the payment reversed: its difference with it
    cur.callfunc('gl_core.reverse', int, [e2, None, 'test'])
    assert bal('50.00.00') == -921.66 and bal('81.02.00') == 0
    # the valuation on a day: the balance in USD at its rate; written, then nothing more
    day = d(2026, 6, 30)
    r = cur.callfunc('gl_core.rate2_of', float, ['USD', day])
    rows = cur.execute('select account_code, currency, balance_cur, balance, at_rate, diff '
                       'from table(gl_core.fx_balances(:1, :2))', [books, day]).fetchall()
    want = round(-1000 / r, 2)
    assert rows == [('50.00.00', 'USD', -1000, -921.66, want, round(want + 921.66, 2))]
    if rows[0][5]:
        assert cur.callfunc('gl_core.fx_differences', int, [books, day, None, 'test'])
        assert bal('50.00.00') == want
    assert cur.callfunc('gl_core.fx_differences', int, [books, day, None, 'test']) is None
    # the closing: the difference at 31/12, the balance in USD to 2027 with it
    assert cur.callfunc('gl_core.close_year', int, [books, 2026, None, 'test']) > 0
    end = round(-1000 / cur.callfunc('gl_core.rate2_of', float, ['USD', d(2026, 12, 31)]), 2)
    assert cur.execute("select count(*) from gl_entry where company_id = :1 and source = 'CLOSE:2026:FX'",
                       [books]).fetchone()[0] == (1 if end != want else 0)
    assert cur.execute("select l.credit, l.currency, l.amount_cur from gl_line l join gl_entry e on e.id = l.entry_id "
                       "where e.company_id = :1 and e.source = 'OPEN:2027' and l.account_code = '50.00.00'",
                       [books]).fetchall() == [(-end, 'USD', 1000)]
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0
    # undone: the difference of the closing too
    cur.callfunc('gl_core.reopen_year', int, [books, 2026, 'test'])
    assert bal('50.00.00') == want


def test_db_the_second_currency(cur, books):
    d = datetime.date
    usd = cur.execute("select count(*) from bk_fx_rate where currency = 'USD'").fetchone()[0]
    if not usd:
        pytest.skip('no rates of USD (BK_BASE)')
    fails(cur, 'GL-482', 'gl_core.set_currency2', books, 'EUR')
    fails(cur, 'GL-482', 'gl_core.set_currency2', books, 'XXX')
    e1 = entry(cur, books, d(2026, 2, 10), [('64.98.00', 10.01, 0), ('64.98.00', 10.01, 0), ('64.98.00', 10.01, 0),
                                            ('38.00.00', 0, 30.03)])
    assert cur.execute('select debit2 from gl_line where entry_id = :1', [e1]).fetchone() == (None,)
    # set: the entries of before again in it, at the rate of their day; equal debits and credits in it
    cur.callproc('gl_core.set_currency2', [books, 'USD'])
    r1 = cur.callfunc('gl_core.rate2_of', float, ['USD', d(2026, 2, 10)])
    assert cur.execute('select currency2, rate2 from gl_entry where id = :1', [e1]).fetchone() == ('USD', r1)
    got = cur.execute('select sum(debit2), sum(credit2), max(credit2) from gl_line where entry_id = :1', [e1]).fetchone()
    assert got[0] == got[1] == got[2]
    assert abs(got[2] - round(30.03 * r1, 2)) <= 0.02
    # a new one: the rate given; a reversal as what it reverses
    e2 = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', d(2026, 3, 1), 'x', None, 'test', None, 1.5])
    cur.callproc('gl_core.add_line', [e2, '64.98.00', 100, 0, None])
    cur.callproc('gl_core.add_line', [e2, '38.00.00', 0, 100, None])
    cur.callproc('gl_core.post', [e2, 'test'])
    assert cur.execute('select debit2, credit2 from gl_line where entry_id = :1 order by line_no', [e2]).fetchall() \
        == [(150, 0), (0, 150)]
    r = cur.callfunc('gl_core.reverse', int, [e2, d(2026, 4, 1), 'test'])
    assert cur.execute('select rate2 from gl_entry where id = :1', [r]).fetchone() == (1.5,)
    assert cur.execute('select debit2, credit2 from gl_line where entry_id = :1 order by line_no', [r]).fetchall() \
        == [(0, 150), (150, 0)]
    # given in it, not equal: an error
    e3 = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', d(2026, 3, 1), 'x', None, 'test', None, None])
    cur.callproc('gl_core.add_line', [e3, '64.98.00', 100, 0, None, 120, None])
    cur.callproc('gl_core.add_line', [e3, '38.00.00', 0, 100, None, None, 100])
    fails(cur, 'GL-459', 'gl_core.post', e3, 'test')
    cur.callproc('gl_core.remove_entry', [e3])
    # a posted line: its amounts never change, its second currency may (set_currency2)
    with pytest.raises(oracledb.DatabaseError) as x:
        cur.execute('update gl_line set debit = debit + 1 where entry_id = :1', [e1])
    assert 'GL-499' in str(x.value)
    # closed: in the second currency too each account at zero, opened again with it; the statements in it
    entry(cur, books, d(2026, 1, 1), [('38.03.00', 5000, 0), ('40.00.00', 0, 5000)], 'OPN', 0)
    entry(cur, books, d(2026, 5, 2), [('30.00.00', 1240, 0), ('70.00.00', 0, 1000), ('54.00.70', 0, 240)], 'SAL')
    assert cur.callfunc('gl_core.close_year', int, [books, 2026, None, 'test']) > 0
    assert cur.execute('select count(*) from (select l.account_code from gl_line l join gl_entry e on e.id = l.entry_id '
                       'where e.company_id = :1 and e.year = 2026 group by l.account_code '
                       'having sum(l.debit2) <> sum(l.credit2))', [books]).fetchone()[0] == 0
    b = {r[0]: r[1:] for r in cur.execute("select descr, amount, amount2 from table(gl_report.statement(:1, 2027, 'B')) "
                                          "where style = 'T'", [books])}
    assert b['Σύνολο ενεργητικού'] == b['Σύνολο παθητικού'] and b['Σύνολο ενεργητικού'][1] > 0
    fails(cur, 'GL-483', 'gl_core.set_currency2', books, 'GBP')
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_the_vat():
    """its codes (of the base: the rates of Greece, the accounts of the chart), a line its code and role, a posted one
    never changed (its VAT neither: a value none compared as such); its rows, its settlement, its report"""
    t = read('GL_TABLES.sql')
    assert 'create table if not exists gl_vat (' in t
    assert t.index('create table if not exists gl_vat (') < t.index("col('gl_line', 'vat_code'")
    assert "col('gl_line', 'vat_code', 'varchar2(6) constraint gl_line_vat_fk references gl_vat');" in t
    assert "check (rate = 0 or account_code is not null)" in t
    # (a = b is null with one of them none, and not (null) let a change through: same() both none, or equal)
    assert t.count('function same(a varchar2, b varchar2) return boolean is') == 2
    for x in ('same(:new.reverses_id, :old.reverses_id)', 'same(:new.source, :old.source)',
              'same(:new.currency, :old.currency)', 'same(:new.vat_code, :old.vat_code)',
              'same(:new.vat_role, :old.vat_role)', 'same(:new.descr, :old.descr)'):
        assert x in t, x
    assert 'is null and :old.' not in t
    codes = re.findall(r"select '([SP][0-9]+)'(?: code)?, '[^']+'(?: descr)?, '([SP])'(?: side)?, ([0-9]+)(?: rate)?, "
                       r"(?:'([0-9.]+)'|null)", read('GL_BASE.sql'))
    assert {c[0] for c in codes} == {'S24', 'S13', 'S6', 'S0', 'P24', 'P13', 'P6', 'P0'}
    chart = {r[0] for r in base_accounts()}
    for code, side, rate, acc in codes:
        assert code[0] == side and code[1:] == rate, code
        assert (acc == '') == (rate == '0') and (not acc or acc in chart), code
        assert not acc or acc == ('54.00.70' if side == 'S' else '54.00.29'), code
    c = read('GL_CORE.sql')
    body = c[c.index('package body'):]
    # (its VAT on the next line, on the account of the code, the same side; the settlement after the last one)
    assert "v.code, 'B');" in body and "v.code, 'V');" in body
    assert "'VAT:' || p_year || ':' || p_to" in body and 'last_ >= p_to' in body
    assert "select 'VAT', l.entry_id || '/' || l.line_no" in c
    assert 'l.vat_code, l.vat_role' in body          # (a reversal: with its codes)
    r = read('GL_REPORT.sql')
    assert "k not in ('B', 'R', 'T', 'D', 'L', 'V')" in r and 'gl_core.vat_rows(p_company_id, p_year, f, t)' in r
    d = read('GL_DEMO.sql')
    assert "p_vat_code => p_code" in d and "gl_core.vat_settle(co, y, m, m, '54.00.99', 'demo')" in d
    assert "'54.00.29', t(vat)" not in d and "'54.00.70', '0', t(vat)" not in d


def test_db_a_line_with_its_vat(cur, books):
    """the VAT by itself on the next line, the same side (of a credit note the other way); given; 0%: none; the code
    not on the account of the VAT; a posted line: its code never changed"""
    d = datetime.date
    cur.callproc('gl_core.set_vat', ['T24', 'Δοκιμή 24%', 'S', 24, '54.00.70', 'Y'])
    cur.callproc('gl_core.set_vat', ['T0', 'Δοκιμή 0%', 'P', 0, None, 'Y'])
    e = cur.callfunc('gl_core.new_entry', int, [books, 'SAL', d(2026, 2, 3), 'πώληση', None, 'test', None])
    cur.callproc('gl_core.add_line', [e, '70.00.00', 0, 1000, None, None, None, None, None, None, 'T24'])
    cur.callproc('gl_core.add_line', [e, '73.00.00', 0, 100, None, None, None, None, None, None, 'T24', 23.99])
    cur.callproc('gl_core.add_line', [e, '30.00.00', 1363.99, 0, None])
    cur.callproc('gl_core.post', [e, 'test'])
    assert cur.execute('select account_code, debit, credit, vat_code, vat_role from gl_line where entry_id = :1 '
                       'order by line_no', [e]).fetchall() == [
        ('70.00.00', 0, 1000, 'T24', 'B'), ('54.00.70', 0, 240, 'T24', 'V'),
        ('73.00.00', 0, 100, 'T24', 'B'), ('54.00.70', 0, 23.99, 'T24', 'V'), ('30.00.00', 1363.99, 0, None, None)]
    # a credit note: its VAT a debit
    n = cur.callfunc('gl_core.new_entry', int, [books, 'SAL', d(2026, 2, 9), 'πιστωτικό', None, 'test', None])
    cur.callproc('gl_core.add_line', [n, '70.00.00', 50, 0, None, None, None, None, None, None, 'T24'])
    cur.callproc('gl_core.add_line', [n, '64.98.00', 10, 0, None, None, None, None, None, None, 'T0'])
    assert cur.execute('select account_code, debit, credit from gl_line where entry_id = :1 order by line_no',
                       [n]).fetchall() == [('70.00.00', 50, 0), ('54.00.70', 12, 0), ('64.98.00', 10, 0)]
    fails(cur, 'GL-493', 'gl_core.add_line', n, '54.00.70', 0, 10, None, None, None, None, None, None, 'T24')
    fails(cur, 'GL-490', 'gl_core.add_line', n, '70.00.00', 0, 10, None, None, None, None, None, None, 'NONE')
    fails(cur, 'GL-494', 'gl_core.add_line', n, '64.98.00', 10, 0, None, None, None, None, None, None, 'T0', 1)
    fails(cur, 'GL-494', 'gl_core.add_line', n, '70.00.00', 0, 10, None, None, None, None, None, None, 'T24', -1)
    fails(cur, 'GL-494', 'gl_core.add_line', n, '70.00.00', 0, 10, None, None, None, None, None, None, None, 5)
    cur.callproc('gl_core.set_vat', ['T24', 'Δοκιμή 24%', 'S', 24, '54.00.70', 'N'])
    fails(cur, 'GL-490', 'gl_core.add_line', n, '70.00.00', 0, 10, None, None, None, None, None, None, 'T24')
    fails(cur, 'GL-491', 'gl_core.set_vat', 't-24', 'x', 'S', 24, '54.00.70', 'Y')
    fails(cur, 'GL-492', 'gl_core.set_vat', 'T9', 'x', 'S', 9, None, 'Y')
    fails(cur, 'GL-492', 'gl_core.set_vat', 'T9', 'x', 'S', 9, '54.00', 'Y')
    # posted: its code, its role, its words never changed (none from a value: GL-499 too)
    for sql in ('update gl_line set vat_code = null, vat_role = null where entry_id = :1 and line_no = 1',
                "update gl_line set vat_code = 'T0' where entry_id = :1 and line_no = 1",
                "update gl_line set descr = 'x' where entry_id = :1 and line_no = 1",
                "update gl_entry set source = 'x' where id = :1"):
        with pytest.raises(oracledb.DatabaseError) as x:
            cur.execute(sql, [e])
        assert 'GL-499' in str(x.value), sql
    # reversed: with its codes, its VAT the other way
    r = cur.callfunc('gl_core.reverse', int, [e, None, 'test'])
    assert cur.execute('select account_code, debit, credit, vat_code, vat_role from gl_line where entry_id = :1 '
                       'and line_no = 2', [r]).fetchone() == ('54.00.70', 240, 0, 'T24', 'V')
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_db_the_vat_settled(cur, books):
    """by code its value and its VAT; the lines without a code; the settlement up to a period to 54.00.99, once, after
    the last one; its reversal, again; the report"""
    d = datetime.date
    cur.callproc('gl_core.set_vat', ['T24', 'Δοκιμή πωλήσεις 24%', 'S', 24, '54.00.70', 'Y'])
    cur.callproc('gl_core.set_vat', ['U24', 'Δοκιμή αγορές 24%', 'P', 24, '54.00.29', 'Y'])

    def invoice(day, acc, net, code, partner):
        e = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', day, 'τιμολόγιο', None, 'test', None])
        sale = code == 'T24'
        cur.callproc('gl_core.add_line', [e, acc, 0 if sale else net, net if sale else 0, None, None, None, None, None,
                                          None, code])
        tot = cur.execute('select sum(debit + credit) from gl_line where entry_id = :1', [e]).fetchone()[0]
        cur.callproc('gl_core.add_line', [e, partner, tot if sale else 0, 0 if sale else tot, None])
        cur.callproc('gl_core.post', [e, 'test'])
        return e
    invoice(d(2026, 1, 10), '70.00.00', 1000, 'T24', '30.00.00')
    invoice(d(2026, 2, 10), '70.00.00', 500, 'T24', '30.00.00')
    invoice(d(2026, 2, 12), '20.01', 2000, 'U24', '50.00.00')
    # by hand on the account of the VAT: without a code
    entry(cur, books, d(2026, 2, 20), [('54.00.29', 10, 0), ('38.00.00', 0, 10)])

    def rows(f, t):
        return {(x[0], x[1] or x[2]): x[3:] for x in cur.execute(
            'select side, code, account_code, base, vat from table(gl_core.vat_rows(:1, 2026, :2, :3)) '
            'where code in (\'T24\', \'U24\') or code is null', [books, f, t])}
    assert rows(1, 1) == {('S', 'T24'): (1000, 240), ('P', 'U24'): (0, 0)}
    assert rows(1, 2) == {('S', 'T24'): (1500, 360), ('P', 'U24'): (2000, 480), ('P', '54.00.29'): (None, 10)}
    fails(cur, 'GL-495', 'gl_core.vat_settle', books, 2026, 13, fn=int)
    fails(cur, 'GL-495', 'gl_core.vat_settle', books, 2026, 2, 3, fn=int)
    # January: 240 to pay
    s1 = cur.callfunc('gl_core.vat_settle', int, [books, 2026, 1, 1, '54.00.99', 'test'])
    assert cur.execute('select account_code, debit, credit from gl_line where entry_id = :1 order by line_no',
                       [s1]).fetchall() == [('54.00.70', 240, 0), ('54.00.99', 0, 240)]
    assert cur.execute('select source, entry_date, period, journal_code from gl_entry where id = :1', [s1]).fetchone() \
        == ('VAT:2026:1', datetime.datetime(2026, 1, 31), 1, 'GEN')
    assert cur.callfunc('gl_core.vat_settled', int, [books, 2026]) == 1
    fails(cur, 'GL-496', 'gl_core.vat_settle', books, 2026, 1, fn=int)
    # February: 120 - 490 = a credit of 370 (a debit on 54.00.99); the settlement not among the rows without a code
    s2 = cur.callfunc('gl_core.vat_settle', int, [books, 2026, 2, None, '54.00.99', 'test'])
    assert cur.execute('select account_code, debit, credit from gl_line where entry_id = :1 order by line_no',
                       [s2]).fetchall() == [('54.00.70', 120, 0), ('54.00.29', 0, 490), ('54.00.99', 370, 0)]
    assert 'πιστωτικό υπόλοιπο 370,00' in cur.execute('select descr from gl_entry where id = :1', [s2]).fetchone()[0]
    assert rows(1, 2)[('P', '54.00.29')] == (None, 10)
    fails(cur, 'GL-496', 'gl_core.vat_settle', books, 2026, 1, fn=int)
    # nothing left: none
    assert cur.callfunc('gl_core.vat_settle', int, [books, 2026, 3, None, '54.00.99', 'test']) is None
    # reversed: again (its source #2)
    cur.callfunc('gl_core.reverse', int, [s2, None, 'test'])
    assert cur.callfunc('gl_core.vat_settled', int, [books, 2026]) == 1
    s3 = cur.callfunc('gl_core.vat_settle', int, [books, 2026, 2, None, '54.00.99', 'test'])
    assert cur.execute('select source from gl_entry where id = :1', [s3]).fetchone() == ('VAT:2026:2#2',)
    assert cur.execute("select nvl(sum(credit - debit), 0) from gl_line l join gl_entry e on e.id = l.entry_id "
                       "where e.company_id = :1 and l.account_code in ('54.00.70', '54.00.29')", [books]).fetchone() \
        == (0,)
    # the report: its rows, the VAT to pay of January
    v = cur.execute("select style, code, n2, n3 from table(gl_report.print_rows('V', :1, 2026, 1, 1)) order by seq",
                    [books]).fetchall()
    assert v[0][0] == 'H' and ('A', 'T24', 1000, 240) in v and v[-1] == ('T', None, None, 240)
    assert 'έως την περίοδο 2' in cur.callfunc('gl_report.period', str, ['V', books, 2026, 1, 1])
    assert cur.callfunc('gl_report.label', str, ['N3', 'V', books, 2026]) == 'ΦΠΑ'
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_the_bank_into_the_books():
    """its tables (before the chart, the companies and the accounts of the bank they read: dropped first), its map of
    the base (each kind of movement on an account of the chart), its package, its REST, its pages, its demo"""
    t = read('GL_TABLES.sql')
    assert 'create table if not exists gl_bank (' in t and 'create table if not exists gl_bank_map (' in t
    assert 'constraint gl_bank_account_fk references bk_account' in t
    assert "check (op in ('DEP', 'WDR', 'TRI', 'TRO', 'INC', 'OUT', 'PUR', 'FEE', 'INT', 'TAX', 'IEX'))" in t
    u = read('UNINSTALL.sql')
    for x in ('gl_bank_map', 'gl_bank'):
        assert u.index('drop table if exists %s purge;' % x) < u.index('gl_account purge') < u.index('bk_account purge')
    m = dict(re.findall(r"select '([A-Z]{3})'(?: op)?, '([0-9.]+)'(?: acc)? from dual", read('GL_BASE.sql')))
    assert set(m) == {'DEP', 'WDR', 'TRI', 'TRO', 'INC', 'OUT', 'PUR', 'FEE', 'INT', 'TAX', 'IEX'}
    chart = {r[0] for r in base_accounts()}
    assert all(a in chart for a in m.values()), m
    assert m['DEP'] == m['WDR'] == '38.00.00' and m['INT'] == '76.03.00' and m['TAX'] == '33.13.00'
    c = read('GL_CORE.sql')
    for f in ('procedure set_bank(', 'procedure set_bank_map(', 'function bank_account(', 'function bank_pending(',
              'function post_bank('):
        assert c.count(f) == 2, f
    body = c[c.index('package body'):]
    # (one entry BNK a movement, again only when reversed; not the payments of the payroll; all or none)
    assert "next_source(p_company_id, 'BK:' || r.entry_id)" in body and "re.entry_id in (x.id, o.id)" in body
    assert 'rollback to post_bank_;' in body and "'81.02.00', 0, fx" in body and "'81.00.00', -fx, 0" in body
    j = src('java', 'bk', 'api', 'Ledger.java')
    for call in ('case "bank" -> {', 'gl_core.set_bank(', 'gl_core.set_bank_map(', 'gl_core.post_bank(',
                 'table(gl_core.bank_pending(?, ?))', 'gl_core.bank_account(?, k.op)'):
        assert call in j, call
    js = src('resources', 'web', 'ledger.js')
    for call in ("['bank', 'Κινήσεις λογαριασμών']", "['bmap', 'Αντιστοίχιση κινήσεων']", "gl('bank?",
                 "gl('bank/accounts', ", "gl('bank/map', ", "gl('bank/post', {", 'bank, bmap,'):
        assert call in js, call
    d = read('GL_DEMO.sql')
    assert "gl_core.set_bank(fxp, co, '38.03.00');" in d and "gl_core.post_bank(co, to_date(n || '-12-31'" in d


def test_db_the_bank_into_the_books(cur, books):
    """two accounts of the bank of a company: each movement an entry BNK, once (again when reversed, a draft too); a
    transfer between them only on them; the books as the bank; the map of the company before that of all; refused"""
    x = cur.execute(
        "select t.entry_id, t.account_id, i.account_id from bk_line t join bk_line i on i.entry_id = t.entry_id "
        "join bk_entry e on e.id = t.entry_id "
        "join bk_account a on a.id = t.account_id join bk_product pa on pa.id = a.product_id "
        "join bk_account b on b.id = i.account_id join bk_product pb on pb.id = b.product_id "
        "where e.kind = 'TRF' and t.op = 'TRO' and i.op = 'TRI' and t.account_id <> i.account_id "
        "and pa.kind in ('CUR', 'SAV') and pb.kind in ('CUR', 'SAV') and a.currency = 'EUR' and b.currency = 'EUR' "
        "and t.debit = i.credit "
        "and not exists (select 1 from gl_bank g where g.account_id in (a.id, b.id)) "
        "and not exists (select 1 from py_employer p where p.account_id in (a.id, b.id)) "
        "order by t.entry_id fetch first 1 rows only").fetchone()
    if not x:
        pytest.skip('no transfer between two accounts of deposits in € (the demo of the bank)')
    trf, a1, a2 = x
    # (each year of their movements open)
    for (y,) in cur.execute('select distinct extract(year from e.book_date) from bk_line l join bk_entry e '
                            'on e.id = l.entry_id where l.account_id in (:1, :2)', [a1, a2]).fetchall():
        if y != 2026:
            cur.callproc('gl_core.open_year', [books, y])
    day0 = datetime.date(2000, 1, 1)
    cur.callproc('gl_core.set_bank', [a1, books, '38.03.00', day0, 'Y'])
    cur.callproc('gl_core.set_bank', [a2, books, '38.03.00', day0, 'Y'])
    pend = cur.execute('select entry_id, op, internal, contra_code from table(gl_core.bank_pending(:1))',
                       [books]).fetchall()
    assert pend and {(p[1], p[2], p[3]) for p in pend if p[0] == trf} == {('TRO', 'Y', None), ('TRI', 'Y', None)}
    assert all(p[3] for p in pend if p[2] == 'N')
    made = cur.callfunc('gl_core.post_bank', int, [books, None, 'Y', 'test'])
    assert made == len({p[0] for p in pend})
    assert cur.callfunc('gl_core.post_bank', int, [books, None, 'Y', 'test']) == 0
    assert cur.execute('select count(*) from table(gl_core.bank_pending(:1))', [books]).fetchone() == (0,)
    # the books as the bank: 38.03.00 the money of the two accounts (their credits - their debits)
    bank = cur.execute('select sum(nvl(base_credit, credit) - nvl(base_debit, debit)) from bk_line '
                       'where account_id in (:1, :2)', [a1, a2]).fetchone()[0]
    gl = cur.execute("select sum(l.debit - l.credit) from gl_line l join gl_entry e on e.id = l.entry_id "
                     "where e.company_id = :1 and l.account_code = '38.03.00'", [books]).fetchone()[0]
    assert gl == bank
    # the transfer between them: only on them
    e = cur.callfunc('gl_core.source_entry', int, [books, 'BK:%d' % trf])
    assert {r[0] for r in cur.execute('select account_code from gl_line where entry_id = :1', [e])} == {'38.03.00'}
    assert cur.execute('select journal_code, status from gl_entry where id = :1', [e]).fetchone() == ('BNK', 'P')
    # reversed in the books: again, here a draft (BK:<entry>#2); a draft: not again
    cur.callfunc('gl_core.reverse', int, [e, None, 'test'])
    assert cur.execute('select count(distinct entry_id) from table(gl_core.bank_pending(:1))', [books]).fetchone() == (1,)
    assert cur.callfunc('gl_core.post_bank', int, [books, None, 'N', 'test']) == 1
    assert cur.execute("select status from gl_entry where company_id = :1 and source = :2",
                       [books, 'BK:%d#2' % trf]).fetchone() == ('D',)
    assert cur.callfunc('gl_core.post_bank', int, [books, None, 'Y', 'test']) == 0
    # the map: of the company before that of all
    cur.callproc('gl_core.set_bank_map', [books, 'FEE', '64.98.00'])
    assert cur.callfunc('gl_core.bank_account', str, [books, 'FEE']) == '64.98.00'
    assert cur.callfunc('gl_core.bank_account', str, [None, 'FEE']) == '65.98.00'
    cur.callproc('gl_core.set_bank_map', [books, 'FEE', None])
    assert cur.callfunc('gl_core.bank_account', str, [books, 'FEE']) == '65.98.00'
    # refused
    loan = cur.execute("select a.id from bk_account a join bk_product p on p.id = a.product_id where p.kind not in "
                       "('CUR', 'SAV') fetch first 1 rows only").fetchone()
    if loan:
        fails(cur, 'GL-423', 'gl_core.set_bank', loan[0], books, '38.03.00', day0, 'Y')
    fails(cur, 'GL-424', 'gl_core.set_bank', a1, books, '38.03', day0, 'Y')
    fails(cur, 'GL-425', 'gl_core.set_bank_map', books, 'XXX', '65.98.00')
    fails(cur, 'GL-426', 'gl_core.set_bank_map', books, 'FEE', '65.98')
    fails(cur, 'GL-428', 'gl_core.post_bank', books, None, 'X', 'test', fn=int)
    other = cur.callfunc('gl_core.new_company', int, ['Χωρίς χρήση', None, None])
    fails(cur, 'GL-429', 'gl_core.set_bank', a1, other, '38.03.00', None, 'Y')
    # the payments of the payroll: never from the bank (post_payroll writes them)
    assert cur.execute("select count(*) from gl_entry g join py_run_emp r on g.source = 'BK:' || r.entry_id").fetchone() \
        == (0,)
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_the_cost_centers():
    """its tables (a line its center: dropped after the lines), a posted line its center never changed, add_line with a
    center or a key, the reversal with its centers, its view, its check, its REST, its pages, its demo"""
    t = read('GL_TABLES.sql')
    for x in ('gl_cost_center', 'gl_cc_key', 'gl_cc_key_part'):
        assert 'create table if not exists %s (' % x in t, x
    assert t.index('create table if not exists gl_cost_center (') < t.index("col('gl_line', 'cost_center_id'")
    assert "col('gl_line', 'cost_center_id', 'number constraint gl_line_cc_fk references gl_cost_center');" in t
    assert 'same(:new.cost_center_id, :old.cost_center_id)' in t
    u = read('UNINSTALL.sql')
    assert u.index('gl_line purge') < u.index('gl_cc_key_part purge') < u.index('gl_cc_key purge') \
        < u.index('gl_cost_center purge') < u.index('gl_company purge')
    assert 'drop view if exists gl_cc_v;' in u
    c = read('GL_CORE.sql')
    for f in ('procedure set_cost_center(', 'procedure set_cc_key('):
        assert c.count(f) == 2, f
    assert c.count('p_cost_center varchar2 default null, p_cc_key varchar2 default null') == 2
    body = c[c.index('package body'):]
    assert 'l.vat_code, l.vat_role, l.cost_center_id' in body
    assert "if kind_ is not null and kind_ not in ('X', 'R') then" in body
    assert 'create or replace view gl_cc_v as' in c and "select 'CC', l.entry_id || '/' || l.line_no" in c
    j = src('java', 'bk', 'api', 'Ledger.java')
    for call in ('case "cost-centers" -> {', 'gl_core.set_cost_center(', 'gl_core.set_cc_key(', 'from gl_cc_v v',
                 'Http.text(line, "cost_center", false)', 'Http.text(line, "cc_key", false)', 'cc.code cost_center'):
        assert call in j, call
    js = src('resources', 'web', 'ledger.js')
    for call in ("['centers', 'Κέντρα κόστους']", "['cctrial', 'Κέντρα κόστους']", "gl('cost-centers?company=",
                 "gl('cost-centers', ", "gl('cost-centers/keys', {", "gl('cost-centers/trial?", "gl('cost-centers/lines?",
                 "x.cost_center = l.cc.slice(2)", "x.cc_key = l.cc.slice(2)", 'centers, cctrial,'):
        assert call in js, call
    d = read('GL_DEMO.sql')
    assert "gl_core.set_cc_key(co, 'GEN', 'Γενικά έξοδα', 'ADM=50;SAL=30;WH=20');" in d
    assert "p_cc_key => 'GEN'" in d and "p_cost_center => 'SAL'" in d


def test_db_the_cost_centers(cur, books):
    """a line its center; split by a key (the rounding on the largest, its VAT each part); only on an expense or a
    revenue, a center of the company, active; the reversal with its centers; the results by center; posted: never
    changed"""
    d = datetime.date
    for code, descr in (('ADM', 'Διοίκηση'), ('sal', 'Πωλήσεις'), ('WH', 'Αποθήκη')):
        cur.callproc('gl_core.set_cost_center', [books, code, descr, 'Y'])
    cur.callproc('gl_core.set_cc_key', [books, 'GEN', 'Γενικά', 'ADM=50; SAL=30 ;WH=20'])

    def add(e, acc, dr, cr, vat=None, cc=None, key=None):
        cur.callproc('gl_core.add_line', [e, acc, dr, cr, None, None, None, None, None, None, vat, None, cc, key])
    e = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', d(2026, 3, 31), 'ενοίκιο', None, 'test', None])
    add(e, '62.04.00', 1000.01, 0, vat='P24', key='GEN')
    add(e, '64.08.00', 100, 0, cc='wh')
    add(e, '73.00.00', 0, 50, cc='SAL')
    add(e, '50.00.00', 0, 1290.01)
    cur.callproc('gl_core.post', [e, 'test'])
    lines = cur.execute('select l.account_code, l.debit, l.credit, l.vat_role, c.code from gl_line l '
                        'left join gl_cost_center c on c.id = l.cost_center_id where l.entry_id = :1 order by l.line_no',
                        [e]).fetchall()
    assert lines == [('62.04.00', 500.01, 0, 'B', 'ADM'), ('54.00.29', 120, 0, 'V', None),
                     ('62.04.00', 300, 0, 'B', 'SAL'), ('54.00.29', 72, 0, 'V', None),
                     ('62.04.00', 200, 0, 'B', 'WH'), ('54.00.29', 48, 0, 'V', None),
                     ('64.08.00', 100, 0, None, 'WH'), ('73.00.00', 0, 50, None, 'SAL'),
                     ('50.00.00', 0, 1290.01, None, None)]

    def by_center():
        return dict(cur.execute('select nvl(center_code, \'-\'), sum(case kind when \'R\' then amount else -amount end) '
                                'from gl_cc_v where company_id = :1 group by center_code', [books]).fetchall())
    assert by_center() == {'ADM': -500.01, 'SAL': -250, 'WH': -300}
    # posted: its center never changed
    with pytest.raises(oracledb.DatabaseError) as x:
        cur.execute('update gl_line set cost_center_id = null where entry_id = :1 and line_no = 1', [e])
    assert 'GL-499' in str(x.value)
    # reversed: with its centers
    r = cur.callfunc('gl_core.reverse', int, [e, None, 'test'])
    assert cur.execute('select count(*) from gl_line where entry_id = :1 and cost_center_id is not null', [r]).fetchone() \
        == (5,)
    assert by_center() == {'ADM': 0, 'SAL': 0, 'WH': 0}
    # refused
    n = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', d(2026, 3, 31), 'x', None, 'test', None])
    for args, code in (((n, '50.00.00', 1, 0, None, 'ADM'), 'GL-436'), ((n, '62.04.00', 1, 0, None, 'NONE'), 'GL-435'),
                       ((n, '62.04.00', 1, 0, None, 'ADM', 'GEN'), 'GL-439'), ((n, '62.04.00', 1, 0, None, None, 'XX'),
                                                                               'GL-438')):
        with pytest.raises(oracledb.DatabaseError) as x:
            add(*args)
        assert code in str(x.value), args
    fails(cur, 'GL-437', 'gl_core.set_cc_key', books, 'BAD', 'x', 'ADM=50;SAL=40')
    fails(cur, 'GL-437', 'gl_core.set_cc_key', books, 'BAD', 'x', 'ADM50')
    fails(cur, 'GL-437', 'gl_core.set_cc_key', books, 'BAD', 'x', 'ADM=50;ADM=50')
    fails(cur, 'GL-434', 'gl_core.set_cost_center', books, 'A B', 'x', 'Y')
    # a center of another company: not here
    other = cur.callfunc('gl_core.new_company', int, ['Άλλη', None, None])
    cur.callproc('gl_core.set_cost_center', [other, 'OTH', 'Άλλο', 'Y'])
    with pytest.raises(oracledb.DatabaseError) as x:
        add(n, '62.04.00', 1, 0, None, 'OTH')
    assert 'GL-435' in str(x.value)
    # inactive: not on a line, nor by a key
    cur.callproc('gl_core.set_cost_center', [books, 'WH', 'Αποθήκη', 'N'])
    for args in ((n, '62.04.00', 1, 0, None, 'WH'), (n, '62.04.00', 1, 0, None, None, 'GEN')):
        with pytest.raises(oracledb.DatabaseError) as x:
            add(*args)
        assert 'GL-435' in str(x.value), args
    cur.callproc('gl_core.set_cost_center', [books, 'WH', 'Αποθήκη', 'Y'])
    # a small amount by the key: one line (the largest), none of nothing
    add(n, '62.04.00', 0.01, 0, None, None, 'GEN')
    assert cur.execute('select count(*) from gl_line where entry_id = :1', [n]).fetchone() == (1,)
    # the key taken away: the lines split by it stay
    cur.callproc('gl_core.set_cc_key', [books, 'GEN', None, None])
    assert cur.execute('select count(*) from gl_cc_key where company_id = :1', [books]).fetchone() == (0,)
    assert cur.execute('select count(*) from gl_check').fetchone()[0] == 0


def test_db_the_source_of_another_system(cur, books):
    """next_source, public for the REST (another system sends its documents once each): the source itself, after a
    reversal <source>#2"""
    assert cur.callfunc('gl_core.next_source', str, [books, 'MM:TPY:1']) == 'MM:TPY:1'
    e = cur.callfunc('gl_core.new_entry', int, [books, 'GEN', datetime.date(2026, 3, 5), 'τιμολόγιο', None, 'test',
                                                'MM:TPY:1'])
    cur.callproc('gl_core.add_line', [e, '38.00.00', 10, 0, None])
    cur.callproc('gl_core.add_line', [e, '70.00.00', 0, 10, None])
    cur.callproc('gl_core.post', [e, 'test'])
    cur.callfunc('gl_core.reverse', int, [e, datetime.date(2026, 3, 6), 'test'])
    assert cur.callfunc('gl_core.next_source', str, [books, 'MM:TPY:1']) not in ('MM:TPY:1', None)
    assert cur.callfunc('gl_core.next_source', str, [books, 'MM:TPY:1']).startswith('MM:TPY:1#')
    assert cur.callfunc('gl_core.next_source', str, [books, 'MM:TPY:2']) == 'MM:TPY:2'
    assert 'function next_source(p_company_id number, p_source varchar2) return varchar2;\nend gl_core;' \
        in read('GL_CORE.sql')
