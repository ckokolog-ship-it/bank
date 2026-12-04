-- DEMO_DUMMY.sql -- dummy entries in bulk for the lab (to see how the bank goes with many of them, and the voucher
-- with them): N entries (1000000 by default), written straight into the tables in batches of 100000 (each one
-- committed whole), and after them everything still agrees:
--
--   * in fours that cancel each other on the same day: a transfer A -> B, the same back B -> A, a deposit into A, a
--     withdrawal of the same from A. One four in 10 (when there is an account in another currency, with its rates):
--     the transfer A -> F into an account in another currency (USD, GBP ...) and back F -> A, as bk_core.transfer
--     does it: through the position of the bank in each currency (FX_POS), at the mid rate of the day, each currency
--     balanced; the entry its original amount, currency and rate (the voucher: the 2nd currency on its 2nd row)
--   * each entry balanced (its debits its credits in each currency, every line in the base too); each account, the
--     cash and FX_POS at the end of each day as before: its balance, its value balances, its interest (accrued,
--     capitalized) unchanged -- BK_CHECK as before
--   * only open current and savings accounts (never a loan, a card, a term deposit), opened before the days
--   * on days of the year before the month of the open day (the limits of the day and of the month of the rules: not
--     touched; the open day: not touched), from the first day all of the accounts in euro were open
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
-- its helpers (dropped at the end): the accounts in euro, those in another currency, the rates of the days, the
-- fours of a batch
drop table if exists bk_dummy_acc purge;
drop table if exists bk_dummy_fxa purge;
drop table if exists bk_dummy_rate purge;
drop table if exists bk_dummy_q purge;
create table bk_dummy_acc (n number primary key, id number not null);
create table bk_dummy_fxa (n number primary key, id number not null, currency varchar2(3) not null, decs number not null);
create table bk_dummy_rate (cur varchar2(3), d date, mid number, constraint bk_dummy_rate_pk primary key (cur, d));
create table bk_dummy_q (q number primary key, d date not null, a number not null, b number not null, f number,
                         cur varchar2(3), mid number, x number not null, y number, z number not null);
declare
  n_req     number := nvl(to_number('&n'), 1000000);
  c_batch   constant pls_integer := 25000;        -- (fours: 100000 entries)
  d_to      date;
  d_from    date;
  nd        number;
  e0        number;
  y_        number;
  cnt       number;
  fcnt      number;
  br        varchar2(4);
  nq        number;
  qdone     number := 0;
  mq        number;
  vs        number;
  vr        number;
  vp        number;
  sz0       number;
  sz1       number;
  nfx       number := 0;
  full_     boolean := false;
  t0        number := dbms_utility.get_time;
  n         number;
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ... (client: '
                            || sys_context('userenv', 'language') || ')');
  end if;
  if n_req < 4 then
    raise_application_error(-20001, 'Πόσες; π.χ. @DEMO_DUMMY.sql 1000000');
  end if;
  nq := trunc(n_req / 4);
  -- the days: of the year, before the month of the open day
  d_to := trunc(bk_core.open_day, 'MM') - 1;
  -- the accounts in euro: open, current or savings, opened by then; the days from the last of them opened
  insert into bk_dummy_acc (n, id)
  select row_number() over (order by a.id), a.id from bk_account a join bk_product p on p.id = a.product_id
  where a.status = 'O' and a.currency = 'EUR' and p.kind in ('CUR', 'SAV') and a.opened_on <= d_to;
  cnt := sql%rowcount;
  if cnt < 2 then
    raise_application_error(-20001, 'Χρειάζονται 2 ανοιχτοί τρεχούμενοι / ταμιευτηρίου σε ευρώ, ανοιγμένοι ως '
                            || to_char(d_to, 'DD/MM/YYYY'));
  end if;
  select greatest(trunc(d_to, 'YYYY'), max(a.opened_on)) into d_from
  from bk_account a where a.id in (select id from bk_dummy_acc);
  nd := d_to - d_from + 1;
  -- the rates of the days (mid, as bk_core.fx_rate: the last one on or before the day) of the currencies of the
  -- open current and savings accounts in another currency opened by the first day; only those with one each day
  insert into bk_dummy_rate (cur, d, mid)
  select c.cur, dd.d,
         (select max(r.mid) keep (dense_rank last order by r.day) from bk_fx_rate r
          where r.currency = c.cur and r.day <= dd.d)
  from (select distinct a.currency cur from bk_account a join bk_product p on p.id = a.product_id
        where a.status = 'O' and a.currency <> 'EUR' and p.kind in ('CUR', 'SAV') and a.opened_on <= d_from) c
  cross join (select d_from + level - 1 d from dual connect by level <= nd) dd;
  delete from bk_dummy_rate where cur in (select cur from bk_dummy_rate where mid is null or mid <= 0);
  insert into bk_dummy_fxa (n, id, currency, decs)
  select row_number() over (order by a.id), a.id, a.currency, c.decimals
  from bk_account a join bk_product p on p.id = a.product_id join bk_currency c on c.code = a.currency
  where a.status = 'O' and a.currency <> 'EUR' and p.kind in ('CUR', 'SAV') and a.opened_on <= d_from
    and a.currency in (select cur from bk_dummy_rate);
  fcnt := sql%rowcount;
  commit;
  y_ := extract(year from d_to);
  select min(code) into br from bk_branch;
  select nvl(max(id), 0) into e0 from bk_entry;
  select nvl(sum(bytes), 0) into sz0 from user_segments;
  dbms_output.put_line('== ' || 4 * nq || ' εγγραφές σε ' || cnt || ' λογαριασμούς σε ευρώ και ' || fcnt
                       || ' σε άλλο νόμισμα, ' || to_char(d_from, 'DD/MM/YYYY') || ' - ' || to_char(d_to, 'DD/MM/YYYY')
                       || ' (' || nd || ' ημέρες); τώρα ' || round(sz0 / 1048576) || ' MB, χρειάζονται ~'
                       || round(nq * 2 / 1024) || ' MB ακόμα');
  -- the counters of the numbers of the vouchers of the year (S transfers, R deposits, P withdrawals)
  merge into bk_voucher_no c
  using (select y_ year, column_value grp from table(sys.odcivarchar2list('S', 'R', 'P'))) g
  on (c.year = g.year and c.grp = g.grp)
  when not matched then insert (year, grp, last_no) values (g.year, g.grp, 0);
  commit;
  while qdone < nq and not full_ loop
    mq := least(c_batch, nq - qdone);
    begin
      -- the fours of the batch: q of all of them (its accounts, amounts, day); one in 10 with F in another currency
      execute immediate 'truncate table bk_dummy_q';
      select last_no into vs from bk_voucher_no where year = y_ and grp = 'S' for update;
      select last_no into vr from bk_voucher_no where year = y_ and grp = 'R' for update;
      select last_no into vp from bk_voucher_no where year = y_ and grp = 'P' for update;
      insert into bk_dummy_q (q, d, a, b, f, cur, mid, x, y, z)
      select g.q, g.d, a.id, b.id, f.id, f.currency, r.mid, g.x,
             case when f.id is not null then round(g.x * r.mid, f.decs) end, g.z
      from (select qdone + level q, d_from + mod(qdone + level, nd) d,
                   round(10 + mod((qdone + level) * 7919, 99990) / 10, 2) x,
                   round(20 + mod((qdone + level) * 104729, 49990) / 10, 2) z,
                   mod((qdone + level) * 7919, cnt) ia
            from dual connect by level <= mq) g
      join bk_dummy_acc a on a.n = g.ia + 1
      join bk_dummy_acc b on b.n = mod(g.ia + 1 + mod(g.q, cnt - 1), cnt) + 1
      left join bk_dummy_fxa f on fcnt > 0 and mod(g.q, 10) = 0 and f.n = mod(trunc(g.q / 10), greatest(fcnt, 1)) + 1
      left join bk_dummy_rate r on r.cur = f.currency and r.d = g.d;
      -- (an amount in the other currency of 0: that four in euro only)
      update bk_dummy_q set f = null, cur = null, mid = null, y = null where y <= 0;
      -- the entries (their ids after e0, by q of all of them): t 1 A -> B (or A -> F), 2 back, 3 the deposit, 4 the
      -- withdrawal; their numbers by the four in the batch (q - qdone)
      insert into bk_entry (id, kind, book_date, value_date, descr, channel, branch_code, voucher_no,
                            orig_amount, orig_currency, fx_rate)
      select e0 + (g.q - 1) * 4 + t.t,
             case t.t when 1 then 'TRF' when 2 then 'TRF' when 3 then 'DEP' else 'WDR' end,
             g.d, g.d,
             case when g.f is not null and t.t = 1 then 'Αγορά συναλλάγματος (dummy)'
                  when g.f is not null and t.t = 2 then 'Πώληση συναλλάγματος (dummy)'
                  else case t.t when 1 then 'Μεταφορά (dummy)' when 2 then 'Μεταφορά πίσω (dummy)'
                                when 3 then 'Κατάθεση (dummy)' else 'Ανάληψη (dummy)' end end,
             'BR', br,
             case t.t when 1 then vs + 2 * (g.q - qdone) - 1 when 2 then vs + 2 * (g.q - qdone)
                      when 3 then vr + (g.q - qdone) else vp + (g.q - qdone) end,
             case when g.f is not null and t.t = 1 then g.x when g.f is not null and t.t = 2 then g.y end,
             case when g.f is not null and t.t = 1 then 'EUR' when g.f is not null and t.t = 2 then g.cur end,
             case when g.f is not null and t.t = 1 then round(g.y / g.x, 8)
                  when g.f is not null and t.t = 2 then round(g.x / g.y, 8) end
      from bk_dummy_q g, (select level t from dual connect by level <= 4) t;
      -- their lines: s odd the debit, s even the credit. Two each (A, B the accounts, x the amount of the transfer,
      -- z of the deposit and the withdrawal: the cash in and out); the transfer with F four, as bk_core.transfer:
      --   A -> F   A  x EUR      FX_POS  x EUR      FX_POS  y         F  y
      --   F -> A   F  y          FX_POS  y          FX_POS  x EUR     A  x EUR
      insert into bk_line (entry_id, account_id, gl_code, debit, credit, op, value_date, currency, base_debit,
                           base_credit)
      select e, acc, gl, case mod(s, 2) when 1 then amt else 0 end, case mod(s, 2) when 0 then amt else 0 end, op, d,
             cur, case mod(s, 2) when 1 then bamt else 0 end, case mod(s, 2) when 0 then bamt else 0 end
      from (
        select x.*, case when x.cur = 'EUR' then x.amt else round(x.amt / x.mid, 2) end bamt
        from (
          select e0 + (g.q - 1) * 4 + t.t e, s.s, g.d, g.mid,
                 case when w.fx = 1 then case when (t.t = 1 and s.s = 1) or (t.t = 2 and s.s = 4) then g.a
                                              when (t.t = 1 and s.s = 4) or (t.t = 2 and s.s = 1) then g.f end
                      else case t.t when 1 then decode(s.s, 1, g.a, g.b) when 2 then decode(s.s, 1, g.b, g.a)
                                    when 3 then decode(s.s, 2, g.a) else decode(s.s, 1, g.a) end end acc,
                 case when w.fx = 1 then case when s.s in (2, 3) then 'FX_POS' end
                      when (t.t = 3 and s.s = 1) or (t.t = 4 and s.s = 2) then 'CASH' end gl,
                 case when w.fx = 1 then case when (t.t = 1 and s.s <= 2) or (t.t = 2 and s.s >= 3) then g.x
                                              else g.y end
                      when t.t in (1, 2) then g.x else g.z end amt,
                 case when w.fx = 1 then case when (t.t = 1 and s.s <= 2) or (t.t = 2 and s.s >= 3) then 'EUR'
                                              else g.cur end
                      else 'EUR' end cur,
                 case when w.fx = 1 then decode(s.s, 1, 'TRO', 4, 'TRI')
                      else case t.t when 1 then decode(s.s, 1, 'TRO', 'TRI') when 2 then decode(s.s, 1, 'TRO', 'TRI')
                                    when 3 then decode(s.s, 2, 'DEP') else decode(s.s, 1, 'WDR') end end op
          from bk_dummy_q g
          cross join (select level t from dual connect by level <= 4) t
          cross join (select level s from dual connect by level <= 4) s
          cross apply (select case when g.f is not null and t.t in (1, 2) then 1 else 0 end fx from dual) w
          where s.s <= 2 or w.fx = 1) x);
      select count(*) into n from bk_dummy_q where f is not null;
      update bk_voucher_no set last_no = last_no + case grp when 'S' then 2 * mq else mq end
      where year = y_ and grp in ('S', 'R', 'P');
      commit;
      qdone := qdone + mq;
      nfx := nfx + n;
      dbms_output.put_line('   ' || lpad(4 * qdone, 9) || '  (' || round((dbms_utility.get_time - t0) / 100) || ' s)');
    exception
      when others then
        rollback;
        if sqlcode in (-1653, -1654, -1688, -1691, -1536, -1652, -30036, -1659, -1658) then
          full_ := true;
          dbms_output.put_line('== ΧΩΡΟΣ: ' || sqlerrm || ' -- σταμάτησε στις ' || 4 * qdone
                               || ' (αυτή η παρτίδα αναιρέθηκε, οι προηγούμενες μένουν)');
        else
          raise;
        end if;
    end;
  end loop;
  -- (their ids given here: the identity after them)
  execute immediate 'alter table bk_entry modify id generated by default on null as identity (start with limit value)';
  select nvl(sum(bytes), 0) into sz1 from user_segments;
  dbms_output.put_line('== προστέθηκαν ' || 4 * qdone || ' εγγραφές (' || 2 * nfx || ' σε δύο νομίσματα), +'
                       || round((sz1 - sz0) / 1048576) || ' MB, ' || round((dbms_utility.get_time - t0) / 100) || ' s');
  for c in (select e.id, e.descr, e.orig_amount, e.orig_currency from bk_entry e
            where e.id > e0 and e.orig_currency is not null and rownum <= 3) loop
    dbms_output.put_line('   για το παραστατικό: P_ENTRY=' || c.id || '  ' || c.descr || ' ' || c.orig_amount || ' '
                         || c.orig_currency);
  end loop;
  -- all agrees: the check of the whole database
  select count(*) into n from bk_check;
  dbms_output.put_line('== BK_CHECK: ' || n || case when n = 0 then ' -- όλα συμφωνούν' else ' διαφορές:' end);
  for c in (select what, ref, detail from bk_check where rownum <= 20) loop
    dbms_output.put_line('   ' || c.what || ' ' || c.ref || ': ' || c.detail);
  end loop;
end;
/
drop table if exists bk_dummy_q purge;
drop table if exists bk_dummy_rate purge;
drop table if exists bk_dummy_fxa purge;
drop table if exists bk_dummy_acc purge;
undefine n
