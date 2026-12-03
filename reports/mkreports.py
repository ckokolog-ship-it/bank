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


# -- the voucher (BK_VOUCHER), as PAY_40 of Report Builder -------------------------------------------------------
# Its head (in the margin, on every page): the store, the department, the date; the title in a box (ΓΡΑΜΜΑΤΙΟ
# ΕΙΣΠΡΑΞΗΣ: 49); the number, the series and the reason, the number of the voucher; the lines LINE0..LINE5 in boxes
# and the reason LINE6, written by a function as text of a fixed width (Courier); the headings of the columns as text
# too (LINE7, LINE8), over the fields of the rows: these at the same places in characters of Courier. The rows: two
# rows a line; the cash not printed (the format trigger of the row, as R_1FormatTrigger of PAY_40). Under the last row,
# pushed down with them: the total, in words in euro and in drachmas, the signatures. Then the attached (the other
# entries of the account that day), only when there are (M_2_GRPFR2FormatTrigger of PAY_40). On every page from the
# carry-over and to it only where there is one, «continues», page X of Y.
CW = 8 * 0.6 / 72          # the width of a character of Courier 8, in inches
VROW_H, VLINE_H = 0.32, 0.15
VBODY_Y = 4.02


def at(col, chars):
    """the x and width of a field from col, chars characters of Courier"""
    return col * CW, chars * CW


# the fields of a row: (item, row 0/1, col, chars, alignment) -- the columns of LINE7/LINE8 of bk_report (rpad)
VFIELDS = [('CODE', 0, 0, 34, 'start'), ('CUR', 0, 35, 4, 'start'), ('DEBIT_CUR', 0, 39, 14, 'end'),
           ('CREDIT_CUR', 0, 53, 14, 'end'), ('DEBIT', 0, 67, 16, 'end'), ('CREDIT', 0, 83, 14, 'end'),
           ('DESCR', 1, 4, 30, 'start'), ('DESCR2', 1, 35, 62, 'start')]
VCOL = {f: (c, n, a) for f, _, c, n, a in VFIELDS}
VITEMS = [('SEQ', 'number', 22), ('CODE', 'vchar2', 34), ('DESCR', 'vchar2', 300), ('DESCR2', 'vchar2', 300),
          ('CUR', 'vchar2', 3), ('DEBIT_CUR', 'number', 22), ('CREDIT_CUR', 'number', 22), ('DEBIT', 'number', 22),
          ('CREDIT', 'number', 22), ('IS_CASH', 'vchar2', 1), ('PRIOR_DEBIT', 'number', 22),
          ('PRIOR_CREDIT', 'number', 22), ('CUM_DEBIT', 'number', 22), ('CUM_CREDIT', 'number', 22)]
VQUERY = ("select seq, code, descr, descr2, cur, debit_cur, credit_cur, debit, credit, is_cash, prior_debit, "
          "prior_credit, cum_debit, cum_credit\nfrom table(bk_report.voucher_rows(:P_ENTRY))\norder by seq")
AITEMS = [('ASEQ', 'number', 22, 'seq'), ('ADATE', 'date', 9, 'adate'), ('AENTRY', 'number', 22, 'entry_id'),
          ('ADOC', 'vchar2', 100, 'doc'), ('ANET', 'number', 22, 'net'), ('ATAX', 'number', 22, 'tax'),
          ('ATOTAL', 'number', 22, 'total')]
AQUERY = ("select seq aseq, adate, entry_id aentry, doc adoc, net anet, tax atax, total atotal\n"
          "from table(bk_report.attach_rows(:P_ENTRY))\norder by seq")
# the attached: (item, x, width, alignment, mask)
ACOLS = [('ADATE', 0.05, 0.85, 'start', 'DD/MM/YYYY'), ('AENTRY', 0.95, 0.85, 'end', None),
         ('ADOC', 1.95, 2.15, 'start', None), ('ANET', 4.15, 1.0, 'end', 'NNNGNNNGNN0D00'),
         ('ATAX', 5.2, 0.95, 'end', 'NNNGNNNGNN0D00'), ('ATOTAL', 6.2, 1.05, 'end', 'NNNGNNNGNN0D00')]
AHEAD = {'ADATE': 'ATT_DATE', 'AENTRY': 'ATT_NO', 'ADOC': 'ATT_DOC', 'ANET': 'ATT_NET', 'ATAX': 'ATT_TAX',
         'ATOTAL': 'ATT_TOTAL'}
VSUMMARIES = [('CS_PF_DEBIT', 'PRIOR_DEBIT', 'first', 'page'), ('CS_PF_CREDIT', 'PRIOR_CREDIT', 'first', 'page'),
              ('CS_PL_DEBIT', 'CUM_DEBIT', 'last', 'page'), ('CS_PL_CREDIT', 'CUM_CREDIT', 'last', 'page'),
              ('CS_T_DEBIT', 'DEBIT', 'sum', 'report'), ('CS_T_CREDIT', 'CREDIT', 'sum', 'report'),
              # (a next page: the last row of this one before the last of all -- the format triggers)
              ('CS_PL_SEQ', 'SEQ', 'last', 'page'), ('CS_N', 'SEQ', 'count', 'report'),
              ('CS_ATT_NET', 'ANET', 'sum', 'report'), ('CS_ATT_TAX', 'ATAX', 'sum', 'report'),
              ('CS_ATT_TOTAL', 'ATOTAL', 'sum', 'report')]
# its words (bk_report.voucher_text)
VTEXTS = (['TITLE', 'STORE', 'DEPT', 'DATE', 'NO', 'SERIES', 'PARNO', 'AITIOL'] + ['LINE%d' % i for i in range(9)]
          + ['TOTAL', 'WORDS_EUR', 'WORDS_GRD', 'SIGN1', 'SIGN2', 'PLACE', 'CHECKED', 'ID', 'RECEIVED', 'FROM_CARRY',
             'TO_CARRY', 'CONTINUES', 'PAGE', 'OF', 'ATT_TITLE', 'ATT_DATE', 'ATT_NO', 'ATT_DOC', 'ATT_NET', 'ATT_TAX',
             'ATT_TOTAL', 'ATT_SUMS'])
MONO = 'Courier'
# the boxes and the rules of the form (lines); False: none (if the Reports Server refuses them)
BOXES = True


def vtext(key):
    return 'CF_V_' + key


def rect(name, x, y, w, h, pad='      '):
    """a box: its four sides as lines (as the form of PAY_40, which has lines only)"""
    out = []
    for i, (x1, y1, x2, y2) in enumerate(((x, y, x + w, y), (x, y + h, x + w, y + h), (x, y, x, y + h),
                                          (x + w, y, x + w, y + h))):
        out += seg('%s_%d' % (name, i + 1), x1, y1, x2, y2, pad)
    return out


def seg(name, x1, y1, x2, y2, pad):
    if not BOXES:
        return []
    return [pad + '<line name="%s" arrow="none">' % name,
            pad + '  ' + geo(x1, y1, x2 - x1, y2 - y1),
            pad + '  <visualSettings linePattern="solid"/>',
            pad + '  <points>',
            pad + '    <point x="%.5f" y="%.5f"/>' % (x1, y1),
            pad + '    <point x="%.5f" y="%.5f"/>' % (x2, y2),
            pad + '  </points>',
            pad + '</line>']


def hline(name, x, y, w, pad='      '):
    return seg(name, x, y, x + w, y, pad)


def build_voucher():
    out = ['<?xml version="1.0" encoding="UTF-8" ?>',
           '<report name="bk_voucher" DTDVersion="9.0.2.0.10" unitOfMeasurement="inch">',
           '  <data>',
           '    <userParameter %s/>' % attrs(dict(name='P_ENTRY', datatype='number', width=12))]
    for q, g, items, query in (('Q_LINES', 'G_LINES', [(n, d, w, n.lower()) for n, d, w in VITEMS], VQUERY),
                               ('Q_ATT', 'G_ATT', AITEMS, AQUERY)):
        out += ['    <dataSource name="%s">' % q, '      <select>', '      <![CDATA[%s]]>' % query, '      </select>',
                '      <group name="%s">' % g]
        for i, (n, dt, w, expr) in enumerate(items, 1):
            out += ['        <dataItem %s>' % attrs(dict(name=n, datatype=dt, columnOrder=10 + i, width=w,
                                                           defaultLabel=n.title())),
                    '          <dataDescriptor %s/>' % attrs(dict(expression=expr, descriptiveExpression=n,
                                                                    order=i, width=w)),
                    '        </dataItem>']
        out += ['      </group>', '    </dataSource>']
    for n, src, fn, reset in VSUMMARIES:
        out.append('    <summary %s/>' % attrs(dict(name=n, source=src, function=fn, width=22, precision=15,
                                                    scale=2, reset=reset, compute='report')))
    for k in VTEXTS:
        # (width: bytes -- Greek is 2 a letter)
        out.append('    <formula %s/>' % attrs(dict(name=vtext(k), source=vtext(k).lower() + 'formula',
                                                    datatype='character', width=1000)))
    out.append('  </data>')

    def mono(name, src, x, y, w, h=VLINE_H, align='start', mask=None, bold=False, pad='          ', trigger=None):
        return field(name, src, x, y, w, h=h, align=align, mask=mask, bold=bold, size=8, pad=pad, trigger=trigger,
                     face=MONO)

    body_h = PAGE_H - VBODY_Y - 0.75
    x_db, w_db = at(67, 16)
    x_cr, w_cr = at(83, 14)
    x_lb, w_lb = at(35, 32)            # (the words of a total: before the euro columns)
    out += ['  <layout>',
            '  <section name="main" width="%.5f" height="%.5f">' % (PAGE_W, PAGE_H),
            '    <body width="%.5f" height="%.5f">' % (PAGE_W - 2 * LEFT, body_h),
            '      <location x="%.5f" y="%.5f"/>' % (LEFT, VBODY_Y),
            '      <frame name="M_LINES">',
            '        ' + geo(0, 0, 7.30, 2.25),
            '        <generalLayout verticalElasticity="variable"/>',
            '        <repeatingFrame name="R_LINES" source="G_LINES" printDirection="down" minWidowRecords="1" '
            'columnMode="no">',
            '          ' + geo(0, 0, 7.30, VROW_H),
            '          <generalLayout verticalElasticity="expand"/>',
            '          <advancedLayout formatTrigger="f_rowformattrigger"/>']
    for f, row, col, chars, a in VFIELDS:
        x, w = at(col, chars)
        out.append(mono('F_' + f, f, x, 0.01 + row * VLINE_H, w, align=a,
                        mask='NNNGNNNGNN0D00' if a == 'end' else None))
    out.append('        </repeatingFrame>')
    # under the last row, pushed down with the rows: the total, in words, the signatures
    out += ['        <frame name="M_FOOT">', '          ' + geo(0, 0.40, 7.30, 1.80)]
    out += rect('B_TOTAL', 0, 0.42, 7.30, 0.22, pad='          ')
    out.append(mono('F_TOTAL', vtext('TOTAL'), x_lb, 0.45, w_lb, align='end', bold=True))
    out.append(mono('F_T_DEBIT', 'CS_T_DEBIT', x_db, 0.45, w_db, align='end', mask='NNNGNNNGNN0D00', bold=True))
    out.append(mono('F_T_CREDIT', 'CS_T_CREDIT', x_cr, 0.45, w_cr, align='end', mask='NNNGNNNGNN0D00', bold=True))
    for k, (key, y) in enumerate((('WORDS_EUR', 0.70), ('WORDS_GRD', 0.96))):
        out += rect('B_' + key, 0, y, 7.30, 0.22, pad='          ')
        out.append(mono('F_' + key, vtext(key), 0.05, y + 0.03, 7.20, bold=True))
    out.append(field('F_RECEIVED', vtext('RECEIVED'), 0.10, 1.28, 3.0, bold=True, pad='          '))
    for key, x, w in (('SIGN1', 0.10, 2.2), ('SIGN2', 2.60, 1.8), ('PLACE', 4.60, 2.6)):
        out.append(field('F_' + key, vtext(key), x, 1.48, w, bold=True, pad='          '))
    out.append(field('F_ID', vtext('ID'), 0.10, 1.90, 4.0, pad='          '))
    out.append(field('F_CHECKED', vtext('CHECKED'), 4.60, 1.90, 2.6, bold=True, pad='          '))
    out += ['        </frame>', '      </frame>']
    # the attached: only when there are
    out += ['      <frame name="M_ATT">', '        ' + geo(0, 2.35, 7.30, 1.15),
            '        <generalLayout verticalElasticity="variable"/>',
            '        <advancedLayout formatTrigger="f_attformattrigger"/>']
    out.append(field('F_ATT_TITLE', vtext('ATT_TITLE'), 0.0, 2.38, 7.30, h=0.18, bold=True, size=9))
    out += rect('B_ATT_HEAD', 0, 2.60, 7.30, 0.20, pad='        ')
    for c, x, w, a, _ in ACOLS:
        out.append(field('F_H_' + c, vtext(AHEAD[c]), x, 2.62, w, align=a, bold=True))
    out += ['        <repeatingFrame name="R_ATT" source="G_ATT" printDirection="down" minWidowRecords="1" '
            'columnMode="no">',
            '          ' + geo(0, 2.84, 7.30, 0.18),
            '          <generalLayout verticalElasticity="expand"/>']
    for c, x, w, a, m in ACOLS:
        out.append(field('F_' + c, c, x, 2.85, w, align=a, mask=m, pad='          '))
    out.append('        </repeatingFrame>')
    out += ['        <frame name="M_ATT_SUMS">', '          ' + geo(0, 3.06, 7.30, 0.30)]
    out += hline('L_ATT_SUMS', 4.15, 3.08, 3.10, pad='          ')
    out.append(field('F_ATT_SUMS', vtext('ATT_SUMS'), 1.95, 3.11, 2.15, align='end', bold=True, pad='          '))
    for c, src in (('ANET', 'CS_ATT_NET'), ('ATAX', 'CS_ATT_TAX'), ('ATOTAL', 'CS_ATT_TOTAL')):
        _, x, w, a, m = [r for r in ACOLS if r[0] == c][0]
        out.append(field('F_S_' + c, src, x, 3.11, w, align=a, mask=m, bold=True, pad='          '))
    out += ['        </frame>', '      </frame>', '    </body>', '    <margin>']

    # the head of each page
    L = LEFT
    out.append(field('F_STORE', vtext('STORE'), L, 0.30, 3.7, h=0.17, bold=True, size=9))
    out.append(field('F_DEPT', vtext('DEPT'), L, 0.47, 3.7, h=0.17, bold=True, size=9))
    out.append(field('F_DATE', vtext('DATE'), L, 0.64, 3.7, h=0.17, bold=True, size=9))
    out += rect('B_TITLE', L + 3.9, 0.28, 3.40, 0.32)
    out.append(field('F_TITLE', vtext('TITLE'), L + 3.95, 0.33, 3.30, h=0.22, align='center', bold=True, size=11))
    out.append(field('F_L_PAGE', vtext('PAGE'), L + 5.2, 0.66, 0.75, h=0.17, align='end', size=8))
    out.append(field('F_PAGE', 'PageNumber', L + 6.0, 0.66, 0.35, h=0.17, align='end', size=8))
    out.append(field('F_L_OF', vtext('OF'), L + 6.38, 0.66, 0.40, h=0.17, align='center', size=8))
    out.append(field('F_PAGES', 'TotalPages', L + 6.80, 0.66, 0.45, h=0.17, size=8))
    out += hline('L_HEAD', L, 0.90, 7.30)
    out.append(field('F_NO', vtext('NO'), L, 0.96, 2.4, h=0.17, bold=True, size=9))
    out.append(field('F_SERIES', vtext('SERIES'), L + 2.4, 0.96, 2.9, h=0.17, align='center', bold=True, size=9))
    out.append(field('F_PARNO', vtext('PARNO'), L + 5.3, 0.96, 2.0, h=0.17, align='end', bold=True, size=9))
    # the lines of the head, each in its box (LINE3 higher), written by the function: Courier
    y = 1.20
    for i in range(6):
        h = 0.34 if i == 3 else 0.20
        out += rect('B_LINE%d' % i, L, y, 7.30, h)
        out.append(mono('F_LINE%d' % i, vtext('LINE%d' % i), L + 0.05, y + 0.03, 7.20, h=h - 0.06, pad='      '))
        y += h + 0.02
    out += hline('L_AITIOL1', L, 2.74, 7.30)
    out.append(field('F_AITIOL', vtext('AITIOL'), L, 2.77, 7.30, h=0.17, align='center', size=8))
    out += hline('L_AITIOL2', L, 2.96, 7.30)
    out += rect('B_LINE6', L, 3.02, 7.30, 0.34)
    out.append(mono('F_LINE6', vtext('LINE6'), L + 0.05, 3.05, 7.20, h=0.28, pad='      '))
    # the headings of the columns: text of LINE7, LINE8 in a bar
    out += rect('B_HEAD', L, 3.42, 7.30, 0.36)
    out.append(mono('F_LINE7', vtext('LINE7'), L, 3.45, 7.30, bold=True, pad='      '))
    out.append(mono('F_LINE8', vtext('LINE8'), L, 3.61, 7.30, bold=True, pad='      '))
    # from the carry-over: from the 2nd page; to it and «continues»: when a page follows
    for name, key, srcs, yy, trig in (
            ('F_FROM', 'FROM_CARRY', ('CS_PF_DEBIT', 'CS_PF_CREDIT'), 3.82, 'f_fromformattrigger'),
            ('F_TO', 'TO_CARRY', ('CS_PL_DEBIT', 'CS_PL_CREDIT'), VBODY_Y + body_h + 0.05, 'f_toformattrigger')):
        out.append(mono(name, vtext(key), L + x_lb, yy, w_lb, align='end', bold=True, pad='      ', trigger=trig))
        out.append(mono(name + '_DEBIT', srcs[0], L + x_db, yy, w_db, align='end', mask='NNNGNNNGNN0D00', bold=True,
                        pad='      ', trigger=trig))
        out.append(mono(name + '_CREDIT', srcs[1], L + x_cr, yy, w_cr, align='end', mask='NNNGNNNGNN0D00', bold=True,
                        pad='      ', trigger=trig))
    out.append(field('F_CONTINUES', vtext('CONTINUES'), L, VBODY_Y + body_h + 0.26, 7.30, h=0.2, align='center',
                     bold=True, trigger='f_toformattrigger'))
    out += ['    </margin>', '  </section>', '  </layout>', '  <programUnits>']
    for k in VTEXTS:
        out.extend(['    <function name="%s" returnType="character">' % (vtext(k).lower() + 'formula'),
                    '      <textSource>',
                    "      <![CDATA[function %sformula return Char is\nbegin\n  return bk_report.voucher_text('%s', "
                    ":P_ENTRY);\nend;]]>" % (vtext(k).lower(), k),
                    '      </textSource>',
                    '    </function>'])
    # the format triggers: the cash not printed (as the accounts 38 of PAY_40); from the carry-over after the 1st page;
    # to it (and «continues») when the last row of this page is not the last of all; the attached when there are
    for n, body in (('f_rowformattrigger', "begin\n  return nvl(:IS_CASH, 'N') <> 'Y';"),
                    ('f_fromformattrigger', 'p number;\nbegin\n  srw.get_page_num(p);\n  return p > 1;'),
                    ('f_toformattrigger', 'begin\n  return nvl(:CS_PL_SEQ, 0) < nvl(:CS_N, 0);'),
                    ('f_attformattrigger', 'begin\n  return bk_report.attach_count(:P_ENTRY) > 0;')):
        out.extend(['    <function name="%s">' % n,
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
