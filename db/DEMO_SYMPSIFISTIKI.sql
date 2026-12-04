-- DEMO_SYMPSIFISTIKI.sql -- a ΣΥΜΨΗΦΙΣΤΙΚΗ ΕΓΓΡΑΦΗ of 100 lines for the voucher (BK_VOUCHER): one entry (TRF),
-- 50 debits of accounts and 50 credits of accounts, the sum of the debits equal to the sum of the credits. Of the
-- lab only: written straight into the tables (as BK_BENCH), the balances of the accounts with it; the accounts:
-- the open current and savings ones in euro (never a loan, a card, a term deposit: a credit to a loan outside its
-- schedule, BK_CHECK «LOAN owed .., principal ..» and the day not closed -- FIX_SYMPSIFISTIKI.sql for those before),
-- the debits from those with the most money. At the end its number and its URL.
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @DEMO_SYMPSIFISTIKI.sql
--
-- (without NLS_LANG the Greek of its description went in broken -- 9421: ORA-12713 in Report Builder; the script
-- stops now unless the client is AL32UTF8)
set serveroutput on
set feedback off
set define off
declare
  type t_ids is table of number;
  dr t_ids;
  cr t_ids;
  e number;
  d date := bk_core.open_day;
  amt number;
  tot number := 0;
  rest number;
  dsum number;
  csum number;
  url varchar2(400);
  acc number;            -- (an element of a collection: first in a variable -- in SQL, PLS-00425 in 23ai)
begin
  if sys_context('userenv', 'language') not like '%.AL32UTF8' then
    raise_application_error(-20001, 'Χωρίς NLS_LANG: NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus ... (client: '
                            || sys_context('userenv', 'language') || ')');
  end if;
  select id bulk collect into dr from (
    select id from bk_account where status = 'O' and currency = 'EUR'
      and product_id in (select id from bk_product where kind in ('CUR', 'SAV')) order by balance desc, id)
  where rownum <= 50;
  select id bulk collect into cr from (
    select id from bk_account where status = 'O' and currency = 'EUR'
      and product_id in (select id from bk_product where kind in ('CUR', 'SAV')) order by balance, id)
  where rownum <= 50;
  if dr.count = 0 then
    raise_application_error(-20001, 'Κανένας ανοιχτός λογαριασμός σε ευρώ');
  end if;
  insert into bk_entry (kind, book_date, value_date, descr, channel, branch_code)
  values ('TRF', d, d, 'Συμψηφιστική εγγραφή 100 γραμμών (lab)', 'BR', bk_core.session_branch)
  returning id into e;
  -- 50 debits: amounts of every size (10,00 .. 9.999,99); fewer accounts: the same ones again
  for i in 1 .. 50 loop
    amt := round(10 + mod(i * 7919, 9990) + mod(i * 37, 100) / 100, 2);
    acc := dr(mod(i - 1, dr.count) + 1);
    insert into bk_line (entry_id, account_id, gl_code, debit, credit, op, value_date, currency, base_debit, base_credit)
    values (e, acc, null, amt, 0, 'TRO', d, 'EUR', amt, 0);
    update bk_account set balance = balance - amt where id = acc;
    tot := tot + amt;
  end loop;
  -- 50 credits: the total in 50, the last one the rest (to the cent)
  rest := tot;
  for i in 1 .. 50 loop
    amt := case when i < 50 then round(tot / 50 + mod(i * 131, 200) - 100, 2) else rest end;
    rest := rest - amt;
    acc := cr(mod(i - 1, cr.count) + 1);
    insert into bk_line (entry_id, account_id, gl_code, debit, credit, op, value_date, currency, base_debit, base_credit)
    values (e, acc, null, 0, amt, 'TRI', d, 'EUR', 0, amt);
    update bk_account set balance = balance + amt where id = acc;
  end loop;
  select sum(debit), sum(credit) into dsum, csum from bk_line where entry_id = e;
  if dsum <> csum then
    raise_application_error(-20001, 'Χρέωση ' || dsum || ' <> πίστωση ' || csum);
  end if;
  commit;
  dbms_output.put_line('== η συμψηφιστική: ' || e || ', 100 γραμμές, χρέωση = πίστωση = '
                       || to_char(dsum, 'FM999G999G990D00'));
  select max(value) into url from bk_setting where name = 'REPORTS_URL';
  dbms_output.put_line('   ' || nvl(url, 'http://forms1.home.lan:9012/reports/rwservlet?bank')
                       || '&report=BK_VOUCHER.rdf&desformat=PDF&P_ENTRY=' || e);
end;
/
