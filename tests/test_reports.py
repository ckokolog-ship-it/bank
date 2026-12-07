"""test_reports.py -- the reports of the bank (reports/mkreports.py, db/BK_REPORT.sql): the XML (ASCII, its
parameters, its query of bk_report), and on a live database the rows of them: the statement of an account (its
lines of the period, the running balance from the balance before it, the carry-over of each row), its interest
(the stretches and the capitalizations; the accrued at the end as the account has it), the words.

    BANK_DSN=bank/<password>@localhost:1521/FREEPDB1 python3 -m pytest -q tests
"""
import datetime
import glob
import importlib.util
import os
import re
import xml.etree.ElementTree as ET

import pytest

from test_core import DSN, account, close_days, db, oracledb  # noqa: F401  (db: the fixture)

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('mkreports', os.path.join(HERE, '..', 'reports', 'mkreports.py'))
mkreports = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mkreports)
BUILT = mkreports.build_all()
DAY = datetime.timedelta(days=1)


@pytest.mark.parametrize('name', list(BUILT))
def test_the_xml_of_a_report(name):
    xml = BUILT[name]
    assert all(ord(c) < 128 for c in xml)
    root = ET.fromstring(xml)
    if name == 'BK_VOUCHER':
        assert [p.get('name') for p in root.iter('userParameter')] == ['P_ENTRY', 'P_DAY', 'P_BRANCH', 'P_FROM', 'P_TO']
        # (it runs at once in Report Builder: the voucher of the lab)
        assert root.find('.//userParameter[@name="P_ENTRY"]').get('initialValue') == '9399'
        sel = [x.text for x in root.iter('select')]
        assert 'bk_report.voucher_rows(v.entry_id)' in sel[0] and 'bk_report.attach_rows(v.entry_id)' in sel[1]
        # (Q_2 not linked to Q_1: the attached in the trailer, out of G_ENT -- those of the vouchers of the parameters)
        assert 'bk_report.voucher_list(:P_ENTRY, :P_DAY, :P_BRANCH, :P_FROM, :P_TO)' in sel[1]
        assert root.find('.//link') is None
    elif name.startswith('GL_'):
        assert [p.get('name') for p in root.iter('userParameter')] == \
            ['P_KIND', 'P_COMPANY', 'P_YEAR', 'P_FROM', 'P_TO', 'P_ACCOUNT', 'P_JOURNAL', 'P_LEVEL']
        assert root.find('.//userParameter[@name="P_KIND"]').get('initialValue') == mkreports.GL_REPORTS[name]['kind']
        assert 'gl_report.print_rows(:P_KIND, :P_COMPANY, :P_YEAR, :P_FROM, :P_TO, :P_ACCOUNT, :P_JOURNAL, :P_LEVEL)' \
            in root.find('.//select').text
        # A4 landscape, every column in it
        sec = root.find('.//section[@name="main"]')
        assert (sec.get('width'), sec.get('height')) == ('11.69000', '8.27000')
        for f in root.find('.//repeatingFrame[@name="R_ROWS"]').iter('field'):
            g = f.find('geometryInfo')
            assert float(g.get('x')) + float(g.get('width')) <= mkreports.GL_W + 1e-6, f.get('name')
    else:
        assert [p.get('name') for p in root.iter('userParameter')] == ['P_KIND', 'P_ACCOUNT', 'P_FROM', 'P_TO']
        assert root.find('.//userParameter[@name="P_KIND"]').get('initialValue') == mkreports.REPORTS[name]['kind']
        assert 'bk_report.report_rows(:P_KIND, :P_ACCOUNT' in root.find('.//select').text
    # every field on a column of the query, a summary, a formula or the page number
    names = {i.get('name') for i in root.iter('dataItem')} | {s.get('name') for s in root.iter('summary')} \
        | {f.get('name') for f in root.iter('formula')} | {'PageNumber', 'TotalPages'}
    assert {f.get('source') for f in root.iter('field')} <= names
    funcs = {f.get('name') for f in root.iter('function')}
    assert {f.get('source') for f in root.iter('formula')} <= funcs
    # on the disk as made
    path = os.path.join(HERE, '..', 'reports', name + '.xml')
    assert open(path, encoding='ascii').read() == xml, 'python3 reports/mkreports.py'


def test_the_reports_of_the_ledger():
    """GL_BALANCE, GL_TRIAL, GL_DAYBOOK, GL_LEDGER, GL_VAT: their columns, the second currency in its own; the words
    bold of the headings and the totals (DESCR_B over DESCR); the carry-over of each page of the journal book, both
    currencies"""
    assert set(mkreports.GL_REPORTS) == {'GL_BALANCE', 'GL_TRIAL', 'GL_DAYBOOK', 'GL_LEDGER', 'GL_VAT'}
    want = {'GL_BALANCE': 4, 'GL_TRIAL': 8, 'GL_DAYBOOK': 4, 'GL_LEDGER': 6, 'GL_VAT': 3}
    for name, n in want.items():
        root = ET.fromstring(BUILT[name])
        r = {f.get('name'): f for f in root.find('.//repeatingFrame[@name="R_ROWS"]').iter('field')}
        assert [k for k in r if re.match(r'F_N[0-9]$', k)] == ['F_N%d' % i for i in range(1, n + 1)], name
        assert r['F_DESCR_B'].find('font').get('bold') == 'yes' and r['F_DESCR'].find('font').get('bold') is None
        assert r['F_DESCR_B'].find('geometryInfo').attrib == r['F_DESCR'].find('geometryInfo').attrib
        # a line in a foreign currency: its amount and rate in a column of the journal book and of the ledger
        assert ('F_FX' in r) == (name in ('GL_DAYBOOK', 'GL_LEDGER')), name
        heads = {f.get('source') for f in root.find('.//margin').iter('field')}
        assert {'CF_L_N%d' % i for i in range(1, n + 1)} <= heads, name
        funcs = {f.get('name'): f.find('textSource').text for f in root.iter('function')}
        assert "gl_report.label('N%d', :P_KIND, :P_COMPANY, :P_YEAR)" % n in funcs['cf_l_n%dformula' % n]
        sums = {x.get('name'): (x.get('source'), x.get('function'), x.get('reset')) for x in root.iter('summary')}
        if name == 'GL_DAYBOOK':
            assert sums == dict({'CS_PF_N%d' % i: ('P%d' % i, 'first', 'page') for i in range(1, 5)},
                                **{'CS_PL_N%d' % i: ('C%d' % i, 'last', 'page') for i in range(1, 5)})
        else:
            assert not sums, name
    b = open(os.path.join(HERE, '..', 'reports', 'build_reports.sh'), encoding='utf-8').read()
    assert 'GL_BALANCE GL_TRIAL GL_DAYBOOK\n  GL_LEDGER GL_VAT}' in b


def test_db_the_rows_of_the_reports_of_the_ledger(db):
    """print_rows: a company, its second currency, an entry: each report its rows, its sums equal; the words"""
    c = db.conn.cursor()
    if not c.execute("select count(*) from user_objects where object_name = 'GL_REPORT'").fetchone()[0]:
        pytest.skip('INSTALL.sql first (GL_REPORT)')
    if not c.execute("select count(*) from bk_fx_rate where currency = 'USD'").fetchone()[0]:
        pytest.skip('no rates of USD')
    d = datetime.date
    cid = c.callfunc('gl_core.new_company', int, ['Αναφορές (lab)', '999999990', None])
    c.callproc('gl_core.open_year', [cid, 2026])
    c.callproc('gl_core.set_currency2', [cid, 'USD'])
    for day, lines, j in ((d(2026, 1, 1), [('38.03.00', 5000, 0), ('40.00.00', 0, 5000)], 'OPN'),
                          (d(2026, 2, 3), [('30.00.00', 1240, 0), ('70.00.00', 0, 1000), ('54.00.70', 0, 240)], 'SAL'),
                          (d(2026, 3, 4), [('38.03.00', 1240, 0), ('30.00.00', 0, 1240)], 'BNK')):
        e = c.callfunc('gl_core.new_entry', int, [cid, j, day, 'δοκιμή', 0 if j == 'OPN' else None, 'test', None])
        for a, dr, cr in lines:
            c.callproc('gl_core.add_line', [e, a, dr, cr, None])
        c.callproc('gl_core.post', [e, 'test'])

    def rows(kind, *more):
        return c.execute('select style, ldate, doc, code, descr, n1, n2, n3, n4, n5, n6, n7, n8, p1, p2, c1, c2 '
                         'from table(gl_report.print_rows(:1, :2, 2026' + ''.join(', :%d' % (i + 3) for i in range(len(more)))
                         + ')) order by seq', [kind, cid, *more]).fetchall()
    # the trial balance: the sums, both currencies, each balanced
    t = rows('T', 0, 13)
    assert t[-1][0] == 'T' and t[-1][5:7] == (0, 7480) and t[-1][7] == 7480 and t[-1][8] == 0
    assert t[-1][10] == t[-1][11] and t[-1][10] > 0 and t[-1][12] == 0
    assert [x[3] for x in t if x[3] in ('3', '30', '30.00.00')] == ['3', '30', '30.00.00']
    assert [x[0] for x in t if x[3] in ('3', '30.00.00')] == ['G', 'A']
    assert [x[3] for x in rows('T', 0, 13, None, None, 1)][:-1] == ['3', '4', '5', '7']
    # the journal book: each entry and its lines; the carry-over: before and with each row
    j = rows('D', 0, 13)
    assert [x[0] for x in j] == ['E', 'A', 'A', 'E', 'A', 'A', 'A', 'E', 'A', 'A', 'T']
    assert j[3][2] == 'SAL 1' and j[3][1].date() == d(2026, 2, 3) and '1 € = ' in j[3][4] and 'USD' in j[3][4]
    assert j[4][3] == '30.00.00' and j[4][5] == 1240 and j[4][7] > 1240
    assert all(x[13] + (x[5] or 0) == x[15] for x in j[:-1])
    assert j[-1][5] == j[-1][6] == 7480 and j[-1][7] == j[-1][8] > 0
    assert [x[0] for x in rows('D', 0, 13, None, 'BNK')] == ['E', 'A', 'A', 'T']
    # the ledger of 30: its balance before (from 3), its lines with the balance after each, its sums
    k = rows('L', 3, 13, '30')
    assert [x[0] for x in k] == ['G', 'O', 'A', 'T', 'T'] and k[0][3] == '30.00.00'
    assert k[1][7] == 1240 and k[1][10] > 0 and k[2][6] == 1240 and k[2][7] == 0 and k[3][5:8] == (0, 1240, 0)
    k = rows('L', 0, 13, '30')
    assert [x[0] for x in k] == ['G', 'A', 'A', 'T', 'T'] and [x[7] for x in k[1:3]] == [1240, 0]
    assert k[1][10] > 0 and k[3][7] == 0 and k[3][10] == k[2][10] and k[4][5:7] == (1240, 1240)
    # a line in a foreign currency: its amount and rate (FX) in the journal book and in the ledger
    e = c.callfunc('gl_core.new_entry', int, [cid, 'PUR', d(2026, 3, 9), 'USD', None, 'test', None])
    c.callproc('gl_core.add_line', [e, '50.01', None, None, None, None, None, 'USD', -1000, 1.085])
    c.callproc('gl_core.add_line', [e, '64.98.00', 921.66, 0, None])
    c.callproc('gl_core.post', [e, 'test'])
    fx = c.execute("select fx from table(gl_report.print_rows('D', :1, 2026)) where code = '50.01'", [cid]).fetchall()
    assert fx == [('USD 1.000,00 @ 1,085',)]
    fx = c.execute("select fx from table(gl_report.print_rows('L', :1, 2026, 0, 13, '50.01')) where style = 'A'",
                   [cid]).fetchall()
    assert fx == [('USD 1.000,00 @ 1,085',)]
    assert c.callfunc('gl_report.label', str, ['FX', 'D', cid, 2026]) == 'Σε νόμισμα'
    c.callfunc('gl_core.reverse', int, [e, None, 'test'])
    # the balance sheet: the statement, its sides equal in both currencies
    b = {x[4]: x[5:9] for x in rows('B', 0, 13) if x[0] == 'T'}
    assert b['Σύνολο ενεργητικού'][0] == b['Σύνολο παθητικού'][0] == 6240
    assert b['Σύνολο ενεργητικού'][2] == b['Σύνολο παθητικού'][2] > 0
    # the words: the title, the line under it, the second currency in its headings
    assert c.callfunc('gl_report.title', str, ['T', cid, 2026]) == \
        'Ισοζύγιο λογαριασμών 2026  ·  Αναφορές (lab)  ·  ΑΦΜ 999999990'
    assert c.callfunc('gl_report.period', str, ['L', cid, 2026, 1, 12, '30']) == \
        'Περίοδοι 1–12  ·  λογαριασμός 30 Πελάτες  ·  δεύτερο νόμισμα USD'
    assert c.callfunc('gl_report.label', str, ['N6', 'T', cid, 2026]) == 'Χρέωση USD'
    assert c.callfunc('gl_report.label', str, ['N1', 'B', cid, 2026]) == 'Χρήση 2026'
    with pytest.raises(oracledb.DatabaseError) as x:
        rows('X')
    assert 'GL-485' in str(x.value)
    db.conn.rollback()


def rows(db, kind, a, d1, d2):
    db.cur.execute('select seq, ldate, doc_text, descr, debit, credit, balance, prior_debit, prior_credit, '
                   'prior_balance, cum_debit, cum_credit from table(bk_report.report_rows(:k, :a, :d1, :d2)) '
                   'order by seq', k=kind, a=a, d1=d1, d2=d2)
    cols = [d[0].lower() for d in db.cur.description]
    return [dict(zip(cols, r)) for r in db.cur]


def carried(rs):
    """each row: what was before it in the period and up to it"""
    pd = pc = 0
    for r in rs:
        assert (r['prior_debit'], r['prior_credit']) == pytest.approx((pd, pc), abs=1e-9)
        pd += r['debit'] or 0
        pc += r['credit'] or 0
        assert (r['cum_debit'], r['cum_credit']) == pytest.approx((pd, pc), abs=1e-9)
        assert r['balance'] == pytest.approx(r['prior_balance'] + (r['credit'] or 0) - (r['debit'] or 0), abs=1e-9)


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_statement_of_an_account(db):
    a = account(db, 'TS1')
    d0 = db.day()
    e1 = db.fn('deposit', int, a, 1000, 'Test καρτέλα')
    db.fn('withdraw', int, a, 200)
    db.conn.commit()
    rs = rows(db, 'S', a, d0, d0)
    assert [(r['debit'], r['credit'], r['balance']) for r in rs] == [(None, 1000, 1000), (200, None, 800)]
    assert rs[0]['prior_balance'] == 0 and rs[0]['ldate'].date() == d0.date()
    assert rs[0]['doc_text'] == d0.strftime('%d/%m/%Y')
    assert rs[0]['descr'] == '#%d Κατάθεση: Test καρτέλα' % e1 and 'Ανάληψη' in rs[1]['descr']
    carried(rs)
    # the next day: before it the 800; a move of it, and a reversal of the withdrawal marked
    close_days(db, 1)
    db.fn('deposit', int, a, 50)
    db.conn.commit()
    rs = rows(db, 'S', a, d0 + DAY, d0 + DAY)
    assert [(r['prior_balance'], r['credit'], r['balance']) for r in rs] == [(800, 50, 850)]
    carried(rs)
    # nothing in the period: one row, the balance before it
    rs = rows(db, 'S', a, d0 + 10 * DAY, d0 + 20 * DAY)
    assert len(rs) == 1 and rs[0]['balance'] == rs[0]['prior_balance'] == 850 and rs[0]['debit'] is None
    assert rs[0]['descr'] == 'Από προηγούμενη περίοδο'
    # the whole of it: its end the balance of the account
    rs = rows(db, 'S', a, d0, d0 + DAY)
    assert rs[-1]['balance'] == db.balance(a) and len(rs) == 3
    carried(rs)
    with pytest.raises(Exception, match='BK-108'):
        rows(db, 'S', -1, d0, d0)
    with pytest.raises(Exception, match='BK-145'):
        rows(db, 'X', a, d0, d0)


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_interest_of_an_account(db):
    a = account(db, 'TS1')
    d0 = db.day()
    db.fn('deposit', int, a, 5000)
    db.conn.commit()
    end = (d0.replace(day=28) + 4 * DAY).replace(day=1) - DAY          # the end of the month: capitalized
    close_days(db, (end - d0).days + 3)
    db.fn('deposit', int, a, 1000)
    db.conn.commit()
    close_days(db, 1)
    db.proc('accrue', a)
    db.conn.commit()
    rs = rows(db, 'I', a, d0, db.day())
    carried(rs)
    acc = db.one('select sum(interest) from bk_accrual where account_id = :a', a=a)[0]
    gross, tax = db.one('select gross, tax from bk_capital where account_id = :a', a=a)
    assert sum(r['credit'] or 0 for r in rs) == pytest.approx(acc, abs=1e-9)
    assert [r['debit'] for r in rs if r['debit']] == [gross]
    cap = [r for r in rs if r['debit']][0]
    assert cap['ldate'].date() == end.date() and cap['doc_text'] is None
    assert 'φόρος %s €' % ('%.2f' % tax).replace('.', ',') in cap['descr']
    # a stretch: its words
    s = rs[0]
    assert s['ldate'].date() == d0.date() and '5.000,00 € × 3% × ' in s['descr'] and s['descr'].endswith('/365')
    # the end: the accrued of the account; from the day after the capitalization: before it what was left
    assert rs[-1]['balance'] == db.one('select accrued from bk_account where id = :a', a=a)[0]
    after = rows(db, 'I', a, end + DAY, db.day())
    assert after[-1]['balance'] == rs[-1]['balance']
    assert after[0]['prior_balance'] == cap['balance']


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_words_of_the_reports(db):
    a = account(db, 'TS1')
    iban = db.one('select iban from bk_account where id = :a', a=a)[0]
    t = db.one("select bk_report.title('S', :a), bk_report.title('I', :a) from dual", a=a)
    assert t[0].startswith('Καρτέλα λογαριασμού ' + iban) and t[1].startswith('Τόκοι λογαριασμού ' + iban)
    for key in mkreports.LABELS + ['PERIOD']:
        for k in ('S', 'I'):
            w = db.one('select bk_report.label(:k, :p) from dual', k=key, p=k)[0]
            assert w and w != key and all(ord(c) < 128 or 'Ά' <= c <= 'ώ' or c in '×/ ' for c in w), (key, w)
    assert db.one("select bk_report.label('DEBIT', 'S'), bk_report.label('DEBIT', 'I') from dual") == \
        ('Χρέωση', 'Κεφαλαιοποίηση')


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_statement_of_a_credit_card(db):
    """its lines of the period of a statement; the balance what is owed, from what was owed before it to its
    closing; under the title its minimum and its due date"""
    from test_core import customer
    d = db.day() + 2 * DAY
    a = db.fn('cc_open', int, 'VISA', customer(db), 2000, d.day if d.day <= 28 else 1)
    k = db.fn('new_card', int, a)
    p = account(db, 'TC1')
    db.fn('deposit', int, p, 1000)
    db.fn('cc_purchase', int, k, 300, 'Test ηλεκτρονικά')
    db.conn.commit()
    for _ in range(40):
        if db.one('select count(*) from bk_cc_statement where account_id = :a', a=a)[0]:
            break
        close_days(db, 1)
    db.fn('cc_purchase', int, k, 120, 'Test καύσιμα')
    db.fn('cc_pay', int, a, p, 100)
    db.conn.commit()
    for _ in range(40):
        if db.one('select count(*) from bk_cc_statement where account_id = :a', a=a)[0] == 2:
            break
        close_days(db, 1)
    s = db.one('select period_from, stmt_date, opening, closing, min_due, due_date from bk_cc_statement '
               'where account_id = :a order by stmt_date desc fetch first 1 rows only', a=a)
    rs = rows(db, 'C', a, s[0], s[1])
    assert rs[0]['prior_balance'] == s[2] == 300 and rs[-1]['balance'] == s[3]
    assert [(r['debit'], r['credit']) for r in rs][:2] == [(120, None), (None, 100)]
    assert rs[0]['descr'].endswith(' Αγορά: Test καύσιμα') and 'Πληρωμή κάρτας' in rs[1]['descr']
    for r in rs:                                     # (owed: charges less payments)
        assert r['balance'] == pytest.approx(r['prior_balance'] + (r['debit'] or 0) - (r['credit'] or 0), abs=1e-9)
    t = db.one("select bk_report.period('C', :a, :f, :t), bk_report.title('C', :a), bk_report.label('BALANCE', 'C') "
               "from dual", a=a, f=s[0], t=s[1])
    assert ('Ελάχιστη καταβολή %s €' % ('%.2f' % s[4]).replace('.', ',')) in t[0] and s[5].strftime('%d/%m/%Y') in t[0]
    assert t[1].startswith('Κίνηση πιστωτικής κάρτας ') and t[2] == 'Οφειλή'
    assert db.one("select bk_report.period('S', :a, :f, :t) from dual", a=a, f=s[0], t=s[1])[0] == \
        'Διάστημα: %s - %s' % (s[0].strftime('%d/%m/%Y'), s[1].strftime('%d/%m/%Y'))


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_schedule_of_a_loan(db):
    """its installments: the interest as debit, the principal as credit, the balance the principal left (from its
    principal before them); under the title its principal, months, rate and day"""
    from test_core import customer
    c = customer(db)
    p = db.fn('open_account', int, 'TC1', c, 0)
    a = db.fn('ln_open', int, 'CONS', c, 6000, 12, p, 10)
    db.conn.commit()
    d0, end = db.one('select min(due_date), max(due_date) from bk_ln_schedule where account_id = :a', a=a)
    rs = rows(db, 'L', a, d0 - 40 * DAY, end)
    assert len(rs) == 12 and rs[0]['prior_balance'] == 6000 and rs[-1]['balance'] == 0
    assert sum(r['credit'] for r in rs) == pytest.approx(6000, abs=1e-9)
    assert rs[0]['debit'] == round(6000 * 9.5 / 1200, 2) and rs[0]['doc_text'] == 'Δόση 1' and 'θα έρθει' in rs[0]['descr']
    # from its 4th: before them the principal of the first three paid
    s3 = db.one('select balance from bk_ln_schedule where account_id = :a and n = 3', a=a)[0]
    rs = rows(db, 'L', a, rs[3]['ldate'], end)
    assert rs[0]['prior_balance'] == s3 and len(rs) == 9
    t = db.one("select bk_report.period('L', :a, null, null), bk_report.title('L', :a), bk_report.label('CREDIT', 'L') from dual", a=a)
    assert t[0].startswith('Κεφάλαιο 6.000,00 € σε 12 μήνες') and 'σταθερό επιτόκιο, τώρα 9,5%' in t[0] and 'δόση στις 10' in t[0]
    assert t[1].startswith('Πρόγραμμα αποπληρωμής δανείου ') and t[2] == 'Κεφάλαιο'
    with pytest.raises(Exception, match='BK-155'):
        rows(db, 'L', p, d0, end)


# the amount in Greek words, as bk_report.amount_words: neuter for euros and millions («τρία», «διακόσια»), feminine
# for thousands («τρεις χιλιάδες», «διακόσιες»), «εκατό» alone but «εκατόν» before more
U = ['', 'ένα', 'δύο', 'τρία', 'τέσσερα', 'πέντε', 'έξι', 'επτά', 'οκτώ', 'εννέα', 'δέκα', 'έντεκα', 'δώδεκα',
     'δεκατρία', 'δεκατέσσερα', 'δεκαπέντε', 'δεκαέξι', 'δεκαεπτά', 'δεκαοκτώ', 'δεκαεννέα']
FEM = {1: 'μία', 3: 'τρεις', 4: 'τέσσερις', 13: 'δεκατρείς', 14: 'δεκατέσσερις'}
TENS = ['', '', 'είκοσι', 'τριάντα', 'σαράντα', 'πενήντα', 'εξήντα', 'εβδομήντα', 'ογδόντα', 'ενενήντα']
HUND = ['', '', 'διακόσι', 'τριακόσι', 'τετρακόσι', 'πεντακόσι', 'εξακόσι', 'επτακόσι', 'οκτακόσι', 'εννιακόσι']


def words3(n, fem=False):
    u = lambda k: FEM.get(k, U[k]) if fem else U[k]  # noqa: E731
    h, r = divmod(n, 100)
    w = []
    if h == 1:
        w.append('εκατό' if r == 0 else 'εκατόν')
    elif h > 1:
        w.append(HUND[h] + ('ες' if fem else 'α'))
    if r:
        w.append(u(r) if r < 20 else TENS[r // 10] + (' ' + u(r % 10) if r % 10 else ''))
    return ' '.join(w)


def amount_words(a, cur='EUR'):
    grd = cur == 'GRD'                    # drachmas: whole, feminine («μία», «τρεις», «διακόσιες», «χίλιες»)
    cents = round(abs(a)) * 100 if grd else round(abs(a) * 100)
    e, c = divmod(cents, 100)
    tr, rest = divmod(e, 10 ** 12)
    b, rest = divmod(rest, 10 ** 9)
    m, rest = divmod(rest, 10 ** 6)
    th, rest = divmod(rest, 1000)
    w = []
    if tr:
        w.append(words3(tr) + (' τρισεκατομμύριο' if tr == 1 else ' τρισεκατομμύρια'))
    if b:
        w.append(words3(b) + (' δισεκατομμύριο' if b == 1 else ' δισεκατομμύρια'))
    if m:
        w.append(words3(m) + (' εκατομμύριο' if m == 1 else ' εκατομμύρια'))
    if th == 1:
        w.append('χίλιες' if grd else 'χίλια')
    elif th:
        w.append(words3(th, True) + ' χιλιάδες')
    if rest:
        w.append(words3(rest, grd))
    t = (' '.join(w) or 'μηδέν')
    if grd:
        t += ' δραχμή' if e == 1 else ' δραχμές'
        return t[0].upper() + t[1:]
    t += ' ευρώ'
    if c:
        t += ' και ' + words3(c) + (' λεπτό' if c == 1 else ' λεπτά')
    return t[0].upper() + t[1:]


WORDS = {0: 'Μηδέν ευρώ', 0.01: 'Μηδέν ευρώ και ένα λεπτό', 1: 'Ένα ευρώ', 3: 'Τρία ευρώ', 14: 'Δεκατέσσερα ευρώ',
         100: 'Εκατό ευρώ', 101: 'Εκατόν ένα ευρώ', 200: 'Διακόσια ευρώ', 1000: 'Χίλια ευρώ',
         1234.5: 'Χίλια διακόσια τριάντα τέσσερα ευρώ και πενήντα λεπτά', 2000: 'Δύο χιλιάδες ευρώ',
         3004: 'Τρεις χιλιάδες τέσσερα ευρώ', 13000: 'Δεκατρείς χιλιάδες ευρώ', 21000: 'Είκοσι μία χιλιάδες ευρώ',
         100000: 'Εκατό χιλιάδες ευρώ', 214000: 'Διακόσιες δεκατέσσερις χιλιάδες ευρώ',
         1000000: 'Ένα εκατομμύριο ευρώ', 3400000.99: 'Τρία εκατομμύρια τετρακόσιες χιλιάδες ευρώ και ενενήντα εννέα λεπτά',
         2000000000: 'Δύο δισεκατομμύρια ευρώ', 1000000000000: 'Ένα τρισεκατομμύριο ευρώ',
         1001000000000: 'Ένα τρισεκατομμύριο ένα δισεκατομμύριο ευρώ'}


@pytest.mark.parametrize('amount', list(WORDS))
def test_the_amount_in_words(amount):
    assert amount_words(amount) == WORDS[amount]


# in drachmas (the 2nd line in words of the voucher, as PAY_40): whole, and feminine
GRD = {1: 'Μία δραχμή', 3: 'Τρεις δραχμές', 200: 'Διακόσιες δραχμές', 1000: 'Χίλιες δραχμές',
       2014: 'Δύο χιλιάδες δεκατέσσερις δραχμές', 420656.4: 'Τετρακόσιες είκοσι χιλιάδες εξακόσιες πενήντα έξι δραχμές',
       1000001: 'Ένα εκατομμύριο μία δραχμές'}


@pytest.mark.parametrize('amount', list(GRD))
def test_the_amount_in_words_in_drachmas(amount):
    assert amount_words(amount, 'GRD') == GRD[amount]


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_amount_in_words_of_the_database(db):
    for amount, words in WORDS.items():
        assert db.cur.callfunc('bk_report.amount_words', str, [amount]) == words, amount
    for amount in (7, 19, 40, 99, 110, 999, 1001, 11111, 45678.9, 999999.99, 1001001, 123456789.12):
        assert db.cur.callfunc('bk_report.amount_words', str, [amount]) == amount_words(amount), amount
    for amount, words in GRD.items():
        assert db.cur.callfunc('bk_report.amount_words', str, [amount, 'GRD']) == words, amount


def vrows(db, e):
    db.cur.execute('select * from table(bk_report.voucher_rows(:e)) order by seq', e=e)
    cols = [d[0].lower() for d in db.cur.description]
    return [dict(zip(cols, r)) for r in db.cur]


def vtext(db, key, e):
    return db.cur.callfunc('bk_report.voucher_text', str, [key, e])


@pytest.mark.skipif(not DSN, reason='BANK_DSN not set')
def test_the_voucher_of_an_entry(db):
    a = account(db, 'TS1')
    e = db.fn('deposit', int, a, 1234.5, 'Test παραστατικό')
    db.conn.commit()
    rs = vrows(db, e)
    # its lines: the debits first; one the account (its IBAN, its holder), the other an account of the bank
    assert len(rs) == 2 and sum(r['debit'] or 0 for r in rs) == sum(r['credit'] or 0 for r in rs) == 1234.5
    assert rs[0]['debit'] == 1234.5 and rs[1]['credit'] == 1234.5
    iban = db.cur.execute('select iban from bk_account where id = :a', a=a).fetchone()[0]
    assert rs[1]['code'] == iban
    # in euro: no currency of its own
    assert all(r['cur'] is None and r['debit_cur'] is None for r in rs)
    # the carry-over: before each row and with it
    assert (rs[0]['prior_debit'], rs[1]['prior_debit'], rs[1]['cum_debit'], rs[1]['cum_credit']) == (0, 1234.5, 1234.5, 1234.5)
    # its words: a deposit is a ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ with its number of the year
    assert vtext(db, 'TITLE', e).startswith('ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ: ')
    assert vtext(db, 'NO', e) == 'ΑΡ. ΚΑΤΑΧΩΡΗΣΗΣ: %d' % e
    assert vtext(db, 'SIGN1', e) == 'Ο ΚΑΤΑΘΕΤΗΣ' and vtext(db, 'RECEIVED', e) is None
    assert vtext(db, 'WORDS_GRD', e) == 'ΠΟΣΟ ΟΛΟΓΡΑΦΩΣ ΔΡΑΧΜΕΣ: ' + amount_words(1234.5 * 340.75, 'GRD')
    assert vtext(db, 'WORDS_EUR', e).startswith('ΠΟΣΟ ΟΛΟΓΡΑΦΩΣ ΕΥΡΩ   : ')
    # the lines of the head: text of a fixed width (Courier), the headings at the places of the fields
    assert vtext(db, 'LINE6', e).startswith('Test παραστατικό')
    # (each line of the head at most 80 letters, its headings whole: cut at 80, the last one was lost)
    for i in range(9):
        assert len(vtext(db, 'LINE%d' % i, e) or '') <= (160 if i == 6 else 80), i
    l7, l8 = vtext(db, 'LINE7', e), vtext(db, 'LINE8', e)
    assert len(l7) == 80 and l7.endswith(' ΕΥΡΩ')
    assert len(l8) == 80 and l8.endswith(' ΠΙΣΤΩΣΗ') and l8.split() == [
        'ΠΕΡΙΓΡΑΦΗ', 'ΝΟΜ.', 'ΧΡΕΩΣΗ', 'ΠΙΣΤΩΣΗ', 'ΧΡΕΩΣΗ', 'ΠΙΣΤΩΣΗ']
    # a withdrawal: an ΕΝΤΑΛΜΑ ΠΛΗΡΩΜΗΣ, and «ΕΛΑΒΑ ΤΟ ΠΑΡΑΠΑΝΩ ΠΟΣΟ»
    w = db.fn('withdraw', int, a, 10, 'Test ανάληψη')
    db.conn.commit()
    assert vtext(db, 'TITLE', w).startswith('ΕΝΤΑΛΜΑ ΠΛΗΡΩΜΗΣ: ') and vtext(db, 'RECEIVED', w)
    # the number of the voucher kept in the entry, given when written: the next of its year and group, no gap
    vn = {x: db.cur.execute('select voucher_no from bk_entry where id = :x', x=x).fetchone()[0] for x in (e, w)}
    assert vtext(db, 'TITLE', e) == 'ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ: %d' % vn[e] and vtext(db, 'TITLE', w).endswith(': %d' % vn[w])
    e2 = db.fn('deposit', int, a, 1, 'Test 2')
    db.conn.commit()
    assert db.cur.execute('select voucher_no from bk_entry where id = :x', x=e2).fetchone()[0] == vn[e] + 1
    assert db.cur.execute("select last_no from bk_voucher_no where grp = 'R' and year = "
                          "(select extract(year from book_date) from bk_entry where id = :x)", x=e2).fetchone()[0] \
        == vn[e] + 1
    # the attached: the other entries of the account that day
    db.cur.execute('select entry_id from table(bk_report.attach_rows(:e))', e=e)
    assert w in [r[0] for r in db.cur]
    assert db.cur.callfunc('bk_report.attach_count', int, [e]) >= 1
    # its rows as PAY_40: the amount in euro and in drachmas, Χ / Π
    assert (rs[1]['amount'], rs[1]['amount_grd'], rs[1]['axia']) == (1234.5, 420656, 'Π')
    # the vouchers of the day of the entry: it and the withdrawal, one a page
    db.cur.execute("select entry_id, total, total_grd from table(bk_report.voucher_list(null, "
                   "(select to_char(book_date, 'dd/mm/yyyy') from bk_entry where id = :e), null, :e, :w))", e=e, w=w)
    assert [r[0] for r in db.cur] == [e, w]
    # (the day wins over the entry)
    db.cur.execute("select count(*) from table(bk_report.voucher_list(:e, (select to_char(book_date, 'dd/mm/yyyy') "
                   "from bk_entry where id = :e), null, :e, :w))", e=e, w=w)
    assert db.cur.fetchone()[0] == 2
    db.cur.execute('select total, total_grd from table(bk_report.voucher_list(:e))', e=e)
    assert db.cur.fetchall() == [(1234.5, 420656)]
    with pytest.raises(Exception, match='BK-179'):
        db.cur.execute('select * from table(bk_report.voucher_list(null))').fetchall()
    with pytest.raises(Exception, match='BK-177'):
        vrows(db, -1)


def test_the_function_of_christos_keeps_its_slots():
    """db/FN_SPELL_NUMBER.sql: its words at places of a fixed width (SUBSTR by 10, 14): the spelling fixed
    («ΤΕΣΣΕΡΙΣ», «ΔΕΚΑΤΕΣΣΕΡΙΣ») with a space more, so no word after them moved; no schema of another system"""
    src = open(os.path.join(HERE, '..', 'db', 'FN_SPELL_NUMBER.sql'), encoding='utf-8').read()
    code = src[src.index('CREATE OR REPLACE'):]
    assert 'ΤΕΣΣΕΡΕΙΣ' not in code and 'CREATE OR REPLACE FUNCTION Fn_Spell_Number' in code
    lists = [ln.split("'")[1] for ln in code.splitlines() if "numbers := '" in ln]
    ones = [x for x in lists if x.startswith('ΜΙΑ ') and 'ΤΡΕΙΣ' in x][0]
    tens = [x for x in lists if 'ΔΕΚΑΤΕΣΣΕΡΙΣ' in x][0]
    # (the ones slide a little: «ΔΥΟ» has a space more, the rest start with spaces; LTRIM takes them later)
    assert [ones[i:i + 10].strip() for i in range(0, 90, 10)] == \
        ['ΜΙΑ', 'ΔΥΟ', 'ΤΡΕΙΣ', 'ΤΕΣΣΕΡΙΣ', 'ΠΕΝΤΕ', 'ΕΞΙ', 'ΕΠΤΑ', 'ΟΚΤΩ', 'ΕΝΝΕΑ']
    assert tens[56:70].rstrip() == 'ΔΕΚΑΤΕΣΣΕΡΙΣ' and tens[70:84].rstrip() == 'ΔΕΚΑΠΕΝΤΕ'


def test_the_greek_of_the_package_fits():
    """bk_report: the strings of the voucher and of the amount in words sized in letters (CHAR), not in bytes: a
    Greek letter is 2 bytes in AL32UTF8, and «δεκατέσσερις» (12 letters) in a varchar2(20) was ORA-06502 -- as
    Fn_Spell_Number of Christos had it from the start (VARCHAR2 (20 CHAR))"""
    import re
    s = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    new = s[s.index('  -- 0..999 in words'):s.index('  function branch(p_kind varchar2, p_account_id number) return varchar2 is')]
    assert 'function voucher_line' in new and 'function attach_rows' in new
    rec = s[s.index('  type t_vrow is record ('):s.index('  function amount_words(p_amount number')]
    for part in (new, rec):
        assert not re.findall(r'varchar2\(\d+\)', part), re.findall(r'varchar2\(\d+\)', part)
    root = ET.fromstring(BUILT['BK_VOUCHER'])
    assert {f.get('width') for f in root.iter('formula')} == {'1000'}


# the tree of PAY_40 (Report Builder), frame by frame: what each holds, by the name there; and M_6 of here, the
# totals of the page and the running ones (and «συνεχίζεται»)
# The attached (M_2_GRPFR2) not in R_2 as in PAY_40: in the trailer, R_4 a voucher of them a page, their head in it
PAY_40 = ('M_2_GRPFR', [('R_2', [('M_1', [('M_4', []), ('M_3', []), ('M_5', []),
                                          ('M_1_GRPFR', [('R_1', [])]),
                                          ('M_6', [])])])])
TRAILER = ('M_2_GRPFR2', [('R_4', [('M_2_HDR1', []), ('M_2_GRPFR1', [('R_3', []), ('M_2_FTR1', [])])])])


def tree(n):
    return (n.get('name'), [tree(c) for c in n if c.tag in ('frame', 'repeatingFrame')])


def test_the_voucher_is_the_tree_of_pay_40():
    """BK_VOUCHER: the frames of PAY_40 one by one, in the same places; one voucher a page (R_2); the head on every
    page, the total, the words and the signatures on the last, anchored to the lines; «continues» on all but the
    last; the cash not printed; the attached only when there are"""
    root = ET.fromstring(BUILT['BK_VOUCHER'])
    secs = {x.get('name'): x.find('body') for x in root.iter('section')}
    assert list(secs) == ['trailer', 'main']
    # each body at 0, 0 (the trailer at -11: REP-1226 «the body location is beyond the print area»); all in the page
    for sec in root.iter('section'):
        loc = sec.find('body/location')
        assert (loc.get('x'), loc.get('y')) == ('0.00000', '0.00000'), sec.get('name')
        for e in sec.iter('geometryInfo'):
            assert float(e.get('x')) >= 0 and float(e.get('y')) >= 0, sec.get('name')
        for e in sec.iter('point'):
            assert float(e.get('x')) >= 0 and float(e.get('y')) >= 0, sec.get('name')
    body = secs['main']
    assert tree(body.find('frame')) == PAY_40 and tree(secs['trailer'].find('frame')) == TRAILER
    r2 = root.find('.//repeatingFrame[@name="R_2"]')
    assert (r2.get('source'), r2.get('maxRecordsPerPage')) == ('G_ENT', '1')
    geo = {e.get('name'): e.find('geometryInfo') for e in root.iter() if e.find('geometryInfo') is not None}
    # (R_1 0.18 lower than in PAY_40: «ΑΠΟ ΜΕΤΑΦΟΡΑ» over it)
    for name, y in (('M_1', 0.22876), ('M_1_GRPFR', 4.01538), ('R_1', 4.04016 + 0.18), ('M_2_GRPFR2', 0.16602)):
        assert abs(float(geo[name].get('y')) - y) < 0.001, name

    def on(name):
        a = root.find('.//*[@name="%s"]/advancedLayout' % name)
        return a.get('printObjectOnPage'), a.find('anchor').get('parentObjectName') if a.find('anchor') is not None else None
    assert on('F_LINE1') == ('allPage', None) and on('M_4') == ('allPage', None)
    for f in ('F_TOTAL_EUR', 'F_TOTAL_CR', 'F_WORDS_EUR', 'F_SIGN1', 'F_SIGN2', 'F_CHECKED', 'B_41'):
        assert on(f) == ('lastPage', 'M_1_GRPFR'), f
    # «συνεχίζεται»: in M_1 right under the totals (M_6), on all but the last page, anchored to the frame of the lines
    # and printed by it as B_30 of PAY_40 (no anchor: REP-1216; at 10.33: REP-1814)
    def y(name):
        g = root.find('.//*[@name="%s"]/geometryInfo' % name)
        return float(g.get('y')), float(g.get('y')) + float(g.get('height'))
    assert root.find('.//frame[@name="M_1"]/field[@name="F_CONTINUES"]') is not None
    assert on('F_CONTINUES') == ('allButLastPage', 'M_1_GRPFR')
    assert y('M_6')[1] <= y('F_CONTINUES')[0] and y('F_CONTINUES')[1] <= y('F_BOOKED')[0]
    # the last page or all but it: of the anchoring object, never of the enclosing one (REP-1216: M_2_FTR1, F_CONTINUES)
    for e in root.iter():
        a = e.find('advancedLayout')
        if a is not None and a.get('printObjectOnPage') in ('lastPage', 'allButLastPage'):
            assert a.get('basePrintingOn') == 'anchoringObject', e.get('name')
    # the attached: their head on each page of a voucher of them (R_4), their sums once after them (no print on)
    assert on('M_2_HDR1') == ('allPage', None) and root.find('.//frame[@name="M_2_FTR1"]/advancedLayout') is None
    r4 = root.find('.//repeatingFrame[@name="R_4"]')
    assert (r4.get('source'), r4.get('maxRecordsPerPage')) == ('G_ATT_E', '1')
    # (every line printed, the cash too: hidden, its debit was in the running totals and the balance with no line)
    r1a = root.find('.//repeatingFrame[@name="R_1"]/advancedLayout')
    assert r1a is None or r1a.get('formatTrigger') is None
    assert root.find('.//frame[@name="M_2_GRPFR2"]/advancedLayout') is None
    # each object inside its frame, as Report Builder places it by its geometry (a field out of its repeating
    # frame: REP-1213); the places of PAY_40 (it has some of 0.00001 over the edge, by itself)
    def box(e):
        g = e.find('geometryInfo')
        return [float(g.get(k)) for k in ('x', 'y', 'width', 'height')]

    def inside(parent):
        for c in parent:
            if c.find('geometryInfo') is not None:
                if parent.tag in ('frame', 'repeatingFrame'):
                    px, py, pw, ph = box(parent)
                    x, y, w, h = box(c)
                    assert x >= px - 2e-5 and y >= py - 2e-5 and x + w <= px + pw + 2e-5 and y + h <= py + ph + 2e-5, \
                        (c.get('name'), parent.get('name'))
                inside(c)
    inside(body)
    inside(secs['trailer'])
    adoc, r3 = box(root.find('.//field[@name="F_ADOC"]')), box(root.find('.//repeatingFrame[@name="R_3"]'))
    assert adoc[1] + adoc[3] < r3[1] + r3[3] - 0.001
    # the rules from side to side of the box (M_1): no gap between them and its sides
    m1 = box(root.find('.//frame[@name="M_1"]'))
    for n in ('B_22', 'B_23', 'B_27', 'B_29', 'B_24', 'B_25', 'B_40'):
        x, _, w, _ = box(root.find('.//line[@name="%s"]' % n))
        assert abs(x - m1[0]) < 1e-5 and abs(x + w - m1[0] - m1[2]) < 1e-5, n
    assert abs(box(root.find('.//line[@name="B_26"]'))[0] - m1[0]) < 1e-5
    # no format trigger reads a column of the page (REP-1275)
    funcs = {f.get('name'): f.find('textSource').text for f in root.iter('function')}
    assert not [f for f in funcs if 'formattrigger' in f]
    # the words of the attached: formulas of G_ATT_E, of its voucher (:ATT_OF), not of G_ENT (out of it there)
    ge = root.find('.//group[@name="G_ATT_E"]')
    for f in root.find('layout/section[@name="trailer"]').iter('field'):
        if f.get('source').startswith('CF_'):
            assert f.get('source').startswith('CF_A_') and ge.find('formula[@name="%s"]' % f.get('source')) is not None
            assert ':ATT_OF' in funcs[f.get('source').lower() + 'formula'], f.get('name')
    assert {x.get('reset') for x in root.iter('summary')} == {'G_ATT_E', 'page'}
    # Courier New (TrueType): «Courier» of Windows is bitmap, 10 at least (the 7 drawn as 10: REP-1814)
    assert {f.get('face') for f in root.iter('font')} == {'Courier New'}
    # a page of debits only: its credit 0,00, not empty
    assert 'nvl(r.credit, 0) credit' in root.find('.//select').text
    # the running total on each line (its 2nd row); the totals of the page and the running ones on every page
    r1 = {f.get('source') for f in root.find('.//repeatingFrame[@name="R_1"]').iter('field')}
    assert {'CUM_DEBIT', 'CUM_CREDIT'} <= r1
    m6 = root.find('.//frame[@name="M_6"]')
    assert m6.find('advancedLayout').get('printObjectOnPage') == 'allPage'
    assert {f.get('source') for f in m6.iter('field')} >= {'CS_PG_DEBIT', 'CS_PG_CREDIT', 'CS_RUN_DEBIT',
                                                           'CS_RUN_CREDIT'}
    pages = {x.get('name') for x in root.iter('summary') if x.get('reset') == 'page'}
    assert not any(':' + n in funcs[f].upper() for f in funcs for n in pages)
    # the words: of the voucher of each record
    assert all(":ENTRY_ID" in funcs[f] for f in funcs if f.startswith('cf_v_'))


def test_the_demo_of_a_long_compensation():
    """db/DEMO_SYMPSIFISTIKI.sql: one entry (TRF: a ΣΥΜΨΗΦΙΣΤΙΚΗ ΕΓΓΡΑΦΗ) of 50 debits and 50 credits, equal; the
    balances of the accounts with it; its URL with &report (no substitution of SQL*Plus)"""
    s = open(os.path.join(HERE, '..', 'db', 'DEMO_SYMPSIFISTIKI.sql'), encoding='utf-8').read()
    assert 'set define off' in s and "values ('TRF'," in s
    assert s.count('for i in 1 .. 50 loop') == 2 and 'if dsum <> csum then' in s
    assert s.count('update bk_account set balance') == 2
    # (it stops without NLS_LANG AL32UTF8: its Greek went in broken once, 9421, ORA-12713 in Report Builder)
    assert "not like '%.AL32UTF8'" in s and s.index("not like '%.AL32UTF8'") < s.index('insert into bk_entry')
    # only current and savings accounts: a credit to a loan outside its schedule was BK_CHECK «LOAN owed ..,
    # principal ..», the day not closed
    assert s.count("and product_id in (select id from bk_product where kind in ('CUR', 'SAV'))") == 2


def test_the_fix_of_the_demo_of_a_long_compensation():
    """db/FIX_SYMPSIFISTIKI.sql: the lines of the demo entries before on a loan, a card, a term deposit to current
    and savings accounts, the balances of both with them (debits = credits still); again: nothing"""
    s = open(os.path.join(HERE, '..', 'db', 'FIX_SYMPSIFISTIKI.sql'), encoding='utf-8').read()
    assert "not like '%.AL32UTF8'" in s and 'set define off' in s
    # (by the ASCII of its description: that of 9421 went in with its Greek broken -- by all of it, half the loans
    # were left)
    assert "e.kind = 'TRF' and e.descr like '% 100 %(lab)'" in s and "p.kind not in ('CUR', 'SAV')" in s
    assert 'Συμψηφιστική εγγραφή 100 γραμμών (lab)' in open(os.path.join(HERE, '..', 'db', 'DEMO_SYMPSIFISTIKI.sql'),
                                                         encoding='utf-8').read()
    for u in ('update bk_account set balance = balance - (l.credit - l.debit) where id = l.account_id',
              'update bk_account set balance = balance + (l.credit - l.debit) where id = acc',
              'update bk_line set account_id = acc where id = l.id'):
        assert u in s, u
    assert 'commit;' in s and 'from bk_check' in s


def test_the_dummy_entries_agree():
    """db/DEMO_DUMMY.sql: the dummy entries in fours (A -> B, B -> A, a deposit into A, the same out of A) on the same
    day; one in 10 A -> F, F -> A with F in another currency through FX_POS (as bk_core.transfer): each entry
    balanced in each currency, each account, the cash and FX_POS at the end of each day as before -- the same here"""
    s = open(os.path.join(HERE, '..', 'db', 'DEMO_DUMMY.sql'), encoding='utf-8').read()
    assert "not like '%.AL32UTF8'" in s and s.index("not like '%.AL32UTF8'") < s.index('insert into bk_entry')
    for f in ("p.kind in ('CUR', 'SAV')", "a.status = 'O' and a.currency = 'EUR'",
              "a.status = 'O' and a.currency <> 'EUR'", "d_to := trunc(bk_core.open_day, 'MM') - 1;",
              'round(10 + mod((qdone + level) * 7919, 99990) / 10, 2) x',
              'round(20 + mod((qdone + level) * 104729, 49990) / 10, 2) z', 'mod((qdone + level) * 7919, cnt) ia',
              'join bk_dummy_acc b on b.n = mod(g.ia + 1 + mod(g.q, cnt - 1), cnt) + 1',
              'f.n = mod(trunc(g.q / 10), greatest(fcnt, 1)) + 1', 'round(g.x * r.mid, f.decs)',
              "case when x.cur = 'EUR' then x.amt else round(x.amt / x.mid, 2) end bamt",
              "then 'FX_POS'", 'e0 + (g.q - 1) * 4 + t.t',
              "update bk_voucher_no set last_no = last_no + case grp when 'S' then 2 * mq else mq end",
              'start with limit value', 'from bk_check', 'rollback;', '-1653', '-1536', 'P_ENTRY='):
        assert f in s, f
    # (a rate on each day of each currency, as bk_core.fx_rate: the last one on or before it)
    assert 'max(r.mid) keep (dense_rank last order by r.day)' in s and 'r.day <= dd.d' in s
    # (the ids of the entries by q of all of them: never again in the next batch; the numbers by q in the batch,
    # with the counters read again in it)
    assert s.count('e0 + (g.q - 1) * 4 + t.t') == 2 and 'e0 + (g.q - qdone' not in s
    loop = s[s.index('while qdone < nq'):]
    assert loop.index("grp = 'S' for update") < loop.index('insert into bk_entry')
    # the same, here
    from collections import defaultdict
    for cnt in (2, 3, 7, 50):
        for fcnt in (0, 1, 4):
            for nd in (1, 5, 31):
                net = defaultdict(int)
                seen = set()
                ids = set()
                for qdone in (0, 200):
                    for q in range(qdone + 1, qdone + 201):
                        ia = (q * 7919) % cnt
                        ib = (ia + 1 + q % (cnt - 1)) % cnt
                        assert ia != ib
                        d = q % nd
                        x = round(10 + ((q * 7919) % 99990) / 10, 2)
                        z = round(20 + ((q * 104729) % 49990) / 10, 2)
                        assert x > 0 and z > 0
                        f = ('F', (q // 10) % fcnt) if fcnt and q % 10 == 0 else None
                        mid = 1.07 + d / 100 + (f[1] if f else 0)
                        y = round(x * mid, 2)
                        if f:
                            t12 = [[(ia, 'EUR', x), ('FX_POS', 'EUR', -x), ('FX_POS', 'X', y), (f, 'X', -y)],
                                   [(f, 'X', y), ('FX_POS', 'X', -y), ('FX_POS', 'EUR', x), (ia, 'EUR', -x)]]
                        else:
                            t12 = [[(ia, 'EUR', x), (ib, 'EUR', -x)], [(ib, 'EUR', x), (ia, 'EUR', -x)]]
                        entries = t12 + [[('CASH', 'EUR', z), (ia, 'EUR', -z)], [(ia, 'EUR', z), ('CASH', 'EUR', -z)]]
                        for t, lines in enumerate(entries, 1):
                            e = (q - 1) * 4 + t
                            assert e not in ids
                            ids.add(e)
                            bal = defaultdict(int)
                            for i, (acc, cur, amt) in enumerate(lines, 1):
                                assert (amt > 0) == (i % 2 == 1)      # (s odd the debit)
                                bal[cur] += round(amt * 100)
                                net[(acc, cur, d)] += round(amt * 100)
                            assert all(v == 0 for v in bal.values())
                        k = q - qdone
                        vs, vr, vp = qdone * 2, qdone, qdone
                        for v in (('S', vs + 2 * k - 1), ('S', vs + 2 * k), ('R', vr + k), ('P', vp + k)):
                            assert v not in seen
                            seen.add(v)
                assert all(v == 0 for v in net.values())
    d = open(os.path.join(HERE, '..', 'db', 'DEMO_DUMMY_DROP.sql'), encoding='utf-8').read()
    assert "descr like '%(dummy)'" in d and 'from bk_check' in d
    assert s.count("(dummy)'") == 6


def test_the_words_of_the_voucher_fit_the_client():
    """bk_report.voucher_text: its words in the character set of the client (Report Builder on Windows: a letter it
    has not was ORA-12713 in cf_v_line6formula); the branch of the account when the entry has none (e-banking)"""
    s = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    body = s[s.index('  function voucher_text1(p_key varchar2, p_entry_id number) return varchar2 is'):]
    body = body[:body.index('\n  end;')]
    assert "sys_context('userenv', 'language')" in body and 'convert(convert(t, cs, db), db, cs)' in body
    assert 'voucher_text0(p_key, p_entry_id)' in body
    # (a letter of 4 bytes, an emoji, «?» always: even with AL32UTF8 on both sides, ORA-12713 in Report Builder)
    assert "o := o || case when lengthb(c) > 3 then '?'" in body
    # (a letter the Greek of Windows has not, «?»: the «×» of the line 4 was ORA-12713 in cf_v_line4formula)
    assert "convert(convert(c, 'EL8MSWIN1253', db), db, 'EL8MSWIN1253')" in body
    import re
    vl = s[s.index('  function voucher_line('):]
    vl = vl[:vl.index('\n  end;')]
    for lit in re.findall(r"'([^']*)'", vl):
        for c in lit:
            assert ord(c) < 128 or c.encode('cp1253', 'ignore'), (lit, c)
    assert body.index('lengthb(c) > 3') < body.index('if cs is null or cs = db then')
    t0 = s[s.index('  function voucher_text0('):]
    assert 'acc := voucher_account(e.id);' in t0[:t0.index('g := case')]


def test_the_voucher_is_not_slow():
    """voucher_list: two selects (with an OR of the entry and the day no index: all of BK_ENTRY and BK_LINE read,
    twice a voucher); its words and the number of its attached kept for the entry (some 50 formulas, a format trigger
    at each page), for 30 seconds (a change of the entry seen at the next run)"""
    s = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    body = s[s.index('create or replace package body bk_report'):]
    vl = body[body.index('  function voucher_list('):]
    vl = vl[:vl.index('\n  end;')]
    code = '\n'.join(x.split('--')[0] for x in vl.lower().splitlines())
    assert ' or ' not in code.replace('(p_branch is null or', '')
    assert 'where e.id = p_entry' in vl and 'where e.book_date = d' in vl
    vt = body[body.index('  function voucher_text(p_key varchar2, p_entry_id number) return varchar2 is'):]
    vt = vt[:vt.index('\n  end;')]
    assert 'g_txt(k) := voucher_text1(p_key, p_entry_id);' in vt and 'sysdate - g_kept_at >= c_keep' in vt
    ac = body[body.index('  function attach_count('):]
    ac = ac[:ac.index('\n  end;')]
    assert 'return g_att_count;' in ac and 'sysdate - g_kept_at < c_keep' in ac
    # (the cache before its users: a variable of the body after a function, PLS-00103)
    assert body.index('g_txt t_txt;') < body.index('  function money(')


def test_the_total_between_two_rules():
    """the total between two solid rules from side to side of the box (B_26 over it, closing the lines; B_41 under
    it): no «!», no dashes of PAY_40 -- as rules of their own they were a step lower than B_26 in the PDF"""
    xml = open(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml'), encoding='ascii').read()
    assert 'dashStyle' not in xml
    root = ET.fromstring(xml)
    assert not [ln for ln in root.iter('line') if re.match(r'B_(8|10)_', ln.get('name'))]
    for n in ('B_8', 'B_9', 'B_10'):
        assert root.find('.//*[@name="%s"]' % n) is None, n
    ys = {}
    for n in ('B_26', 'B_41'):
        ln = root.find('.//line[@name="%s"]' % n)
        g = ln.find('geometryInfo')
        assert abs(float(g.get('x')) - mkreports.M1_X) < 1e-5, n
        assert abs(float(g.get('x')) + float(g.get('width')) - (mkreports.M1_X + mkreports.M1_W)) < 1e-5, n
        assert ln.find('visualSettings').get('linePattern') == 'solid'
        a = ln.find('advancedLayout')
        assert a.get('printObjectOnPage') == 'lastPage' and a.find('anchor').get('parentObjectName') == 'M_1_GRPFR'
        ys[n] = float(g.get('y'))
    tot = root.find('.//field[@name="F_TOTAL_EUR"]/geometryInfo')
    words = root.find('.//field[@name="F_WORDS_EUR"]/geometryInfo')
    assert ys['B_26'] < float(tot.get('y')) and float(tot.get('y')) + float(tot.get('height')) < ys['B_41']
    assert ys['B_41'] < float(words.get('y'))


def test_the_time_of_a_voucher():
    """time_voucher.sh: each part of a slow voucher timed (the database, the Reports Server, its engine); the number
    of the title counted in an index (book_date, kind, id), not in the rows of the year"""
    t = open(os.path.join(HERE, '..', 'reports', 'time_voucher.sh'), encoding='utf-8').read()
    for s in ('bk_report.voucher_rows', 'bk_report.attach_rows', 'bk_report.voucher_text', 'showenv', 'rwserver.conf',
              'destype=cache&desformat=PDF'):
        assert s in t, s
    assert os.access(os.path.join(HERE, '..', 'reports', 'time_voucher.sh'), os.X_OK)
    # what it got: a PDF, or the page of an error of Reports (http 200 too; 5484 bytes in 0.005 s was no run)
    assert '"%PDF"' in t and 'NOT a PDF' in t
    tables = open(os.path.join(HERE, '..', 'db', 'BK_TABLES.sql'), encoding='utf-8').read()
    assert 'drop index if exists bk_entry_book_kind_ix;' in tables


def test_the_number_of_a_voucher_given_once():
    """ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ: 49 -- given when the entry is written (the trigger bk_entry_voucher_no, from the counter
    of its year and group BK_VOUCHER_NO) and kept in it, not counted at each print: a count of the entries of the
    year before it was 10 s to minutes a print with a billion of them. The entries before it numbered once by their
    order; one number once a year and group; its index not on a function (replaced at each install: ORA-30554)"""
    t = open(os.path.join(HERE, '..', 'db', 'BK_TABLES.sql'), encoding='utf-8').read()
    r = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    title = r[r.index("      when 'TITLE' then"):r.index("      when 'STORE' then")]
    assert 'n := e.voucher_no;' in title and 'count(' not in title and 'from bk_entry' not in title
    assert "add_('BK_ENTRY', 'VOUCHER_NO', 'voucher_no number');" in t
    assert 'create table if not exists bk_voucher_no (' in t
    trig = t[t.index('create or replace trigger bk_entry_voucher_no'):]
    trig = trig[:trig.index('\n/\n')]
    assert 'before insert on bk_entry for each row' in trig and 'when (new.voucher_no is null)' in trig
    assert 'update bk_voucher_no set last_no = last_no + 1 where year = y and grp = g returning last_no into n;' in trig
    assert 'when dup_val_on_index then' in trig and ':new.voucher_no := n;' in trig
    # (the entries before it: numbered before the trigger is made, the counters from them)
    assert t.index('when matched then update set e.voucher_no = v.no;') < t.index('create or replace trigger')
    uk = t[t.index('create unique index if not exists bk_entry_voucher_uk'):]
    uk = uk[:uk.index(';')]
    assert 'bk_voucher_grp' not in uk and 'voucher_no' in uk
    # the load of the bench: its numbers given by itself, the counter after (no trigger a row)
    b = open(os.path.join(HERE, '..', 'db', 'BK_BENCH.sql'), encoding='utf-8').read()
    assert b.count('descr, channel, voucher_no)') == 2 and 'merge into bk_voucher_no c' in b
    u = open(os.path.join(HERE, '..', 'db', 'UNINSTALL.sql'), encoding='utf-8').read()
    assert 'drop table if exists bk_voucher_no purge;' in u


def test_the_running_totals_in_the_columns_of_the_amounts():
    """a line in its columns, no drachmas: the account (its name on the 2nd row, under it), Χ/Π, ΧΡΕΩΣΗ, ΠΙΣΤΩΣΗ,
    ΠΡΟΟΔ. ΧΡΕΩΣΗ, ΠΡΟΟΔ. ΠΙΣΤΩΣΗ, ΥΠΟΛΟΙΠΟ (running debit - running credit); each column from its heading to the
    totals of the page (debit, credit), the running ones and «ΑΠΟ / ΣΕ ΜΕΤΑΦΟΡΑ» (running, balance), the total"""
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    g = {f.get('name'): f.find('geometryInfo') for f in root.iter('field')}
    x = lambda n: (round(float(g[n].get('x')), 4), round(float(g[n].get('width')), 4))  # noqa: E731
    y = lambda n: round(float(g[n].get('y')), 4)  # noqa: E731
    src = {f.get('name'): f.get('source') for f in root.iter('field')}
    mask = {f.get('name'): f.get('formatMask') for f in root.iter('field')}
    cols = [('F_H_DEBIT', 'F_DEBIT', 'F_PG_SUMS_D', 'F_TOTAL_EUR'),
            ('F_H_CREDIT', 'F_CREDIT', 'F_PG_SUMS_C', 'F_TOTAL_CR'),
            ('F_H_PROOD_D', 'F_H_RUN_D', 'F_CUM_DEBIT', 'F_RUN_SUMS_D', 'F_CARRY_DEBIT', 'F_TO_CARRY_D'),
            ('F_H_PROOD_C', 'F_H_RUN_C', 'F_CUM_CREDIT', 'F_RUN_SUMS_C', 'F_CARRY_CREDIT', 'F_TO_CARRY_C'),
            ('F_H_BAL', 'F_BAL', 'F_RUN_SUMS_B', 'F_CARRY_BAL', 'F_TO_CARRY_B')]
    for col in cols:
        assert len({x(n) for n in col}) == 1, col
    # left to right, one beside the other, in the box
    xs = [x(c[0]) for c in cols]
    assert all(a[0] + a[1] <= b[0] + 1e-6 for a, b in zip(xs, xs[1:])) and xs[-1][0] + xs[-1][1] <= 0.13513 + 6.67737
    assert x('F_CODE')[0] + x('F_CODE')[1] <= x('F_AXIA')[0] <= x('F_AXIA')[0] + x('F_AXIA')[1] <= xs[0][0]
    # the 1st row of a line: all its amounts; the 2nd: its name under its account
    row1 = {y(n) for n in ('F_CODE', 'F_AXIA', 'F_DEBIT', 'F_CREDIT', 'F_CUM_DEBIT', 'F_CUM_CREDIT', 'F_BAL')}
    assert len(row1) == 1 and y('F_DESCR') > row1.pop() and x('F_DESCR')[0] == x('F_CODE')[0]
    # ... and, when the line is not in euro, its 2nd currency for information: its code under Χ/Π, its amount under
    # its debit or credit (no running ones of it)
    row2 = {y(n) for n in ('F_DESCR', 'F_CUR', 'F_DEBIT_CUR', 'F_CREDIT_CUR')}
    assert len(row2) == 1
    assert x('F_CUR') == x('F_AXIA') and x('F_DEBIT_CUR') == x('F_DEBIT') and x('F_CREDIT_CUR') == x('F_CREDIT')
    assert x('F_DESCR')[0] + x('F_DESCR')[1] <= x('F_CUR')[0]
    assert (src['F_CUR'], src['F_DEBIT_CUR'], src['F_CREDIT_CUR']) == ('CUR', 'DEBIT_CUR', 'CREDIT_CUR')
    assert 'r.cur, r.debit_cur, r.credit_cur, r.rate' in root.find('.//dataSource[@name="Q_1"]/select').text
    # ... and its rate of the day under the running debit and credit (of euro only: empty on the 2nd row)
    assert src['F_RATE'] == 'RATE' and y('F_RATE') == y('F_CUR') and x('F_RATE')[0] == x('F_CUM_DEBIT')[0]
    assert x('F_RATE')[0] + x('F_RATE')[1] <= x('F_CUM_CREDIT')[0] + x('F_CUM_CREDIT')[1] + 1e-6
    assert x('F_RATE')[1] >= len('ΙΣΟΤ. 162,345678') * 0.1
    assert 'substr(r.axia, 1, 1) axia' in root.find('.//dataSource[@name="Q_1"]/select').text
    # debit and credit of the line empty where it has none (not 0,00); the balance with its minus after it
    assert (src['F_DEBIT'], src['F_CREDIT'], src['F_BAL']) == ('DEBIT_V', 'CREDIT_V', 'BAL')
    assert mask['F_BAL'] == mask['F_RUN_SUMS_B'] == 'NNNGNNNGNN0D00MI'
    sel = root.find('.//dataSource[@name="Q_1"]/select').text
    assert 'r.cum_debit - r.cum_credit bal' in sel and 'r.prior_debit - r.prior_credit prior_bal' in sel
    sums = {e.get('name'): (e.get('source'), e.get('function')) for e in root.iter('summary')}
    assert sums['CS_RUN_BAL'] == ('BAL', 'last') and sums['CS_CARRY_BAL'] == ('PRIOR_BAL', 'first')
    # no drachmas: no column, no total, no words of them
    xml = open(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml'), encoding='ascii').read()
    for gone in ('GRD', 'DRX', 'F_AMOUNT', 'H_EUR'):
        assert gone not in xml, gone
    assert root.find('.//frame[@name="M_3"]/field[@name="F_H_RUN_D"]') is not None
    s = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    for k, w in (('H_DEBIT', 'ΧΡΕΩΣΗ'), ('H_CREDIT', 'ΠΙΣΤΩΣΗ'), ('H_PROOD', 'ΠΡΟΟΔ.'), ('H_BAL', 'ΥΠΟΛΟΙΠΟ'),
                 ('H_RUN_D', 'ΧΡΕΩΣΗ'), ('H_RUN_C', 'ΠΙΣΤΩΣΗ')):
        assert "when '%s' then return '%s';" % (k, w) in s, k


# the attributes of each element of the XML of Reports that its rwconverter and Report Builder took (PAY_40 and
# the reports of here): another one, unknown to its DTD, is REP-6106 only there (dashStyle) -- here at once
REPORTS_XML_ATTRS = {
    'advancedLayout': ['basePrintingOn', 'formatTrigger', 'printObjectOnPage'],
    'anchor': ['childEdgePercent', 'childEdgeType', 'parentEdgePercent', 'parentObjectName'],
    'body': ['height', 'width'],
    'data': [],
    'dataDescriptor': ['descriptiveExpression', 'expression', 'order', 'width'],
    'dataItem': ['columnOrder', 'datatype', 'defaultLabel', 'name', 'width'],
    'dataSource': ['name'],
    'field': ['alignment', 'formatMask', 'minWidowLines', 'name', 'source', 'spacing'],
    'font': ['bold', 'face', 'size'],
    'formula': ['datatype', 'name', 'source', 'width'],
    'frame': ['name'],
    'function': ['name', 'returnType'],
    'generalLayout': ['horizontalElasticity', 'pageProtect', 'verticalElasticity'],
    'geometryInfo': ['height', 'width', 'x', 'y'],
    'group': ['name'],
    'layout': [],
    'line': ['arrow', 'name'],
    'link': ['childColumn', 'childQuery', 'condition', 'parentColumn', 'parentGroup', 'sqlClause'],
    'location': ['x', 'y'],
    'margin': [],
    'point': ['x', 'y'],
    'points': [],
    'programUnits': [],
    'repeatingFrame': ['columnMode', 'maxRecordsPerPage', 'minWidowRecords', 'name', 'printDirection', 'source'],
    'report': ['DTDVersion', 'name', 'unitOfMeasurement'],
    'reportPrivate': ['defaultReportType', 'templateName', 'versionFlags2'],
    'section': ['height', 'name', 'width'],
    'select': [],
    'string': [],
    'summary': ['compute', 'function', 'name', 'precision', 'reset', 'scale', 'source', 'width'],
    'text': ['minWidowLines', 'name'],
    'textSegment': [],
    'textSettings': ['spacing'],
    'textSource': [],
    'userParameter': ['datatype', 'initialValue', 'name', 'width'],
    'visualSettings': ['fillBackgroundColor', 'linePattern', 'lineWidth'],
}


def test_the_xml_of_the_reports_has_only_attributes_reports_knows():
    for path in sorted(glob.glob(os.path.join(HERE, '..', 'reports', '*.xml'))):
        for e in ET.parse(path).getroot().iter():
            assert e.tag in REPORTS_XML_ATTRS, (os.path.basename(path), e.tag)
            extra = set(e.attrib) - set(REPORTS_XML_ATTRS[e.tag])
            assert not extra, (os.path.basename(path), e.tag, e.get('name'), extra)


def test_the_voucher_on_all_its_pages_and_its_attached_after():
    """M_1 (the box, the head) on all the pages of a voucher, not its first only; the attached (M_2_GRPFR2) anchored
    under M_1: after its last page, not on its 2nd between its lines. On the server Courier for Courier New (the
    metrics of the engine: "Courier New" was DeviceFont10cpi, no Greek, all cut)"""
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    assert root.find('.//frame[@name="M_1"]/advancedLayout').get('printObjectOnPage') == 'allPage'
    # the attached in the trailer, not in R_2: there M_1 was on their pages too (REP-1814 «horizontally and vertically
    # cannot fit within location R_4»), or they over its head
    assert root.find('.//section[@name="main"]//frame[@name="M_2_GRPFR2"]') is None
    assert root.find('.//section[@name="trailer"]/body/frame[@name="M_2_GRPFR2"]') is not None
    b = open(os.path.join(HERE, '..', 'reports', 'build_reports.sh'), encoding='utf-8').read()
    assert """sed 's/face="Courier New"/face="Courier"/g' "$xml" > "$srv\"""" in b
    assert b.index('xml=$srv') < b.index('conv yes')


def test_the_carry_from_the_page_before():
    """«ΑΠΟ ΜΕΤΑΦΟΡΑ» over the lines on all pages but the first: the running totals before the first line of the page
    (summaries «first» of PRIOR_DEBIT/CREDIT reset by page), in the columns of the running totals; R_1 lower for it,
    its 5 lines a page still in their frame"""
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    sums = {x.get('name'): x for x in root.iter('summary')}
    for n, src in (('CS_CARRY_DEBIT', 'PRIOR_DEBIT'), ('CS_CARRY_CREDIT', 'PRIOR_CREDIT')):
        assert (sums[n].get('source'), sums[n].get('function'), sums[n].get('reset')) == (src, 'first', 'page')
    assert 'r.prior_debit' in root.find('.//dataSource[@name="Q_1"]/select').text
    g = {f.get('name'): f for f in root.iter('field')}
    grp = root.find('.//frame[@name="M_1_GRPFR"]')
    for n in ('F_FROM_CARRY', 'F_CARRY_DEBIT', 'F_CARRY_CREDIT'):
        assert grp.find('field[@name="%s"]' % n) is not None, n
        assert g[n].find('advancedLayout').get('printObjectOnPage') == 'allButFirstPage', n
    x = lambda n: g[n].find('geometryInfo').get('x')  # noqa: E731
    assert x('F_CARRY_DEBIT') == x('F_CUM_DEBIT') and x('F_CARRY_CREDIT') == x('F_CUM_CREDIT')
    carry = g['F_FROM_CARRY'].find('geometryInfo')
    r1 = root.find('.//repeatingFrame[@name="R_1"]/geometryInfo')
    f = grp.find('geometryInfo')
    assert float(carry.get('y')) + float(carry.get('height')) <= float(r1.get('y'))
    assert float(r1.get('y')) + 5 * float(r1.get('height')) <= float(f.get('y')) + float(f.get('height'))


def test_the_carry_to_the_next_page():
    """«ΣΕ ΜΕΤΑΦΟΡΑ» right under the lines on all pages but the last: the running totals of the page, in their
    columns, anchored to the frame of the lines and printed by it (REP-1216), before the place of the total"""
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    g = {f.get('name'): f for f in root.iter('field')}
    m1 = root.find('.//frame[@name="M_1"]')
    for n, src in (('F_TO_CARRY_D', 'CS_RUN_DEBIT'), ('F_TO_CARRY_C', 'CS_RUN_CREDIT'), ('F_TO_CARRY', 'CF_R_TO_CARRY')):
        assert m1.find('field[@name="%s"]' % n) is not None and g[n].get('source') == src, n
        a = g[n].find('advancedLayout')
        assert (a.get('printObjectOnPage'), a.get('basePrintingOn'), a.find('anchor').get('parentObjectName')) == \
            ('allButLastPage', 'anchoringObject', 'M_1_GRPFR'), n
    x = lambda n: g[n].find('geometryInfo').get('x')  # noqa: E731
    assert x('F_TO_CARRY_D') == x('F_CUM_DEBIT') and x('F_TO_CARRY_C') == x('F_CUM_CREDIT')
    y = float(g['F_TO_CARRY'].find('geometryInfo').get('y'))
    f = root.find('.//frame[@name="M_1_GRPFR"]/geometryInfo')
    assert float(f.get('y')) + float(f.get('height')) <= y
    assert y + 0.125 <= float(g['F_TOTAL_EUR'].find('geometryInfo').get('y'))


def test_the_words_of_the_pages_but_the_last_are_of_the_report():
    """ΣΕ ΜΕΤΑΦΟΡΑ and ΣΥΝΕΧΙΖΕΤΑΙ: formulas of the report (outside the groups), as the totals of the page beside them
    (formulas of G_ENT there: not printed, their amounts were)"""
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    data = root.find('data')
    for k in ('TO_CARRY', 'CONTINUES'):
        assert data.find('formula[@name="CF_R_%s"]' % k) is not None, k
    g = {f.get('name'): f.get('source') for f in root.iter('field')}
    assert g['F_CONTINUES'] == 'CF_R_CONTINUES' and g['F_TO_CARRY'] == 'CF_R_TO_CARRY'
    funcs = {f.get('name'): f.find('textSource').text for f in root.iter('function')}
    assert "bk_report.voucher_text('TO_CARRY', 0)" in funcs['cf_r_to_carryformula']


def test_the_words_of_the_totals_fit_even_a_wide_font():
    """ΣΥΝΟΛΑ ΣΕΛΙΔΑΣ, ΠΡΟΟΔΕΥΤΙΚΑ ΣΥΝΟΛΑ, ΣΕ/ΑΠΟ ΜΕΤΑΦΟΡΑ, ΣΥΝΕΧΙΖΕΤΑΙ: in their fields even at 10 letters a inch (the PDF
    of Report Builder: «... (ΧΡΕΩΣΗ / ΠΙΣΤΩΣΗ)» was REP-1814 in F_RUN_SUMS)"""
    import re
    s = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    words = dict(re.findall(r"when '([A-Z_]+)' then return '([^']*)';", s))
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    g = {f.get('source'): float(f.find('geometryInfo').get('width')) for f in root.iter('field')}
    for k in ('PG_SUMS', 'RUN_SUMS', 'TO_CARRY', 'FROM_CARRY', 'CONTINUES'):
        w = g.get('CF_V_' + k, g.get('CF_R_' + k))
        assert len(words[k]) * 0.1 <= w, (k, words[k], w)


def test_all_the_words_of_the_voucher_fit_even_a_wide_font():
    """every field of a word of BK_REPORT in BK_VOUCHER (not those named above alone: F_AITIOL was REP-1814 in the PDF
    of Report Builder after them): its word at 10 letters a inch in it (in its frame: the test of the frames)"""
    import re
    s = open(os.path.join(HERE, '..', 'db', 'BK_REPORT.sql'), encoding='utf-8').read()
    words = dict(re.findall(r"when '([A-Z_]+)' then return '([^']*)';", s))
    root = ET.parse(os.path.join(HERE, '..', 'reports', 'BK_VOUCHER.xml')).getroot()
    n = 0
    for f in root.iter('field'):
        m = re.match(r'CF_[VRA]_([A-Z_0-9]+)$', f.get('source') or '')
        if not m or m.group(1) not in words:
            continue
        g = f.find('geometryInfo')
        w = float(g.get('width'))
        assert len(words[m.group(1)]) * 0.1 <= w + 1e-6, (f.get('name'), words[m.group(1)], w)
        n += 1
    assert n > 20, n


def test_the_pdf_fonts_of_report_builder_on_windows():
    """windows/builder_pdf_fonts.ps1: the PDF of Report Builder with cour.ttf for Courier New (and its bold first),
    no alias of it in [ Global ], the fonts of Windows in REPORTS_PATH; ASCII (Windows PowerShell 5: ANSI)"""
    raw = open(os.path.join(HERE, '..', 'windows', 'builder_pdf_fonts.ps1'), 'rb').read()
    raw.decode('ascii')
    t = raw.decode('ascii')
    assert """'"Courier New"...Bold' = 'courbd.ttf'; '"Courier New"' = 'cour.ttf'""" in t
    assert t.index('"Courier New"...Bold') < t.index("'\"Courier New\"' = 'cour.ttf'")
    for s in ("$section -eq 'Global'", "PDF:Subset", "'REPORTS_PATH'", "REPORTS_ENHANCED_SUBSET", '.bak', '-Check'):
        assert s in t, s
