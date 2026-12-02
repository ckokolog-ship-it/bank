-- SPELL_COMPARE.sql -- ο «διαγωνισμός»: η fn_spell_number (του Χρήστου, FN_SPELL_NUMBER.sql) και η
-- bk_report.amount_words στα ίδια ποσά. Και οι δύο φέρνονται σε κοινή μορφή (κεφαλαία, χωρίς τόνους, ένα κενό
-- ανάμεσα στις λέξεις): η μία γράφει «ΧΙΛΙΑ ... Ευρώ», η άλλη «Χίλια ... ευρώ». Βγάζει όσα διαφέρουν (τα πρώτα
-- 40), όσα έβγαλαν λάθος, και πόσα συμφώνησαν.
--
--   sqlplus bank@localhost:1521/FREEPDB1 @SPELL_COMPARE.sql
set serveroutput on size unlimited
set linesize 250
declare
  type t_n is table of number;
  ns t_n := t_n();
  same pls_integer := 0;
  differ pls_integer := 0;
  errs pls_integer := 0;
  his varchar2(1000);
  mine varchar2(1000);

  function norm(p varchar2) return varchar2 is
  begin
    return trim(regexp_replace(upper(translate(p, 'άέήίόύώϊϋΐΰΆΈΉΊΌΎΏ', 'αεηιουωιυιυΑΕΗΙΟΥΩ')), ' +', ' '));
  end;

  procedure add_(p number) is
  begin
    ns.extend;
    ns(ns.count) := p;
  end;
begin
  for i in 0 .. 2000 loop add_(i); end loop;                         -- όλα ως τις δύο χιλιάδες
  for i in 1 .. 1000 loop add_(i * 997); end loop;                   -- ως το ένα εκατομμύριο, «ανάκατα»
  for i in 1 .. 1000 loop add_(round(i * 12345.67, 2)); end loop;    -- με λεπτά
  for i in 0 .. 99 loop add_(1 + i / 100); end loop;                 -- όλα τα λεπτά
  for i in 1 .. 12 loop                                              -- οι μεγάλοι: 10, 100, ... και 2..01
    add_(power(10, i));
    add_(2 * power(10, i) + 1);
    add_(power(10, i) - 1);
  end loop;
  for i in 1 .. 200 loop add_(round(dbms_random.value(0, 1e12), 2)); end loop;

  for i in 1 .. ns.count loop
    begin
      his := fn_spell_number(ns(i));
      mine := bk_report.amount_words(ns(i));
      if norm(his) = norm(mine) then
        same := same + 1;
      else
        differ := differ + 1;
        if differ <= 40 then
          dbms_output.put_line(to_char(ns(i), 'FM999G999G999G990D00'));
          dbms_output.put_line('  του Χρήστου: ' || his);
          dbms_output.put_line('  του Claude:  ' || mine);
        end if;
      end if;
    exception
      when others then
        errs := errs + 1;
        if errs <= 10 then
          dbms_output.put_line(to_char(ns(i), 'FM999G999G999G990D00') || '  ΛΑΘΟΣ: ' || sqlerrm);
        end if;
    end;
  end loop;
  dbms_output.put_line('== ' || ns.count || ' ποσά: ' || same || ' ίδια, ' || differ || ' διαφορετικά, '
                       || errs || ' με λάθος');
end;
/
