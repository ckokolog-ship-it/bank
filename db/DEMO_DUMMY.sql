-- DEMO_DUMMY.sql -- dummy entries in bulk for the lab (to see how the bank goes with many of them): N entries (1000000
-- by default), written straight into the tables in batches of 100000 (each one committed whole), and after them
-- everything still agrees:
--
--   * in fours that cancel each other on the same day: a transfer A -> B, the same back B -> A, a deposit into A, a
--     withdrawal of the same from A. Each entry balanced (its debits its credits, in EUR and in the base); each
--     account, and the cash, at the end of each day as before: its balance, its value balances, its interest
--     (accrued, capitalized) unchanged -- BK_CHECK as before
--   * only open current and savings accounts in euro (never a loan, a card, a term deposit), opened before the day
--   * on days of the year before the month of the open day (the limits of the day and of the month of the rules: not
--     touched; the open day: not touched), from the first day all of the accounts were open
--   * each one its number of voucher of its year and group (bk_voucher_no after them, as the trigger would)
--   * «(dummy)» in their description: DEMO_DUMMY_DROP.sql takes them away again
--
-- Space: about 0.5 KB an entry with its lines and their indexes (1000000: about 0.5 GB). When the tablespace or the
-- quota is full, the batch it was in is rolled back and it stops there: the batches before it stay, all agrees.
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @DEMO_DUMMY.sql            (1000000)
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @DEMO_DUMMY.sql 100000     (fewer; a multiple of 4)
set serveroutput on size unlimited
set feedback off
set verify off
-- (without the number: 1000000)
set termout off
column 1 new_value 1
select null "1" from dual where 1 = 0;
set termout on
define n = '&1'
declare
  n_req     number := nvl(to_number('&n'), 1000000);
  c_batch   constant pls_integer := 100000;       -- (a multiple of 4)
  d_to      date;
  d_from    date;
  nd        number;
  e0        number;
  y         number;
  cnt       number;
  br        varchar2(4);
  done      number := 0;
  m         number;
  vs        number;
  vr        number;
  vp        number;
  sz0       number;
  sz1       number;
  full_     boolean := false;
  t0        number := dbms_utility.get_time;
  n         number;
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ... (client: '
                            || sys_context('userenv', 'language') || ')');
  end if;
  select count(*) into n from user_tab_cols where table_name = 'BK_ENTRY' and column_name = 'VOUCHER_NO';
  if n = 0 then
    raise_application_error(-20001, 'Πρώτα lab_update --force bank (bk_entry.voucher_no)');
  end if;
  if n_req < 4 then
    raise_application_error(-20001, 'Πόσες; π.χ. @DEMO_DUMMY.sql 1000000');
  end if;
  n_req := n_req - mod(n_req, 4);
  -- the days: of the year, before the month of the open day
  d_to := trunc(bk_core.open_day, 'MM') - 1;
  -- the accounts: open, current or savings, in euro, opened by then; their days from the last of them opened
  execute immediate 'drop table if exists bk_dummy_acc purge';
  execute immediate 'create table bk_dummy_acc (n number primary key, id number not null)';
  execute immediate q'[insert into bk_dummy_acc (n, id)
    select row_number() over (order by a.id), a.id from bk_account a join bk_product p on p.id = a.product_id
    where a.status = 'O' and a.currency = 'EUR' and p.kind in ('CUR', 'SAV') and a.opened_on <= :d]' using d_to;
  execute immediate 'select count(*) from bk_dummy_acc' into cnt;
  if cnt < 2 then
    raise_application_error(-20001, 'Χρειάζονται 2 ανοιχτοί τρεχούμενοι / ταμιευτηρίου σε ευρώ, ανοιγμένοι ως '
                            || to_char(d_to, 'DD/MM/YYYY'));
  end if;
  execute immediate 'select greatest(:y, max(a.opened_on)) from bk_account a where a.id in (select id from bk_dummy_acc)'
    into d_from using trunc(d_to, 'YYYY');
  nd := d_to - d_from + 1;
  y := extract(year from d_to);
  select min(code) into br from bk_branch;
  select nvl(max(id), 0) into e0 from bk_entry;
  select nvl(sum(bytes), 0) into sz0 from user_segments;
  dbms_output.put_line('== ' || n_req || ' εγγραφές σε ' || cnt || ' λογαριασμούς, ' || to_char(d_from, 'DD/MM/YYYY')
                       || ' - ' || to_char(d_to, 'DD/MM/YYYY') || ' (' || nd || ' ημέρες); τώρα '
                       || round(sz0 / 1048576) || ' MB, χρειάζονται ~' || round(n_req * 0.5 / 1024) || ' MB ακόμα');
  -- the counters of the numbers of the vouchers of the year (S transfers, R deposits, P withdrawals)
  merge into bk_voucher_no c
  using (select y year, column_value grp from table(sys.odcivarchar2list('S', 'R', 'P'))) g
  on (c.year = g.year and c.grp = g.grp)
  when not matched then insert (year, grp, last_no) values (g.year, g.grp, 0);
  commit;
  while done < n_req and not full_ loop
    m := least(c_batch, n_req - done);
    begin
      select last_no into vs from bk_voucher_no where year = y and grp = 'S' for update;
      select last_no into vr from bk_voucher_no where year = y and grp = 'R' for update;
      select last_no into vp from bk_voucher_no where year = y and grp = 'P' for update;
      -- the entries: r = 1..m of the batch, k its four in the batch, q its four of all (its accounts, amounts, day)
      execute immediate q'[
        insert into bk_entry (id, kind, book_date, value_date, descr, channel, branch_code, voucher_no)
        select :e0 + r,
               case mod(r, 4) when 1 then 'TRF' when 2 then 'TRF' when 3 then 'DEP' else 'WDR' end,
               :d_from + mod(q, :nd), :d_from + mod(q, :nd),
               case mod(r, 4) when 1 then 'Μεταφορά (dummy)' when 2 then 'Μεταφορά πίσω (dummy)'
                              when 3 then 'Κατάθεση (dummy)' else 'Ανάληψη (dummy)' end,
               'BR', :br,
               case mod(r, 4) when 1 then :vs + 2 * k - 1 when 2 then :vs + 2 * k
                              when 3 then :vr + k else :vp + k end
        from (select level r, ceil(level / 4) k, :q0 + ceil(level / 4) q from dual connect by level <= :m)]'
        using e0 + done, d_from, nd, d_from, nd, br, vs, vs, vr, vp, done / 4, m;
      -- their lines, two each (s 1: the debit, s 2: the credit): A, B the accounts of the four, x the amount of the
      -- transfer (there and back), z that of the deposit and of the withdrawal (the cash in and out)
      execute immediate q'[
        insert into bk_line (entry_id, account_id, gl_code, debit, credit, op, value_date, currency, base_debit,
                             base_credit)
        select e, acc, gl, case s when 1 then amt else 0 end, case s when 2 then amt else 0 end, op, d, 'EUR',
               case s when 1 then amt else 0 end, case s when 2 then amt else 0 end
        from (
          select g.e, g.s, g.d,
                 case g.t when 1 then decode(g.s, 1, a.id, b.id) when 2 then decode(g.s, 1, b.id, a.id)
                          when 3 then decode(g.s, 2, a.id) else decode(g.s, 1, a.id) end acc,
                 case when (g.t = 3 and g.s = 1) or (g.t = 0 and g.s = 2) then 'CASH' end gl,
                 case when g.t in (1, 2) then g.x else g.z end amt,
                 case g.t when 1 then decode(g.s, 1, 'TRO', 'TRI') when 2 then decode(g.s, 1, 'TRO', 'TRI')
                          when 3 then decode(g.s, 2, 'DEP') else decode(g.s, 1, 'WDR') end op
          from (select :e0 + r e, mod(r, 4) t, s.s, q, :d_from + mod(q, :nd) d,
                       round(10 + mod(q * 7919, 99990) / 10, 2) x, round(20 + mod(q * 104729, 49990) / 10, 2) z,
                       mod(q * 7919, :cnt) ia
                from (select level r, :q0 + ceil(level / 4) q from dual connect by level <= :m),
                     (select 1 s from dual union all select 2 from dual) s) g
          join bk_dummy_acc a on a.n = g.ia + 1
          join bk_dummy_acc b on b.n = mod(g.ia + 1 + mod(g.q, :cnt1), :cnt) + 1)]'
        using e0 + done, d_from, nd, cnt, done / 4, m, cnt - 1, cnt;
      update bk_voucher_no set last_no = last_no + case grp when 'S' then m / 2 else m / 4 end
      where year = y and grp in ('S', 'R', 'P');
      commit;
      done := done + m;
      dbms_output.put_line('   ' || lpad(done, 9) || '  (' || round((dbms_utility.get_time - t0) / 100) || ' s)');
    exception
      when others then
        if sqlcode in (-1653, -1654, -1688, -1691, -1536, -1652, -30036, -1659, -1658) then
          rollback;
          full_ := true;
          dbms_output.put_line('== ΧΩΡΟΣ: ' || sqlerrm || ' -- σταμάτησε στις ' || done
                               || ' (αυτή η παρτίδα αναιρέθηκε, οι προηγούμενες μένουν)');
        else
          rollback;
          raise;
        end if;
    end;
  end loop;
  -- (their ids given here: the identity after them)
  execute immediate 'alter table bk_entry modify id generated by default on null as identity (start with limit value)';
  execute immediate 'drop table if exists bk_dummy_acc purge';
  select nvl(sum(bytes), 0) into sz1 from user_segments;
  dbms_output.put_line('== προστέθηκαν ' || done || ' εγγραφές (' || 2 * done || ' γραμμές), +'
                       || round((sz1 - sz0) / 1048576) || ' MB, ' || round((dbms_utility.get_time - t0) / 100) || ' s');
  -- all agrees: the check of the whole database
  select count(*) into n from bk_check;
  dbms_output.put_line('== BK_CHECK: ' || n || case when n = 0 then ' -- όλα συμφωνούν' else ' διαφορές:' end);
  for c in (select what, ref, detail from bk_check where rownum <= 20) loop
    dbms_output.put_line('   ' || c.what || ' ' || c.ref || ': ' || c.detail);
  end loop;
end;
/
undefine n
