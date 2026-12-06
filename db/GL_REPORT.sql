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
end gl_report;
/
