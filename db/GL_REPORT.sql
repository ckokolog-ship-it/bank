-- GL_REPORT.sql -- what the books show (GL_CORE): the balance sheet and the results of a year, with those of the
-- year before beside them, in the base currency and in the second one of the company, for the pages of the ledger
-- and its reports.
--
--   statement(company, year, 'B', to)  the balance sheet (ισολογισμός) up to a period (13: the whole year): the
--             assets (the groups 1-3, debit), the equity and the liabilities (4 and 5, credit); the results not yet
--             closed under the equity; the memo accounts (0) apart. Without the balance sheet of the closing (89.01)
--   statement(company, year, 'R', to)  the results (αποτελέσματα χρήσης): the income (7), the cost of the goods
--             sold (80: the stock of the end, step 1 of the closing), the expenses (6), the operating result, the
--             other results (81-86), the taxes (88) and the net result. Without the steps 2-5 of the closing
--
-- Each row: its side (A assets, L liabilities, R results), its style (H a heading, G a group, A an account, T a
-- total), its level, its code (an account of the first degree, or a group), its words, its amount in the year and
-- in the year before (to its period 13), and both in the second currency (AMOUNT2, PRIOR2: the sums of the lines
-- in it, as they were written; none when the company has no second currency). A reversal goes with what it reverses.
--
-- The reports of the ledger (reports/mkreports.py: GL_BALANCE, GL_TRIAL, GL_DAYBOOK, GL_LEDGER), their rows by
-- print_rows and their Greek by title, period and label (the XML is ASCII), each with the second currency beside:
--
--   P_KIND B, R  the balance sheet, the results (statement, to the period P_TO): N1 the year, N2 the year before,
--             N3 and N4 the same in the second currency
--   P_KIND T  the trial balance (ισοζύγιο) of the periods P_FROM-P_TO, each account up to P_LEVEL (none: all): N1
--             its balance before, N2 its debits, N3 its credits, N4 its balance; N5-N8 in the second currency; at
--             the end the sums (of the lines, each once)
--   P_KIND D  the journal book (ημερολόγιο) of the periods (of a journal P_JOURNAL, or all): each entry (its day, its
--             journal and number, its words, its rate) and its lines: N1 debit, N2 credit, N3 and N4 in the second
--             currency; P1-P4 the sums before the row, C1-C4 with it (the carry-over of a page); at the end the sums
--   P_KIND L  the ledger (αναλυτικό καθολικό) of the periods, of an account and those under it (P_ACCOUNT, or all):
--             each account, its balance before, its lines: N1 debit, N2 credit, N3 the balance after it, N4-N6 the
--             same in the second currency; its sums; at the end those of all
--
-- A line in a foreign currency (D, L): in FX its currency, its amount in it, its rate («USD 1.000,00 @ 1,085»).
-- The style of a row: H a heading, G a group or an account (L), E an entry (D), O a balance before, A a line or an
-- account, T a total. The amounts of the second currency none when the company has none.
create or replace package gl_report as
  type t_srow is record (
    seq          number,
    side         varchar2(1),
    style        varchar2(1),
    lvl          number,
    code         varchar2(30),
    descr        varchar2(200 char),
    amount       number,
    prior_amount number,
    amount2      number,
    prior2       number);
  type t_srows is table of t_srow;
  function statement(p_company_id number, p_year number, p_kind varchar2, p_to number default 13) return t_srows pipelined;

  type t_prow is record (
    seq    number,
    style  varchar2(1),
    ldate  date,
    doc    varchar2(40 char),
    code   varchar2(30),
    descr  varchar2(300 char),
    fx     varchar2(60 char),                        -- (D, L) a line in a foreign currency: USD 1.000,00 @ 1,085
    n1 number, n2 number, n3 number, n4 number, n5 number, n6 number, n7 number, n8 number,
    p1 number, p2 number, p3 number, p4 number,      -- (D) the sums before the row
    c1 number, c2 number, c3 number, c4 number);     -- ... with it
  type t_prows is table of t_prow;
  function print_rows(p_kind varchar2, p_company_id number, p_year number, p_from number default 0,
                      p_to number default 13, p_account varchar2 default null, p_journal varchar2 default null,
                      p_level number default null) return t_prows pipelined;
  function title(p_kind varchar2, p_company_id number, p_year number) return varchar2;
  function period(p_kind varchar2, p_company_id number, p_year number, p_from number default 0,
                  p_to number default 13, p_account varchar2 default null, p_journal varchar2 default null,
                  p_level number default null) return varchar2;
  -- DATE DOC CODE DESCR N1-N8 FROM_CARRY TO_CARRY PAGE (those of the second currency with its code; none without it)
  function label(p_key varchar2, p_kind varchar2, p_company_id number, p_year number default null) return varchar2;
end gl_report;
/

create or replace package body gl_report as
  type t_bal is table of number index by varchar2(30);
  -- the four amounts of a row: the year, the year before, both in the second currency
  type t_q is record (a number := 0, p number := 0, a2 number := 0, p2 number := 0);

  -- the balances (debit - credit) of the accounts of the first degree in a year up to a period, in the base currency
  -- (b) and in the second one (b2), without the entries of the sources matching p_except (and their reversals)
  procedure balances(p_company_id number, p_year number, p_to number, p_except varchar2, b out t_bal, b2 out t_bal) is
  begin
    for r in (select substr(l.account_code, 1, 2) code, sum(l.debit) - sum(l.credit) bal,
                     nvl(sum(l.debit2), 0) - nvl(sum(l.credit2), 0) bal2
              from gl_line l join gl_entry e on e.id = l.entry_id
              where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period <= p_to
                and not regexp_like(nvl(nvl(e.source, (select o.source from gl_entry o where o.id = e.reverses_id)), '-'),
                                    p_except)
              group by substr(l.account_code, 1, 2)) loop
      b(r.code) := r.bal;
      b2(r.code) := r.bal2;
    end loop;
  end;

  function statement(p_company_id number, p_year number, p_kind varchar2, p_to number default 13)
    return t_srows pipelined is
    cur t_bal;
    pri t_bal;
    cur2 t_bal;
    pri2 t_bal;
    has2 boolean;
    seq_ number := 0;
    q t_q;
    tot t_q;
    op t_q;
    x t_q;
    z t_q;           -- (all 0)
    n number;
    except_ varchar2(40) := case p_kind when 'B' then '^CLOSE:[0-9]+:B' else '^CLOSE:[0-9]+:[2-5B]' end;

    function v(b t_bal, k varchar2) return number is
    begin
      return case when b.exists(k) then b(k) else 0 end;
    end;
    -- an account of the first degree (its sign: 1 debit, -1 credit)
    function acc(k varchar2, p_sign number default 1) return t_q is
      r t_q;
    begin
      r.a := v(cur, k) * p_sign;
      r.p := v(pri, k) * p_sign;
      r.a2 := v(cur2, k) * p_sign;
      r.p2 := v(pri2, k) * p_sign;
      return r;
    end;
    -- the accounts starting with g (a group: one digit)
    function grp(g varchar2, p_sign number default 1) return t_q is
      r t_q;
      k varchar2(30) := cur.first;
    begin
      while k is not null loop
        if k like g || '%' then
          r.a := r.a + cur(k) * p_sign;
          r.a2 := r.a2 + cur2(k) * p_sign;
        end if;
        k := cur.next(k);
      end loop;
      k := pri.first;
      while k is not null loop
        if k like g || '%' then
          r.p := r.p + pri(k) * p_sign;
          r.p2 := r.p2 + pri2(k) * p_sign;
        end if;
        k := pri.next(k);
      end loop;
      return r;
    end;
    function plus(a t_q, b t_q, p_sign number default 1) return t_q is
      r t_q;
    begin
      r.a := a.a + b.a * p_sign;
      r.p := a.p + b.p * p_sign;
      r.a2 := a.a2 + b.a2 * p_sign;
      r.p2 := a.p2 + b.p2 * p_sign;
      return r;
    end;
    function nz(a t_q) return boolean is
    begin
      return a.a <> 0 or a.p <> 0 or a.a2 <> 0 or a.p2 <> 0;
    end;
    function descr_of(p_code varchar2) return varchar2 is
      d varchar2(200 char);
    begin
      select max(descr) into d from gl_account where code = p_code;
      return nvl(d, p_code);
    end;
    function row_(p_side varchar2, p_style varchar2, p_lvl number, p_code varchar2, p_descr varchar2,
                  p_q t_q) return gl_report.t_srow is
      r gl_report.t_srow;
    begin
      seq_ := seq_ + 1;
      r.seq := seq_;
      r.side := p_side;
      r.style := p_style;
      r.lvl := p_lvl;
      r.code := p_code;
      r.descr := p_descr;
      if p_style <> 'H' then
        r.amount := p_q.a;
        r.prior_amount := p_q.p;
        if has2 then
          r.amount2 := p_q.a2;
          r.prior2 := p_q.p2;
        end if;
      end if;
      return r;
    end;
  begin
    if p_kind is null or p_kind not in ('B', 'R') then
      raise_application_error(-20484, 'GL-484: statement: B ισολογισμός ή R αποτελέσματα');
    end if;
    select count(*) into n from gl_company where id = p_company_id and currency2 is not null;
    has2 := n > 0;
    balances(p_company_id, p_year, nvl(p_to, 13), except_, cur, cur2);
    balances(p_company_id, p_year - 1, 13, except_, pri, pri2);

    if p_kind = 'B' then
      -- the assets
      pipe row (row_('A', 'H', 0, null, 'ΕΝΕΡΓΗΤΙΚΟ', z));
      tot := z;
      for g in 1 .. 3 loop
        q := grp(to_char(g));
        if nz(q) then
          pipe row (row_('A', 'G', 1, to_char(g), descr_of(to_char(g)), q));
          for k in (select code from gl_account where parent_code = to_char(g) order by code) loop
            if nz(acc(k.code)) then
              pipe row (row_('A', 'A', 2, k.code, descr_of(k.code), acc(k.code)));
            end if;
          end loop;
        end if;
        tot := plus(tot, q);
      end loop;
      pipe row (row_('A', 'T', 0, null, 'Σύνολο ενεργητικού', tot));
      -- the equity and the liabilities; the results not closed with the equity
      pipe row (row_('L', 'H', 0, null, 'ΠΑΘΗΤΙΚΟ', z));
      tot := z;
      for g in 4 .. 5 loop
        q := grp(to_char(g), -1);
        op := z;
        if g = 4 then
          op := plus(plus(plus(op, grp('6'), -1), grp('7'), -1), plus(grp('8'), grp('89'), -1), -1);
        end if;
        x := plus(q, op);
        if nz(x) then
          pipe row (row_('L', 'G', 1, to_char(g), descr_of(to_char(g)), x));
          for k in (select code from gl_account where parent_code = to_char(g) order by code) loop
            if nz(acc(k.code)) then
              pipe row (row_('L', 'A', 2, k.code, descr_of(k.code), acc(k.code, -1)));
            end if;
          end loop;
          if nz(op) then
            pipe row (row_('L', 'A', 2, null, 'Αποτελέσματα χρήσης (πριν από το κλείσιμο)', op));
          end if;
        end if;
        tot := plus(tot, x);
      end loop;
      pipe row (row_('L', 'T', 0, null, 'Σύνολο παθητικού', tot));
      -- the memo accounts: the debit ones and the credit ones
      q := z;
      x := z;
      for k in (select code from gl_account where parent_code = '0' order by code) loop
        op := acc(k.code);
        q.a := q.a + greatest(op.a, 0);
        q.p := q.p + greatest(op.p, 0);
        q.a2 := q.a2 + greatest(op.a2, 0);
        q.p2 := q.p2 + greatest(op.p2, 0);
        x.a := x.a + greatest(-op.a, 0);
        x.p := x.p + greatest(-op.p, 0);
        x.a2 := x.a2 + greatest(-op.a2, 0);
        x.p2 := x.p2 + greatest(-op.p2, 0);
      end loop;
      if nz(q) then
        pipe row (row_('A', 'T', 0, '0', 'Λογαριασμοί τάξεως χρεωστικοί', q));
      end if;
      if nz(x) then
        pipe row (row_('L', 'T', 0, '0', 'Λογαριασμοί τάξεως πιστωτικοί', x));
      end if;
    else
      -- the income, the cost of the goods sold, the expenses
      pipe row (row_('R', 'H', 0, '7', 'Έσοδα', z));
      for k in (select code from gl_account where parent_code = '7' order by code) loop
        if nz(acc(k.code)) then
          pipe row (row_('R', 'A', 1, k.code, descr_of(k.code), acc(k.code, -1)));
        end if;
      end loop;
      op := grp('7', -1);
      pipe row (row_('R', 'T', 0, null, 'Σύνολο εσόδων', op));
      if nz(acc('80')) then
        pipe row (row_('R', 'A', 1, '80', 'Κόστος πωληθέντων', acc('80')));
        op := plus(op, acc('80'), -1);
        pipe row (row_('R', 'T', 0, null, 'Μικτά αποτελέσματα', op));
      end if;
      pipe row (row_('R', 'H', 0, '6', 'Έξοδα', z));
      for k in (select code from gl_account where parent_code = '6' order by code) loop
        if nz(acc(k.code)) then
          pipe row (row_('R', 'A', 1, k.code, descr_of(k.code), acc(k.code)));
        end if;
      end loop;
      pipe row (row_('R', 'T', 0, null, 'Σύνολο εξόδων', grp('6')));
      op := plus(op, grp('6'), -1);
      pipe row (row_('R', 'T', 0, null, 'Αποτελέσματα εκμετάλλευσης', op));
      -- the other results (81-86): a gain positive
      n := 0;
      for k in (select code from gl_account where parent_code = '8' and code between '81' and '86' order by code) loop
        if nz(acc(k.code)) then
          if n = 0 then
            pipe row (row_('R', 'H', 0, '8', 'Λοιπά αποτελέσματα', z));
          end if;
          pipe row (row_('R', 'A', 1, k.code, descr_of(k.code), acc(k.code, -1)));
          n := n + 1;
        end if;
        op := plus(op, acc(k.code), -1);
      end loop;
      pipe row (row_('R', 'T', 0, null, 'Αποτελέσματα χρήσης προ φόρων', op));
      if nz(acc('88')) then
        pipe row (row_('R', 'A', 1, '88', 'Φόροι και λοιπά (88)', acc('88', -1)));
        op := plus(op, acc('88'), -1);
      end if;
      pipe row (row_('R', 'T', 0, null, 'Καθαρά αποτελέσματα χρήσης', op));
    end if;
    return;
  end;
  function cur2_of(p_company_id number) return varchar2 is
    c varchar2(3);
  begin
    select max(currency2) into c from gl_company where id = p_company_id;
    return c;
  end;

  function fx_text(p_currency varchar2, p_amount number, p_rate number) return varchar2 is
  begin
    return case when p_currency is not null then
      p_currency || ' ' || to_char(p_amount, 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''') || ' @ '
      || rtrim(rtrim(to_char(p_rate, 'FM999G999G990D99999999', 'NLS_NUMERIC_CHARACTERS='',.'''), '0'), ',') end;
  end;

  function print_rows(p_kind varchar2, p_company_id number, p_year number, p_from number default 0,
                      p_to number default 13, p_account varchar2 default null, p_journal varchar2 default null,
                      p_level number default null) return t_prows pipelined is
    k varchar2(1) := upper(p_kind);
    has2 boolean := cur2_of(p_company_id) is not null;
    f number := nvl(p_from, 0);
    t number := nvl(p_to, 13);
    acc varchar2(30) := trim(p_account);
    jr varchar2(10) := upper(trim(p_journal));
    r t_prow;
    z t_prow;
    s1 number := 0; s2 number := 0; s3 number := 0; s4 number := 0;
    a1 number; a2 number; a3 number; a4 number; b1 number; b2 number;
    seq_ number := 0;
    last_id number;
    last_code varchar2(30);
    dsc varchar2(200 char);

    function two(x number) return number is
    begin
      return case when has2 then nvl(x, 0) end;
    end;
    procedure put(p_style varchar2, p_date date, p_doc varchar2, p_code varchar2, p_descr varchar2) is
    begin
      seq_ := seq_ + 1;
      r.seq := seq_;
      r.style := p_style;
      r.ldate := p_date;
      r.doc := p_doc;
      r.code := p_code;
      r.descr := substr(p_descr, 1, 300);
    end;
    -- an account of L: its sums at the end
    procedure close_acc is
    begin
      if last_code is null then
        return;
      end if;
      r := z;
      put('T', null, null, last_code, 'Σύνολο ' || last_code);
      r.n1 := a1; r.n2 := a2; r.n3 := b1;
      r.n4 := two(a3); r.n5 := two(a4); r.n6 := two(b2);
    end;
  begin
    if k is null or k not in ('B', 'R', 'T', 'D', 'L', 'V') then
      raise_application_error(-20485, 'GL-485: print_rows: B ισολογισμός, R αποτελέσματα, T ισοζύγιο, D ημερολόγιο, '
                                      || 'L αναλυτικό καθολικό, V ΦΠΑ');
    end if;

    if k in ('B', 'R') then
      for x in (select * from table(statement(p_company_id, p_year, k, t)) order by seq) loop
        r := z;
        put(x.style, null, null, x.code, lpad(' ', 3 * x.lvl) || x.descr);
        r.n1 := x.amount; r.n2 := x.prior_amount; r.n3 := x.amount2; r.n4 := x.prior2;
        pipe row (r);
      end loop;

    elsif k = 'T' then
      for x in (with mv as (
                  select l.account_code,
                         sum(case when e.period < f then l.debit - l.credit else 0 end) opening,
                         sum(case when e.period >= f then l.debit else 0 end) debit,
                         sum(case when e.period >= f then l.credit else 0 end) credit,
                         sum(case when e.period < f then nvl(l.debit2, 0) - nvl(l.credit2, 0) else 0 end) opening2,
                         sum(case when e.period >= f then nvl(l.debit2, 0) else 0 end) debit2,
                         sum(case when e.period >= f then nvl(l.credit2, 0) else 0 end) credit2
                  from gl_line l join gl_entry e on e.id = l.entry_id
                  where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period <= t
                  group by l.account_code)
                select a.code, a.descr, gl_core.postable(a.code) postable, gl_core.level_of(a.code) lvl,
                       sum(mv.opening) opening, sum(mv.debit) debit, sum(mv.credit) credit,
                       sum(mv.opening2) opening2, sum(mv.debit2) debit2, sum(mv.credit2) credit2
                from gl_account a join mv on mv.account_code = a.code or mv.account_code like a.code || '.%'
                     or (length(a.code) = 1 and substr(mv.account_code, 1, 1) = a.code)
                where gl_core.level_of(a.code) <= nvl(p_level, 99)
                group by a.code, a.descr
                order by nlssort(a.code, 'NLS_SORT=BINARY')) loop
        r := z;
        put(case when x.postable = 'Y' then 'A' else 'G' end, null, null, x.code, lpad(' ', 2 * (x.lvl - 1)) || x.descr);
        r.n1 := x.opening; r.n2 := x.debit; r.n3 := x.credit; r.n4 := x.opening + x.debit - x.credit;
        r.n5 := two(x.opening2); r.n6 := two(x.debit2); r.n7 := two(x.credit2);
        r.n8 := two(x.opening2 + x.debit2 - x.credit2);
        pipe row (r);
      end loop;
      -- the sums: of the lines, each once
      select nvl(sum(case when e.period < f then l.debit - l.credit end), 0),
             nvl(sum(case when e.period >= f then l.debit end), 0),
             nvl(sum(case when e.period >= f then l.credit end), 0),
             nvl(sum(case when e.period < f then nvl(l.debit2, 0) - nvl(l.credit2, 0) end), 0),
             nvl(sum(case when e.period >= f then l.debit2 end), 0),
             nvl(sum(case when e.period >= f then l.credit2 end), 0)
      into a1, a2, a3, b1, a4, b2
      from gl_line l join gl_entry e on e.id = l.entry_id
      where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period <= t;
      r := z;
      put('T', null, null, null, 'Σύνολα');
      r.n1 := a1; r.n2 := a2; r.n3 := a3; r.n4 := a1 + a2 - a3;
      r.n5 := two(b1); r.n6 := two(a4); r.n7 := two(b2); r.n8 := two(b1 + a4 - b2);
      pipe row (r);

    elsif k = 'V' then
      -- the VAT: the sales (S), the purchases (P), each code (its rate, its net value, its VAT) and the lines without a
      -- code; their sums; the VAT to pay (or the credit)
      for sd in (select 'S' side, 'Εκροές (πωλήσεις)' descr, 'Σύνολο εκροών' total from dual union all
                 select 'P', 'Εισροές (αγορές - δαπάνες)', 'Σύνολο εισροών' from dual) loop
        r := z;
        put('H', null, null, null, sd.descr);
        pipe row (r);
        a1 := 0;
        a2 := 0;
        for x in (select * from table(gl_core.vat_rows(p_company_id, p_year, f, t)) where side = sd.side) loop
          r := z;
          if x.code is not null then
            put('A', null, null, x.code, x.descr);
            r.n1 := x.rate;
            r.n2 := x.base;
          else
            put('A', null, null, x.account_code, 'Χωρίς κωδικό ΦΠΑ · ' || x.descr);
          end if;
          r.n3 := x.vat;
          a1 := a1 + nvl(x.base, 0);
          a2 := a2 + x.vat;
          pipe row (r);
        end loop;
        r := z;
        put('T', null, null, null, sd.total);
        r.n2 := a1;
        r.n3 := a2;
        pipe row (r);
        if sd.side = 'S' then
          b1 := a2;
        else
          b2 := a2;
        end if;
      end loop;
      r := z;
      put('T', null, null, null, case when b1 - b2 >= 0 then 'ΦΠΑ για απόδοση (εκροές - εισροές)'
                                      else 'Πιστωτικό υπόλοιπο (εισροές - εκροές)' end);
      r.n3 := abs(b1 - b2);
      pipe row (r);

    elsif k = 'D' then
      for x in (select e.id, e.entry_date, e.journal_code, e.no, e.descr, e.rate2, e.currency2, e.reverses_id,
                       l.account_code, a.descr account_descr, l.descr line_descr, l.debit, l.credit, l.debit2, l.credit2,
                       l.currency, l.amount_cur, l.rate
                from gl_entry e join gl_line l on l.entry_id = e.id join gl_account a on a.code = l.account_code
                where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period between f and t
                  and (jr is null or e.journal_code = jr)
                order by e.entry_date, e.period, e.journal_code, e.no, l.line_no) loop
        if last_id is null or last_id <> x.id then
          r := z;
          put('E', x.entry_date, x.journal_code || ' ' || x.no, null,
              x.descr || case when x.reverses_id is not null then ' (αντιλογισμός)' end
              || case when has2 and x.rate2 is not null then
                   '  ·  1 € = ' || rtrim(rtrim(to_char(x.rate2, 'FM999G999G990D999999', 'NLS_NUMERIC_CHARACTERS='',.'''),
                                                '0'), ',') || ' ' || x.currency2 end);
          r.p1 := s1; r.p2 := s2; r.p3 := two(s3); r.p4 := two(s4);
          r.c1 := s1; r.c2 := s2; r.c3 := two(s3); r.c4 := two(s4);
          pipe row (r);
          last_id := x.id;
        end if;
        r := z;
        put('A', null, null, x.account_code, x.account_descr || case when x.line_descr is not null then ' – ' || x.line_descr end);
        r.fx := fx_text(x.currency, x.amount_cur, x.rate);
        r.n1 := nullif(x.debit, 0); r.n2 := nullif(x.credit, 0);
        r.n3 := case when has2 then nullif(x.debit2, 0) end; r.n4 := case when has2 then nullif(x.credit2, 0) end;
        r.p1 := s1; r.p2 := s2; r.p3 := two(s3); r.p4 := two(s4);
        s1 := s1 + x.debit; s2 := s2 + x.credit; s3 := s3 + nvl(x.debit2, 0); s4 := s4 + nvl(x.credit2, 0);
        r.c1 := s1; r.c2 := s2; r.c3 := two(s3); r.c4 := two(s4);
        pipe row (r);
      end loop;
      r := z;
      put('T', null, null, null, 'Σύνολα');
      r.n1 := s1; r.n2 := s2; r.n3 := two(s3); r.n4 := two(s4);
      r.p1 := s1; r.p2 := s2; r.p3 := two(s3); r.p4 := two(s4);
      r.c1 := s1; r.c2 := s2; r.c3 := two(s3); r.c4 := two(s4);
      pipe row (r);

    else
      -- each account with a balance before or lines in the periods; the balance before, its lines, its sums
      for x in (with sel as (
                  select l.account_code, e.period, e.entry_date, e.journal_code, e.no, e.descr, l.line_no,
                         l.descr line_descr, l.debit, l.credit, nvl(l.debit2, 0) debit2, nvl(l.credit2, 0) credit2,
                         l.currency, l.amount_cur, l.rate
                  from gl_line l join gl_entry e on e.id = l.entry_id
                  where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period <= t
                    and (acc is null or l.account_code = acc or l.account_code like acc || '.%'
                         or (length(acc) = 1 and substr(l.account_code, 1, 1) = acc)))
                select account_code, 0 kind, null period, null entry_date, null journal_code, null no, null descr,
                       null line_no, null line_descr, sum(debit - credit) debit, 0 credit,
                       sum(debit2 - credit2) debit2, 0 credit2, null currency, null amount_cur, null rate
                from sel where period < f group by account_code
                having sum(debit - credit) <> 0 or sum(debit2 - credit2) <> 0
                union all
                select account_code, 1, period, entry_date, journal_code, no, descr, line_no, line_descr,
                       debit, credit, debit2, credit2, currency, amount_cur, rate
                from sel where period >= f
                order by 1, 2, 4, 3, 5, 6, 8) loop
        if last_code is null or last_code <> x.account_code then
          close_acc;
          if last_code is not null then
            pipe row (r);
          end if;
          r := z;
          select max(descr) into dsc from gl_account where code = x.account_code;
          put('G', null, x.account_code, x.account_code, dsc);
          pipe row (r);
          last_code := x.account_code;
          a1 := 0; a2 := 0; a3 := 0; a4 := 0; b1 := 0; b2 := 0;
        end if;
        r := z;
        if x.kind = 0 then
          b1 := x.debit;
          b2 := x.debit2;
          put('O', null, null, null, 'Υπόλοιπο προηγουμένων περιόδων');
        else
          put('A', x.entry_date, x.journal_code || ' ' || x.no, null,
              x.descr || case when x.line_descr is not null and x.line_descr <> x.descr then ' – ' || x.line_descr end);
          r.fx := fx_text(x.currency, x.amount_cur, x.rate);
          r.n1 := nullif(x.debit, 0); r.n2 := nullif(x.credit, 0);
          r.n4 := case when has2 then nullif(x.debit2, 0) end; r.n5 := case when has2 then nullif(x.credit2, 0) end;
          a1 := a1 + x.debit; a2 := a2 + x.credit; a3 := a3 + x.debit2; a4 := a4 + x.credit2;
          b1 := b1 + x.debit - x.credit;
          b2 := b2 + x.debit2 - x.credit2;
          s1 := s1 + x.debit; s2 := s2 + x.credit; s3 := s3 + x.debit2; s4 := s4 + x.credit2;
        end if;
        r.n3 := b1;
        r.n6 := two(b2);
        pipe row (r);
      end loop;
      close_acc;
      if last_code is not null then
        pipe row (r);
      end if;
      r := z;
      put('T', null, null, null, 'Γενικά σύνολα');
      r.n1 := s1; r.n2 := s2; r.n4 := two(s3); r.n5 := two(s4);
      pipe row (r);
    end if;
    return;
  end;

  function title(p_kind varchar2, p_company_id number, p_year number) return varchar2 is
    t varchar2(300 char);
  begin
    select name || '  ·  ΑΦΜ ' || afm into t from gl_company where id = p_company_id;
    return case upper(p_kind) when 'B' then 'Ισολογισμός' when 'R' then 'Αποτελέσματα χρήσης'
                              when 'T' then 'Ισοζύγιο λογαριασμών' when 'D' then 'Ημερολόγιο'
                              when 'V' then 'ΦΠΑ: εκροές και εισροές'
                              else 'Αναλυτικό καθολικό' end || ' ' || p_year || '  ·  ' || t;
  exception
    when no_data_found then
      return to_char(p_company_id);
  end;

  function period(p_kind varchar2, p_company_id number, p_year number, p_from number default 0,
                  p_to number default 13, p_account varchar2 default null, p_journal varchar2 default null,
                  p_level number default null) return varchar2 is
    k varchar2(1) := upper(p_kind);
    c2 varchar2(3) := cur2_of(p_company_id);
    s varchar2(400 char);
    d varchar2(200 char);
  begin
    if k in ('B', 'R') then
      s := case when nvl(p_to, 13) >= 13 then 'Όλη η χρήση' else 'Έως την περίοδο ' || p_to end
           || ', δίπλα η χρήση ' || (p_year - 1);
    else
      s := 'Περίοδοι ' || nvl(p_from, 0) || '–' || nvl(p_to, 13);
    end if;
    if k = 'V' then
      s := 'Περίοδοι ' || greatest(nvl(p_from, 1), 1) || '–' || least(nvl(p_to, 12), 12) || '  ·  εκκαθαρισμένος έως '
           || case when gl_core.vat_settled(p_company_id, p_year) > 0
                   then 'την περίοδο ' || gl_core.vat_settled(p_company_id, p_year) else 'καμία περίοδο' end;
      return s;
    end if;
    if k = 'T' and p_level is not null then
      s := s || '  ·  ως το βαθμό ' || p_level;
    end if;
    if k = 'D' and trim(p_journal) is not null then
      select max(descr) into d from gl_journal where code = upper(trim(p_journal));
      s := s || '  ·  ημερολόγιο ' || upper(trim(p_journal)) || nvl2(d, ' ' || d, null);
    end if;
    if k = 'L' and trim(p_account) is not null then
      select max(descr) into d from gl_account where code = trim(p_account);
      s := s || '  ·  λογαριασμός ' || trim(p_account) || nvl2(d, ' ' || d, null);
    end if;
    return s || case when c2 is not null then '  ·  δεύτερο νόμισμα ' || c2 end;
  end;

  function label(p_key varchar2, p_kind varchar2, p_company_id number, p_year number default null) return varchar2 is
    k varchar2(1) := upper(p_kind);
    key_ varchar2(30) := upper(p_key);
    c2 varchar2(3) := cur2_of(p_company_id);
    function two(w varchar2) return varchar2 is
    begin
      return case when c2 is not null then w || ' ' || c2 end;
    end;
  begin
    if key_ in ('FROM_CARRY', 'TO_CARRY', 'PAGE', 'FX') then
      return case key_ when 'FROM_CARRY' then 'ΑΠΟ ΜΕΤΑΦΟΡΑ' when 'TO_CARRY' then 'ΣΕ ΜΕΤΑΦΟΡΑ' when 'FX' then 'Σε νόμισμα'
                       else 'Σελίδα' end;
    end if;
    if k in ('B', 'R') then
      return case key_ when 'CODE' then 'Λογ.' when 'DESCR' then 'Περιγραφή'
        when 'N1' then 'Χρήση ' || p_year when 'N2' then 'Χρήση ' || (p_year - 1)
        when 'N3' then two(to_char(p_year)) when 'N4' then two(to_char(p_year - 1)) end;
    elsif k = 'T' then
      return case key_ when 'CODE' then 'Λογαριασμός' when 'DESCR' then 'Περιγραφή'
        when 'N1' then 'Από μεταφ.' when 'N2' then 'Χρέωση' when 'N3' then 'Πίστωση' when 'N4' then 'Υπόλοιπο'
        when 'N5' then two('Από μετ.') when 'N6' then two('Χρέωση') when 'N7' then two('Πίστωση')
        when 'N8' then two('Υπόλοιπο') end;
    elsif k = 'V' then
      return case key_ when 'CODE' then 'Κωδικός' when 'DESCR' then 'Περιγραφή' when 'N1' then 'Συντελ. %'
        when 'N2' then 'Καθαρή αξία' when 'N3' then 'ΦΠΑ' end;
    elsif k = 'D' then
      return case key_ when 'DATE' then 'Ημερομηνία' when 'DOC' then 'Άρθρο' when 'CODE' then 'Λογαριασμός'
        when 'DESCR' then 'Περιγραφή' when 'N1' then 'Χρέωση' when 'N2' then 'Πίστωση'
        when 'N3' then two('Χρέωση') when 'N4' then two('Πίστωση') end;
    else
      return case key_ when 'DATE' then 'Ημερομηνία' when 'DOC' then 'Άρθρο' when 'DESCR' then 'Περιγραφή'
        when 'N1' then 'Χρέωση' when 'N2' then 'Πίστωση' when 'N3' then 'Υπόλοιπο'
        when 'N4' then two('Χρέωση') when 'N5' then two('Πίστωση') when 'N6' then two('Υπόλοιπο') end;
    end if;
  end;
end gl_report;
/
