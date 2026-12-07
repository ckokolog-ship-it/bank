#!/usr/bin/env python3
"""mkreports.py -- the reports of the bank in the XML of Oracle Reports 14 (rwconverter makes the .rdf:
build_reports.sh, on forms1):

  BK_STATEMENT  the statement (καρτέλα) of an account: its lines of the period by their book date, the value
                date, the entry and its words, debit, credit, the running balance
  BK_CC_STATEMENT  the statement (κίνηση) of a credit card: its lines of the period of the statement, the balance
                what is owed (charges less payments); under the title its minimum and its due date
  BK_LN_SCHEDULE  the schedule of a loan: its installments (their interest, their principal, the principal left,
                each paid or not, late, its fee); under the title its principal, months, rate and day
  BK_BR_CASH    the cash of a branch: each day of the period by channel (the counter, its ATMs), in and out in
                euro, the running cash (P_ACCOUNT: the code of the branch as a number, 2 for 0002)
  BK_INTEREST   its interest: the stretches of the period (balance x rate x days / days of the year) as
                credit, the capitalizations (gross; the tax and the net in the words) as debit; the balance:
                the interest accrued and not capitalized yet (6 decimals, as BK_ACCRUAL)
  BK_VOUCHER    the voucher of one entry (P_ENTRY), as PAY_40 of Report Builder: ΓΡΑΜΜΑΤΙΟ ΕΙΣΠΡΑΞΗΣ, ΕΝΤΑΛΜΑ
                ΠΛΗΡΩΜΗΣ or ΣΥΜΨΗΦΙΣΤΙΚΗ ΕΓΓΡΑΦΗ by its kind; its head as lines of text of a fixed width written by a
                function, in boxes; its lines (two rows each; the cash not printed); the total, in words in euro
                and in drachmas, the signatures, pushed down with the rows; the attached, only when there are

On the right of the line under the title, the branch of the account (bk_report.branch).

The parameters: P_KIND (S, I, C, L, B), P_ACCOUNT (the id of the account), P_FROM and P_TO (DD/MM/YYYY). The rows:
bk_report.report_rows of the database (db/BK_REPORT.sql). On every page, on top "from the carry-over" (από
μεταφορά): the totals before its first row (the first PRIOR_*, a summary reset at the page); at the bottom "to
the carry-over" (σε μεταφορά): with its last row (the last CUM_* and BALANCE). After the last row: the totals
of the period, the balance before it and at its end. (The layout: as the ledgers of the mini market.)

The reports of the ledger (GL_*, A4 landscape; their rows gl_report.print_rows of db/GL_REPORT.sql, each with the
second currency of the company beside, its columns empty when it has none):

  GL_BALANCE    the balance sheet (P_KIND B) or the results (R) to the period P_TO, the year before beside
  GL_TRIAL      the trial balance (ισοζύγιο) of the periods P_FROM-P_TO, each account up to P_LEVEL (none: all)
  GL_DAYBOOK    the journal book (ημερολόγιο): each entry and its lines (of the journal P_JOURNAL, or all); the
                carry-over of each page, in both currencies; a line in a foreign currency: its amount and rate (FX)
  GL_LEDGER     the ledger (αναλυτικό καθολικό): each account (P_ACCOUNT and those under it, or all), its balance
                before, its lines with the balance after each one (in a foreign currency: its amount and rate), its sums
  GL_VAT        the VAT (P_KIND V) of the periods P_FROM-P_TO (1-12): the sales and the purchases, each code its rate,
                its net value and its VAT, the lines without a code; their sums, the VAT to pay (or the credit)

Their parameters: P_KIND, P_COMPANY, P_YEAR, P_FROM, P_TO (periods 0-13), P_ACCOUNT, P_JOURNAL, P_LEVEL.

The XML is ASCII, as the forms: the Greek (the title, the headings, the words) comes from the database when
the report runs (bk_report.title and bk_report.label, in formula columns).

  python3 mkreports.py        (writes BK_*.xml here)
"""
import re
import os
from xml.sax.saxutils import quoteattr

HERE = os.path.dirname(os.path.abspath(__file__))

# A4 portrait, in inches; the body under the heading of the page, above its foot
PAGE_W, PAGE_H = 8.27, 11.69
LEFT = 0.4
BODY_Y, BODY_H = 1.35, 9.55
FOOT_Y = BODY_Y + BODY_H + 0.1
ROW_H = 0.17
# Helvetica: a face the Reports of Linux has (Arial it has not: rwconverter put Symbol in its place, and so "GR" became
# "ΓΡ" in HTML and the Greek symbols in PDF); in PDF a TrueType with Greek in its place by uifont.ali (DejaVu Sans:
# pdf_fonts.sh on forms1; on Windows Helvetica -> Arial)
FONT, SIZE = 'Helvetica', 8
# the rows: 7 points (in the PDF the face is DejaVu Sans, wider than Helvetica: at 8 the words of a row were cut)
ROW_SIZE = 7

# the columns: (item, x in the body, width, alignment); the heading of the page has the same x + LEFT
COLS = [('LDATE', 0.00, 0.72, 'start'), ('DOC_TEXT', 0.75, 0.72, 'start'), ('DESCR', 1.50, 2.55, 'start'),
        ('DEBIT', 4.08, 0.95, 'end'), ('CREDIT', 5.06, 1.00, 'end'), ('BALANCE', 6.09, 1.15, 'end')]
X = {c: (x, w, a) for c, x, w, a in COLS}

# the data of the query: (name, datatype, width)
ITEMS = [('SEQ', 'number', 22), ('LDATE', 'date', 9), ('DOC_TEXT', 'vchar2', 40), ('DESCR', 'vchar2', 300),
         ('DEBIT', 'number', 22), ('CREDIT', 'number', 22), ('BALANCE', 'number', 22),
         ('PRIOR_DEBIT', 'number', 22), ('PRIOR_CREDIT', 'number', 22), ('PRIOR_BALANCE', 'number', 22),
         ('CUM_DEBIT', 'number', 22), ('CUM_CREDIT', 'number', 22)]

# the summaries: (name, source, function, reset); a page one only in the margin
SUMMARIES = [('CS_PF_DEBIT', 'PRIOR_DEBIT', 'first', 'page'), ('CS_PF_CREDIT', 'PRIOR_CREDIT', 'first', 'page'),
             ('CS_PF_BALANCE', 'PRIOR_BALANCE', 'first', 'page'),
             ('CS_PL_DEBIT', 'CUM_DEBIT', 'last', 'page'), ('CS_PL_CREDIT', 'CUM_CREDIT', 'last', 'page'),
             ('CS_PL_BALANCE', 'BALANCE', 'last', 'page'),
             ('CS_T_DEBIT', 'DEBIT', 'sum', 'report'), ('CS_T_CREDIT', 'CREDIT', 'sum', 'report'),
             ('CS_OPEN', 'PRIOR_BALANCE', 'first', 'report'), ('CS_CLOSE', 'BALANCE', 'last', 'report')]

# the words: formula columns of the report, from the database
LABELS = ['DATE', 'DOC', 'DESCR', 'DEBIT', 'CREDIT', 'BALANCE', 'FROM_CARRY', 'TO_CARRY', 'TOTALS',
          'OPEN', 'CLOSE', 'PAGE']

QUERY = ("select seq, ldate, doc_text, descr, debit, credit, balance, prior_debit, prior_credit, "
         "prior_balance, cum_debit, cum_credit\n"
         "from table(bk_report.report_rows(:P_KIND, :P_ACCOUNT, to_date(:P_FROM, 'DD/MM/YYYY'), "
         "to_date(:P_TO, 'DD/MM/YYYY')))\norder by seq")

MONEY, MONEY6 = 'NNNGNNNGNN0D00', 'NNNGNNNGNN0D000000'
REPORTS = {
    'BK_STATEMENT': dict(kind='S', mask=MONEY),
    'BK_CC_STATEMENT': dict(kind='C', mask=MONEY),
    'BK_LN_SCHEDULE': dict(kind='L', mask=MONEY),
    'BK_BR_CASH': dict(kind='B', mask=MONEY),
    # the interest of a stretch and the accrued ones with 6 decimals (as BK_ACCRUAL); a capitalization 2
    'BK_INTEREST': dict(kind='I', mask=MONEY6, masks={'DEBIT': MONEY}),
}


def attrs(d):
    return ' '.join('%s=%s' % (k, quoteattr(str(v))) for k, v in d.items())


def geo(x, y, w, h):
    return '<geometryInfo x="%.5f" y="%.5f" width="%.5f" height="%.5f"/>' % (x, y, w, h)


def field(name, source, x, y, w, h=ROW_H, align='start', mask=None, bold=False, size=SIZE, pad='        ',
          trigger=None, face=None):
    a = dict(name=name, source=source, minWidowLines=1, spacing=0, alignment=align)
    if mask:
        a['formatMask'] = mask
    lines = [pad + '<field %s>' % attrs(a),
             pad + '  <font face="%s" size="%d"%s/>' % (face or FONT, size, ' bold="yes"' if bold else ''),
             pad + '  ' + geo(x, y, w, h)]
    if trigger:
        # a function of programUnits returning boolean: shown or not (as in PAY_40: in advancedLayout)
        lines.append(pad + '  <advancedLayout formatTrigger="%s"/>' % trigger)
    return '\n'.join(lines + [pad + '</field>'])


def formula_name(label):
    return 'CF_L_' + label


def build(name, r):
    mask = r['mask']
    masks = r.get('masks', {})
    out = ['<?xml version="1.0" encoding="UTF-8" ?>',
           '<report name="%s" DTDVersion="9.0.2.0.10" unitOfMeasurement="inch">' % name.lower(),
           '  <data>']
    for p, dt, w, init in (('P_KIND', 'character', 1, r['kind']), ('P_ACCOUNT', 'number', 10, None),
                           ('P_FROM', 'character', 10, None), ('P_TO', 'character', 10, None)):
        a = dict(name=p, datatype=dt, width=w)
        if init:
            a['initialValue'] = init
        out.append('    <userParameter %s/>' % attrs(a))
    out += ['    <dataSource name="Q_ROWS">',
            '      <select>',
            '      <![CDATA[%s]]>' % QUERY,
            '      </select>',
            '      <group name="G_ROWS">']
    for i, (n, dt, w) in enumerate(ITEMS, 1):
        out += ['        <dataItem %s>' % attrs(dict(name=n, datatype=dt, columnOrder=10 + i, width=w,
                                                       defaultLabel=n.title())),
                '          <dataDescriptor %s/>' % attrs(dict(expression=n.lower(), descriptiveExpression=n,
                                                                order=i, width=w)),
                '        </dataItem>']
    out += ['      </group>', '    </dataSource>']
    for n, src, fn, reset in SUMMARIES:
        out.append('    <summary %s/>' % attrs(dict(name=n, source=src, function=fn, width=22, precision=12,
                                                    scale=6, reset=reset, compute='report')))
    out.append('    <formula %s/>' % attrs(dict(name='CF_TITLE', source='cf_titleformula', datatype='character',
                                                width=300)))
    out.append('    <formula %s/>' % attrs(dict(name='CF_PERIOD', source='cf_periodformula', datatype='character',
                                                width=100)))
    out.append('    <formula %s/>' % attrs(dict(name='CF_BRANCH', source='cf_branchformula', datatype='character',
                                                width=100)))
    for lb in LABELS:
        out.append('    <formula %s/>' % attrs(dict(name=formula_name(lb), source=formula_name(lb).lower() + 'formula',
                                                    datatype='character', width=100)))
    out.append('  </data>')

    # the layout: the rows and after them the totals, in the body; the heading and the foot of each
    # page (with the carry-over) in the margin
    out += ['  <layout>',
            '  <section name="main" width="%.5f" height="%.5f">' % (PAGE_W, PAGE_H),
            '    <body width="%.5f" height="%.5f">' % (PAGE_W - 2 * LEFT, BODY_H),
            '      <location x="%.5f" y="%.5f"/>' % (LEFT, BODY_Y),
            '      <frame name="M_ROWS">',
            '        ' + geo(0, 0, 7.30, ROW_H * 6),
            '        <generalLayout verticalElasticity="variable"/>',
            '        <repeatingFrame name="R_ROWS" source="G_ROWS" printDirection="down" minWidowRecords="1" '
            'columnMode="no">',
            '          ' + geo(0, 0, 7.30, ROW_H),
            '          <generalLayout verticalElasticity="expand"/>']
    for c, x, w, a in COLS:
        m = 'DD/MM/YYYY' if c == 'LDATE' else masks.get(c, mask) if a == 'end' else None
        out.append(field('F_' + c, c, x, 0, w, align=a, mask=m, size=ROW_SIZE, pad='          '))
    out.append('        </repeatingFrame>')
    # the totals after the last row: a frame of their own under the rows, pushed down with them as
    # one (fields alone at the bottom edge of M_ROWS stayed where they were drawn, on the 5th row)
    y = ROW_H * 1.5
    out += ['        <frame name="M_TOTALS">',
            '          ' + geo(0, y, 7.30, ROW_H * 3.8)]
    x, w, _ = X['DESCR']
    rows = [('F_OPEN', formula_name('OPEN'), [('F_OPEN_B', 'CS_OPEN', 'BALANCE')]),
            ('F_TOTALS', formula_name('TOTALS'), [('F_T_DEBIT', 'CS_T_DEBIT', 'DEBIT'), ('F_T_CREDIT', 'CS_T_CREDIT', 'CREDIT')]),
            ('F_CLOSE', formula_name('CLOSE'), [('F_CLOSE_B', 'CS_CLOSE', 'BALANCE')])]
    for k, (fname, label, vals) in enumerate(rows):
        yy = y + ROW_H * 0.2 + k * ROW_H * 1.2
        out.append(field(fname, label, x, yy, w, align='end', bold=True, pad='          '))
        for vn, src, col in vals:
            cx, cw, _ = X[col]
            out.append(field(vn, src, cx, yy, cw, align='end', mask=masks.get(col, mask), bold=True, pad='          '))
    out += ['        </frame>', '      </frame>', '    </body>', '    <margin>']
    # the heading: the title, the period, the page; the headings of the columns; from the carry-over
    out.append(field('F_TITLE', 'CF_TITLE', LEFT, 0.30, 5.6, h=0.24, bold=True, size=12))
    out.append(field('F_PERIOD', 'CF_PERIOD', LEFT, 0.58, 5.0, h=0.2, size=9))
    out.append(field('F_BRANCH', 'CF_BRANCH', LEFT + 5.1, 0.58, 2.14, h=0.2, align='end', size=9))
    out.append(field('F_L_PAGE', formula_name('PAGE'), LEFT + 5.6, 0.30, 0.9, h=0.2, align='end', size=9))
    out.append(field('F_PAGE', 'PageNumber', LEFT + 6.55, 0.30, 0.6, h=0.2, size=9))
    for c, lb in (('LDATE', 'DATE'), ('DOC_TEXT', 'DOC'), ('DESCR', 'DESCR'), ('DEBIT', 'DEBIT'),
                  ('CREDIT', 'CREDIT'), ('BALANCE', 'BALANCE')):
        x, w, a = X[c]
        out.append(field('F_H_' + c, formula_name(lb), LEFT + x, 0.88, w, align=a, bold=True))
    for fname, label, vals, yy in (
            ('F_FROM', 'FROM_CARRY', [('F_PF_DEBIT', 'CS_PF_DEBIT', 'DEBIT'), ('F_PF_CREDIT', 'CS_PF_CREDIT', 'CREDIT'),
                                      ('F_PF_BALANCE', 'CS_PF_BALANCE', 'BALANCE')], 1.10),
            ('F_TO', 'TO_CARRY', [('F_PL_DEBIT', 'CS_PL_DEBIT', 'DEBIT'), ('F_PL_CREDIT', 'CS_PL_CREDIT', 'CREDIT'),
                                  ('F_PL_BALANCE', 'CS_PL_BALANCE', 'BALANCE')], FOOT_Y)):
        x, w, _ = X['DESCR']
        out.append(field(fname, formula_name(label), LEFT + x, yy, w, align='end', bold=True))
        for vn, src, col in vals:
            cx, cw, _ = X[col]
            out.append(field(vn, src, LEFT + cx, yy, cw, align='end', mask=masks.get(col, mask), bold=True))
    out += ['    </margin>', '  </section>', '  </layout>', '  <programUnits>']

    def fn(n, body):
        out.extend(['    <function name="%s" returnType="character">' % n,
                    '      <textSource>',
                    '      <![CDATA[function %s return Char is\nbegin\n  %s\nend;]]>' % (n, body),
                    '      </textSource>',
                    '    </function>'])
    fn('cf_titleformula', 'return bk_report.title(:P_KIND, :P_ACCOUNT);')
    fn('cf_periodformula', "return bk_report.period(:P_KIND, :P_ACCOUNT, to_date(:P_FROM, 'DD/MM/YYYY'), "
                           "to_date(:P_TO, 'DD/MM/YYYY'));")
    fn('cf_branchformula', 'return bk_report.branch(:P_KIND, :P_ACCOUNT);')
    for lb in LABELS:
        fn(formula_name(lb).lower() + 'formula', "return bk_report.label('%s', :P_KIND);" % lb)
    out += ['  </programUnits>',
            '  <reportPrivate defaultReportType="tabular" versionFlags2="0" templateName=""/>',
            '</report>']
    xml = '\n'.join(out) + '\n'
    assert all(ord(c) < 128 for c in xml), name
    return xml


# -- the voucher (BK_VOUCHER), object by object as PAY_40 of Report Builder ----------------------------------------
# The same tree, the same places (inches), the same «print on» and anchors; only the data are those of the bank and
# its words come from bk_report.voucher_text (the XML is ASCII). R_2: one voucher a record of G_ENT, one a page
# (maxRecordsPerPage 1): one entry (P_ENTRY) or those of a day (P_DAY dd/mm/yyyy), of a branch (P_BRANCH), from a
# number to a number (P_FROM, P_TO), as the &PWhere of PAY_40. M_1, the form: its head on every page (allPage); the
# lines in M_1_GRPFR, a frame of a fixed size: what does not fit goes on to the next page under the same head; the
# cash not printed (the format trigger of R_1). Under the lines, anchored to M_1_GRPFR and on the last page only
# (lastPage): the total in euro and drachmas, in words, the signatures; «continues» on all but the last
# (allButLastPage) -- no format trigger with a column of the page (REP-1275). The attached (M_2_GRPFR2): only when
# there are (the format trigger, as SynPar), their head on every page, their sums on the last.
# (Courier New: TrueType, of any size; «Courier» of Windows is a bitmap one of 10, 12, 15 only -- Report Builder
# drew the 7 as 10: the IBAN cut, LINE1 in two rows, REP-1814)
VFONT, VSIZE = 'Courier New', 7
VMONEY = 'NNNGNNNGNN0D00'
# (the balance of the running totals: below 0 too, its minus after it)
VBAL = 'NNNGNNNGNN0D00MI'
# the columns of a line (no drachmas): the account (its name on the 2nd row), Χ/Π, debit, credit, the running debit,
# the running credit, the balance of them (running debit - running credit); each amount column VW wide
B26_Y = 6.87012
B41_Y = 7.16000
X_CODE, W_CODE, X_XP, W_XP = 0.32000, 1.60000, 1.97000, 0.34000
VW = 0.88000
X_DEB, X_CRE, X_RUND, X_RUNC, X_BAL = (2.32000 + i * VW for i in range(5))
# (name, type, width, its value at first: the voucher 9399, the one the lab ran, so that it runs in Report Builder
# at once; P_DAY given wins over it -- bk_report.voucher_list)
VPARAMS = [('P_ENTRY', 'number', 12, '9399'), ('P_DAY', 'character', 10, None), ('P_BRANCH', 'character', 4, None),
           ('P_FROM', 'number', 12, None), ('P_TO', 'number', 12, None)]
VLIST = 'table(bk_report.voucher_list(:P_ENTRY, :P_DAY, :P_BRANCH, :P_FROM, :P_TO)) v'
# Q_1: the vouchers and their lines, two groups as G_2 / G_1 of PAY_40
VQUERY = ('select v.entry_id, v.book_date, v.total, r.seq, r.code, r.descr, substr(r.axia, 1, 1) axia, r.amount, '
          'r.cur, r.debit_cur, r.credit_cur, r.rate, '
          'r.is_cash, nvl(r.debit, 0) debit, nvl(r.credit, 0) credit, r.debit debit_v, r.credit credit_v, '
          'r.cum_debit, r.cum_credit, r.prior_debit, r.prior_credit, r.cum_debit - r.cum_credit bal, '
          'r.prior_debit - r.prior_credit prior_bal\nfrom %s, table(bk_report.voucher_rows(v.entry_id)) r\n'
          'order by v.entry_id, r.seq' % VLIST)
VG_ENT = [('ENTRY_ID', 'number', 22, 'v.entry_id'), ('BOOK_DATE', 'date', 9, 'v.book_date'),
          ('TOTAL', 'number', 22, 'v.total')]
VG_LINES = [('SEQ', 'number', 22, 'r.seq'), ('CODE', 'vchar2', 34, 'r.code'), ('DESCR', 'vchar2', 300, 'r.descr'),
            # (Χ or Π alone: its currency and amount in it on the 2nd row, in their columns)
            ('AXIA', 'vchar2', 30, 'substr(r.axia, 1, 1)'), ('AMOUNT', 'number', 22, 'r.amount'),
            # (the 2nd currency of the line, for information: that of its account when not euro, the base one -- paid
            # in dollars, its value in euro on the 1st row)
            ('CUR', 'vchar2', 3, 'r.cur'), ('DEBIT_CUR', 'number', 22, 'r.debit_cur'),
            ('CREDIT_CUR', 'number', 22, 'r.credit_cur'),
            # (and its rate of the day, under the running ones: they are of euro only)
            ('RATE', 'vchar2', 30, 'r.rate'),
            ('IS_CASH', 'vchar2', 1, 'r.is_cash'),
            # (0, not null: a page of debits only, its credit 0,00 -- not empty)
            ('DEBIT', 'number', 22, 'nvl(r.debit, 0)'), ('CREDIT', 'number', 22, 'nvl(r.credit, 0)'),
            # (in their columns: empty, not 0,00, where the line has none)
            ('DEBIT_V', 'number', 22, 'r.debit'), ('CREDIT_V', 'number', 22, 'r.credit'),
            # (the running totals: debit and credit up to the line, of the voucher)
            ('CUM_DEBIT', 'number', 22, 'r.cum_debit'), ('CUM_CREDIT', 'number', 22, 'r.cum_credit'),
            # (and before it: of the first line of a page, the «ΑΠΟ ΜΕΤΑΦΟΡΑ» of the page)
            ('PRIOR_DEBIT', 'number', 22, 'r.prior_debit'), ('PRIOR_CREDIT', 'number', 22, 'r.prior_credit'),
            # (the balance: running debit - running credit, up to the line and before it)
            ('BAL', 'number', 22, 'r.cum_debit - r.cum_credit'),
            ('PRIOR_BAL', 'number', 22, 'r.prior_debit - r.prior_credit')]
# the totals of the page (its lines) and the running ones (up to its last line), on every page; the last: debit =
# credit. (Columns of the page: in fields only -- in a format trigger, REP-1275)
VPAGE_SUMS = [('CS_PG_DEBIT', 'DEBIT', 'sum'), ('CS_PG_CREDIT', 'CREDIT', 'sum'),
              ('CS_RUN_DEBIT', 'CUM_DEBIT', 'last'), ('CS_RUN_CREDIT', 'CUM_CREDIT', 'last'),
              # (brought forward: the running totals before the first line of the page -- those of the page before)
              ('CS_CARRY_DEBIT', 'PRIOR_DEBIT', 'first'), ('CS_CARRY_CREDIT', 'PRIOR_CREDIT', 'first'),
              ('CS_RUN_BAL', 'BAL', 'last'), ('CS_CARRY_BAL', 'PRIOR_BAL', 'first')]
# Q_2: the attached of the vouchers of the parameters (as Q_2 of PAY_40: G_3 / G_4), not linked to Q_1: printed in the
# trailer, after all, a voucher of attached a page (R_4); only the vouchers that have (attach_rows)
AQUERY = ('select v.entry_id att_of, a.seq aseq, a.adate, a.kind akind, a.entry_id aentry, a.doc adoc, a.net anet, '
          'a.tax atax, a.total atotal\nfrom %s, table(bk_report.attach_rows(v.entry_id)) a\n'
          'order by v.entry_id, a.seq' % VLIST)
AG_E = [('ATT_OF', 'number', 22, 'v.entry_id')]
AG = [('ASEQ', 'number', 22, 'a.seq'), ('ADATE', 'date', 9, 'a.adate'), ('AKIND', 'vchar2', 3, 'a.kind'),
      ('AENTRY', 'number', 22, 'a.entry_id'), ('ADOC', 'vchar2', 100, 'a.doc'), ('ANET', 'number', 22, 'a.net'),
      ('ATAX', 'number', 22, 'a.tax'), ('ATOTAL', 'number', 22, 'a.total')]
# its words (bk_report.voucher_text), formulas of G_ENT: of the voucher of each record
VTEXTS = (['BANK', 'BANK_FULL', 'BANK_ID', 'L_STORE', 'STORE', 'L_DEPT', 'DEPT', 'TITLE', 'NO', 'SERIES', 'PARNO']
          + ['LINE%d' % i for i in range(7)]
          + ['AITIOL', 'H_ACC', 'H_DESCR', 'H_AXIA', 'H_DEBIT', 'H_CREDIT', 'H_PROOD', 'H_BAL', 'TOTAL', 'WORDS_EUR',
             'SIGN1',
             'SIGN2', 'PLACE', 'CHECKED', 'BOOKED', 'CONTINUES', 'H_RUN_D', 'H_RUN_C', 'PG_SUMS', 'RUN_SUMS', 'L_DEBIT',
             'L_CREDIT', 'FROM_CARRY', 'TO_CARRY'])
# the words of the attached: formulas of G_ATT_E (of its voucher, :ATT_OF) -- in the trailer, out of G_ENT
ATEXTS = ['ATT_TITLE', 'ATT_DATE', 'ATT_DOC', 'ATT_NET', 'ATT_TAX', 'ATT_TOTAL', 'ATT_NO', 'ATT_SUMS']


def atext(key):
    return 'CF_A_' + key


# the attached in the trailer: their places those of PAY_40 (from 11.17 on, after M_1) this higher
TRAILER_UP = 11.00000
ALL, FIRST, LAST, NOTLAST, NOTFIRST = 'allPage', 'firstPage', 'lastPage', 'allButLastPage', 'allButFirstPage'
# the lines (R_1) lower in their frame by this: over them, on all pages but the first, «ΑΠΟ ΜΕΤΑΦΟΡΑ» (5 lines still
# fit: 0.20 + 5 x 0.458 < 2.67)
R1_DOWN = 0.18000


# the places of PAY_40 exactly (inches; the first copy had them cut to 2 decimals: a field on the edge of its frame,
# outside it for Report Builder, REP-1213): name here -> (name in PAY_40, keep the width of here)
PAY40_GEO = {
    'M_2_GRPFR': (0.02075, 0.01038, 6.98962, 21.72949), 'R_2': (0.04175, 0.03125, 6.90613, 21.56287),
    'M_1': (0.13513, 0.22876, 6.67737, 10.43787),
    'F_Line1': (0.32251, 1.84534, 6.32336, 0.12463), 'F_Line2': (0.32251, 2.02209, 6.32336, 0.12463),
    'F_Line3': (0.32251, 2.18848, 6.32336, 0.12463), 'F_Line4': (0.32251, 2.35498, 6.32336, 0.12463),
    'F_Line5': (0.32251, 2.52148, 6.32336, 0.12708), 'F_Line6': (0.32092, 3.15125, 6.32336, 0.28625),
    'F_LINE0': (0.32251, 1.68958, 6.32336, 0.12463),
    'B_2': (0.32263, 0.36328, 2.06226, 0.15625), 'B_1': (0.32263, 0.67590, 1.05188, 0.15625),
    'B_3': (1.21899, 0.67578, 3.29211, 0.15625), 'B_4': (0.32263, 0.85291, 0.96851, 0.15625),
    'B_5': (1.21899, 0.85291, 2.50049, 0.15625), 'B_14': (3.62170, 0.34253, 2.58337, 0.15625),
    'M_3': (0.14209, 3.58875, 6.58313, 0.27405), 'B_13': (0.32788, 3.64819, 1.58325, 0.15625),
    'B_12': (2.03638, 3.64856, 1.42688, 0.15625), 'B_11': (2.88879, 3.63806, 0.33337, 0.15625),
    'B_7': (6.05774, 3.63806, 0.58337, 0.13586), 'B_38': (4.63599, 3.65942, 0.58337, 0.13586),
    'M_4': (1.09058, 1.12317, 4.10413, 0.21875), 'F_3': (1.13232, 1.17517, 4.02075, 0.14587),
    'M_5': (0.14600, 6.81250, 6.61438, 0.47473), 'B_20': (0.32251, 1.51062, 1.44788, 0.16675),
    'B_21': (2.91638, 1.51086, 2.00000, 0.15625), 'B_22': (0.14209, 3.55017, 6.60791, 0.00000),
    'B_23': (0.14209, 3.92419, 6.58704, 0.00000), 'B_27': (0.19812, 2.70837, 6.54150, 0.00000),
    'B_28': (2.43274, 2.85413, 1.66663, 0.15625), 'B_29': (0.20825, 3.08240, 6.54175, 0.00000),
    'B_15': (3.62170, 0.51038, 3.00000, 0.15625), 'M_1_GRPFR': (0.14905, 4.01550, 6.61475, 2.67004),
    'R_1': (0.14905, 4.04016, 6.59399, 0.45789), 'F_tr_ar_Axia': (2.90051, 4.32190, 0.87646, 0.12500),
    'F_tr_debit': (5.33191, 4.15271, 1.30920, 0.13843), 'F_log_descr': (2.03638, 4.16125, 1.76904, 0.14575),
    'F_tr_account': (0.32288, 4.16077, 1.59558, 0.14575), 'B_25': (0.14905, 4.45618, 6.58350, 0.00000),
    'B_24': (0.14905, 4.06140, 6.57312, 0.00000), 'F_tr_debit1': (3.91016, 4.15320, 1.30920, 0.13843),
    'F_2': (5.35693, 8.84009, 1.24963, 0.17456), 'B_18': (3.35449, 6.97913, 0.50000, 0.15625),
    'F_4': (5.31592, 6.97913, 1.30920, 0.13843), 'B_19': (5.42261, 9.03674, 0.75000, 0.15625),
    'B_26': (0.14600, 6.87012, 4.42688, 0.00000), 'FSynOl': (0.32288, 7.35278, 6.43750, 0.51184),
    'B_8': (4.58081, 6.85413, 2.16663, 0.09375), 'B_9': (3.18909, 7.00000, 0.08337, 0.15625),
    'B_16': (1.94641, 8.84302, 0.91663, 0.15625), 'B_17': (3.42566, 8.84314, 0.75000, 0.15625),
    'B_10': (3.22937, 7.12524, 3.52063, 0.15625), 'B_30': (1.61279, 10.33069, 3.83337, 0.15625),
    'F_6': (3.91016, 6.97961, 1.30920, 0.13843), 'FSynOl1': (0.32288, 7.98621, 6.43750, 0.51184),
    'B_37': (0.26062, 10.17712, 1.66663, 0.15625), 'B_39': (5.02319, 1.51135, 1.02063, 0.14587),
    'M_2_GRPFR2': (0.07751, 11.16602, 6.83337, 2.31250), 'R_4': (0.07751, 12.15625, 6.83337, 1.18750),
    'M_2_GRPFR1': (0.16089, 12.22595, 6.75000, 1.00171), 'R_3': (0.16089, 12.22595, 6.75000, 0.33325),
    'F_SP_HM_PARAST1': (0.24414, 12.22595, 0.83337, 0.16663),
    'F_SP_SEIRA_PARAST1': (1.24414, 12.22595, 0.33337, 0.16663),
    'F_SP_ARTIM1': (1.74414, 12.22595, 0.83337, 0.16663), 'F_SP_AXIATIM1': (2.74414, 12.22595, 1.25000, 0.16663),
    'F_SP_POSOFPA1': (4.16089, 12.22595, 1.25000, 0.16663), 'F_SP_SYNOLO1': (5.57751, 12.22595, 1.25000, 0.16663),
    'F_SP_ARPRAXHS1': (0.24414, 12.39258, 1.66675, 0.16663), 'M_2_FTR1': (0.16089, 12.55920, 6.75000, 0.62830),
    'F_CSAxia1': (2.74414, 12.80896, 1.25000, 0.16663), 'F_CSPosoFPA1': (4.16089, 12.80896, 1.25000, 0.16663),
    'F_CSSyn1': (5.57751, 12.80896, 1.25000, 0.16663), 'B_33': (1.26953, 12.81201, 0.58337, 0.15625),
    'B_34': (0.25000, 12.72864, 6.57288, 0.00000), 'B_35': (0.27087, 13.08276, 6.56250, 0.00000),
    'M_2_HDR1': (0.16089, 11.31018, 6.75000, 0.81494),
    'B_SP_HM_PARAST1': (0.24414, 11.61108, 0.83337, 0.16907),
    'B_SP_SEIRA_PARAST1': (1.24414, 11.61108, 1.34961, 0.18994),
    'B_SP_AXIATIM1': (2.74414, 11.61108, 1.25000, 0.15869), 'B_SP_POSOFPA1': (4.16089, 11.61108, 1.25000, 0.16907),
    'B_SP_SYNOLO1': (5.57751, 11.61108, 1.25000, 0.16907),
    'B_SP_ARPRAXHS1': (0.24414, 11.79919, 1.66675, 0.17944), 'B_31': (0.25000, 11.53137, 6.59375, 0.00000),
    'B_32': (0.26038, 12.04175, 6.57300, 0.00000), 'B_36': (0.89539, 11.33337, 3.66663, 0.15625)}
SAME = ['M_2_GRPFR', 'R_2', 'M_1', 'M_3', 'M_4', 'M_5', 'M_1_GRPFR', 'R_1', 'M_2_GRPFR2', 'M_2_GRPFR1', 'R_3',
        'M_2_FTR1', 'M_2_HDR1', 'B_22', 'B_23', 'B_27', 'B_29', 'B_24', 'B_25', 'B_26', 'B_31', 'B_32', 'B_34',
        'B_35', 'F_LINE0']
VGEO = dict({n: (n, False) for n in SAME}, **{
    'F_BANK': ('B_2', False), 'F_BANK_FULL': ('B_14', False), 'F_BANK_ID': ('B_15', False),
    'F_L_STORE': ('B_1', False), 'F_STORE': ('B_3', False), 'F_L_DEPT': ('B_4', False), 'F_DEPT': ('B_5', False),
    'F_TITLE': ('F_3', False), 'F_NO': ('B_20', True), 'F_SERIES': ('B_21', True), 'F_PARNO': ('B_39', True),
    'F_LINE1': ('F_Line1', False), 'F_LINE2': ('F_Line2', False), 'F_LINE3': ('F_Line3', False),
    'F_LINE4': ('F_Line4', False), 'F_LINE5': ('F_Line5', False), 'F_LINE6': ('F_Line6', False),
    'F_AITIOL': ('B_28', False), 'F_H_ACC': ('B_13', False), 'F_H_DESCR': ('B_12', True),
    'F_H_AXIA': ('B_11', True), 'F_H_EUR': ('B_38', False), 'F_H_DRX': ('B_7', False),
    'F_CODE': ('F_tr_account', False), 'F_DESCR': ('F_log_descr', False), 'F_AXIA': ('F_tr_ar_Axia', False),
    'F_AMOUNT': ('F_tr_debit1', False), 'F_AMOUNT_GRD': ('F_tr_debit', False), 'F_TOTAL': ('B_18', False),
    'F_TOTAL_EUR': ('F_6', False), 'F_TOTAL_GRD': ('F_4', False), 'F_WORDS_GRD': ('FSynOl', False),
    'F_WORDS_EUR': ('FSynOl1', False), 'F_SIGN1': ('B_16', True), 'F_SIGN2': ('B_17', True),
    'F_DAY': ('F_2', False), 'F_CHECKED': ('B_19', True), 'F_BOOKED': ('B_37', True),
    'F_ATT_TITLE': ('B_36', True), 'F_H_ADATE': ('B_SP_HM_PARAST1', False),
    'F_H_ADOC': ('B_SP_SEIRA_PARAST1', False), 'F_H_ANET': ('B_SP_AXIATIM1', False),
    'F_H_ATAX': ('B_SP_POSOFPA1', False), 'F_H_ATOTAL': ('B_SP_SYNOLO1', False),
    'F_H_ANO': ('B_SP_ARPRAXHS1', False), 'F_ADATE': ('F_SP_HM_PARAST1', False),
    'F_AKIND': ('F_SP_SEIRA_PARAST1', True), 'F_AENTRY': ('F_SP_ARTIM1', False),
    'F_ANET': ('F_SP_AXIATIM1', False), 'F_ATAX': ('F_SP_POSOFPA1', False), 'F_ATOTAL': ('F_SP_SYNOLO1', False),
    'F_ADOC': ('F_SP_ARPRAXHS1', True), 'F_ATT_SUMS': ('B_33', True), 'F_S_ANET': ('F_CSAxia1', False),
    'F_S_ATAX': ('F_CSPosoFPA1', False), 'F_S_ATOTAL': ('F_CSSyn1', False)})
# the columns of the lines and of the total ours (no drachmas, debit / credit / running / balance): not of PAY_40
for _n in ('F_H_ACC', 'F_H_DESCR', 'F_H_AXIA', 'F_H_EUR', 'F_H_DRX', 'F_CODE', 'F_DESCR', 'F_AXIA', 'F_AMOUNT',
           'F_AMOUNT_GRD', 'F_TOTAL', 'F_TOTAL_EUR', 'F_TOTAL_GRD', 'F_WORDS_GRD', 'F_WORDS_EUR', 'B_26'):
    VGEO.pop(_n)


# the box of the form (M_1): its rules from side to side, and the frames of the lines with them (a line outside its
# repeating frame: REP-1213); B_26 from the left side to where it ends in PAY_40
M1_X, M1_W = 0.13513, 6.67737
TO_THE_BOX = {'B_22', 'B_23', 'B_27', 'B_29', 'B_24', 'B_25', 'B_26', 'M_1_GRPFR', 'R_1'}


def pay40_places(lines):
    """the geometry (and the points of a line) of each object as in PAY_40"""
    out, cur, pts = [], None, []
    for ln in lines:
        m = re.search(r'<(field|text|line|frame|repeatingFrame) name="([^"]+)"', ln)
        if m:
            cur, pts = m.group(2), []
        elif cur in VGEO and '<geometryInfo ' in ln:
            pay, keep_w = VGEO[cur]
            x, y, w, h = PAY40_GEO[pay]
            if keep_w:
                w = float(re.search(r'width="([0-9.]+)"', ln).group(1))
            if cur == 'M_3':
                h = 0.33000             # (a 2nd row of headings: the running totals)
            if cur == 'F_ADOC':
                h = 0.16                # (its 2nd row: not on the bottom edge of R_3, as before: REP-1213)
            if cur in TO_THE_BOX:
                # (from its left edge to its right one: no gap between a rule and the sides of the box)
                right = x + w if cur == 'B_26' else M1_X + M1_W
                x, w = M1_X, right - M1_X
            ln = ln[:ln.index('<geometryInfo')] + geo(x, y, w, h)
            pts = [(x, y), (x + w, y)]
        elif cur in VGEO and '<point ' in ln and pts:
            ln = ln[:ln.index('<point')] + '<point x="%.5f" y="%.5f"/>' % pts.pop(0)
        out.append(ln)
    return out


def trailer_up(lines):
    """all of the trailer TRAILER_UP higher (the attached: at the top of their page, not at 11.17 of PAY_40); R_4 from
    the head of the attached (M_2_HDR1 in it: of each voucher)"""
    out, on = [], False
    for ln in lines:
        if '<section name="trailer"' in ln:
            on = True
        elif on and '</section>' in ln:
            on = False
        # (its objects only: the location of its body stays at 0 -- at -11 REP-1226 «the body location is beyond the
        # print area»)
        if on and '<location ' not in ln:
            ln = re.sub(r'( y=")([0-9.]+)(")', lambda m: '%s%.5f%s' % (m.group(1), float(m.group(2)) - TRAILER_UP,
                                                                     m.group(3)), ln)
        out.append(ln)
    return out


def r1_down(lines):
    """R_1 and all it holds R1_DOWN lower (its places those of PAY_40 before): room for «ΑΠΟ ΜΕΤΑΦΟΡΑ» over it"""
    out, depth = [], 0
    for ln in lines:
        if '<repeatingFrame name="R_1"' in ln:
            depth = 1
        elif depth and '<repeatingFrame ' in ln:
            depth += 1
        if depth:
            ln = re.sub(r'( y=")([0-9.]+)(")', lambda m: '%s%.5f%s' % (m.group(1), float(m.group(2)) + R1_DOWN,
                                                                     m.group(3)), ln)
        if depth and '</repeatingFrame>' in ln:
            depth -= 1
        out.append(ln)
    return out


WIDE_CHAR = 0.10000     # a letter of the widest font of a PDF (DeviceFont10cpi: 10 a inch, whatever its size)


def wide_fit(lines, sql=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'db', 'BK_REPORT.sql')):
    """each field of a word of BK_REPORT (CF_V_*, CF_R_*) wide enough for it even at WIDE_CHAR a letter: no REP-1814
    «cannot fit» in a PDF whose font is wider than that of the screen (Report Builder: F_RUN_SUMS, F_AITIOL). Wider to
    the right (to the left one of alignment end), never out of the box"""
    words = dict(re.findall(r"when '([A-Z_]+)' then return '([^']*)';", open(sql, encoding='utf-8').read()))
    num = r'x="([0-9.]+)" y="([0-9.]+)" width="([0-9.]+)" height="([0-9.]+)"'
    out, need, end, frames, opened = [], None, False, [], False
    for ln in lines:
        m = re.search(r'<field name="[^"]+" source="CF_[VRA]_([A-Z_0-9]+)"', ln)
        if re.search(r'<(frame|repeatingFrame) ', ln):
            frames.append(None)
            opened = True
        elif re.search(r'</(frame|repeatingFrame)>', ln):
            frames.pop()
        elif m:
            need = len(words.get(m.group(1), '')) * WIDE_CHAR
            end = 'alignment="end"' in ln
        elif opened and '<geometryInfo ' in ln:
            x, y, w, h = [float(v) for v in re.search(num, ln).groups()]
            frames[-1] = x + w
            opened = False
        elif need is not None and '<geometryInfo ' in ln:
            x, y, w, h = [float(v) for v in re.search(num, ln).groups()]
            if need > w + 1e-6:
                right = min(r for r in frames + [M1_X + M1_W] if r is not None)
                x = x + w - need if end else min(x, right - need)
                w = need
                ln = ln[:ln.index('<geometryInfo')] + geo(x, y, w, h)
            need = None
        out.append(ln)
    return out


# the words of the report (not of a voucher: the same for all)
VRTEXTS = ['TO_CARRY', 'CONTINUES']


def vrtext(key):
    return 'CF_R_' + key


def vtext(key):
    return 'CF_V_' + key


def adv(on=None, base='enclosingObject', anchor=None, trigger=None, pad=''):
    """<advancedLayout>: print on (all, first, last, all but last page), anchored (to M_1_GRPFR unless the anchor
    names its parent), a format trigger"""
    a = {}
    if on:
        a['printObjectOnPage'] = on
        a['basePrintingOn'] = 'anchoringObject' if anchor else base
    if trigger:
        a['formatTrigger'] = trigger
    if not a and not anchor:
        return []
    if not anchor:
        return [pad + '<advancedLayout %s/>' % attrs(a)]
    return [pad + '<advancedLayout %s>' % attrs(a),
            pad + '  <anchor %s/>' % attrs(dict({'parentObjectName': 'M_1_GRPFR'}, **anchor)),
            pad + '</advancedLayout>']


def vfield(name, src, x, y, w, h, pad, align='start', mask=None, bold=False, size=VSIZE, on=None, anchor=None,
           gray=False, base='enclosingObject'):
    a = dict(name=name, source=src, minWidowLines=1, spacing=0, alignment=align)
    if mask:
        a['formatMask'] = mask
    out = [pad + '<field %s>' % attrs(a),
           pad + '  <font face="%s" size="%d"%s/>' % (VFONT, size, ' bold="yes"' if bold else ''),
           pad + '  ' + geo(x, y, w, h)]
    out += adv(on, base=base, anchor=anchor, pad=pad + '  ')
    if gray:
        out.append(pad + '  <visualSettings fillBackgroundColor="gray"/>')
    return out + [pad + '</field>']


def vline(name, x, y, w, pad, on=None, anchor=None):
    out = [pad + '<line name="%s" arrow="none">' % name, pad + '  ' + geo(x, y, w, 0)]
    out += adv(on, anchor=anchor, pad=pad + '  ')
    return out + [pad + '  <visualSettings linePattern="solid"/>',
                  pad + '  <points>',
                  pad + '    <point x="%.5f" y="%.5f"/>' % (x, y),
                  pad + '    <point x="%.5f" y="%.5f"/>' % (x + w, y),
                  pad + '  </points>',
                  pad + '</line>']


def frame(name, x, y, w, h, pad, elastic=None, on=None, trigger=None, box=False, protect=False, horizontal=False,
          base='enclosingObject', anchor=None):
    out = [pad + '<frame name="%s">' % name, pad + '  ' + geo(x, y, w, h)]
    g = {}
    if protect:
        g['pageProtect'] = 'yes'
    if elastic:
        g['verticalElasticity'] = elastic
    if horizontal:
        g['horizontalElasticity'] = 'variable'
    if g:
        out.append(pad + '  <generalLayout %s/>' % attrs(g))
    out += adv(on, base=base, anchor=anchor, trigger=trigger, pad=pad + '  ')
    if box:
        out.append(pad + '  <visualSettings lineWidth="1" linePattern="solid"/>')
    return out


def rframe(name, source, x, y, w, h, pad, maxrec=None, elastic=None, on=None, trigger=None):
    a = dict(name=name, source=source, printDirection='down')
    if maxrec:
        a['maxRecordsPerPage'] = maxrec
    a.update(minWidowRecords=1, columnMode='no')
    out = [pad + '<repeatingFrame %s>' % attrs(a), pad + '  ' + geo(x, y, w, h)]
    if elastic:
        out.append(pad + '  <generalLayout verticalElasticity="%s"/>' % elastic)
    return out + adv(on, trigger=trigger, pad=pad + '  ')


def items(group_items, pad, start):
    out = []
    for i, (n, dt, w, expr) in enumerate(group_items, start):
        out += [pad + '<dataItem %s>' % attrs(dict(name=n, datatype=dt, columnOrder=10 + i, width=w,
                                                     defaultLabel=n.title())),
                pad + '  <dataDescriptor %s/>' % attrs(dict(expression=expr, descriptiveExpression=n, order=i,
                                                             width=w)),
                pad + '</dataItem>']
    return out


def build_voucher():
    out = ['<?xml version="1.0" encoding="UTF-8" ?>',
           '<report name="bk_voucher" DTDVersion="9.0.2.0.10" unitOfMeasurement="inch">',
           '  <data>']
    for n, dt, w, init in VPARAMS:
        a = dict(name=n, datatype=dt, width=w)
        if init:
            a['initialValue'] = init
        out.append('    <userParameter %s/>' % attrs(a))
    # Q_1: G_ENT (the voucher, its words) and G_LINES (its lines)
    out += ['    <dataSource name="Q_1">', '      <select>', '      <![CDATA[%s]]>' % VQUERY, '      </select>',
            '      <group name="G_ENT">']
    out += items(VG_ENT, '        ', 1)
    for k in VTEXTS:
        # (width: bytes -- Greek is 2 a letter)
        out.append('        <formula %s/>' % attrs(dict(name=vtext(k), source=vtext(k).lower() + 'formula',
                                                        datatype='character', width=1000)))
    out += ['      </group>', '      <group name="G_LINES">']
    out += items(VG_LINES, '        ', len(VG_ENT) + 1)
    out += ['      </group>', '    </dataSource>']
    # Q_2: G_ATT_E (the voucher, its sums) and G_ATT (its attached)
    out += ['    <dataSource name="Q_2">', '      <select>', '      <![CDATA[%s]]>' % AQUERY, '      </select>',
            '      <group name="G_ATT_E">']
    out += items(AG_E, '        ', 1)
    for n, src in (('CS_ATT_NET', 'ANET'), ('CS_ATT_TAX', 'ATAX'), ('CS_ATT_TOTAL', 'ATOTAL')):
        out.append('        <summary %s/>' % attrs(dict(name=n, source=src, function='sum', width=22, precision=15,
                                                        scale=2, reset='G_ATT_E', compute='report')))
    for k in ATEXTS:
        out.append('        <formula %s/>' % attrs(dict(name=atext(k), source=atext(k).lower() + 'formula',
                                                        datatype='character', width=1000)))
    out += ['      </group>', '      <group name="G_ATT">']
    out += items(AG, '        ', len(AG_E) + 1)
    out += ['      </group>', '    </dataSource>']
    for n, src, fn in VPAGE_SUMS:
        out.append('    <summary %s/>' % attrs(dict(name=n, source=src, function=fn, width=22, precision=15, scale=2,
                                                    reset='page', compute='report')))
    # the words of the pages but the last (ΣΕ ΜΕΤΑΦΟΡΑ, ΣΥΝΕΧΙΖΕΤΑΙ): of the report, as the totals of the page beside
    # them -- formulas of G_ENT there were not printed (their amounts of the report were)
    for k in VRTEXTS:
        out.append('    <formula %s/>' % attrs(dict(name=vrtext(k), source=vrtext(k).lower() + 'formula',
                                                    datatype='character', width=1000)))
    out.append('  </data>')

    p1, p2, p3, p4, p5 = ' ' * 10, ' ' * 12, ' ' * 14, ' ' * 16, ' ' * 18

    def t(name, key, x, y, w, h=0.15625, pad=p2, **kw):
        return vfield(name, vtext(key), x, y, w, h, pad, **kw)

    out += ['  <layout>',
            '  <section name="main" width="8.50000" height="11.00000">',
            '    <body width="8.46875" height="11.00000">',
            '      <location x="0.00000" y="0.00000"/>']
    out += frame('M_2_GRPFR', 0.02075, 0.01038, 6.98962, 21.72949, '      ', elastic='variable')
    out += rframe('R_2', 'G_ENT', 0.04175, 0.03125, 6.90613, 21.56287, '        ', maxrec=1, elastic='variable',
                  on=FIRST)
    # M_1: the form, its frame drawn (as the box of PAY_40)
    # (on all the pages of the voucher, its box and its head with it: on the first page only, as in PAY_40, a voucher
    # of 20 pages had them on the first one, the rest its lines alone)
    out += frame('M_1', 0.13513, 0.22876, 6.67737, 10.43787, p1, elastic='variable', on=ALL, box=True,
                 protect=True)
    # its head: the bank, the branch, the department; the title in M_4; the number, the series, the voucher
    out += t('F_BANK', 'BANK', 0.32251, 0.36255, 2.06250, on=ALL)
    out += t('F_BANK_FULL', 'BANK_FULL', 3.62000, 0.34167, 2.58000, on=ALL)
    out += t('F_BANK_ID', 'BANK_ID', 3.62000, 0.51000, 3.00000, on=ALL)
    out += t('F_L_STORE', 'L_STORE', 0.32251, 0.67505, 0.85000, on=ALL)
    out += t('F_STORE', 'STORE', 1.21000, 0.67505, 3.29000, on=ALL)
    out += t('F_L_DEPT', 'L_DEPT', 0.32251, 0.85205, 0.85000, on=ALL)
    out += t('F_DEPT', 'DEPT', 1.21000, 0.85205, 2.50000, on=ALL)
    out += frame('M_4', 1.09058, 1.12317, 4.10413, 0.21875, p2, on=ALL, horizontal=True)
    out += t('F_TITLE', 'TITLE', 1.13232, 1.17517, 4.02075, 0.14587, pad=p3, bold=True, size=9)
    out.append(p2 + '</frame>')
    out += t('F_NO', 'NO', 0.32251, 1.51062, 2.50000, 0.16675, on=ALL)
    out += t('F_SERIES', 'SERIES', 2.91000, 1.51062, 2.05000, on=ALL)
    out += t('F_PARNO', 'PARNO', 5.02000, 1.51100, 1.65000, 0.14000)
    # the lines of the head, written by the function (as P_Line0..6)
    for i, y in enumerate((1.68909, 1.84534, 2.02200, 2.18800, 2.35400, 2.52100)):
        out += t('F_LINE%d' % i, 'LINE%d' % i, 0.32251, y, 6.32336, 0.12463, on=ALL, gray=i > 0)
    out += vline('B_27', 0.19812, 2.70837, 6.54150, p2, on=ALL)
    out += t('F_AITIOL', 'AITIOL', 2.43274, 2.85413, 1.66663, on=ALL, gray=True)
    out += vline('B_29', 0.20825, 3.08240, 6.54175, p2, on=ALL)
    out += t('F_LINE6', 'LINE6', 0.32251, 3.15100, 6.32336, 0.28000, on=ALL, gray=True)
    # the headings of the columns, between two rules
    out += vline('B_22', 0.14209, 3.55017, 6.60791, p2)
    out += frame('M_3', 0.14209, 3.58800, 6.58000, 0.27000, p2, on=ALL)
    # (1st row: the account, Χ/Π, debit, credit, ΠΡΟΟΔ. over the running ones, the balance; 2nd row: the name under
    # the account, ΧΡΕΩΣΗ / ΠΙΣΤΩΣΗ under ΠΡΟΟΔ.)
    for n, k, x, w, a in (('F_H_ACC', 'H_ACC', X_CODE, W_CODE, 'start'), ('F_H_AXIA', 'H_AXIA', X_XP, W_XP, 'start'),
                          ('F_H_DEBIT', 'H_DEBIT', X_DEB, VW, 'end'), ('F_H_CREDIT', 'H_CREDIT', X_CRE, VW, 'end'),
                          ('F_H_PROOD_D', 'H_PROOD', X_RUND, VW, 'end'), ('F_H_PROOD_C', 'H_PROOD', X_RUNC, VW, 'end'),
                          ('F_H_BAL', 'H_BAL', X_BAL, VW, 'end')):
        out += t(n, k, x, 3.64800, w, 0.13000, pad=p3, align=a)
    out += t('F_H_DESCR', 'H_DESCR', X_CODE, 3.78000, W_CODE, 0.12500, pad=p3)
    out += t('F_H_RUN_D', 'H_RUN_D', X_RUND, 3.78000, VW, 0.12500, pad=p3, align='end')
    out += t('F_H_RUN_C', 'H_RUN_C', X_RUNC, 3.78000, VW, 0.12500, pad=p3, align='end')
    out.append(p2 + '</frame>')
    out += vline('B_23', 0.14209, 3.92419, 6.58704, p2)
    out += frame('M_5', 0.14600, 6.81250, 6.61438, 0.47473, p2) + [p2 + '</frame>']
    # the lines: a fixed frame (what does not fit: the next page); two rows each, a rule above and under
    out += frame('M_1_GRPFR', 0.14209, 4.01538, 6.61000, 2.67000, p2)
    # over the lines, on all pages but the first: «ΑΠΟ ΜΕΤΑΦΟΡΑ», the running totals of the page before, in their
    # columns (the first page of the frame of the lines: the first of the voucher)
    out += t('F_FROM_CARRY', 'FROM_CARRY', 0.32288, 4.04500, 2.00000, pad=p3, on=NOTFIRST, bold=True)
    out += vfield('F_CARRY_DEBIT', 'CS_CARRY_DEBIT', X_RUND, 4.04500, VW, 0.15625, p3, align='end',
                  mask=VMONEY, on=NOTFIRST, bold=True)
    out += vfield('F_CARRY_CREDIT', 'CS_CARRY_CREDIT', X_RUNC, 4.04500, VW, 0.15625, p3, align='end',
                  mask=VMONEY, on=NOTFIRST, bold=True)
    out += vfield('F_CARRY_BAL', 'CS_CARRY_BAL', X_BAL, 4.04500, VW, 0.15625, p3, align='end',
                  mask=VBAL, on=NOTFIRST, bold=True)
    # (every line printed, the cash too: hidden, as the accounts 38 of PAY_40, its debit was in the running totals
    # and the balance of the lines with no line of it -- a debit from nowhere, a balance 0,00 after a credit)
    out += rframe('R_1', 'G_LINES', 0.14905, 4.04016, 6.59399, 0.45789, p3)
    # its 1st row: the account, Χ/Π, its debit, its credit (each in its column, the other empty), the running debit
    # and credit up to it, their balance; the totals of the page and the running ones (M_6) in the same columns
    out += vfield('F_CODE', 'CODE', X_CODE, 4.16000, W_CODE, 0.14000, p4, on=ALL)
    out += vfield('F_AXIA', 'AXIA', X_XP, 4.16000, W_XP, 0.14000, p4)
    out += vfield('F_DEBIT', 'DEBIT_V', X_DEB, 4.16000, VW, 0.14000, p4, align='end', mask=VMONEY)
    out += vfield('F_CREDIT', 'CREDIT_V', X_CRE, 4.16000, VW, 0.14000, p4, align='end', mask=VMONEY)
    out += vfield('F_CUM_DEBIT', 'CUM_DEBIT', X_RUND, 4.16000, VW, 0.14000, p4, align='end', mask=VMONEY)
    out += vfield('F_CUM_CREDIT', 'CUM_CREDIT', X_RUNC, 4.16000, VW, 0.14000, p4, align='end', mask=VMONEY)
    out += vfield('F_BAL', 'BAL', X_BAL, 4.16000, VW, 0.14000, p4, align='end', mask=VBAL)
    # its 2nd row: the name (of the holder of the account, or of the account of the bank) under the account; when the
    # line is not in euro, for information its currency under Χ/Π and its amount in it under its debit or credit (the
    # euro of the 1st row its value; no running ones of it: amounts of other currencies are not added)
    out += vfield('F_DESCR', 'DESCR', X_CODE, 4.32100, X_XP - X_CODE - 0.03000, 0.12500, p4, on=ALL)
    out += vfield('F_CUR', 'CUR', X_XP, 4.32100, W_XP, 0.12500, p4)
    out += vfield('F_DEBIT_CUR', 'DEBIT_CUR', X_DEB, 4.32100, VW, 0.12500, p4, align='end', mask=VMONEY)
    out += vfield('F_CREDIT_CUR', 'CREDIT_CUR', X_CRE, 4.32100, VW, 0.12500, p4, align='end', mask=VMONEY)
    out += vfield('F_RATE', 'RATE', X_RUND, 4.32100, 2 * VW, 0.12500, p4, align='end')
    out += vline('B_24', 0.14209, 4.06100, 6.57000, p4)
    out += vline('B_25', 0.14209, 4.45600, 6.58000, p4)
    out += [p3 + '</repeatingFrame>', p2 + '</frame>']
    # under the lines, anchored to them, on the last page: the total, in words, the signatures, the place and day
    A = lambda pe, ce=None, edge=None: dict(  # noqa: E731
        ([('childEdgeType', edge)] if edge else []) + [('parentEdgePercent', pe)]
        + ([('childEdgePercent', ce)] if ce is not None else []))
    # (the total under the debit and the credit -- equal; no drachmas: no total, no words of them)
    # (the rule under the lines, over the total: one, solid, from side to side of the box -- it closes the lines; the
    # dashes over the amounts of PAY_40, B_8, as rules of their own were lower than it in the PDF, a step)
    out += vline('B_26', M1_X, B26_Y, M1_W, p2, on=LAST, anchor=A(23, 39))
    out += t('F_TOTAL', 'TOTAL', X_XP - 0.27000, 6.97913, 0.60000, on=LAST, anchor=A(64, None, 'left'))
    out += vfield('F_TOTAL_EUR', 'TOTAL', X_DEB, 6.97913, VW, 0.13843, p2, align='end', mask=VMONEY,
                  on=LAST, anchor=A(84, 46), bold=True)
    out += vfield('F_TOTAL_CR', 'TOTAL', X_CRE, 6.97913, VW, 0.13843, p2, align='end', mask=VMONEY,
                  on=LAST, anchor=A(96, 91), bold=True)
    # (and under it the same, from side to side: the total between two rules -- no «!», no dashes of PAY_40)
    out += vline('B_41', M1_X, B41_Y, M1_W, p2, on=LAST, anchor=A(23, 39))
    out += t('F_WORDS_EUR', 'WORDS_EUR', 0.32288, 7.35278, 6.43750, 0.51184, on=LAST, anchor=A(28, 35))
    out += t('F_SIGN1', 'SIGN1', 1.94000, 8.84300, 1.00000, on=LAST, anchor=A(14, 50))
    out += t('F_SIGN2', 'SIGN2', 3.42000, 8.84300, 0.80000, on=LAST, anchor=A(31, 25))
    out += t('F_PLACE', 'PLACE', 4.30000, 8.84800, 1.00000, align='end', on=LAST, anchor=A(50, 43))
    out += vfield('F_DAY', 'BOOK_DATE', 5.35693, 8.84009, 1.24963, 0.17456, p2, mask='DD/MM/YYYY', on=LAST,
                  anchor=A(54, 17))
    out += t('F_CHECKED', 'CHECKED', 5.42000, 9.03600, 0.80000, on=LAST, anchor=A(52, 9, 'left'))
    # the totals of the page and the running ones, on every page, under the signatures
    out += frame('M_6', M1_X, 9.30000, M1_W, 0.55000, p2, on=ALL)
    out += vline('B_40', M1_X, 9.33000, M1_W, p3)
    # (those of the page under the debit and the credit, the running ones under the running and the balance: the
    # columns of the lines)
    out += t('F_PG_SUMS', 'PG_SUMS', 0.32288, 9.40000, 1.95000, pad=p3, bold=True)
    out += vfield('F_PG_SUMS_D', 'CS_PG_DEBIT', X_DEB, 9.40000, VW, 0.15625, p3, align='end', mask=VMONEY, bold=True)
    out += vfield('F_PG_SUMS_C', 'CS_PG_CREDIT', X_CRE, 9.40000, VW, 0.15625, p3, align='end', mask=VMONEY, bold=True)
    out += t('F_RUN_SUMS', 'RUN_SUMS', 0.32288, 9.60000, 1.95000, pad=p3, bold=True)
    out += vfield('F_RUN_SUMS_D', 'CS_RUN_DEBIT', X_RUND, 9.60000, VW, 0.15625, p3, align='end', mask=VMONEY,
                  bold=True)
    out += vfield('F_RUN_SUMS_C', 'CS_RUN_CREDIT', X_RUNC, 9.60000, VW, 0.15625, p3, align='end', mask=VMONEY,
                  bold=True)
    out += vfield('F_RUN_SUMS_B', 'CS_RUN_BAL', X_BAL, 9.60000, VW, 0.15625, p3, align='end', mask=VBAL, bold=True)
    out.append(p2 + '</frame>')
    out += t('F_BOOKED', 'BOOKED', 0.26062, 10.17712, 3.00000)
    # under them, on all but the last page, «ΤΟ ΠΑΡΑΣΤΑΤΙΚΟ ΣΥΝΕΧΙΖΕΤΑΙ...»: as B_30 of PAY_40, anchored to the frame of the
    # lines and printed by it (all but last page of the enclosing object: REP-1216); right under the totals, not at
    # 10.33 of PAY_40 (there REP-1814, «cannot fit within location F_CONTINUES»)
    # (4.80 wide: its 46 letters even at 10 a inch, REP-1814 otherwise)
    out += vfield('F_CONTINUES', vrtext('CONTINUES'), 0.95000, 9.88000, 4.80000, 0.15625, p2, on=NOTLAST,
                  anchor=A(7, 7, 'left'))
    # right under the lines, on all pages but the last: «ΣΕ ΜΕΤΑΦΟΡΑ», the running totals of the page (to the next one,
    # its «ΑΠΟ ΜΕΤΑΦΟΡΑ»), in their columns; anchored and printed as F_CONTINUES (REP-1216). Where on the last page
    # the total is
    out += vfield('F_TO_CARRY', vrtext('TO_CARRY'), 0.32288, 6.68700, 2.00000, 0.12500, p2, on=NOTLAST,
                  anchor=A(7, 7, 'left'), bold=True)
    out += vfield('F_TO_CARRY_D', 'CS_RUN_DEBIT', X_RUND, 6.68700, VW, 0.12500, p2, align='end', mask=VMONEY,
                  on=NOTLAST, anchor=A(7, 7, 'left'), bold=True)
    out += vfield('F_TO_CARRY_C', 'CS_RUN_CREDIT', X_RUNC, 6.68700, VW, 0.12500, p2, align='end', mask=VMONEY,
                  on=NOTLAST, anchor=A(7, 7, 'left'), bold=True)
    out += vfield('F_TO_CARRY_B', 'CS_RUN_BAL', X_BAL, 6.68700, VW, 0.12500, p2, align='end', mask=VBAL,
                  on=NOTLAST, anchor=A(7, 7, 'left'), bold=True)
    out.append(p1 + '</frame>')
    out += ['        </repeatingFrame>', '      </frame>', '    </body>', '  </section>', '  </layout>',
            '  <programUnits>']
    # the attached: in the trailer, after all the pages of the vouchers -- in R_2 they were on pages of it, M_1 on all
    # of them (10.44"): no room for R_4 (REP-1814 «horizontally and vertically cannot fit within location R_4»), or over
    # its head. A voucher of attached a page (R_4), their head on each of its pages, their sums after them
    tr = ['  <section name="trailer" width="8.50000" height="11.00000">',
          '    <body width="8.46875" height="11.00000">',
          '      <location x="0.00000" y="0.00000"/>']
    tr += frame('M_2_GRPFR2', 0.07751, 11.16602, 6.83337, 2.31250, p1, elastic='variable')
    tr += rframe('R_4', 'G_ATT_E', 0.07751, 11.30000, 6.83337, 2.04375, p2, maxrec=1, elastic='variable')
    tr += frame('M_2_HDR1', 0.16000, 11.31000, 6.75000, 0.81000, p3, on=ALL)
    tr += vfield('F_ATT_TITLE', atext('ATT_TITLE'), 0.89000, 11.33000, 4.90000, 0.15625, p4)
    tr += vline('B_31', 0.25000, 11.53000, 6.59000, p4)
    for n, k, x, y, w in (('F_H_ADATE', 'ATT_DATE', 0.24000, 11.61000, 0.83000),
                          ('F_H_ADOC', 'ATT_DOC', 1.24000, 11.61000, 1.34000),
                          ('F_H_ANET', 'ATT_NET', 2.74000, 11.61000, 1.25000),
                          ('F_H_ATAX', 'ATT_TAX', 4.16000, 11.61000, 1.25000),
                          ('F_H_ATOTAL', 'ATT_TOTAL', 5.57000, 11.61000, 1.25000),
                          ('F_H_ANO', 'ATT_NO', 0.24000, 11.79000, 1.66000)):
        tr += vfield(n, atext(k), x, y, w, 0.15625, p4,
                     align='end' if k in ('ATT_NET', 'ATT_TAX', 'ATT_TOTAL') else 'start')
    tr += vline('B_32', 0.26000, 12.04000, 6.57000, p4)
    tr.append(p3 + '</frame>')
    tr += frame('M_2_GRPFR1', 0.16000, 12.22000, 6.75000, 1.00000, p3, elastic='variable')
    tr += rframe('R_3', 'G_ATT', 0.16000, 12.22000, 6.75000, 0.33000, p4)
    for n, src, x, y, w, a, m in (('F_ADATE', 'ADATE', 0.24000, 12.22000, 0.83000, 'start', 'DD/MM/YYYY'),
                                  ('F_AKIND', 'AKIND', 1.24000, 12.22000, 0.45000, 'start', None),
                                  ('F_AENTRY', 'AENTRY', 1.74000, 12.22000, 0.83000, 'start', None),
                                  ('F_ANET', 'ANET', 2.74000, 12.22000, 1.25000, 'end', VMONEY),
                                  ('F_ATAX', 'ATAX', 4.16000, 12.22000, 1.25000, 'end', VMONEY),
                                  ('F_ATOTAL', 'ATOTAL', 5.57000, 12.22000, 1.25000, 'end', VMONEY),
                                  ('F_ADOC', 'ADOC', 0.24000, 12.39000, 2.40000, 'start', None)):
        tr += vfield(n, src, x, y, w, 0.16000, p5, align=a, mask=m)
    tr.append(p4 + '</repeatingFrame>')
    # (their sums once, after the last of them: no «print on» of the last page)
    tr += frame('M_2_FTR1', 0.16000, 12.55000, 6.75000, 0.62000, p4)
    tr += vline('B_34', 0.25000, 12.72000, 6.57000, p5)
    tr += vfield('F_ATT_SUMS', atext('ATT_SUMS'), 1.26000, 12.81000, 1.20000, 0.15000, p5)
    for n, src, x in (('F_S_ANET', 'CS_ATT_NET', 2.74000), ('F_S_ATAX', 'CS_ATT_TAX', 4.16000),
                      ('F_S_ATOTAL', 'CS_ATT_TOTAL', 5.57000)):
        tr += vfield(n, src, x, 12.80000, 1.25000, 0.16000, p5, align='end', mask=VMONEY, bold=True)
    tr += vline('B_35', 0.27000, 13.08000, 6.56000, p5)
    tr += [p4 + '</frame>', p3 + '</frame>', p2 + '</repeatingFrame>', p1 + '</frame>', '    </body>', '  </section>']
    # (the trailer before the main section, as in the XML of PAY_40)
    i = out.index('  <layout>') + 1
    out[i:i] = tr
    for k in ATEXTS:
        out.extend(['    <function name="%s" returnType="character">' % (atext(k).lower() + 'formula'),
                    '      <textSource>',
                    "      <![CDATA[function %sformula return Char is\nbegin\n  return bk_report.voucher_text('%s', "
                    ":ATT_OF);\nend;]]>" % (atext(k).lower(), k),
                    '      </textSource>',
                    '    </function>'])
    for k in VRTEXTS:
        out.extend(['    <function name="%s" returnType="character">' % (vrtext(k).lower() + 'formula'),
                    '      <textSource>',
                    "      <![CDATA[function %sformula return Char is\nbegin\n  return bk_report.voucher_text('%s', "
                    "0);\nend;]]>" % (vrtext(k).lower(), k),
                    '      </textSource>',
                    '    </function>'])
    for k in VTEXTS:
        out.extend(['    <function name="%s" returnType="character">' % (vtext(k).lower() + 'formula'),
                    '      <textSource>',
                    "      <![CDATA[function %sformula return Char is\nbegin\n  return bk_report.voucher_text('%s', "
                    ":ENTRY_ID);\nend;]]>" % (vtext(k).lower(), k),
                    '      </textSource>',
                    '    </function>'])
    out += ['  </programUnits>',
            '  <reportPrivate defaultReportType="tabular" versionFlags2="0" templateName=""/>',
            '</report>']
    xml = '\n'.join(wide_fit(r1_down(trailer_up(pay40_places(out))))) + '\n'
    assert all(ord(c) < 128 for c in xml), 'BK_VOUCHER'
    return xml


# -- the reports of the ledger (GL_*): A4 landscape, the rows of gl_report.print_rows, each a style (the words of
# the headings, the groups, the entries and the totals bold: a second field of them over the first, one of the two
# empty); the second currency in columns of its own ----------------------------------------------------------------
GL_PAGE_W, GL_PAGE_H = 11.69, 8.27
GL_BODY_H = GL_PAGE_H - BODY_Y - 0.55
GL_FOOT_Y = BODY_Y + GL_BODY_H + 0.1
GL_W = GL_PAGE_W - 2 * LEFT
GL_MONEY = 'NNNGNNNGNN0D00MI'
GL_PARAMS = [('P_KIND', 'character', 1), ('P_COMPANY', 'number', 10), ('P_YEAR', 'number', 4),
             ('P_FROM', 'number', 2), ('P_TO', 'number', 2), ('P_ACCOUNT', 'character', 30),
             ('P_JOURNAL', 'character', 10), ('P_LEVEL', 'number', 2)]
GL_ITEMS = ([('SEQ', 'number', 22), ('STYLE', 'vchar2', 1), ('LDATE', 'date', 9), ('DOC', 'vchar2', 40),
             ('CODE', 'vchar2', 30), ('DESCR', 'vchar2', 300), ('DESCR_B', 'vchar2', 300), ('FX', 'vchar2', 60)]
            + [('N%d' % i, 'number', 22) for i in range(1, 9)]
            + [('%s%d' % (c, i), 'number', 22) for c in 'PC' for i in range(1, 5)])
GL_QUERY = ("select seq, style, ldate, doc, code, case when style in ('A', 'O') then descr end descr, "
            "case when style not in ('A', 'O') then descr end descr_b, fx, n1, n2, n3, n4, n5, n6, n7, n8, "
            "p1, p2, p3, p4, c1, c2, c3, c4\n"
            "from table(gl_report.print_rows(:P_KIND, :P_COMPANY, :P_YEAR, :P_FROM, :P_TO, :P_ACCOUNT, :P_JOURNAL, "
            ":P_LEVEL))\norder by seq")


def gl_cols(spec):
    """(item, width) from the left, 0.03 between: (item, x, width, alignment)"""
    out, x = [], 0.0
    for c, w in spec:
        out.append((c, round(x, 2), w, 'end' if c.startswith('N') or c == 'FX' else 'start'))
        x += w + 0.03
    assert x - 0.03 <= GL_W + 1e-6, spec
    return out


GL_REPORTS = {
    'GL_BALANCE': dict(kind='B', cols=gl_cols([('CODE', 0.60), ('DESCR', 4.50)] + [('N%d' % i, 1.35) for i in range(1, 5)])),
    'GL_TRIAL': dict(kind='T', cols=gl_cols([('CODE', 0.85), ('DESCR', 2.70)] + [('N%d' % i, 0.88) for i in range(1, 9)])),
    'GL_DAYBOOK': dict(kind='D', carry=4, cols=gl_cols([('LDATE', 0.70), ('DOC', 0.70), ('CODE', 0.85), ('DESCR', 2.30),
                                                        ('FX', 1.37)]
                                                       + [('N%d' % i, 1.13) for i in range(1, 5)])),
    'GL_LEDGER': dict(kind='L', cols=gl_cols([('LDATE', 0.70), ('DOC', 0.70), ('DESCR', 1.83), ('FX', 1.34)]
                                             + [('N%d' % i, 1.00) for i in range(1, 7)])),
    'GL_VAT': dict(kind='V', cols=gl_cols([('CODE', 0.85), ('DESCR', 5.40)] + [('N%d' % i, 1.40) for i in range(1, 4)])),
}


def gl_label(key):
    return 'CF_L_' + key


def build_gl(name, r):
    cols = r['cols']
    x_of = {c: (x, w, a) for c, x, w, a in cols}
    carry = r.get('carry', 0)
    keys = [c for c, _, _, _ in cols] + (['FROM_CARRY', 'TO_CARRY'] if carry else []) + ['PAGE']
    out = ['<?xml version="1.0" encoding="UTF-8" ?>',
           '<report name="%s" DTDVersion="9.0.2.0.10" unitOfMeasurement="inch">' % name.lower(),
           '  <data>']
    for p, dt, w in GL_PARAMS:
        a = dict(name=p, datatype=dt, width=w)
        if p == 'P_KIND':
            a['initialValue'] = r['kind']
        elif p == 'P_FROM':
            a['initialValue'] = '0'
        elif p == 'P_TO':
            a['initialValue'] = '13'
        out.append('    <userParameter %s/>' % attrs(a))
    out += ['    <dataSource name="Q_ROWS">',
            '      <select>',
            '      <![CDATA[%s]]>' % GL_QUERY,
            '      </select>',
            '      <group name="G_ROWS">']
    for i, (n, dt, w) in enumerate(GL_ITEMS, 1):
        out += ['        <dataItem %s>' % attrs(dict(name=n, datatype=dt, columnOrder=10 + i, width=w,
                                                       defaultLabel=n.title())),
                '          <dataDescriptor %s/>' % attrs(dict(expression=n.lower(), descriptiveExpression=n,
                                                                order=i, width=w)),
                '        </dataItem>']
    out += ['      </group>', '    </dataSource>']
    for i in range(1, carry + 1):
        out.append('    <summary %s/>' % attrs(dict(name='CS_PF_N%d' % i, source='P%d' % i, function='first', width=22,
                                                    precision=12, scale=6, reset='page', compute='report')))
        out.append('    <summary %s/>' % attrs(dict(name='CS_PL_N%d' % i, source='C%d' % i, function='last', width=22,
                                                    precision=12, scale=6, reset='page', compute='report')))
    for f, w in (('CF_TITLE', 300), ('CF_PERIOD', 300)):
        out.append('    <formula %s/>' % attrs(dict(name=f, source=f.lower() + 'formula', datatype='character',
                                                    width=w)))
    for k in keys:
        out.append('    <formula %s/>' % attrs(dict(name=gl_label(k), source=gl_label(k).lower() + 'formula',
                                                    datatype='character', width=100)))
    out.append('  </data>')

    out += ['  <layout>',
            '  <section name="main" width="%.5f" height="%.5f">' % (GL_PAGE_W, GL_PAGE_H),
            '    <body width="%.5f" height="%.5f">' % (GL_W, GL_BODY_H),
            '      <location x="%.5f" y="%.5f"/>' % (LEFT, BODY_Y),
            '      <frame name="M_ROWS">',
            '        ' + geo(0, 0, GL_W, ROW_H * 6),
            '        <generalLayout verticalElasticity="variable"/>',
            '        <repeatingFrame name="R_ROWS" source="G_ROWS" printDirection="down" minWidowRecords="1" '
            'columnMode="no">',
            '          ' + geo(0, 0, GL_W, ROW_H),
            '          <generalLayout verticalElasticity="expand"/>']
    for c, x, w, a in cols:
        m = 'DD/MM/YYYY' if c == 'LDATE' else GL_MONEY if a == 'end' else None
        out.append(field('F_' + c, c, x, 0, w, align=a, mask=m, size=ROW_SIZE, pad='          '))
        if c == 'DESCR':
            out.append(field('F_DESCR_B', 'DESCR_B', x, 0, w, size=ROW_SIZE, bold=True, pad='          '))
    out += ['        </repeatingFrame>', '      </frame>', '    </body>', '    <margin>']
    out.append(field('F_TITLE', 'CF_TITLE', LEFT, 0.30, GL_W - 1.6, h=0.24, bold=True, size=12))
    out.append(field('F_PERIOD', 'CF_PERIOD', LEFT, 0.58, GL_W, h=0.2, size=9))
    out.append(field('F_L_PAGE', gl_label('PAGE'), LEFT + GL_W - 1.5, 0.30, 0.9, h=0.2, align='end', size=9))
    out.append(field('F_PAGE', 'PageNumber', LEFT + GL_W - 0.55, 0.30, 0.55, h=0.2, size=9))
    for c, x, w, a in cols:
        out.append(field('F_H_' + c, gl_label(c), LEFT + x, 0.88, w, align=a, bold=True))
    if carry:
        x, w, _ = x_of['DESCR']
        for fname, label, pre, yy in (('F_FROM', 'FROM_CARRY', 'CS_PF_N', 1.10), ('F_TO', 'TO_CARRY', 'CS_PL_N', GL_FOOT_Y)):
            out.append(field(fname, gl_label(label), LEFT + x, yy, w, align='end', bold=True))
            for i in range(1, carry + 1):
                cx, cw, _ = x_of['N%d' % i]
                out.append(field('F_%s_N%d' % (pre[3:5], i), pre + str(i), LEFT + cx, yy, cw, align='end',
                                 mask=GL_MONEY, bold=True))
    out += ['    </margin>', '  </section>', '  </layout>', '  <programUnits>']

    def fn(n, body):
        out.extend(['    <function name="%s" returnType="character">' % n,
                    '      <textSource>',
                    '      <![CDATA[function %s return Char is\nbegin\n  %s\nend;]]>' % (n, body),
                    '      </textSource>',
                    '    </function>'])
    fn('cf_titleformula', 'return gl_report.title(:P_KIND, :P_COMPANY, :P_YEAR);')
    fn('cf_periodformula', 'return gl_report.period(:P_KIND, :P_COMPANY, :P_YEAR, :P_FROM, :P_TO, :P_ACCOUNT, '
                           ':P_JOURNAL, :P_LEVEL);')
    for k in keys:
        fn(gl_label(k).lower() + 'formula', "return gl_report.label('%s', :P_KIND, :P_COMPANY, :P_YEAR);" % k)
    out += ['  </programUnits>',
            '  <reportPrivate defaultReportType="tabular" versionFlags2="0" templateName=""/>',
            '</report>']
    xml = '\n'.join(out) + '\n'
    assert all(ord(c) < 128 for c in xml), name
    return xml


def build_all():
    made = {name: build(name, r) for name, r in REPORTS.items()}
    made['BK_VOUCHER'] = build_voucher()
    made.update({name: build_gl(name, r) for name, r in GL_REPORTS.items()})
    return made


def main():
    made = build_all()
    for name, xml in made.items():
        open(os.path.join(HERE, name + '.xml'), 'w', encoding='ascii', newline='\n').write(xml)
    print(', '.join(made))
    return made


if __name__ == '__main__':
    main()
