-- FIX_SYMPSIFISTIKI.sql -- the ΣΥΜΨΗΦΙΣΤΙΚΕΣ ΕΓΓΡΑΦΕΣ of 100 lines of DEMO_SYMPSIFISTIKI.sql before it chose only
-- current and savings accounts: their lines on a loan, a card or a term deposit (the credits on the most negative
-- balances: the loans) moved to current and savings accounts in euro, the balances of both with them. The entries
-- stay as they were (100 lines, the same amounts, debits = credits): only the accounts of those lines change. Of the
-- lab only, as the demo: written straight into the tables. Then BK_CHECK has no «LOAN owed .., principal ..» of them
-- and the day closes. Run it again: nothing more to do.
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @FIX_SYMPSIFISTIKI.sql
set serveroutput on
set feedback off
set define off
declare
  type t_ids is table of number;
  dr t_ids;
  cr t_ids;
  i_dr pls_integer := 0;
  i_cr pls_integer := 0;
  acc number;
  n number := 0;
  left_ number;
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
    raise_application_error(-20001, 'Κανένας ανοιχτός τρεχούμενος ή ταμιευτηρίου σε ευρώ');
  end if;
  for l in (select l.id, l.account_id, l.debit, l.credit
            from bk_line l join bk_entry e on e.id = l.entry_id join bk_account a on a.id = l.account_id
            join bk_product p on p.id = a.product_id
            -- (by the ASCII of its description: 9421 went in with its Greek broken, its «100» and «(lab)» as they were)
            where e.kind = 'TRF' and e.descr like '% 100 %(lab)'
              and p.kind not in ('CUR', 'SAV')
            order by l.id
            for update of l.account_id) loop
    if l.debit > 0 then
      i_dr := mod(i_dr, dr.count) + 1;
      acc := dr(i_dr);
    else
      i_cr := mod(i_cr, cr.count) + 1;
      acc := cr(i_cr);
    end if;
    update bk_account set balance = balance - (l.credit - l.debit) where id = l.account_id;
    update bk_account set balance = balance + (l.credit - l.debit) where id = acc;
    update bk_line set account_id = acc where id = l.id;
    n := n + 1;
  end loop;
  commit;
  select count(*) into left_ from bk_check where what in ('LOAN', 'BALANCE', 'ENTRY');
  dbms_output.put_line('== γραμμές που άλλαξαν λογαριασμό: ' || n || ', BK_CHECK (LOAN, BALANCE, ENTRY) τώρα: '
                       || left_);
  for c in (select what, ref, detail from bk_check where rownum <= 10) loop
    dbms_output.put_line('   ' || c.what || ' ' || c.ref || ': ' || c.detail);
  end loop;
end;
/
