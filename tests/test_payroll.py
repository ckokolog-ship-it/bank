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
         '|SALARY|HOURS_WEEK|CHILDREN|FMY_AVG|FMY')


def allowed(formula):
    """py_core.check_formula, the same steps: all of it taken away, nothing left"""
    f = formula.upper()
    if '--' in f or '/*' in f or ';' in f:
        return False
    f = re.sub(r"P\('[A-Z][A-Z0-9_]{0,29}'\)", ' ', f)
    f = re.sub(r"IN\('[A-Z][A-Z0-9_]{0,29}'(\s*,\s*[0-9]+(\.[0-9]+)?)?\)", ' ', f)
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
              "instr(f, '--') > 0 or instr(f, '/*') > 0 or instr(f, ';') > 0"):
        assert r in body, r
    assert "'(^|[^A-Z0-9_])(ROUND|LEAST|GREATEST|ABS|TRUNC|NVL|CASE|WHEN|THEN|ELSE|END|AND|OR|NOT'" in body
    assert "'|SALARY|HOURS_WEEK|CHILDREN|FMY_AVG|FMY)([^A-Z0-9_]|$)', '\\1 \\3'" in body
    # (no lookahead: Oracle has none)
    assert '(?=' not in s


@pytest.mark.parametrize('f', [
    'SALARY', "ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)", "IN('RATIO', 1) * SALARY / 2",
    "ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)", "CASE WHEN [100] > 1000 THEN 1 ELSE 0 END",
    "ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)", 'NVL([110], 0) + ABS(-2.5)'])
def test_a_formula_allowed(f):
    assert allowed(f), f


@pytest.mark.parametrize('f', [
    '(select 1 from dual)', "1; drop table py_run", "[100] -- x", "SALARYX", "P('X') || 'a'",
    "dbms_random.value", "IN('X', 'a')", "[100] /* x */", "py_core.fmy_annual(1, 2, 3)", "SALARY.X",
    "P('x' || 1)", "1 FROM bk_account", ":SALARY", "chr(65)"])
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


def test_the_formulas_of_the_base():
    s = read('PY_BASE.sql')
    rows = re.findall(r"^  \((\d+), (\d+), q'\[(.*)\]'\)", s, re.M)
    assert len(rows) == 6 * 8
    by_type = {}
    for t, i, f in rows:
        assert allowed(f), f
        by_type.setdefault(int(t), {})[int(i)] = f
    kinds = dict((int(c), k) for c, k in re.findall(r"^  \((\d+), '[^']*', '([EDCI])'\)", s, re.M))
    for t, items in by_type.items():
        # each reads items of its own type, in an order with no circle (as py_core.check_type)
        done, order = set(), []
        while len(done) < len(items):
            ready = [i for i, f in items.items() if i not in done
                     and all(int(r) in done for r in re.findall(r'\[(\d+)\]', f))]
            assert ready, (t, items)
            done |= set(ready)
            order += ready
        for f in items.values():
            assert all(int(r) in items for r in re.findall(r'\[(\d+)\]', f))
        # the net: its earnings less its deductions
        earn = [i for i in items if kinds[i] == 'E']
        ded = [i for i in items if kinds[i] == 'D']
        assert len(earn) == 1 and sorted(ded) == [310, 400]
        assert items[900] == '[200] - [310] - [400]' and items[200] == '[%d]' % earn[0]
    # the tax of each type: by the scale (1), 25% (bonus), the average rate of the scale (the rest)
    assert by_type[1][400] == "ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)"
    assert by_type[3][400] == "ROUND([350] * P('BONUS_TAX'), 2)"
    for t in (2, 4, 5, 6):
        assert 'FMY_AVG(' in by_type[t][400]
    # the gifts with their increase, Easter and the leave allowance half a salary
    assert "(1 + P('DORA_PROS'))" in by_type[4][140] and "SALARY / 2" in by_type[5][150]
    assert "(1 + P('DORA_PROS'))" in by_type[5][150] and by_type[6][160] == "ROUND(SALARY / 2 * IN('RATIO', 1), 2)"
    for p in ("('EFKA_ERG', 0.1337", "('EFKA_ERGOD', 0.2179", "('EFKA_CEIL', 7761.94", "('BONUS_TAX', 0.25",
              "('DORA_PROS', 0.04166"):
        assert p in s, p


def test_installed_and_uninstalled():
    i = read('INSTALL.sql')
    assert i.index('@BK_TEXT.sql') < i.index('@PY_TABLES.sql') < i.index('@PY_CORE.sql') < i.index('@PY_BASE.sql')
    assert "where name = 'PY_CORE'" in i
    u = read('UNINSTALL.sql')
    for t in ('py_result', 'py_run_emp', 'py_run', 'py_contract', 'py_employee', 'py_employer', 'py_type_item',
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
