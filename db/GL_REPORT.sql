-- GL_REPORT.sql -- what the books show (GL_CORE): the balance sheet and the results of a year, with those of the
-- year before beside them, for the pages of the ledger and its reports.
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
-- in the year before (to its period 13). A reversal goes with what it reverses.
create or replace package gl_report as
  type t_srow is record (
    seq     number,
    side    varchar2(1),
    style   varchar2(1),
    lvl     number,
    code    varchar2(30),
    descr   varchar2(200 char),
    amount  number,
    prior_amount number);
  type t_srows is table of t_srow;
  function statement(p_company_id number, p_year number, p_kind varchar2, p_to number default 13) return t_srows pipelined;
end gl_report;
/

create or replace package body gl_report as
  type t_bal is table of number index by varchar2(30);

  -- the balances (debit - credit) of the accounts of the first degree in a year up to a period, without the entries
  -- of the sources matching p_except (and their reversals)
  function balances(p_company_id number, p_year number, p_to number, p_except varchar2) return t_bal is
    b t_bal;
  begin
    for r in (select substr(l.account_code, 1, 2) code, sum(l.debit) - sum(l.credit) bal
              from gl_line l join gl_entry e on e.id = l.entry_id
              where e.company_id = p_company_id and e.year = p_year and e.status = 'P' and e.period <= p_to
                and not regexp_like(nvl(nvl(e.source, (select o.source from gl_entry o where o.id = e.reverses_id)), '-'),
                                    p_except)
              group by substr(l.account_code, 1, 2)) loop
      b(r.code) := r.bal;
    end loop;
    return b;
  end;

  function statement(p_company_id number, p_year number, p_kind varchar2, p_to number default 13)
    return t_srows pipelined is
    cur t_bal;
    pri t_bal;
    r t_srow;
    seq_ number := 0;
    a1 number;
    a2 number;
    s1 number;
    s2 number;
    op1 number;
    op2 number;

    function v(b t_bal, k varchar2) return number is
    begin
      return case when b.exists(k) then b(k) else 0 end;
    end;
    -- the sum of the accounts of a group (one digit), or of those in a list of the first degree
    function grp(b t_bal, g varchar2, p_sign number default 1) return number is
      k varchar2(30) := b.first;
      s number := 0;
    begin
      while k is not null loop
        if k like g || '%' then
          s := s + b(k);
        end if;
        k := b.next(k);
      end loop;
      return s * p_sign;
    end;
    function descr_of(p_code varchar2) return varchar2 is
      d varchar2(200 char);
    begin
      select max(descr) into d from gl_account where code = p_code;
      return nvl(d, p_code);
    end;
    function row_(p_side varchar2, p_style varchar2, p_lvl number, p_code varchar2, p_descr varchar2,
                  p_amount number, p_prior number) return t_srow is
      x t_srow;
    begin
      seq_ := seq_ + 1;
      x.seq := seq_;
      x.side := p_side;
      x.style := p_style;
      x.lvl := p_lvl;
      x.code := p_code;
      x.descr := p_descr;
      x.amount := p_amount;
      x.prior_amount := p_prior;
      return x;
    end;
  begin
    if p_kind not in ('B', 'R') then
      raise_application_error(-20480, 'GL-480: statement: B ισολογισμός ή R αποτελέσματα');
    end if;
    if p_kind = 'B' then
      cur := balances(p_company_id, p_year, nvl(p_to, 13), '^CLOSE:[0-9]+:B');
      pri := balances(p_company_id, p_year - 1, 13, '^CLOSE:[0-9]+:B');
      -- the assets
      pipe row (row_('A', 'H', 0, null, 'ΕΝΕΡΓΗΤΙΚΟ', null, null));
      a1 := 0;
      a2 := 0;
      for g in 1 .. 3 loop
        s1 := grp(cur, to_char(g));
        s2 := grp(pri, to_char(g));
        if s1 <> 0 or s2 <> 0 then
          pipe row (row_('A', 'G', 1, to_char(g), descr_of(to_char(g)), s1, s2));
          for k in (select code from gl_account where parent_code = to_char(g) order by code) loop
            if v(cur, k.code) <> 0 or v(pri, k.code) <> 0 then
              pipe row (row_('A', 'A', 2, k.code, descr_of(k.code), v(cur, k.code), v(pri, k.code)));
            end if;
          end loop;
        end if;
        a1 := a1 + s1;
        a2 := a2 + s2;
      end loop;
      pipe row (row_('A', 'T', 0, null, 'Σύνολο ενεργητικού', a1, a2));
      -- the equity and the liabilities; the results not closed with the equity
      pipe row (row_('L', 'H', 0, null, 'ΠΑΘΗΤΙΚΟ', null, null));
      a1 := 0;
      a2 := 0;
      for g in 4 .. 5 loop
        s1 := grp(cur, to_char(g), -1);
        s2 := grp(pri, to_char(g), -1);
        op1 := case when g = 4 then -(grp(cur, '6') + grp(cur, '7') + grp(cur, '8') - grp(cur, '89')) else 0 end;
        op2 := case when g = 4 then -(grp(pri, '6') + grp(pri, '7') + grp(pri, '8') - grp(pri, '89')) else 0 end;
        if s1 + op1 <> 0 or s2 + op2 <> 0 then
          pipe row (row_('L', 'G', 1, to_char(g), descr_of(to_char(g)), s1 + op1, s2 + op2));
          for k in (select code from gl_account where parent_code = to_char(g) order by code) loop
            if v(cur, k.code) <> 0 or v(pri, k.code) <> 0 then
              pipe row (row_('L', 'A', 2, k.code, descr_of(k.code), -v(cur, k.code), -v(pri, k.code)));
            end if;
          end loop;
          if op1 <> 0 or op2 <> 0 then
            pipe row (row_('L', 'A', 2, null, 'Αποτελέσματα χρήσης (πριν από το κλείσιμο)', op1, op2));
          end if;
        end if;
        a1 := a1 + s1 + op1;
        a2 := a2 + s2 + op2;
      end loop;
      pipe row (row_('L', 'T', 0, null, 'Σύνολο παθητικού', a1, a2));
      -- the memo accounts: the debit ones and the credit ones
      a1 := 0;
      a2 := 0;
      s1 := 0;
      s2 := 0;
      for k in (select code from gl_account where parent_code = '0' order by code) loop
        a1 := a1 + greatest(v(cur, k.code), 0);
        a2 := a2 + greatest(v(pri, k.code), 0);
        s1 := s1 + greatest(-v(cur, k.code), 0);
        s2 := s2 + greatest(-v(pri, k.code), 0);
      end loop;
      if a1 <> 0 or a2 <> 0 then
        pipe row (row_('A', 'T', 0, '0', 'Λογαριασμοί τάξεως χρεωστικοί', a1, a2));
      end if;
      if s1 <> 0 or s2 <> 0 then
        pipe row (row_('L', 'T', 0, '0', 'Λογαριασμοί τάξεως πιστωτικοί', s1, s2));
      end if;
    else
      cur := balances(p_company_id, p_year, nvl(p_to, 13), '^CLOSE:[0-9]+:[2-5B]');
      pri := balances(p_company_id, p_year - 1, 13, '^CLOSE:[0-9]+:[2-5B]');
      -- the income, the cost of the goods sold, the expenses
      pipe row (row_('R', 'H', 0, '7', 'Έσοδα', null, null));
      for k in (select code from gl_account where parent_code = '7' order by code) loop
        if v(cur, k.code) <> 0 or v(pri, k.code) <> 0 then
          pipe row (row_('R', 'A', 1, k.code, descr_of(k.code), -v(cur, k.code), -v(pri, k.code)));
        end if;
      end loop;
      pipe row (row_('R', 'T', 0, null, 'Σύνολο εσόδων', grp(cur, '7', -1), grp(pri, '7', -1)));
      op1 := grp(cur, '7', -1);
      op2 := grp(pri, '7', -1);
      if v(cur, '80') <> 0 or v(pri, '80') <> 0 then
        pipe row (row_('R', 'A', 1, '80', 'Κόστος πωληθέντων', v(cur, '80'), v(pri, '80')));
        op1 := op1 - v(cur, '80');
        op2 := op2 - v(pri, '80');
        pipe row (row_('R', 'T', 0, null, 'Μικτά αποτελέσματα', op1, op2));
      end if;
      pipe row (row_('R', 'H', 0, '6', 'Έξοδα', null, null));
      for k in (select code from gl_account where parent_code = '6' order by code) loop
        if v(cur, k.code) <> 0 or v(pri, k.code) <> 0 then
          pipe row (row_('R', 'A', 1, k.code, descr_of(k.code), v(cur, k.code), v(pri, k.code)));
        end if;
      end loop;
      pipe row (row_('R', 'T', 0, null, 'Σύνολο εξόδων', grp(cur, '6'), grp(pri, '6')));
      op1 := op1 - grp(cur, '6');
      op2 := op2 - grp(pri, '6');
      pipe row (row_('R', 'T', 0, null, 'Αποτελέσματα εκμετάλλευσης', op1, op2));
      -- the other results (81-86): a gain positive
      a1 := 0;
      a2 := 0;
      for k in (select code from gl_account where parent_code = '8' and code between '81' and '86' order by code) loop
        if v(cur, k.code) <> 0 or v(pri, k.code) <> 0 then
          if a1 = 0 and a2 = 0 then
            pipe row (row_('R', 'H', 0, '8', 'Λοιπά αποτελέσματα', null, null));
          end if;
          pipe row (row_('R', 'A', 1, k.code, descr_of(k.code), -v(cur, k.code), -v(pri, k.code)));
          a1 := a1 + 1;
        end if;
      end loop;
      for k in (select code from gl_account where parent_code = '8' and code between '81' and '86') loop
        op1 := op1 - v(cur, k.code);
        op2 := op2 - v(pri, k.code);
      end loop;
      pipe row (row_('R', 'T', 0, null, 'Αποτελέσματα χρήσης προ φόρων', op1, op2));
      if v(cur, '88') <> 0 or v(pri, '88') <> 0 then
        pipe row (row_('R', 'A', 1, '88', 'Φόροι και λοιπά (88)', -v(cur, '88'), -v(pri, '88')));
        op1 := op1 - v(cur, '88');
        op2 := op2 - v(pri, '88');
      end if;
      pipe row (row_('R', 'T', 0, null, 'Καθαρά αποτελέσματα χρήσης', op1, op2));
    end if;
    return;
  end;
end gl_report;
/
