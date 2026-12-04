-- PY_BASE.sql -- what the payroll has from the start: the parameters of 2026 (ΕΦΚΑ, the scale of the tax and its
-- reduction: real, from the sources in PY_PARAM.SOURCE -- to be checked against the law before they are trusted), its
-- items, its 6 types with the formula of each item (py_core.check_type: their order). Only what is missing is added
-- (a second run changes nothing; a formula changed since stays as it is).
--
-- The tax of each type, by its formula (all of it can be changed: py_core.set_formula):
--   1 regular       by the scale: the taxable of the month x 14, its tax of the year, / 14; its gross the salary,
--                   and the increase of its hours of night and of Sundays (PY_TIME: NIGHT_HOURS, SUNDAY_HOURS)
--   3 bonus         BONUS_TAX (25%) of its taxable
--   2, 4, 5, 6      overtime, gifts, leave allowance: the average rate of the scale of the regular salary of the year
-- (the scale of 2026 here for 0 - 3 children; more: that of 3 -- the rows of 4 and more to be added)

insert into py_param (name, year, value, descr, source)
select v.name, 2026, v.value, v.descr, v.source from (values
  ('EFKA_ERG', 0.1337, 'ΕΦΚΑ εργαζομένου (μισθωτοί ιδιωτικού τομέα)', 'e-ΕΦΚΑ, αναπροσαρμογή εισφορών από 1/1/2026 (e-forologia.gr id=237776; katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('EFKA_ERGOD', 0.2179, 'ΕΦΚΑ εργοδότη (μισθωτοί ιδιωτικού τομέα)', 'e-ΕΦΚΑ, αναπροσαρμογή εισφορών από 1/1/2026 (e-forologia.gr id=237776; katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('EFKA_CEIL', 7761.94, 'Ανώτατο όριο ασφαλιστέων αποδοχών μηνός (πλαφόν)', 'e-ΕΦΚΑ, αναπροσαρμογή εισφορών από 1/1/2026 (e-forologia.gr id=237776; katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('BONUS_TAX', 0.25, 'Φόρος bonus (σταθερός)', 'απόφαση της μισθοδοσίας'),
  ('DORA_PROS', 0.04166, 'Προσαύξηση δώρων Χριστουγέννων και Πάσχα (1/24)', 'απόφαση της μισθοδοσίας'),
  ('OVT_RATE', 1.2, 'Υπερωρία: το ωρομίσθιο επί', 'απόφαση της μισθοδοσίας'),
  ('PAYS_YEAR', 14, 'Αναγωγή σε ετήσιο (μισθοί του έτους)', 'απόφαση της μισθοδοσίας'),
  ('FMY_RED_FROM', 12000, 'Μείωση φόρου: μειώνεται πάνω από αυτό το ετήσιο ποσό', 'ΚΦΕ άρθρα 15, 16 όπως ισχύουν από 2026 (ν. 5246/2025; taxrevenue.gr, katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('FMY_RED_PCT', 0.02, 'Μείωση φόρου: 20 € ανά 1.000 € πάνω από FMY_RED_FROM', 'ΚΦΕ άρθρα 15, 16 όπως ισχύουν από 2026 (ν. 5246/2025; taxrevenue.gr, katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('FMY_RED_EXTRA', 220, 'Μείωση φόρου: για κάθε παιδί πάνω από τα 5', 'ΚΦΕ άρθρα 15, 16 όπως ισχύουν από 2026 (ν. 5246/2025; taxrevenue.gr, katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('NIGHT_FROM', 22, 'Νυχτερινή εργασία: από την ώρα', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('NIGHT_TO', 6, 'Νυχτερινή εργασία: έως την ώρα (της επόμενης ημέρας)', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('NIGHT_PCT', 0.25, 'Προσαύξηση νυχτερινής εργασίας', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('SUNDAY_PCT', 0.75, 'Προσαύξηση εργασίας Κυριακής', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί')
) v (name, value, descr, source)
where not exists (select 1 from py_param p where p.name = v.name and p.year = 2026);
-- (the night and the Sundays of 2026: after the first run of this file, added then)

insert into py_tax_scale (year, children, band_from, rate)
select 2026, v.children, v.band_from, v.rate from (values
  (0, 0, 0.09),
  (0, 10000, 0.2),
  (0, 20000, 0.26),
  (0, 30000, 0.34),
  (0, 40000, 0.39),
  (0, 60000, 0.44),
  (1, 0, 0.09),
  (1, 10000, 0.18),
  (1, 20000, 0.24),
  (1, 30000, 0.34),
  (1, 40000, 0.39),
  (1, 60000, 0.44),
  (2, 0, 0.09),
  (2, 10000, 0.16),
  (2, 20000, 0.22),
  (2, 30000, 0.34),
  (2, 40000, 0.39),
  (2, 60000, 0.44),
  (3, 0, 0.09),
  (3, 10000, 0.09),
  (3, 20000, 0.2),
  (3, 30000, 0.34),
  (3, 40000, 0.39),
  (3, 60000, 0.44)
) v (children, band_from, rate)
where not exists (select 1 from py_tax_scale s where s.year = 2026);

insert into py_tax_reduction (year, children, amount)
select 2026, v.children, v.amount from (values
  (0, 777),
  (1, 900),
  (2, 1120),
  (3, 1340),
  (4, 1580),
  (5, 1780)
) v (children, amount)
where not exists (select 1 from py_tax_reduction r where r.year = 2026);

insert into py_item (code, descr, kind)
select v.code, v.descr, v.kind from (values
  (100, 'Μισθός', 'E'),
  (110, 'Υπερωρίες', 'E'),
  (120, 'Νυχτερινή προσαύξηση', 'E'),
  (125, 'Προσαύξηση Κυριακών', 'E'),
  (130, 'Bonus', 'E'),
  (140, 'Δώρο Χριστουγέννων', 'E'),
  (150, 'Δώρο Πάσχα', 'E'),
  (160, 'Επίδομα αδείας', 'E'),
  (200, 'Ακαθάριστες αποδοχές', 'I'),
  (310, 'ΕΦΚΑ εργαζομένου', 'D'),
  (320, 'ΕΦΚΑ εργοδότη', 'C'),
  (350, 'Φορολογητέο', 'I'),
  (400, 'ΦΜΥ', 'D'),
  (900, 'Καθαρά', 'I'),
  (910, 'Κόστος εργοδότη', 'I')
) v (code, descr, kind)
where not exists (select 1 from py_item i where i.code = v.code);

insert into py_type (code, descr)
select v.code, v.descr from (values
  (1, 'Τακτική'),
  (2, 'Υπερωρίες'),
  (3, 'Bonus'),
  (4, 'Δώρο Χριστουγέννων'),
  (5, 'Δώρο Πάσχα'),
  (6, 'Επίδομα αδείας')
) v (code, descr)
where not exists (select 1 from py_type t where t.code = v.code);

insert into py_type_item (type_code, item_code, formula)
select v.t, v.i, v.f from (values
  (1, 100, q'[SALARY]'),
  (1, 120, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * NIGHT_HOURS * P('NIGHT_PCT'), 2)]'),
  (1, 125, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * SUNDAY_HOURS * P('SUNDAY_PCT'), 2)]'),
  (1, 200, q'[[100] + [120] + [125]]'),
  (1, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (1, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (1, 350, q'[[200] - [310]]'),
  (1, 400, q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (1, 900, q'[[200] - [310] - [400]]'),
  (1, 910, q'[[200] + [320]]'),
  (2, 110, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * P('OVT_RATE') * IN('HOURS'), 2)]'),
  (2, 200, q'[[110]]'),
  (2, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (2, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (2, 350, q'[[200] - [310]]'),
  (2, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (2, 900, q'[[200] - [310] - [400]]'),
  (2, 910, q'[[200] + [320]]'),
  (3, 130, q'[IN('AMOUNT')]'),
  (3, 200, q'[[130]]'),
  (3, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (3, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (3, 350, q'[[200] - [310]]'),
  (3, 400, q'[ROUND([350] * P('BONUS_TAX'), 2)]'),
  (3, 900, q'[[200] - [310] - [400]]'),
  (3, 910, q'[[200] + [320]]'),
  (4, 140, q'[ROUND(SALARY * IN('RATIO', 1) * (1 + P('DORA_PROS')), 2)]'),
  (4, 200, q'[[140]]'),
  (4, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (4, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (4, 350, q'[[200] - [310]]'),
  (4, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (4, 900, q'[[200] - [310] - [400]]'),
  (4, 910, q'[[200] + [320]]'),
  (5, 150, q'[ROUND(SALARY / 2 * IN('RATIO', 1) * (1 + P('DORA_PROS')), 2)]'),
  (5, 200, q'[[150]]'),
  (5, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (5, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (5, 350, q'[[200] - [310]]'),
  (5, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (5, 900, q'[[200] - [310] - [400]]'),
  (5, 910, q'[[200] + [320]]'),
  (6, 160, q'[ROUND(SALARY / 2 * IN('RATIO', 1), 2)]'),
  (6, 200, q'[[160]]'),
  (6, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (6, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (6, 350, q'[[200] - [310]]'),
  (6, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (6, 900, q'[[200] - [310] - [400]]'),
  (6, 910, q'[[200] + [320]]')
) v (t, i, f)
where not exists (select 1 from py_type_item x where x.type_code = v.t and x.item_code = v.i);

-- (the regular of before: its gross the salary alone -- now with the night and the Sundays, of PY_TIME)
update py_type_item set formula = '[100] + [120] + [125]' where type_code = 1 and item_code = 200 and formula = '[100]';
-- each type checked: its formulas, their order
begin
  for t in (select code from py_type order by code) loop
    py_core.check_type(t.code);
  end loop;
end;
/
commit;
