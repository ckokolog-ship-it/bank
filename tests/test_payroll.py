"""test_payroll.py -- the payroll (db/PY_*.sql): its formulas (what they may say, as py_core.check_formula: the same
regular expressions here), its tax by the scale of 2026 (by hand: the numbers of a payslip), the formulas of
PY_BASE all allowed and in an order with no circle; with BANK_DSN, in the database: a formula of SQL refused, a circle
refused, a month calculated, its net its earnings less its deductions, PY_CHECK empty."""
import os
import re

import pytest

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, '..', 'db')


def read(name):
    return open(os.path.join(DB, name), encoding='utf-8').read()


WORDS = ('ROUND|LEAST|GREATEST|ABS|TRUNC|NVL|CASE|WHEN|THEN|ELSE|END|AND|OR|NOT'
         '|SALARY|HOURS_WEEK|CHILDREN|WORKED_HOURS|NIGHT_HOURS|SUNDAY_HOURS|OVT_HOURS_YEAR|SERVICE_DAYS|SERVICE_YEARS|SERVICE_CY|CY_MONTHS|MONTH|OWED_BACK|FMY_AVG|FMY')


def allowed(formula):
    """py_core.check_formula, the same steps: all of it taken away, nothing left"""
    f = formula.upper()
    if '--' in f or '/*' in f or ';' in f:
        return False
    f = re.sub(r"P\('[A-Z][A-Z0-9_]{0,29}'\)", ' ', f)
    f = re.sub(r"IN_WY\('[A-Z][A-Z0-9_]{0,29}'\)", ' ', f)
    f = re.sub(r"IN_12M\('[A-Z][A-Z0-9_]{0,29}'\)", ' ', f)
    f = re.sub(r"IN_Y\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]{1,2})?\)", ' ', f)
    f = re.sub(r'(^|[^A-Z0-9_])LAST_Y\([0-9]{1,4}\)', r'\1 ', f)
    f = re.sub(r"IN\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)", ' ', f)
    f = re.sub(r"(^|[^A-Z0-9_])C\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)", r'\1 ', f)
    f = re.sub(r"(^|[^A-Z0-9_])T\('[A-Z][A-Z0-9_]{0,29}'\s*,", r'\1 ', f)
    f = re.sub(r"(^|[^A-Z0-9_])(SCALE|BAND)\('[A-Z][A-Z0-9_]{0,29}'\s*,", r'\1 ', f)
    f = re.sub(r'\[[0-9]{1,4}\]', ' ', f)
    for _ in range(2):
        f = re.sub(r'(^|[^A-Z0-9_])(%s)([^A-Z0-9_]|$)' % WORDS, r'\1 \3', f)
    f = re.sub(r'[0-9]+(\.[0-9]+)?', ' ', f)
    f = re.sub(r'[-+*/(),<>=\s]', '', f)
    return f == ''


def test_the_steps_of_the_check_are_those_of_the_package():
    s = read('PY_CORE.sql')
    body = s[s.index('  procedure check_formula(p_formula varchar2) is'):]
    body = body[:body.index('\n  end;')]
    for r in (r"q'[P\('[A-Z][A-Z0-9_]{0,29}'\)]'", r"q'[IN\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)]'",
              r"'\[[0-9]{1,4}\]'", "'[0-9]+(\\.[0-9]+)?'", "'[-+*/(),<>=[:space:]]'",
              "instr(f, '--') > 0 or instr(f, '/*') > 0 or instr(f, ';') > 0",
              r"q'[(^|[^A-Z0-9_])C\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)]', '\1 '",
              r"q'[(^|[^A-Z0-9_])T\('[A-Z][A-Z0-9_]{0,29}'\s*,]', '\1 '"):
        assert r in body, r
    assert "'(^|[^A-Z0-9_])(ROUND|LEAST|GREATEST|ABS|TRUNC|NVL|CASE|WHEN|THEN|ELSE|END|AND|OR|NOT'" in body
    assert "'|SALARY|HOURS_WEEK|CHILDREN|WORKED_HOURS|NIGHT_HOURS|SUNDAY_HOURS|OVT_HOURS_YEAR'\n" \
           "                             || '|SERVICE_DAYS|SERVICE_YEARS|SERVICE_CY|CY_MONTHS|MONTH|OWED_BACK|FMY_AVG|FMY)'" in body
    assert r"q'[IN_WY\('[A-Z][A-Z0-9_]{0,29}'\)]', ' '" in body
    sq = s[s.rindex('  function to_sql('):]
    sq = sq[:sq.index('\n  end;')]
    assert "|SUNDAY_HOURS'\n                             || '|OVT_HOURS_YEAR|SERVICE_DAYS|SERVICE_YEARS'\n" \
           "                             || '|SERVICE_CY|CY_MONTHS|MONTH|OWED_BACK)'" in sq
    assert r"q'[IN_WY\('([A-Z][A-Z0-9_]{0,29})'\)]', ':W_\1'" in sq
    assert "'([^A-Z0-9_]|$)', '\\1 \\3'" in body
    # (no lookahead: Oracle has none)
    assert '(?=' not in s


@pytest.mark.parametrize('f', [
    'SALARY', "ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)", "IN('RATIO', 1) * SALARY / 2",
    "ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)", "CASE WHEN [100] > 1000 THEN 1 ELSE 0 END",
    "ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)", 'NVL([110], 0) + ABS(-2.5)',
    "C('MK')", "C('MK', 1) * 2", "T('BASIC', C('CATEGORY'), C('MK'))", "T('SALARY', 1) + T('FAM', CHILDREN, 0)",
    "ROUND(T('BASIC', C('CAT', 1), GREATEST(1, C('MK'))) * 1.1, 2)",
    "ROUND(SCALE('TAX', [350] * 14, CHILDREN) / 14, 2)", "[200] * BAND('SOL', [200] * 12)", "SCALE('X', 1) + BAND('Y', 2, 3)"])
def test_a_formula_allowed(f):
    assert allowed(f), f


@pytest.mark.parametrize('f', [
    '(select 1 from dual)', "1; drop table py_run", "[100] -- x", "SALARYX", "P('X') || 'a'",
    "dbms_random.value", "IN('X', 'a')", "[100] /* x */", "py_core.fmy_annual(1, 2, 3)", "SALARY.X",
    "P('x' || 1)", "1 FROM bk_account", ":SALARY", "chr(65)", "T('BASIC')", "C('MK', 'a')", "XT('A', 1)",
    "C('A') || 'x'", "T('A' || 'B', 1)", "CT('A', 1)", "C(1)", "SCALE('X')", "XSCALE('A', 1)", "BAND(1, 2)"])
def test_a_formula_refused(f):
    assert not allowed(f), f


def scale_2026():
    """the scale and the reduction of PY_BASE"""
    s = read('PY_BASE.sql')
    rows = re.findall(r'^  \((\d), (\d+), ([0-9.]+)\)', s[s.index('insert into py_tax_scale'):
                                                          s.index('insert into py_tax_reduction')], re.M)
    scale = {}
    for c, b, r in rows:
        scale.setdefault(int(c), []).append((float(b), float(r)))
    red = dict((int(c), float(a)) for c, a in re.findall(r'^  \((\d), (\d+)\)', s[s.index('insert into py_tax_reduction'):
                                                                                   s.index('insert into py_item')], re.M))
    return scale, red


def fmy(x, children=0):
    """py_core.fmy_annual, by hand"""
    scale, red = scale_2026()
    rows = scale[min(children, max(scale))]
    tax = 0
    for i, (b, r) in enumerate(rows):
        to = rows[i + 1][0] if i + 1 < len(rows) else x
        if x > b:
            tax += r * (min(x, to) - b)
    cmax = max(red)
    rd = red[min(children, cmax)] + max(0, children - cmax) * 220
    rd = max(0, rd - max(0, x - 12000) * 0.02)
    return round(max(0, tax - rd), 2)


def test_the_scale_of_2026():
    scale, red = scale_2026()
    assert [r for _, r in scale[0]] == [.09, .20, .26, .34, .39, .44]
    assert [b for b, _ in scale[0]] == [0, 10000, 20000, 30000, 40000, 60000]
    assert [r for _, r in scale[1]][1:3] == [.18, .24] and [r for _, r in scale[3]][1:3] == [.09, .20]
    assert red == {0: 777, 1: 900, 2: 1120, 3: 1340, 4: 1580, 5: 1780}
    # a salary of 1.200 € a month, no children: ΕΦΚΑ 13,37% 160,44; taxable 1.039,56 x 14 = 14.553,84; tax by the
    # scale 900 + 20% of 4.553,84 = 1.810,768, less the reduction 777 - 2% of 2.553,84 = 725,9232: 1.084,84 a year,
    # 77,49 a month; net 1.200 - 160,44 - 77,49 = 962,07
    efka = round(1200 * 0.1337, 2)
    assert efka == 160.44
    annual = (1200 - efka) * 14
    assert fmy(annual) == 1084.84
    assert round(fmy(annual) / 14, 2) == 77.49
    # under the reduction: no tax
    assert fmy(8000) == 0
    # with 2 children: 16% in the 2nd band, a reduction of 1.120
    assert fmy(annual, 2) == round(900 + 0.16 * (annual - 10000) - (1120 - 0.02 * (annual - 12000)), 2)


def base_formulas():
    s = read('PY_BASE.sql')
    ins = s[s.index('insert into py_type_item'):s.index('-- (the formulas of before')]
    by_type = {}
    for t, i, f in re.findall(r"^  \((\d+), (\d+), q'\[(.*)\]'\)", ins, re.M):
        by_type.setdefault(int(t), {})[int(i)] = f
    return s, by_type


def test_the_formulas_of_the_base():
    s, by_type = base_formulas()
    # the regular 35 items (7 of the sickness, 7 of the maternity, 7 of the leave, the back deductions kept), the overtime 10, the rest 9
    # (the leave allowance 10: its days of leave), the severance pay 12, the leave not taken 12
    assert [len(by_type[t]) for t in range(1, 11)] == [35, 10, 9, 9, 9, 10, 12, 12, 11, 9]
    kinds = dict((int(c), k) for c, k in re.findall(r"^  \((\d+), '[^']*', '([EDCI])'\)", s, re.M))
    for t, items in by_type.items():
        for f in items.values():
            assert allowed(f), f
        # each reads items of its own type, in an order with no circle (as py_core.check_type)
        done = set()
        while len(done) < len(items):
            ready = [i for i, f in items.items() if i not in done
                     and all(int(r) in done for r in re.findall(r'\[(\d+)\]', f))]
            assert ready, (t, items)
            done |= set(ready)
        for f in items.values():
            assert all(int(r) in items for r in re.findall(r'\[(\d+)\]', f))
        # the net: its earnings less its deductions; the ΕΦΚΑ on the insured earnings (210)
        earn = [i for i in items if kinds[i] == 'E']
        ded = [i for i in items if kinds[i] == 'D']
        # (the regular: also what it owes of back deductions, 260)
        assert sorted(ded) == ([260, 310, 400] if t == 1 else [310, 400])
        assert items[900] == ('[200] - [310] - [400] - [260]' if t == 1 else '[200] - [310] - [400]')
        assert sorted(int(r) for r in re.findall(r'\[(\d+)\]', items[200])) == sorted(earn)
        assert len(earn) == (9 if t == 1 else 2 if t in (7, 8) else 1)
        # (the severance pay: no ΕΦΚΑ)
        assert ('[210]' in items[310] and '[210]' in items[320]) if t != 7 else items[310] == items[320] == '0'
    # the tax of each type: by the scale (1), 20% apart (overtime), 25% (bonus), the gifts on the income of the year
    assert by_type[1][400] == "ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)"
    assert by_type[2][400] == "ROUND([350] * P('SEP_TAX'), 2)"
    assert by_type[3][400] == "ROUND([350] * P('BONUS_TAX'), 2)"
    # (the έκτακτες παροχές: by the scale on the income of the year, as the payslips of the payroll offices)
    assert by_type[10][135] == "IN('AMOUNT')" and by_type[10][400] == "ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)"
    # (the gifts, the leave allowance: as a salary of their month)
    for t in (4, 5, 6):
        assert by_type[t][400] == by_type[1][400]
    for t in (8,):
        assert by_type[t][400] == ("ROUND([350] * FMY_AVG((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG'))"
                                   " * P('PAYS_YEAR')), 2)")
    # exempt from ΕΦΚΑ: the increases, of a full time employee
    assert by_type[1][210] == "[200] - CASE WHEN HOURS_WEEK >= P('FULL_TIME_HOURS') THEN [115] + [120] + [125] ELSE 0 END"
    assert by_type[2][210] == "[200] - CASE WHEN HOURS_WEEK >= P('FULL_TIME_HOURS') THEN [115] ELSE 0 END"
    # the gifts with their increase, Easter half a salary, the leave allowance the pay of the days of leave
    assert "(1 + P('DORA_PROS'))" in by_type[4][140] and "SALARY / 2" in by_type[5][150]
    assert "(1 + P('DORA_PROS'))" in by_type[5][150] and by_type[6][160].startswith("ROUND(LEAST(SALARY * P('LEAVE_ALW_MAX'),")
    for p in ("('EFKA_ERG', 0.1337", "('EFKA_ERGOD', 0.2179", "('EFKA_CEIL', 7761.94", "('BONUS_TAX', 0.25",
              "('DORA_PROS', 0.04166", "('UE_PCT', 0.2,", "('OVT_PCT', 0.4,", "('OVT_PCT2', 0.6,",
              "('OVT_LIMIT', 150,", "('FULL_TIME_HOURS', 40,", "('SEP_TAX', 0.2,", "('REG_MONTHS', 12,"):
        assert p in s, p
    # the formulas of before, where nobody changed them: to these
    old = s[s.index('-- (the formulas of before'):s.index('-- each type checked')]
    for t, i, o, n in re.findall(r"^  \((\d+), (\d+), q'\[(.*?)\]', q'\[(.*)\]'\)", old, re.M):
        assert n == by_type[int(t)][int(i)] and o != n
    assert 'formula = u.old_f' in old


def overtime(salary, ue, h, before, weekly=40):
    """the formulas 110 and 115, by hand: the hourly wage salary / 25 x 6 / hours of the week; υπερεργασία +20%,
    overtime +40% up to 150 hours of the year, +60% over it"""
    w = salary / 25 * 6 / weekly
    lim = max(0, 150 - before)
    return (round(w * (ue * 1.2 + min(h, lim) * 1.4 + max(0, h - lim) * 1.6), 2),
            round(w * (ue * .2 + min(h, lim) * .4 + max(0, h - lim) * .6), 2))


def test_the_overtime_of_the_law():
    # 1.850 € a month, 40 hours: hourly 11,10; 10 hours of overtime +40%: 155,40, its increase 44,40
    assert overtime(1850, 0, 10, 0) == (155.40, 44.40)
    # 5 of υπερεργασία too: 5 x 13,32 = 66,60 more
    assert overtime(1850, 5, 10, 0) == (222.00, 55.50)
    # 145 of the year before: 5 at +40%, 5 at +60%
    assert overtime(1850, 0, 10, 145) == (round(11.1 * (5 * 1.4 + 5 * 1.6), 2), round(11.1 * (5 * .4 + 5 * .6), 2))
    # paid apart: ΕΦΚΑ only on the hourly wage (a full time employee), 20% of what is left
    pay, inc = overtime(1850, 0, 10, 0)
    efka = round(min(pay - inc, 7761.94) * 0.1337, 2)
    assert efka == 14.84
    tax = round((pay - efka) * 0.2, 2)
    assert (tax, round(pay - efka - tax, 2)) == (28.11, 112.45)


def test_a_gift_on_the_income_of_the_year():
    """3.400 € a month, 2 children, 14 pays: ΕΦΚΑ 454,58, its tax 574,77 a month (as a calculator of net salaries);
    the Christmas gift (+1/24) taxed with the same average rate of the year (its 14 pays: the gifts in it) -- not
    on top of 12 months (that taxed it twice: 1.104,63)"""
    efka = round(3400 * 0.1337, 2)
    assert efka == 454.58
    annual = (3400 - efka) * 14
    assert round(fmy(annual, 2) / 14 + 1e-9, 2) == 574.77      # (Oracle: ROUND of 574,765 up)
    gift = round(3400 * (1 + 0.04166), 2)
    taxable = round(gift - round(gift * 0.1337, 2), 2)
    tax = round(taxable * fmy(annual, 2) / annual, 2)
    assert tax == 598.71
    # (the year: 12 regular + 2 salaries of gifts and leave, each its part -- the tax of the year, no more)
    assert abs(12 * fmy(annual, 2) / 14 + 2 * (3400 - efka) * fmy(annual, 2) / annual - fmy(annual, 2)) < 0.01


def hours(shifts, frm, to, kind, nf=22, nt=6):
    """py_core.time_hours, by hand (datetimes)"""
    import datetime as dt
    h = 0.0
    for a, b in shifts:
        s, e = max(a, frm), min(b, to)
        if s >= e:
            continue
        if kind == 'W':
            h += (e - s).total_seconds() / 3600
        d = dt.datetime.combine(s.date(), dt.time()) - dt.timedelta(days=1)
        while d.date() <= e.date():
            if kind == 'N':
                w0, w1 = d + dt.timedelta(hours=nf), d + dt.timedelta(days=1, hours=nt)
                h += max(0, (min(e, w1) - max(s, w0)).total_seconds()) / 3600
            if kind == 'S' and d.weekday() == 6:
                h += max(0, (min(e, d + dt.timedelta(days=1)) - max(s, d)).total_seconds()) / 3600
            d += dt.timedelta(days=1)
    return round(h, 2)


def test_the_hours_of_a_night():
    """in today at 23:00, out tomorrow at 06:00: 7 hours, all of the night, never negative (a date and a time each);
    a Saturday night to Sunday: its hours after midnight of the Sunday; a shift across the end of the month: the
    hours of each month in its own"""
    import datetime as dt
    sat = dt.datetime(2026, 11, 28)                 # (a Saturday)
    shift = [(sat + dt.timedelta(hours=23), sat + dt.timedelta(days=1, hours=6))]
    m1, m2 = dt.datetime(2026, 11, 1), dt.datetime(2026, 12, 1)
    assert hours(shift, m1, m2, 'W') == 7 and hours(shift, m1, m2, 'N') == 7 and hours(shift, m1, m2, 'S') == 6
    day = [(dt.datetime(2026, 11, 26, 9), dt.datetime(2026, 11, 26, 17))]
    assert hours(day, m1, m2, 'W') == 8 and hours(day, m1, m2, 'N') == 0 and hours(day, m1, m2, 'S') == 0
    late = [(dt.datetime(2026, 11, 26, 20), dt.datetime(2026, 11, 27, 1, 30))]
    assert hours(late, m1, m2, 'N') == 3.5
    edge = [(dt.datetime(2026, 11, 30, 22), dt.datetime(2026, 12, 1, 6))]
    assert hours(edge, m1, m2, 'W') == 2 and hours(edge, m2, dt.datetime(2027, 1, 1), 'W') == 6
    c = read('PY_CORE.sql')
    body = c[c.rindex('  function time_hours('):]
    body = body[:body.index('\n  end;')]
    for f in ('s := greatest(t.time_in, p_from);', 'e := least(t.time_out, p_to);', 'h := h + (e - s) * 24;',
              'd := trunc(s) - 1;', 'least(e, d + 1 + nt / 24) - greatest(s, d + nf / 24)',
              "mod(d - date '2000-01-02', 7) = 0"):
        assert f in body, f
    t = read('PY_TABLES.sql')
    assert 'constraint py_time_ck check (time_out > time_in and time_out - time_in <= 1)' in t
    assert 'time_in < p_out and time_out > p_in' in c and "'TIME'" in c


def test_installed_and_uninstalled():
    i = read('INSTALL.sql')
    assert i.index('@BK_TEXT.sql') < i.index('@PY_TABLES.sql') < i.index('@PY_CORE.sql') < i.index('@PY_BASE.sql')
    assert "where name = 'PY_CORE'" in i
    u = read('UNINSTALL.sql')
    for t in ('py_time', 'py_result', 'py_run_emp', 'py_run', 'py_contract', 'py_employee', 'py_employer', 'py_type_item',
              'py_param'):
        assert 'drop table if exists %s purge;' % t in u, t
    # (before the tables of the bank they read)
    assert u.index('py_employer purge') < u.index('drop package if exists bk_core')
    c = read('PY_CORE.sql')
    # the formulas run with bind variables only (DBMS_SQL), the tax functions with the year and the children first
    assert "dbms_sql.parse(c, 'select ' || p_sql || ' from dual', dbms_sql.native);" in c
    assert 'py_core.fmy_of(:YEAR, :CHILDREN, ' in c and 'py_core.fmy_avg_of(:YEAR, :CHILDREN, ' in c
    # paid through the bank: its entry, BK_CHECK as always
    assert 'bk_core.transfer(acc, x.account_id, x.amount' in c


# --- in the database (BANK_DSN) ---

oracledb = pytest.importorskip('oracledb') if os.environ.get('BANK_DSN') else None


@pytest.fixture(scope='module')
def cur():
    if not os.environ.get('BANK_DSN'):
        pytest.skip('BANK_DSN not set')
    conn = oracledb.connect(os.environ['BANK_DSN'])
    if not conn.cursor().execute("select count(*) from user_objects where object_name = 'PY_CORE'").fetchone()[0]:
        pytest.skip('INSTALL.sql first (PY_CORE)')
    c = conn.cursor()
    yield c
    conn.rollback()


def test_db_a_formula_of_sql_refused(cur):
    for f in ('(select 1 from dual)', "[100] -- x", 'SALARYX'):
        with pytest.raises(oracledb.DatabaseError) as e:
            cur.callproc('py_core.check_formula', [f])
        assert 'PY-31' in str(e.value), f


def test_db_the_tax_of_the_scale(cur):
    assert float(cur.callfunc('py_core.fmy_annual', float, [14553.84, 2026, 0])) == 1084.84


def test_db_a_circle_refused(cur):
    cur.execute("insert into py_type (code, descr) values (99, 'test')")
    cur.execute("insert into py_type_item (type_code, item_code, formula) values (99, 200, '[900]')")
    cur.execute("insert into py_type_item (type_code, item_code, formula) values (99, 900, '[200]')")
    with pytest.raises(oracledb.DatabaseError) as e:
        cur.callproc('py_core.check_type', [99])
    assert 'PY-315' in str(e.value)
    cur.connection.rollback()


def test_the_rest_of_the_payroll():
    """/api/payroll (api/.../Payroll.java): routed by Api, its errors PY-3xx as 400 with their words, each call of its
    list there, what writes through PY_CORE"""
    src = os.path.join(HERE, '..', 'api', 'src', 'main', 'java', 'bk', 'api')
    j = open(os.path.join(src, 'Payroll.java'), encoding='utf-8').read()
    a = open(os.path.join(src, 'Api.java'), encoding='utf-8').read()
    h = open(os.path.join(src, 'Http.java'), encoding='utf-8').read()
    assert 'case "payroll" -> {\n                return Payroll.route(c, u, get, p, q, in);' in a
    assert 'Pattern.compile("((?:BK-1|PY-3|GL-4)\\\\d\\\\d): ([^\\\\n]*)")' in h
    for call in ('py_core.set_formula', 'py_core.new_employer', 'py_core.new_employee', 'py_core.update_employee',
                 'py_core.set_contract', 'py_core.add_time', 'py_core.remove_time', 'py_core.new_run',
                 'py_core.set_input', 'py_core.calculate', 'py_core.pay', 'from py_check', 'from py_payslip_v'):
        assert call in j, call
    c = read('PY_CORE.sql')
    for f in ('function new_employer(', 'function new_employee(', 'procedure update_employee(',
              'procedure set_contract(', 'function add_time(', 'procedure remove_time('):
        assert c.count(f) == 2, f          # (in the spec and in the body)
    # in and out: a date and a time (a night across midnight), never a date alone
    assert 'LocalDateTime.parse(s)' in j and 'dateTime(in, "time_in"), dateTime(in, "time_out")' in j
    # the hours of another system (the shifts of the mini market), once each: its source, the one there is given back
    assert '"py_core.add_time(?, ?, ?, ?)"' in j and 'Http.text(in, "source", false)' in j and 'r.put("existing", true)' in j
    assert "add_col('py_time', 'source', 'varchar2(60) constraint py_time_source_uk unique');" in read('PY_TABLES.sql')


def to_sql(formula):
    """py_core.to_sql, the same steps"""
    f = formula.upper()
    f = re.sub(r"P\('([A-Z][A-Z0-9_]{0,29})'\)", r':P_\1', f)
    f = re.sub(r"IN_WY\('([A-Z][A-Z0-9_]{0,29})'\)", r':W_\1', f)
    f = re.sub(r"IN_12M\('([A-Z][A-Z0-9_]{0,29})'\)", r':Y_\1', f)
    f = re.sub(r"IN_Y\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]{1,2})\)", r':K\2_\1', f)
    f = re.sub(r"IN_Y\('([A-Z][A-Z0-9_]{0,29})'\)", r':K_\1', f)
    f = re.sub(r'(^|[^A-Z0-9_])LAST_Y\(([0-9]{1,4})\)', r'\1:L_\2', f)
    f = re.sub(r"IN\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]+(\.[0-9]+)?)\)", r'nvl(:N_\1, \2)', f)
    f = re.sub(r"IN\('([A-Z][A-Z0-9_]{0,29})'\)", r'nvl(:N_\1, 0)', f)
    f = re.sub(r"(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]+(\.[0-9]+)?)\)", r'\1nvl(:CD_\2, \3)', f)
    f = re.sub(r"(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]{0,29})'\)", r'\1:C_\2', f)
    f = re.sub(r"(^|[^A-Z0-9_])T\('([A-Z][A-Z0-9_]{0,29})'\s*,", r"\1py_core.lookup_of(:MODEL, :YEAR, '_\2',", f)
    f = re.sub(r"(^|[^A-Z0-9_])SCALE\('([A-Z][A-Z0-9_]{0,29})'\s*,", r"\1py_core.scale_of(:MODEL, :YEAR, '_\2',", f)
    f = re.sub(r"(^|[^A-Z0-9_])BAND\('([A-Z][A-Z0-9_]{0,29})'\s*,", r"\1py_core.band_of(:MODEL, :YEAR, '_\2',", f)
    f = re.sub(r'\[([0-9]{1,4})\]', r':I_\1', f)
    f = re.sub(r'(^|[^A-Z0-9_:.])ROUND\(', r'\1py_core.rnd(:RMODE, ', f)
    f = re.sub(r'(^|[^A-Z0-9_:])FMY_AVG\(', r'\1py_core.fmy_avg_of(:YEAR, :CHILDREN, ', f)
    f = re.sub(r'(^|[^A-Z0-9_:])FMY\(', r'\1py_core.fmy_of(:YEAR, :CHILDREN, ', f)
    for _ in range(2):
        f = re.sub(r'(^|[^A-Z0-9_:])(SALARY|HOURS_WEEK|CHILDREN|WORKED_HOURS|NIGHT_HOURS|SUNDAY_HOURS|OVT_HOURS_YEAR'
                   r'|SERVICE_DAYS|SERVICE_YEARS|SERVICE_CY|CY_MONTHS|MONTH|OWED_BACK)([^A-Z0-9_]|$)', r'\1:\2\3', f)
    return f


def test_the_values_of_a_contract_and_the_tables_of_a_model():
    """C('X') a value of the contract (a bind), C('X', d) with what if missing; T('X', k1, k2) a value of a table of
    the model of the run, of its year -- its name after a _: a word of the formulas as its name stays a name"""
    assert to_sql("C('MK')") == ':C_MK'
    assert to_sql("C('MK', 3) + 1") == 'nvl(:CD_MK, 3) + 1'
    assert to_sql("T('BASIC', C('CAT'), C('MK'))") == "py_core.lookup_of(:MODEL, :YEAR, '_BASIC', :C_CAT, :C_MK)"
    assert to_sql("T('SALARY', CHILDREN) * SALARY") == \
        "py_core.lookup_of(:MODEL, :YEAR, '_SALARY', :CHILDREN) * :SALARY"
    assert to_sql("[100] + C('FAM', 0) * P('FAM_CHILD')") == ':I_100 + nvl(:CD_FAM, 0) * :P_FAM_CHILD'
    c = read('PY_CORE.sql')
    body = c[c.rindex('  function to_sql('):]
    body = body[:body.index('\n  end;')]
    for r in (r"q'[(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]{0,29})'\s*,\s*([0-9]+(\.[0-9]+)?)\)]',",
              "'\\1nvl(:CD_\\2, \\3)'", r"q'[(^|[^A-Z0-9_])C\('([A-Z][A-Z0-9_]{0,29})'\)]', '\1:C_\2'",
              r"q'[(^|[^A-Z0-9_])T\('([A-Z][A-Z0-9_]{0,29})'\s*,]',",
              "'\\1py_core.lookup_of(:MODEL, :YEAR, ''_\\2'','"):
        assert r in body, r
    # the name of a table back without its _; a value missing an error (not while a type is tried with 1s)
    assert "return lookup(p_model, p_year, ltrim(p_name, '_'), p_key1, p_key2);" in c
    assert 'if v is null and not g_try then' in c
    # a value of the contract missing (C without a default): an error, not a 0
    assert "elsif b(i) like ':C\\_%' escape '\\' and not v.exists(b(i)) then" in c
    # the parameters of the model over those of all
    assert 'from py_model_param where model_code = p_model and name = upper(p_name) and year <= p_year;' in c


def test_the_models():
    t = read('PY_TABLES.sql')
    for x in ('create table if not exists py_model (', 'create table if not exists py_model_param (',
              'create table if not exists py_lookup (', 'create table if not exists py_contract_var (',
              "select 1, 'Ιδιωτικός τομέας – ΕΦΚΑ' from dual where not exists (select 1 from py_model where code = 1);",
              "add_col('py_type', 'model_code',", "add_col('py_employer', 'model_code',",
              "add_col('py_employee', 'model_code',", "execute immediate 'alter table py_contract modify (salary null)';"):
        assert x in t, x
    u = read('UNINSTALL.sql')
    for x in ('py_lookup', 'py_model_param', 'py_contract_var', 'py_model'):
        assert 'drop table if exists %s purge;' % x in u, x
    assert u.index('py_lookup purge') < u.index('py_contract purge') < u.index('py_model purge')
    c = read('PY_CORE.sql')
    # a run: the employees of the model of its type (their own, else that of their employer)
    assert 'nvl(e.model_code, er.model_code) = md' in c and "select 'MODEL'" in c
    for f in ('procedure new_model(', 'procedure set_model_param(', 'procedure set_lookup(', 'procedure new_type(',
              'procedure new_item(', 'procedure set_contract_var(', 'function lookup(', 'function lookup_of('):
        assert c.count(f) == 2, f          # (in the spec and in the body)


def scale(bands, x, kind='S'):
    """py_core.scale, by hand: S each band its rate on its part of x, B the rate of the band x is in"""
    r = 0
    for i, (b, rate) in enumerate(bands):
        to = bands[i + 1][0] if i + 1 < len(bands) else x
        if kind == 'B':
            if x >= b:
                r = rate
        elif x > b:
            r += rate * (min(x, to) - b)
    return r


def test_the_scales_of_a_model():
    """SCALE('X', x[, key]) and BAND('X', x[, key]): a scale of the model, of the year, by a key (the last one up to
    it); the scale of the tax of 2026 as a scale of a model gives what FMY gives before its reduction"""
    assert to_sql("ROUND(SCALE('FMY', [350] * 14, CHILDREN) / 14, 2)") == \
        "py_core.rnd(:RMODE, py_core.scale_of(:MODEL, :YEAR, '_FMY', :I_350 * 14, :CHILDREN) / 14, 2)"
    assert to_sql("[200] * BAND('SOL', [200])") == ":I_200 * py_core.band_of(:MODEL, :YEAR, '_SOL', :I_200)"
    tax = [(0, .09), (10000, .20), (20000, .26), (30000, .34), (40000, .39), (60000, .44)]
    x = (1200 - 160.44) * 14
    assert round(scale(tax, x) - (777 - 0.02 * (x - 12000)), 2) == fmy(x)
    assert scale(tax, 25000, 'B') == .26 and scale(tax, 20000, 'B') == .26 and scale(tax, 5, 'B') == .09
    assert scale([(1000, .1)], 500) == 0 and scale([(1000, .1)], 500, 'B') == 0
    c = read('PY_CORE.sql')
    body = c[c.rindex('  function scale('):]
    body = body[:body.index('\n  end;')]
    for f in ("and key1 <= nvl(p_key, 0);", "if x >= b.band_from then", "elsif x > b.band_from then",
              "r := r + b.rate * (least(x, nvl(b.band_to, x)) - b.band_from);", "if g_try then"):
        assert f in body, f
    t = read('PY_TABLES.sql')
    assert 'create table if not exists py_scale (' in t and 'drop table if exists py_scale purge;' in read('UNINSTALL.sql')


def test_the_formulas_from_a_day():
    """a formula of an item from a day on: a month calculated with those of its first day (each item the last one up
    to it; one with no formula: out of the type then), each set checked (its order, no circle); the payslip in the
    order of its calculation"""
    c = read('PY_CORE.sql')
    t = read('PY_TABLES.sql')
    assert "constraint py_type_item_pk primary key (type_code, item_code, valid_from)" in t
    assert "add_col('py_type_item', 'valid_from', 'date default date ''2000-01-01'' not null');" in t
    assert "'primary key (type_code, item_code, valid_from)'" in t and "modify (formula null)" in t
    assert "select item_code, max(formula) keep (dense_rank last order by valid_from) formula" in c
    assert "fs := formulas_at(r.type_code, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'), false);" in c
    assert "for d in (select distinct valid_from from py_type_item where type_code = p_type_code" in c
    assert 'values (p_run_id, e.employee_id, fs(j).item_code, a, fs(j).formula, j);' in c
    assert "py_core.type_items(r.type_code, to_date(r.year || '-' || r.month || '-01', 'YYYY-MM-DD'))" in c
    assert c.count('procedure set_formula(p_type_code number, p_item_code number, p_formula varchar2, '
                   'p_valid_from date default null)') == 2
    # (no other order of the items than that of formulas_at: no ORDER BY SEQ of the type in calculate)
    calc = c[c.index('  procedure calculate('):]
    assert 'order by seq' not in calc[:calc.index('\n  end;')]


def test_a_model_copied_exported_imported_and_a_formula_tried():
    """a model: copied to a new one (its types + an offset, all their formulas, checked); exported whole as JSON and
    imported in another database (a new model, its items added if missing, all or nothing: one request, one
    transaction); a formula tried on an employee in a month -- a savepoint, nothing kept"""
    c = read('PY_CORE.sql')
    assert c.count('procedure copy_model(p_from number, p_to number, p_descr varchar2, p_type_offset number)') == 2
    assert c.count('procedure add_formula(p_type_code number, p_item_code number, p_formula varchar2, '
                   'p_valid_from date)') == 2
    body = c[c.rindex('  procedure copy_model('):]
    body = body[:body.index('\n  end;')]
    for f in ('new_model(p_to, p_descr);', 'from py_model_param where model_code = p_from;',
              'from py_lookup where model_code = p_from;', 'from py_scale where model_code = p_from;',
              'new_type(t.code + nvl(p_type_offset, 0), t.descr, p_to, t.net_item);',
              'check_type(t.code + nvl(p_type_offset, 0));'):
        assert f in body, f
    src = os.path.join(HERE, '..', 'api', 'src', 'main', 'java', 'bk', 'api')
    j = open(os.path.join(src, 'Payroll.java'), encoding='utf-8').read()
    assert 'static final String FORMAT = "bank-payroll-model/1";' in j
    for f in ('py_core.copy_model(?, ?, ?, ?)', 'py_core.add_formula(?, ?, ?, ?)', 'py_core.new_item(?, ?, ?)',
              'py_core.set_model_param(?, ?, ?, ?, ?, ?)', 'py_core.set_lookup(?, ?, ?, ?, ?, ?, ?)',
              'py_core.set_scale(?, ?, ?, ?, ?, ?, ?)', 'py_core.check_type(?)'):
        assert f in j, f
    # the formulas of an import: all in, then each type checked (one reads another of its own: not before it is in)
    imp = j[j.index('static Map<String, Object> importModel('):j.index('static Map<String, Object> tryFormula(')]
    assert imp.index('py_core.add_formula') < imp.index('py_core.check_type(?)')
    # a formula tried: under a savepoint, rolled back in finally (nothing kept, an error or not)
    t = j[j.index('static Map<String, Object> tryFormula('):]
    t = t[:t.index('\n    }\n')]
    assert 'java.sql.Savepoint sp = c.setSavepoint();' in t and 'finally {\n            c.rollback(sp);' in t
    assert t.index('setSavepoint') < t.index('py_core.set_formula') < t.index('py_core.calculate')
    assert 'py_core.pay' not in t


def test_the_pages_of_the_payroll():
    """/payroll/: payroll.html, payroll.js (the style of the bank, /web/app.css), the login of the bank; only through
    /api/payroll/; no style or script inline (the Content-Security-Policy of the server); each page its own folder"""
    src = os.path.join(HERE, '..', 'api', 'src', 'main')
    w = open(os.path.join(src, 'java', 'bk', 'api', 'Web.java'), encoding='utf-8').read()
    assert '"payroll.html", "text/html; charset=utf-8"' in w and '"payroll.js", "text/javascript; charset=utf-8"' in w
    assert 'path.startsWith("/payroll/") ? "payroll"' in w
    assert '? !name.startsWith("atm.") && !name.startsWith("payroll.") && !name.startsWith("ledger.")\n' \
           '                    : name.startsWith(folder + ".")' in w
    res = os.path.join(src, 'resources', 'web')
    html = open(os.path.join(res, 'payroll.html'), encoding='utf-8').read()
    js = open(os.path.join(res, 'payroll.js'), encoding='utf-8').read()
    assert '<link rel="stylesheet" href="/web/app.css">' in html and '<script src="payroll.js" defer></script>' in html
    assert '<script>' not in html and 'style=' not in html and 'style:' not in js
    assert "const py = (path, body) => api('payroll/' + path, body);" in js
    for call in ("py('employers'", "py('employees'", "py('runs'", "py('check')", "'/contracts'", "'/vars'",
                 "'/time'", "'/inputs'", "act('calculate'", "act('pay'"):
        assert call in js, call
    assert 'href="/payroll/"' in open(os.path.join(res, 'index.html'), encoding='utf-8').read()


def test_the_pages_of_the_models_and_their_formulas():
    """/payroll/: the models (new, copied, exported as a file, imported from one), their parameters, tables, scales;
    a type: its formulas by their day, one written, tried on an employee of its model in a month (nothing kept),
    saved; the items, the parameters of all"""
    js = open(os.path.join(HERE, '..', 'api', 'src', 'main', 'resources', 'web', 'payroll.js'), encoding='utf-8').read()
    for call in ("py('models', v)", "'/copy'", "'/export'", "py('models/import', j)", "'/params'", "'/lookups'",
                 "'/scales'", "py('types', v)", "'/try'", "py('types/' + t.code + '/items/' + ed.item.value, b)",
                 "py('items', values(f))", "py('params', values(f))"):
        assert call in js, call
    assert 'models, model, type, items, params }[page]' in js


def test_the_hours_to_try():
    """PY_DEMO_TIME.sql: a month of shifts through py_core.add_time (its checks), only to those with no hours in the
    month; the days of the week by 2/1/2000 (a Sunday), whatever the language; a night of a Saturday not past the
    month"""
    s = read('PY_DEMO_TIME.sql')
    assert "wd := mod(d - date '2000-01-02', 7);" in s
    assert 'py_core.add_time(e.id, d + 22 / 24, d + 1 + 6 / 24)' in s and 'd + 1 < d2' in s
    assert 'and not exists (select 1 from py_time x where x.employee_id = emp.id' in s
    assert 'insert into py_time' not in s and 'commit;' in s


def sick(salary, d3, d, d16, service_days, taken=0, efka=1, limits=((0, 0), (11, 12.5), (366, 25)),
         wait=0.5, e1=18.61, e2=34.20):
    """the items 180 - 187 of type 1 (PY_BASE), by hand"""
    left = max(0, scale(list(limits), service_days, 'B') - taken)
    w = min(d3, left)
    r1 = min(d, left - w)
    r2 = min(d16, left - w - r1)
    ef = round((r1 * e1 + r2 * e2) * efka, 2)
    return (-round(salary / 25 * (d3 + d + d16), 2), max(0, round(salary / 25 * (w * wait + r1 + r2), 2) - ef), ef)


def test_the_sickness():
    """1000 a month, 6 days (3 + 3): the employer 60 for the days 1-3 (half of 40) and 120 - 55.83 for the rest;
    the e-ΕΦΚΑ 3 x 18.61 on its own; the 240 of the 6 days taken away"""
    cut, pay, efka = sick(1000, 3, 3, 0, 800)
    assert (cut, round(pay, 2), efka) == (-240, 124.17, 55.83)
    assert round(pay - 60, 2) == 64.17
    # up to 10 days of service: nothing; the first year half a month; the days of the year taken before
    assert sick(1000, 3, 0, 0, 10)[1] == 0
    assert sick(1000, 0, 20, 0, 200)[1] == round(12.5 * (40 - 18.61), 2)
    assert sick(1000, 0, 10, 0, 800, taken=20)[1] == round(5 * (40 - 18.61), 2)
    # no allowance of the e-ΕΦΚΑ (C('SICK_EFKA') 0): the employer all of it
    assert sick(1000, 0, 5, 0, 800, efka=0)[1:] == (200, 0)
    # the days from the 16th: the second allowance
    assert sick(1000, 0, 0, 2, 800)[2] == round(2 * 34.20, 2)
    assert to_sql("BAND('SICK_LIMIT', SERVICE_DAYS) - IN_WY('SICK_D')") == \
        "py_core.band_of(:MODEL, :YEAR, '_SICK_LIMIT', :SERVICE_DAYS) - :W_SICK_D"
    assert allowed("GREATEST(0, BAND('SICK_LIMIT', SERVICE_DAYS) - IN_WY('SICK_D3'))")
    assert not allowed("IN_WY('SICK_D', 1)")
    b = read('PY_BASE.sql')
    for x in ("(1, 181, q'[GREATEST(0, BAND('SICK_LIMIT', SERVICE_DAYS) - IN_WY('SICK_D3') - IN_WY('SICK_D')",
              "(1, 200, q'[[100] + [110] + [120] + [125] + [180] + [185] + [189] + [190] + [195]]'),", "('SICK_EFKA_DAY1', 18.61,",
              "(366, 25, ", "py_core.calculate(x.id);"):
        assert x in b, x
    c = read('PY_CORE.sql')
    assert "v(':SERVICE_DAYS') := greatest(0, se - s1);" in c
    assert "elsif b(i) like ':W\\_%' escape '\\' and not v.exists(b(i)) then" in c


SEV_MONTHS = [(0, 0), (1, 2), (4, 3), (6, 4), (8, 5), (10, 6), (11, 7), (12, 8), (13, 9), (14, 10), (15, 11), (16, 12)]
SEV_TAX = [(0, 0), (60000, 0.1), (100000, 0.2), (150000, 0.3)]


def severance(salary, years, sev=1, notice=0, extra=0, old_months=0, old_salary=0):
    """type 7 (PY_BASE), by hand: (gross, tax, net)"""
    base = round((salary + extra) * 14 / 12, 2)
    gross = round(base * scale(SEV_MONTHS, years, 'B') * (sev + notice * 0.5), 2) \
        + round(old_months * min(old_salary, 2000), 2)
    tax = round(scale(SEV_TAX, gross), 2)
    return gross, tax, round(gross - tax, 2)


def test_the_severance_pay():
    """1200 a month, 7 years: 1400 x 4 = 5600, no tax; with a notice half of it; under a year nothing; 16 years of
    6000: 7000 x 12 = 84000, 10% of the 24000 over 60000"""
    assert severance(1200, 7) == (5600, 0, 5600)
    assert severance(1200, 7, sev=0, notice=1) == (2800, 0, 2800)
    assert severance(1200, 0)[0] == 0
    assert severance(6000, 16) == (84000, 2400, 81600)
    assert severance(1200, 20, old_months=3, old_salary=2500)[0] == 16800 + 6000
    b = read('PY_BASE.sql')
    for x in ("(7, 500, q'[ROUND([501] * [505] * (IN('SEV') + IN('SEV_NOTICE') * P('SEV_NOTICE_PCT')), 2)]'),",
              "(7, 400, q'[ROUND(SCALE('SEV_TAX', [350]), 2)]'),", "('SEV_MONTHS', 16, 12,", "('SEV_TAX', 60000, 0.1,",
              "(7, 'Αποζημίωση απόλυσης')"):
        assert x in b, x
    c = read('PY_CORE.sql')
    assert "se := least(add_months(m1, 1), nvl(e.valid_to + 1, add_months(m1, 1)));" in c
    assert "v(':SERVICE_YEARS') := greatest(0, trunc(months_between(se, s1) / 12));" in c


def maternity(salary, days, service_days, before=0, children=0, members=0, efka=1):
    """the items 190 - 197 of type 1 (PY_BASE), by hand: (cut, employer, its e-ΕΦΚΑ a day, ΔΥΠΑ)"""
    cut = -round(salary / 30 * min(days, 30), 2)
    own = min(days, max(0, scale([(0, 15), (365, 30)], service_days, 'B') - before))
    day = round(min(55.25, max(12.87, salary / 25 * 0.5)) * (1 + min((children + members) * 0.1, 0.4)) * efka, 2) \
        if days > 0 else 0
    pay = max(0, round(salary / 30 * own, 2) - round(own * day, 2))
    return cut, pay, day, max(0, round(-cut - pay - round(day * days, 2), 2))


def test_the_maternity():
    """1500 a month, 3 years, a month of the leave: the employer the month less 30 days of the e-ΕΦΚΑ (30 a day);
    the next month nothing of the employer (its month taken); under a year half a month"""
    cut, pay, day, dypa = maternity(1500, 30, 1100)
    assert (cut, day, pay, dypa) == (-1500, 30, 600, 0)
    assert maternity(1500, 30, 1100, before=30)[1] == 0
    assert maternity(1500, 30, 1100, before=30)[3] == 600
    assert maternity(1500, 30, 200)[1] == 750 - 450
    # the allowance between its minimum and its maximum, + 10% a protected member up to 40%
    assert maternity(500, 10, 1100)[2] == 12.87
    assert maternity(6000, 10, 1100, children=5)[2] == round(55.25 * 1.4, 2)
    assert maternity(1500, 0, 1100) == (0, 0, 0, 0)
    assert allowed("LEAST(IN('MAT_D'), GREATEST(0, BAND('MAT_LIMIT', SERVICE_DAYS) - IN_12M('MAT_D')))")
    assert to_sql("IN_12M('MAT_D')") == ':Y_MAT_D'
    c = read('PY_CORE.sql')
    assert r"q'[IN_12M\('([A-Z][A-Z0-9_]{0,29})'\)]', ':Y_\1'" in c
    assert "elsif b(i) like ':Y\\_%' escape '\\' and not v.exists(b(i)) then" in c
    assert "to_date(x.year || '-' || x.month || '-01', 'YYYY-MM-DD') >= add_months(m1, -12)" in c


LEAVE = {'LEAVE_DAYS': {5: [(0, 0), (1, 20), (2, 21), (3, 22)], 6: [(0, 0), (1, 24), (2, 25), (3, 26)]},
         'LEAVE_SEN': {5: [(0, 0), (10, 25)], 6: [(0, 0), (10, 30)]},
         'LEAVE_TOTAL': {5: [(0, 0), (12, 25), (25, 26)], 6: [(0, 0), (12, 30), (25, 31)]}}


def leave_days(cy, cy_months, years, days_week=5, prior=0):
    """the item 610 of type 1 (PY_BASE), by hand"""
    a = scale(LEAVE['LEAVE_DAYS'][days_week], cy, 'B') * (cy_months / 12 if cy < 3 else 1)
    return round(max(a, scale(LEAVE['LEAVE_SEN'][days_week], years, 'B'),
                     scale(LEAVE['LEAVE_TOTAL'][days_week], years + prior, 'B')), 1)


def test_the_annual_leave():
    """hired on 1/7: 6 months of 20 days, 10; the next year 21, then 22 (26 in a week of 6); 10 years with the
    employer or 12 in all 25; 25 in all 26"""
    assert leave_days(1, 6, 0) == 10
    assert leave_days(1, 6, 0, days_week=6) == 12
    assert leave_days(2, 12, 1) == 21
    assert leave_days(3, 1, 2) == 22 and leave_days(3, 12, 2, days_week=6) == 26
    assert leave_days(11, 12, 10) == 25 and leave_days(5, 12, 4, prior=8) == 25
    assert leave_days(20, 12, 19, prior=6) == 26 and leave_days(20, 12, 19, days_week=6, prior=6) == 31
    assert to_sql("IN_Y('LEAVE_D') + SERVICE_CY + CY_MONTHS") == ':K_LEAVE_D + :SERVICE_CY + :CY_MONTHS'
    c = read('PY_CORE.sql')
    assert "v(':SERVICE_CY') := greatest(0, r.year - extract(year from s1) + 1);" in c
    assert "elsif regexp_like(b(i), '^:K[0-9]*_') and not v.exists(b(i)) then" in c
    b = read('PY_BASE.sql')
    assert "(1, 615, q'[[610] - ([611] - [613])]')," in b and "('LEAVE_TOTAL', 6, 25, 31," in b


def carry(left_before, entitled, taken_q1_before, taken_before, month, taken_now):
    """the items 612 - 616 of type 1 (PY_BASE), by hand: (612, 613, 614, 615, 616)"""
    c = max(0, left_before)
    used = min(c, taken_q1_before + (taken_now if month <= 3 else 0))
    rest = c - used if month <= 3 else 0
    own = entitled - (taken_before + taken_now - used)
    return c, used, rest, own, rest + own


def test_the_leave_carried_over():
    """5 days left of last year: taken first up to 31/3 (2 in February: 3 of them left), the rest lost in April;
    the days of the year untouched by them"""
    assert carry(5, 22, 0, 0, 2, 2) == (5, 2, 3, 22, 25)
    assert carry(5, 22, 2, 2, 4, 1) == (5, 2, 0, 21, 21)
    # more taken than carried: the rest from the days of the year
    assert carry(5, 22, 0, 0, 3, 8) == (5, 5, 0, 19, 19)
    assert carry(-3, 22, 0, 0, 1, 0)[0] == 0
    assert to_sql("IN_Y('LEAVE_D', 3) + LAST_Y(615) * MONTH") == ':K3_LEAVE_D + :L_615 * :MONTH'
    assert allowed("LEAST([612], IN_Y('LEAVE_D', 3) + CASE WHEN MONTH <= 3 THEN IN('LEAVE_D') ELSE 0 END)")
    assert not allowed("LAST_Y([615])") and not allowed("IN_Y('X', 123)")
    c = read('PY_CORE.sql')
    assert "elsif regexp_like(b(i), '^:L_[0-9]+$') and not v.exists(b(i)) then" in c
    assert "x.month <= nvl(to_number(regexp_substr(b(i), '^:K([0-9]+)_', 1, 1, null, 1)), 12)" in c


def leave_allowance(salary, days, days_week=5, ratio=1):
    """the item 160 of type 6 (PY_BASE), by hand"""
    return round(min(salary * 0.5, salary / 25 * days * 6 / days_week) * ratio, 2)


def test_the_leave_allowance():
    """a whole year (22 days of 5, 26.4 of 6): half the salary; hired on 1/7 (10 days of 5: 12 of 6) 12/25 of it"""
    assert leave_allowance(1000, leave_days(3, 12, 2)) == 500
    assert leave_allowance(1000, leave_days(1, 6, 0)) == 480
    assert leave_allowance(1000, leave_days(1, 6, 0, days_week=6), days_week=6) == 480
    assert leave_allowance(1000, leave_days(1, 3, 0)) == 240
    b = read('PY_BASE.sql')
    assert "(6, 160, q'[ROUND(LEAST(SALARY * P('LEAVE_ALW_MAX'), SALARY / 25 * [610] * 6 / C('DAYS_WEEK', 5))" in b
    assert b.count("C('DAYS_WEEK', 5)) * CASE WHEN SERVICE_CY < 3 THEN CY_MONTHS / 12 ELSE 1 END") == 2  # (610: 1, 6)


def leave_comp(salary, cy, cy_months, years, taken, days_week=5, carry=0, alw_paid=0):
    """the items 620 - 631 of type 8 (PY_BASE), by hand: (620, 621, 630, 631)"""
    d = round(max(scale(LEAVE['LEAVE_DAYS'][days_week], cy, 'B'), scale(LEAVE['LEAVE_SEN'][days_week], years, 'B'),
                  scale(LEAVE['LEAVE_TOTAL'][days_week], years, 'B')) * cy_months / 12, 1)
    owed = max(0, d - taken) + carry
    return (d, owed, round(salary / 25 * owed * 6 / days_week, 2),
            max(0, round(min(salary * 0.5, salary / 25 * d * 6 / days_week) - alw_paid, 2)))


def test_the_leave_not_taken():
    """1000 a month, 5 years, leaves on 30/6 with 3 days taken: 11 of 22 its days, 8 owed (9.6 of 6: 384), the
    allowance 11 days (13.2 of 6: 528) up to 500"""
    assert leave_comp(1000, 6, 6, 5, 3) == (11, 8, 384, 500)
    assert leave_comp(1000, 6, 6, 5, 3, alw_paid=500)[3] == 0
    assert leave_comp(1000, 6, 3, 5, 0, carry=2)[1:3] == (7.5, 360)
    b = read('PY_BASE.sql')
    assert "(8, 'Αποζημίωση αδείας (αποχώρηση)')" in b
    assert "(8, 621, q'[(GREATEST(0, [620] - IN_Y('LEAVE_D') - IN('LEAVE_D')) + IN('LEAVE_CARRY')) * IN('LEAVE_END')]')," in b


def retro(salary, old, months, gifts=0, diff=0):
    """type 9 (PY_BASE), by hand: (710, 310, 400, 900)"""
    d = round(diff + (salary - old if old > 0 else 0), 2)
    gross = round(d * (months + gifts), 2)
    efka = round(min(gross, 7761.94) * 0.1337, 2)
    tax = round((gross - efka) * 0.2, 2)
    return gross, efka, tax, round(gross - efka - tax, 2)


def test_the_back_pay():
    """1.300 now, 1.200 paid for 6 months, the gifts of them half a salary: 100 x 6,5 = 650; ΕΦΚΑ 86,91; 20% of
    the rest 112,62; net 450,47"""
    assert retro(1300, 1200, 6, gifts=0.5) == (650, 86.91, 112.62, 450.47)
    assert retro(1300, 0, 3, diff=40)[0] == 120
    assert retro(1300, 0, 0)[0] == 0
    b = read('PY_BASE.sql')
    assert "(9, 'Αναδρομικά')" in b and "(9, 400, q'[ROUND([350] * P('RETRO_TAX'), 2)]')," in b


def fmy_young(x, children, age):
    """py_core.fmy_annual with an age, by hand: the bands under 20.000 at no more than 0% (up to 25), 9% (26 - 30)"""
    scale, red = scale_2026()
    rows = scale[min(children, max(scale))]
    yr = 0 if age is not None and age <= 25 else 0.09 if age is not None and age <= 30 else None
    tax = 0
    for i, (b, r) in enumerate(rows):
        to = rows[i + 1][0] if i + 1 < len(rows) else x
        if x > b:
            tax += (min(r, yr) if yr is not None and b < 20000 else r) * (min(x, to) - b)
    rd = max(0, red[min(children, max(red))] - max(0, x - 12000) * 0.02)
    return round(max(0, tax - rd), 2)


def calc(gross, periods=14, children=0, age=None):
    """py_core.calc_efka, calc_tax, by hand: (ΕΦΚΑ, tax, net)"""
    efka = round(min(gross, 7761.94) * 0.1337, 2)
    tax = round(fmy_young((gross - efka) * periods, children, age) / periods + 1e-9, 2)
    return efka, tax, round(gross - efka - tax, 2)


def test_the_calculator_of_a_salary():
    """3.400 gross, 14 pays, 2 children, over 30: 454,58, 574,77, net 2.370,65 (as a calculator of the net); the
    net back to its gross; the young ones less"""
    assert calc(3400, children=2) == (454.58, 574.77, 2370.65)
    # the gross of a net: the least gross of whole cents with that net or more
    lo, hi = 0, 300 * 237065
    while lo < hi:
        mid = (lo + hi) // 2
        if calc(mid / 100, children=2)[2] >= 2370.65:
            hi = mid
        else:
            lo = mid + 1
    assert abs(lo / 100 - 3400) <= 0.02
    assert calc(1500, age=25)[1] == 0 and calc(1500, age=28)[1] < calc(1500)[1]
    c = read('PY_CORE.sql')
    for f in ('function calc_efka(', 'function calc_tax(', 'function calc_gross('):
        assert c.count(f) == 2, f
    assert 'then least(b.rate, yrate) else b.rate end' in c
    j = open(os.path.join(HERE, '..', 'api', 'src', 'main', 'java', 'bk', 'api', 'Payroll.java'), encoding='utf-8').read()
    assert 'case "calc" -> {' in j and 'py_core.calc_gross(?, ?, ?, ?, ?, ?, ?)' in j
    # another branch: its own % of the employee, up to the ceiling
    assert "* nvl(p_rate / 100, param('EFKA_ERG', p_year, p_model)), 2);" in c
    assert round(min(10000, 7761.94) * 0.1637, 2) == 1270.63


def test_db_the_hours_of_another_system_once(cur):
    """add_time with a source (MM:SHIFT:15): again the same one, not a second; overlapping hours of another: PY-333"""
    import datetime
    emp = cur.execute('select min(id) from py_employee').fetchone()[0]
    if emp is None:
        pytest.skip('no employee (PY_DEMO.sql)')
    t_in, t_out = datetime.datetime(2099, 3, 2, 9), datetime.datetime(2099, 3, 2, 17)
    try:
        a = cur.callfunc('py_core.add_time', int, [emp, t_in, t_out, 'TST:SHIFT:1'])
        assert cur.callfunc('py_core.add_time', int, [emp, t_in, t_out, 'TST:SHIFT:1']) == a
        assert cur.execute("select count(*) from py_time where source = 'TST:SHIFT:1'").fetchone()[0] == 1
        with pytest.raises(oracledb.DatabaseError) as e:
            cur.callfunc('py_core.add_time', int, [emp, t_in, t_out, 'TST:SHIFT:2'])
        assert 'PY-333' in str(e.value)
    finally:
        cur.connection.rollback()


def test_db_a_law_in_the_middle_of_the_year_and_a_new_type(cur):
    """docs/ODIGIES_MISTHODOSIA_TYPOI.md §4.4 and §6.2, as written there: a parameter of a new name, in every type of
    model 1 that reads the old one its own formula from 1/7 with only the name changed -- June as before, July with the
    new rate; a new type as a copy of the bonus, checked, calculated. All rolled back."""
    import datetime
    row = cur.execute("""select e.id, e.employer_id from py_employee e join py_employer r on r.id = e.employer_id
                         where nvl(e.model_code, r.model_code) = 1
                           and exists (select 1 from py_contract c where c.employee_id = e.id and c.valid_to is null)
                         order by e.id fetch first 1 rows only""").fetchone()
    if row is None:
        pytest.skip('no employee of model 1 with a contract (PY_DEMO.sql)')
    emp, er = row
    day = datetime.datetime(2099, 7, 1)
    try:
        cur.execute("insert into py_param (name, year, value, descr, source) values ('TST_EFKA_H2', 2099, 0.1, 'test', 'test')")
        cur.execute("""begin
          for f in (select ti.type_code, ti.item_code, ti.formula
                    from py_type_item ti join py_type ty on ty.code = ti.type_code
                    where ty.model_code = 1 and instr(ti.formula, 'P(''EFKA_ERG'')') > 0
                      and ti.valid_from = (select max(x.valid_from) from py_type_item x
                                           where x.type_code = ti.type_code and x.item_code = ti.item_code
                                             and x.valid_from <= :d)) loop
            py_core.set_formula(f.type_code, f.item_code,
                                replace(f.formula, 'P(''EFKA_ERG'')', 'P(''TST_EFKA_H2'')'), :d);
          end loop;
        end;""", d=day)
        efka = {}
        for month in (6, 7):
            r = cur.callfunc('py_core.new_run', int, [er, 2099, month, 1])
            cur.callproc('py_core.calculate', [r])
            efka[month] = cur.execute('select amount from py_result where run_id = :r and employee_id = :e and item_code = 310',
                                      r=r, e=emp).fetchone()[0]
            base = cur.execute('select least(amount, py_core.param(\'EFKA_CEIL\', 2099)) from py_result '
                               'where run_id = :r and employee_id = :e and item_code = 210', r=r, e=emp).fetchone()[0]
            rate = cur.execute("select py_core.param('EFKA_ERG', 2099) from dual").fetchone()[0] if month == 6 else 0.1
            assert abs(float(efka[month]) - round(float(base) * float(rate), 2)) < 0.006, (month, efka[month], base)
        code = 98
        assert cur.execute('select count(*) from py_type where code = :c', c=code).fetchone()[0] == 0
        cur.execute("""begin
          py_core.new_type(:c, 'Test επίδομα παραγωγικότητας', 1);
          for f in (select item_code, formula, valid_from from py_type_item where type_code = 3) loop
            py_core.add_formula(:c, f.item_code, f.formula, f.valid_from);
          end loop;
          py_core.check_type(:c);
        end;""", c=code)
        r = cur.callfunc('py_core.new_run', int, [er, 2099, 7, code])
        cur.callproc('py_core.set_input', [r, emp, 'AMOUNT', 300])
        cur.callproc('py_core.calculate', [r])
        got = dict(cur.execute('select item_code, amount from py_result where run_id = :r and employee_id = :e',
                               r=r, e=emp).fetchall())
        assert got[200] == 300 and float(got[310]) == 30.0 and float(got[900]) == round(300 - 30 - got[400], 2)
    finally:
        cur.connection.rollback()


def test_the_calculator_by_a_type():
    """py_core.simulate / solve: a type on an employee that is not (no run, nothing saved: also in a query, no DML),
    its inputs NAME=value; /api/payroll/simulate, the page sim of /payroll/"""
    c = read('PY_CORE.sql')
    for f in ('function simulate(p_type_code number', 'function solve(p_type_code number'):
        assert c.count(f) == 2, f
    body = c[c.index('  procedure sim_base('):c.index('end py_core;\n/\n\n-- the check')]
    for dml in ('insert ', 'update ', 'delete ', 'check_type('):
        assert dml not in body.lower().replace('v.delete', ''), dml
    src = os.path.join(HERE, '..', 'api', 'src', 'main', 'java', 'bk', 'api')
    j = open(os.path.join(src, 'Payroll.java'), encoding='utf-8').read()
    assert 'case "simulate" -> {' in j and 'py_core.simulate(?, ?, ?, ?, ?, ?, ?, ?)' in j
    assert 'py_core.solve(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)' in j
    assert 'GET  /api/payroll/simulate?' in j
    w = open(os.path.join(HERE, '..', 'api', 'src', 'main', 'resources', 'web', 'payroll.js'), encoding='utf-8').read()
    assert "['sim', 'Υπολογιστής ανά τύπο']" in w and 'async function sim()' in w and "py('simulate?'" in w
    # back deductions: the regular part again with what it keeps (OWED_BACK), what is below 0 not in what is paid
    assert '"OWED_BACK=" + owed.toPlainString()' in j and 'main.put("owed_back", owed);' in j
    assert 'a + Math.max(0, b)' in w and "ins.push('OWED_BACK')" in w


def test_db_the_calculator_by_a_type(cur):
    def slip(*a):
        s = cur.execute('select py_core.simulate(:1, :2, :3, :4, :5, :6, :7, :8) from dual', list(a)).fetchone()[0]
        return {int(k): float(v) for k, v in (x.split('=') for x in s.split(';'))}
    r = slip(1, 2026, 12, 1500, 40, 0, 5, None)
    assert (r[200], r[310], r[400], r[900]) == (1500, 200.55, 134.66, 1164.79)
    assert r[900] == round(r[200] - r[310] - r[400], 2)
    # backwards: the gross of a net, the net of that gross
    g = float(cur.execute("select py_core.solve(1, 2026, 12, 0, 40, 0, 5, null, 'SALARY', 1100) from dual").fetchone()[0])
    assert slip(1, 2026, 12, g, 40, 0, 5, None)[900] >= 1100 > slip(1, 2026, 12, g - 0.01, 40, 0, 5, None)[900]
    b = float(cur.execute("select py_core.solve(3, 2026, 12, 0, 40, 0, 5, null, 'AMOUNT', 500) from dual").fetchone()[0])
    assert slip(3, 2026, 12, 0, 40, 0, 5, 'AMOUNT=%s' % b)[900] == 500
    # back pay, and less than before: back deductions (all negative)
    r = slip(9, 2026, 12, 1300, 40, 0, 5, 'RETRO_OLD=1200;RETRO_MONTHS=6;RETRO_GIFTS=0.5')
    assert (r[710], r[310], r[400], r[900]) == (650, 86.9, 112.62, 450.48)
    r = slip(9, 2026, 12, 1400, 40, 0, 5, 'RETRO_OLD=1500;RETRO_MONTHS=3')
    assert (r[710], r[310], r[400], r[900]) == (-300, -40.11, -51.97, -207.92)
    for bad in ('X', 'AMOUNT=abc', 'A B=1'):
        with pytest.raises(oracledb.DatabaseError) as e:
            slip(1, 2026, 12, 1500, 40, 0, 5, bad)
        assert 'PY-362' in str(e.value), bad


def test_db_back_deductions_kept_from_the_regular(cur):
    """back pay less than before: its net below 0, not paid; kept from the regular runs after it (260: OWED_BACK up to
    their net, the rest the next month), py_check empty for them. All rolled back."""
    def slip(run, emp):
        return {int(i): float(a) for i, a in cur.execute(
            'select item_code, amount from py_result where run_id = :1 and employee_id = :2', [run, emp])}
    try:
        acc = cur.execute('select min(id) from bk_account').fetchone()[0]
        er, emp = cur.var(int), cur.var(int)
        cur.execute("insert into py_employer (name, account_id) values ('Εργοδότης (lab)', :1) returning id into :2", [acc, er])
        cur.execute("insert into py_employee (employer_id, name, children, account_id) values (:1, 'Εργαζόμενος (lab)', 0, :2) "
                    "returning id into :3", [er.getvalue()[0], acc, emp])
        er, emp = er.getvalue()[0], emp.getvalue()[0]
        cur.execute("insert into py_contract (employee_id, valid_from, salary) values (:1, date '2099-01-01', 1400)", [emp])
        # February: back pay of 30 months at 1.400 instead of 1.500 -- owed 2.079,12
        r9 = cur.callfunc('py_core.new_run', int, [er, 2099, 2, 9])
        cur.callproc('py_core.set_input', [r9, emp, 'RETRO_OLD', 1500])
        cur.callproc('py_core.set_input', [r9, emp, 'RETRO_MONTHS', 30])
        cur.callproc('py_core.calculate', [r9])
        owed = -slip(r9, emp)[900]
        assert slip(r9, emp)[710] == -3000 and owed == 2079.12
        # March: all its net kept; April: the rest
        nets = []
        for m in (3, 4, 5):
            r1 = cur.callfunc('py_core.new_run', int, [er, 2099, m, 1])
            cur.callproc('py_core.calculate', [r1])
            s = slip(r1, emp)
            before = round(s[200] - s[310] - s[400], 2)
            nets.append((s[260], s[900], before))
        (k3, n3, b3), (k4, n4, b4), (k5, n5, b5) = nets
        assert (k3, n3) == (b3, 0)
        assert k4 == round(owed - k3, 2) and n4 == round(b4 - k4, 2) > 0
        assert (k5, n5) == (0, b5)
        assert cur.execute("select count(*) from py_check where what = 'NET' and ref like :1",
                           ['%/' + str(emp)]).fetchone()[0] == 0
    finally:
        cur.connection.rollback()


def test_db_the_extra_benefits_by_the_scale_on_the_income_of_the_year(cur):
    """the έκτακτες παροχές (type 10, 400; the bonus, type 3: 25%): the tax of the year with it less without it, on the regular of the year (salary less its
    ΕΦΚΑ, x 14) -- as a payslip of a payroll office: 3.500 and a bonus of 1.173,90 in a month, ΕΦΚΑ 624,90, tax
    1.108,87 there (1.108,88 here: a cent of rounding)"""
    def slip(*a):
        s = cur.execute('select py_core.simulate(:1, :2, :3, :4, :5, :6, :7, :8) from dual', list(a)).fetchone()[0]
        return {int(k): float(v) for k, v in (x.split('=') for x in s.split(';'))}
    r, b = slip(1, 2026, 12, 3500, 40, 0, 5, None), slip(10, 2026, 12, 3500, 40, 0, 5, 'AMOUNT=1173.90')
    assert b[135] == 1173.90 and slip(3, 2026, 12, 3500, 40, 0, 5, 'AMOUNT=1173.90')[400] == 254.23  # 25% of 1.016,95, cut
    assert round(r[310] + b[310], 2) == 624.90
    assert r[400] == 691.92 and round(r[400] + b[400], 2) == 1108.87
    year = (3500 - 467.95) * 14
    tax = lambda x: float(cur.callfunc('py_core.fmy_annual', float, [x, 2026, 0]))
    assert b[400] == round(tax(year + b[350]) - tax(year), 2)


def test_db_the_gift_as_a_salary_of_its_month(cur):
    """the Christmas gift (type 4, 400): as a salary of its month, its taxable x 14, the tax of the year, / 14, cut to
    the cent -- as a payslip of a payroll office: a salary of 3.500, the gift 3.645,81, ΕΦΚΑ 487,44, tax 743,71"""
    s = cur.execute('select py_core.simulate(4, 2026, 12, 3500, 40, 0, 5, null) from dual').fetchone()[0]
    g = {int(k): float(v) for k, v in (x.split('=') for x in s.split(';'))}
    assert (g[200], g[310], g[400]) == (3645.81, 487.44, 743.71)
    assert round(g[200] - g[310] - g[400], 2) == g[900] == 2414.66


def test_the_rounding_of_each_item():
    """PY_ITEM.ROUNDING: T cut (the default, as the payroll offices), R rounded -- each amount to the cent, and each
    ROUND of its formulas (to_sql: py_core.rnd(:RMODE, ...)); py_core.set_rounding; the API and the page of the items"""
    t = read('PY_TABLES.sql')
    assert "rounding    varchar2(1)   default 'T' not null constraint py_item_rounding_ck check (rounding in ('T', 'R'))" in t
    assert "add_col('py_item', 'rounding'," in t
    c = read('PY_CORE.sql')
    for f in ('function rnd(p_mode number, p_x number, p_d number default 0) return number deterministic',
              'procedure set_rounding(p_item_code number, p_rounding varchar2)'):
        assert c.count(f) == 2, f
    assert "f := regexp_replace(f, '(^|[^A-Z0-9_:.])ROUND\\(', '\\1py_core.rnd(:RMODE, ');" in c
    assert c.count("v(':RMODE') := fs(j).rmode;") == 2 and c.count('rnd(fs(j).rmode, nvl(eval(sq, v), 0), 2)') == 2
    assert to_sql("ROUND([350] * 0.25, 2)") == 'py_core.rnd(:RMODE, :I_350 * 0.25, 2)'
    src = os.path.join(HERE, '..', 'api', 'src', 'main', 'java', 'bk', 'api')
    java = open(os.path.join(src, 'Payroll.java'), encoding='utf-8').read()
    assert 'py_core.set_rounding(?, ?)' in java
    js = open(os.path.join(src, '..', '..', '..', 'resources', 'web', 'payroll.js'), encoding='utf-8').read()
    assert "'Αποκοπή'" in js and "'Στρογγυλοποίηση'" in js


def test_db_the_rounding_of_an_item(cur):
    """the tax of 1.500: 134,6614... cut 134,66 (T, the default), rounded 134,67 (R); all rolled back"""
    sim = lambda: float(dict(x.split('=') for x in cur.execute(
        'select py_core.simulate(1, 2026, 12, 1500, 40, 0, 5, null) from dual').fetchone()[0].split(';'))['400'])
    try:
        assert cur.execute('select rounding from py_item where code = 400').fetchone()[0] == 'T'
        assert sim() == 134.66
        cur.callproc('py_core.set_rounding', [400, 'R'])
        assert sim() == 134.67
        assert float(cur.execute('select py_core.rnd(0, 2.999, 2) + py_core.rnd(1, 2.999, 2) from dual').fetchone()[0]) == 5.99
        try:
            cur.callproc('py_core.set_rounding', [400, 'X'])
            assert False
        except Exception as e:
            assert 'PY-364' in str(e) or '-20364' in str(e), e
    finally:
        cur.connection.rollback()
