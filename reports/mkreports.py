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
  BK_VOUCHER    the voucher (παραστατικό) of one entry (P_ENTRY): its number, dates, kind and reason on top; its
                lines (the account or the account of the bank, debit and credit in euro; P_DRX Y: in drachmas
                too); under the last one the totals, the amount in words and the signatures, a frame of their
                own pushed down with the rows (as the anchors of a layout of Report Builder)

On the right of the line under the title, the branch of the account (bk_report.branch).

The parameters: P_KIND (S, I, C, L, B), P_ACCOUNT (the id of the account), P_FROM and P_TO (DD/MM/YYYY). The rows:
bk_report.report_rows of the database (db/BK_REPORT.sql). On every page, on top "from the carry-over" (από
μεταφορά): the totals before its first row (the first PRIOR_*, a summary reset at the page); at the bottom "to
the carry-over" (σε μεταφορά): with its last row (the last CUM_* and BALANCE). After the last row: the totals
of the period, the balance before it and at its end. (The layout: as the ledgers of the mini market.)

The XML is ASCII, as the forms: the Greek (the title, the headings, the words) comes from the database when
the report runs (bk_report.title and bk_report.label, in formula columns).

  python3 mkreports.py        (writes BK_*.xml here)
"""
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
          trigger=None):
    a = dict(name=name, source=source, minWidowLines=1, spacing=0, alignment=align)
    if mask:
        a['formatMask'] = mask
    if trigger:
        a['formatTrigger'] = trigger                  # (a function of programUnits returning boolean: shown or not)
    return '\n'.join([
        pad + '<field %s>' % attrs(a),
        pad + '  <font face="%s" size="%d"%s/>' % (FONT, size, ' bold="yes"' if bold else ''),
        pad + '  ' + geo(x, y, w, h),
        pad + '</field>'])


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


# the voucher: (item, x in the body, width, alignment); drachmas: whole ones
VCOLS = [('CODE', 0.00, 1.70, 'start'), ('DESCR', 1.73, 2.47, 'start'), ('DEBIT', 4.22, 0.82, 'end'),
         ('CREDIT', 5.06, 0.82, 'end'), ('DEBIT_DRX', 5.90, 0.68, 'end'), ('CREDIT_DRX', 6.60, 0.70, 'end')]
VX = {c: (x, w, a) for c, x, w, a in VCOLS}
VITEMS = [('SEQ', 'number', 22), ('CODE', 'vchar2', 34), ('DESCR', 'vchar2', 300), ('DEBIT', 'number', 22),
          ('CREDIT', 'number', 22), ('DEBIT_DRX', 'number', 22), ('CREDIT_DRX', 'number', 22),
          ('PRIOR_DEBIT', 'number', 22), ('PRIOR_CREDIT', 'number', 22), ('CUM_DEBIT', 'number', 22),
          ('CUM_CREDIT', 'number', 22)]
VSUMMARIES = [('CS_PF_DEBIT', 'PRIOR_DEBIT', 'first', 'page'), ('CS_PF_CREDIT', 'PRIOR_CREDIT', 'first', 'page'),
              ('CS_PL_DEBIT', 'CUM_DEBIT', 'last', 'page'), ('CS_PL_CREDIT', 'CUM_CREDIT', 'last', 'page'),
              ('CS_T_DEBIT', 'DEBIT', 'sum', 'report'), ('CS_T_CREDIT', 'CREDIT', 'sum', 'report'),
              ('CS_T_DEBIT_DRX', 'DEBIT_DRX', 'sum', 'report'), ('CS_T_CREDIT_DRX', 'CREDIT_DRX', 'sum', 'report'),
              # (a next page: the last row of this one before the last of all -- the format triggers)
              ('CS_PL_SEQ', 'SEQ', 'last', 'page'), ('CS_N', 'SEQ', 'count', 'report')]
# its words (bk_report.voucher_text): the heading of the entry, the headings, the totals, the signatures
VTEXTS = ['TITLE', 'NO', 'SERIES', 'DATES', 'KIND', 'REASON', 'MADE_BY', 'WORDS', 'RATE', 'CODE', 'DESCR', 'DEBIT', 'CREDIT',
          'DEBIT_DRX', 'CREDIT_DRX', 'TOTALS', 'RECEIVED', 'CASHIER', 'CHECKED', 'MADE', 'FROM_CARRY', 'TO_CARRY',
          'PAGE', 'OF', 'CONTINUES']
VQUERY = ("select seq, code, descr, debit, credit, debit_drx, credit_drx, prior_debit, prior_credit, cum_debit, "
          "cum_credit\nfrom table(bk_report.voucher_rows(:P_ENTRY, :P_DRX))\norder by seq")
DRX = 'NNNGNNNGNN0'
VROW_H = 0.20
VBODY_Y = 1.75


def vtext(key):
    return 'CF_V_' + key


def build_voucher():
    out = ['<?xml version="1.0" encoding="UTF-8" ?>',
           '<report name="bk_voucher" DTDVersion="9.0.2.0.10" unitOfMeasurement="inch">',
           '  <data>',
           '    <userParameter %s/>' % attrs(dict(name='P_ENTRY', datatype='number', width=12)),
           '    <userParameter %s/>' % attrs(dict(name='P_DRX', datatype='character', width=1, initialValue='N')),
           '    <dataSource name="Q_LINES">',
           '      <select>',
           '      <![CDATA[%s]]>' % VQUERY,
           '      </select>',
           '      <group name="G_LINES">']
    for i, (n, dt, w) in enumerate(VITEMS, 1):
        out += ['        <dataItem %s>' % attrs(dict(name=n, datatype=dt, columnOrder=10 + i, width=w,
                                                       defaultLabel=n.title())),
                '          <dataDescriptor %s/>' % attrs(dict(expression=n.lower(), descriptiveExpression=n,
                                                                order=i, width=w)),
                '        </dataItem>']
    out += ['      </group>', '    </dataSource>']
    for n, src, fn, reset in VSUMMARIES:
        out.append('    <summary %s/>' % attrs(dict(name=n, source=src, function=fn, width=22, precision=14,
                                                    scale=2, reset=reset, compute='report')))
    for k in VTEXTS:
        # (width: bytes -- Greek is 2 a letter; the amount in words can be long)
        out.append('    <formula %s/>' % attrs(dict(name=vtext(k), source=vtext(k).lower() + 'formula',
                                                    datatype='character', width=1000)))
    out.append('  </data>')

    def mask(c):
        return DRX if c.endswith('_DRX') else MONEY

    # the body: the lines (a repeating frame), and under them the totals, the words and the signatures: a frame
    # pushed down with the rows
    body_h = PAGE_H - VBODY_Y - 1.0
    out += ['  <layout>',
            '  <section name="main" width="%.5f" height="%.5f">' % (PAGE_W, PAGE_H),
            '    <body width="%.5f" height="%.5f">' % (PAGE_W - 2 * LEFT, body_h),
            '      <location x="%.5f" y="%.5f"/>' % (LEFT, VBODY_Y),
            '      <frame name="M_LINES">',
            '        ' + geo(0, 0, 7.30, VROW_H * 14),
            '        <generalLayout verticalElasticity="variable"/>',
            '        <repeatingFrame name="R_LINES" source="G_LINES" printDirection="down" minWidowRecords="1" '
            'columnMode="no">',
            '          ' + geo(0, 0, 7.30, VROW_H),
            '          <generalLayout verticalElasticity="expand"/>']
    for c, x, w, a in VCOLS:
        out.append(field('F_' + c, c, x, 0, w, align=a, mask=mask(c) if a == 'end' else None, size=ROW_SIZE,
                         pad='          '))
    out.append('        </repeatingFrame>')
    y = VROW_H * 1.5
    out += ['        <frame name="M_FOOT">',
            '          ' + geo(0, y, 7.30, VROW_H * 12)]
    yy = y + 0.05
    x, w, _ = VX['DESCR']
    out.append(field('F_TOTALS', vtext('TOTALS'), x, yy, w, align='end', bold=True, pad='          '))
    for c, src in (('DEBIT', 'CS_T_DEBIT'), ('CREDIT', 'CS_T_CREDIT'), ('DEBIT_DRX', 'CS_T_DEBIT_DRX'),
                   ('CREDIT_DRX', 'CS_T_CREDIT_DRX')):
        cx, cw, _ = VX[c]
        out.append(field('F_T_' + c, src, cx, yy, cw, align='end', mask=mask(c), bold=True, pad='          '))
    yy += VROW_H * 1.6
    out.append(field('F_WORDS', vtext('WORDS'), 0, yy, 7.30, h=0.2, size=9, bold=True, pad='          '))
    yy += VROW_H * 1.3
    out.append(field('F_RATE', vtext('RATE'), 0, yy, 3.0, size=ROW_SIZE, pad='          '))
    # the signatures: who made it (its user and time under it), the cashier, checked, received
    yy += VROW_H * 2.5
    for k, (key, sx, sw) in enumerate((('MADE', 0.0, 1.5), ('CASHIER', 1.6, 1.3), ('CHECKED', 3.0, 1.3),
                                      ('RECEIVED', 4.4, 2.9))):
        out.append(field('F_S_' + key, vtext(key), sx, yy, sw, bold=True, pad='          '))
    out.append(field('F_MADE_BY', vtext('MADE_BY'), 0.0, yy + VROW_H, 1.85, size=ROW_SIZE, pad='          '))
    out += ['        </frame>', '      </frame>', '    </body>', '    <margin>']
    # the heading of each page: the title and the page; the number and dates, the kind, the reason; the headings
    # of the columns; from the carry-over
    out.append(field('F_TITLE', vtext('TITLE'), LEFT, 0.30, 4.5, h=0.26, bold=True, size=14))
    out.append(field('F_L_PAGE', vtext('PAGE'), LEFT + 5.0, 0.30, 0.9, h=0.2, align='end', size=9))
    out.append(field('F_PAGE', 'PageNumber', LEFT + 5.95, 0.30, 0.35, h=0.2, align='end', size=9))
    out.append(field('F_L_OF', vtext('OF'), LEFT + 6.32, 0.30, 0.35, h=0.2, align='center', size=9))
    out.append(field('F_PAGES', 'TotalPages', LEFT + 6.68, 0.30, 0.6, h=0.2, size=9))
    out.append(field('F_NO', vtext('NO'), LEFT, 0.66, 2.6, h=0.2, size=10, bold=True))
    out.append(field('F_SERIES', vtext('SERIES'), LEFT + 2.6, 0.66, 1.3, h=0.2, size=10, bold=True))
    out.append(field('F_DATES', vtext('DATES'), LEFT + 3.2, 0.66, 4.1, h=0.2, align='end', size=9))
    out.append(field('F_KIND', vtext('KIND'), LEFT, 0.90, 7.3, h=0.2, size=9))
    out.append(field('F_REASON', vtext('REASON'), LEFT, 1.12, 7.3, h=0.2, size=9))
    for c, x, w, a in VCOLS:
        out.append(field('F_H_' + c, vtext(c), LEFT + x, 1.38, w, align=a, bold=True))
    for fname, key, vals, yy in (('F_FROM', 'FROM_CARRY', (('DEBIT', 'CS_PF_DEBIT'), ('CREDIT', 'CS_PF_CREDIT')), 1.56),
                                 ('F_TO', 'TO_CARRY', (('DEBIT', 'CS_PL_DEBIT'), ('CREDIT', 'CS_PL_CREDIT')),
                                  VBODY_Y + body_h + 0.1)):
        x, w, _ = VX['DESCR']
        trig = 'f_fromformattrigger' if fname == 'F_FROM' else 'f_toformattrigger'
        out.append(field(fname, vtext(key), LEFT + x, yy, w, align='end', bold=True, trigger=trig))
        for c, src in vals:
            cx, cw, _ = VX[c]
            out.append(field(fname + '_' + c, src, LEFT + cx, yy, cw, align='end', mask=MONEY, bold=True, trigger=trig))
    out.append(field('F_CONTINUES', vtext('CONTINUES'), LEFT, VBODY_Y + body_h + 0.32, 7.30, h=0.2, align='center',
                     bold=True, trigger='f_toformattrigger'))
    out += ['    </margin>', '  </section>', '  </layout>', '  <programUnits>']
    for k in VTEXTS:
        out.extend(['    <function name="%s" returnType="character">' % (vtext(k).lower() + 'formula'),
                    '      <textSource>',
                    "      <![CDATA[function %sformula return Char is\nbegin\n  return bk_report.voucher_text('%s', "
                    ":P_ENTRY, :P_DRX);\nend;]]>" % (vtext(k).lower(), k),
                    '      </textSource>',
                    '    </function>'])
    # the format triggers: from the carry-over only after the 1st page; to it (and «continues») only when the last
    # row of this page is not the last of all
    for n, body in (('f_fromformattrigger', 'p number;\nbegin\n  srw.get_page_num(p);\n  return p > 1;'),
                    ('f_toformattrigger', 'begin\n  return nvl(:CS_PL_SEQ, 0) < nvl(:CS_N, 0);')):
        out.extend(['    <function name="%s" returnType="boolean">' % n,
                    '      <textSource>',
                    '      <![CDATA[function %s return boolean is\n%s\nend;]]>' % (n, body),
                    '      </textSource>',
                    '    </function>'])
    out += ['  </programUnits>',
            '  <reportPrivate defaultReportType="tabular" versionFlags2="0" templateName=""/>',
            '</report>']
    xml = '\n'.join(out) + '\n'
    assert all(ord(c) < 128 for c in xml), 'BK_VOUCHER'
    return xml


def build_all():
    made = {name: build(name, r) for name, r in REPORTS.items()}
    made['BK_VOUCHER'] = build_voucher()
    return made


def main():
    made = build_all()
    for name, xml in made.items():
        open(os.path.join(HERE, name + '.xml'), 'w', encoding='ascii', newline='\n').write(xml)
    print(', '.join(made))
    return made


if __name__ == '__main__':
    main()
