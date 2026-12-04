-- DEMO_DUMMY_DROP.sql -- takes away again the dummy entries of DEMO_DUMMY.sql (those with «(dummy)» in their
-- description), with their lines and their texts of the AI, in batches of 100000 (each one committed whole). They
-- cancel each other in fours on the same day: whatever was taken away, the balances, the interest and BK_CHECK as
-- before. (Their numbers of voucher are not given again: the counters stay where they are.)
--
--   NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus /@BK_DB @DEMO_DUMMY_DROP.sql
set serveroutput on size unlimited
set feedback off
declare
  type t_ids is table of number;
  ids  t_ids;
  done number := 0;
  n    number;
  cursor c is select id from bk_entry where descr like '%(dummy)' and channel = 'BR';
begin
  open c;
  loop
    fetch c bulk collect into ids limit 100000;
    exit when ids.count = 0;
    execute immediate 'select count(*) from user_tables where table_name = ''BK_AI_ENTRY_TEXT''' into n;
    if n > 0 then
      forall i in 1 .. ids.count
        execute immediate 'delete from bk_ai_entry_text where entry_id = :1' using ids(i);
    end if;
    forall i in 1 .. ids.count delete from bk_line where entry_id = ids(i);
    forall i in 1 .. ids.count delete from bk_entry where id = ids(i);
    done := done + ids.count;
    dbms_output.put_line('   ' || lpad(done, 9));
  end loop;
  close c;
  commit;
  dbms_output.put_line('== αφαιρέθηκαν ' || done || ' dummy εγγραφές');
  select count(*) into n from bk_check;
  dbms_output.put_line('== BK_CHECK: ' || n || case when n = 0 then ' -- όλα συμφωνούν' else ' διαφορές' end);
end;
/
