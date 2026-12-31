-- PY_BASE.sql -- what the payroll has from the start: the parameters of 2026 (ΕΦΚΑ, the scale of the tax and its
-- reduction: real, from the sources in PY_PARAM.SOURCE -- to be checked against the law before they are trusted), its
-- items, its 6 types with the formula of each item (py_core.check_type: their order). Only what is missing is added
-- (a second run changes nothing; a formula changed since stays as it is).
--
-- The tax of each type, by its formula (all of it can be changed: py_core.set_formula):
--   1 regular       by the scale: the taxable of the month x 14, its tax of the year, / 14; its gross the salary,
--                   the increase of its hours of night and of Sundays (PY_TIME: NIGHT_HOURS, SUNDAY_HOURS) and its
--                   overtime paid with it (inputs HOURS_UE, HOURS: on the scale with the salary)
--   2 overtime      paid apart: SEP_TAX (20%) of its taxable (its amount less its ΕΦΚΑ)
--   3 bonus         BONUS_TAX (25%) of its taxable
--   10 extra        έκτακτες παροχές (135): by the scale on the income of the year -- its taxable on the regular one
--                   of the year (the taxable of the salary x PAYS_YEAR), the tax of both less that of the regular
--                   alone (as the payslips of the payroll offices)
--   4, 5, 6         gifts, leave allowance: as a salary of their month -- their taxable x PAYS_YEAR, its tax of the
--                   year, / PAYS_YEAR (as the payslips of the payroll offices: the Christmas gift 3.645,81 of a
--                   salary of 3.500, ΕΦΚΑ 487,44, tax 743,71)
--   8               leave not taken: on the income of the year as the regular one (its taxable x PAYS_YEAR, 14:
--                   the gifts in it) -- its average rate (FMY_AVG) on their taxable
-- Each amount to the cent by the rounding of its item (PY_ITEM.ROUNDING, py_core.set_rounding): T cut, the default
-- (as the payroll offices: 691,9264 -> 691,92), R rounded; also each ROUND of its formulas
-- The overtime: the hourly wage (salary / 25 x 6 / hours of the week); υπερεργασία (HOURS_UE) + UE_PCT (20%),
-- overtime (HOURS) + OVT_PCT (40%) up to OVT_LIMIT (150) hours of the year, + OVT_PCT2 (60%) over it
-- (OVT_HOURS_YEAR: those before). ΕΦΚΑ on 210, the insured earnings: of a full time employee (HOURS_WEEK >=
-- FULL_TIME_HOURS) less the increases (of the overtime 115, of the night, of the Sundays) -- exempt
-- The annual leave (type 1, LEAVE_D the days of leave taken in the month: paid as days of work): the days of the
-- year (610: LEAVE_DAYS by SERVICE_CY, x CY_MONTHS / 12 in its first two calendar years; LEAVE_SEN, LEAVE_TOTAL by
-- its years of service), those taken (IN_Y), what is left -- what the payslip shows, no amount; what was left of
-- the year before (LAST_Y(615): 612) taken first up to 31/3 (the leave taken in the months 1 - 3: 613), its rest
-- (614) lost after it; the days of the year left (615), all the days (616)
-- The leave allowance (type 6): the pay of the days of leave of the year (610, as in type 1; of 6 a week: x 6 /
-- C('DAYS_WEEK', 5), the day 1/25 of the salary) up to LEAVE_ALW_MAX (half) of the salary, x RATIO (1)
-- The leave not taken, when the employee leaves (type 8, input LEAVE_END 1 -- nothing for the rest): its days of
-- the year pro rata (620: the most of the scales of the leave x CY_MONTHS / 12, to the end of its contract) less
-- those taken (IN_Y('LEAVE_D')), + LEAVE_CARRY (days of the year before still owed) -- 621; their pay (630: 1/25 of
-- the salary a day, x 6 / C('DAYS_WEEK', 5)) and the leave allowance of them (631, as type 6, less LEAVE_ALW_PAID
-- paid already); ΕΦΚΑ and the tax as the gifts (added to the income of the year)
-- The back pay (type 9): the difference of a month (RETRO_DIFF, or the salary now less the one paid then,
-- RETRO_OLD) x its months (RETRO_MONTHS, + RETRO_GIFTS: the salaries of the gifts and the leave allowance of them,
-- e.g. 0.5 for a half year); ΕΦΚΑ as the regular; its tax RETRO_TAX (20%) withheld -- its final tax in the year
-- it is of (a tax return of that year), not here. Less than before (back deductions): all of it below 0, its net
-- too -- not paid; kept from the regular runs after it (type 1, 260: OWED_BACK up to its net, the rest the next
-- month), the net of the regular less it
-- The maternity (type 1, MAT_D the days of 30 of its leave in the month, UNPAID_D days without pay -- the special
-- leave of 9 months, paid by the ΔΥΠΑ): the days taken away (190, 189); the employer pays the days of MAT_LIMIT by
-- SERVICE_DAYS less those of the 12 months before (IN_12M: 191) less the allowance of the e-ΕΦΚΑ for them (192:
-- MAT_EFKA_PCT of the daily wage between MAT_EFKA_MIN and MAX, + MAT_EFKA_MEMBER each protected member (the
-- children and C('MAT_MEMBERS') more), up to MAT_EFKA_MEMBER_MAX; none with C('MAT_EFKA') 0) -- 195; 197 what the ΔΥΠΑ pays
-- (an estimate: the salary of the days less the employer, less the e-ΕΦΚΑ of all the days)
-- The severance pay (type 7, inputs SEV 1: without notice, SEV_NOTICE 1: with a written notice, its part
-- SEV_NOTICE_PCT; nothing for the rest of the employees of the run): the regular gross of the month (the salary,
-- SEV_EXTRA its other regular earnings) x 14/12 (PAYS_YEAR / 12), x the salaries of SEV_MONTHS by SERVICE_YEARS;
-- the extra of a service of 17+ years on 12/11/2012 (SEV_OLD_MONTHS x the salary then, SEV_OLD_SALARY, up to
-- SEV_OLD_CAP); no ΕΦΚΑ; its tax by SEV_TAX
-- The sickness (type 1, inputs SICK_D3 the days 1-3 of an illness, SICK_D the days 4-15, SICK_D16 those from the
-- 16th): their days of 1/25 of the salary taken away (180); the employer pays SICK_WAIT_PCT (half) of the days 1-3
-- and of the rest the difference to the e-ΕΦΚΑ allowance (SICK_EFKA_DAY1, 2: 187; none when the contract says
-- C('SICK_EFKA') 0), up to the days of SICK_LIMIT of the working year less those taken (IN_WY: 181) -- 185
-- (the scale of 2026 here for 0 - 3 children; more: that of 3 -- the rows of 4 and more to be added)

insert into py_param (name, year, value, descr, source)
select v.name, 2026, v.value, v.descr, v.source from (values
  ('EFKA_ERG', 0.1337, 'ΕΦΚΑ εργαζομένου (μισθωτοί ιδιωτικού τομέα)', 'e-ΕΦΚΑ, αναπροσαρμογή εισφορών από 1/1/2026 (e-forologia.gr id=237776; katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('EFKA_ERGOD', 0.2179, 'ΕΦΚΑ εργοδότη (μισθωτοί ιδιωτικού τομέα)', 'e-ΕΦΚΑ, αναπροσαρμογή εισφορών από 1/1/2026 (e-forologia.gr id=237776; katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('EFKA_CEIL', 7761.94, 'Ανώτατο όριο ασφαλιστέων αποδοχών μηνός (πλαφόν)', 'e-ΕΦΚΑ, αναπροσαρμογή εισφορών από 1/1/2026 (e-forologia.gr id=237776; katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('BONUS_TAX', 0.25, 'Φόρος bonus (σταθερός)', 'απόφαση της μισθοδοσίας'),
  ('DORA_PROS', 0.04166, 'Προσαύξηση δώρων Χριστουγέννων και Πάσχα (1/24)', 'απόφαση της μισθοδοσίας'),
  ('UE_PCT', 0.2, 'Προσαύξηση υπερεργασίας', 'εργατική νομοθεσία (υπερεργασία +20%; kepea.gr) -- να επιβεβαιωθεί'),
  ('OVT_PCT', 0.4, 'Προσαύξηση νόμιμης υπερωρίας έως OVT_LIMIT ώρες του έτους', 'εργατική νομοθεσία (υπερωρία +40% έως 150 ώρες/έτος, +60% πάνω; kepea.gr) -- να επιβεβαιωθεί'),
  ('OVT_PCT2', 0.6, 'Προσαύξηση νόμιμης υπερωρίας πάνω από OVT_LIMIT ώρες του έτους', 'εργατική νομοθεσία (υπερωρία +40% έως 150 ώρες/έτος, +60% πάνω; kepea.gr) -- να επιβεβαιωθεί'),
  ('OVT_LIMIT', 150, 'Υπερωρίες: ώρες του έτους με OVT_PCT', 'εργατική νομοθεσία (υπερωρία +40% έως 150 ώρες/έτος, +60% πάνω; kepea.gr) -- να επιβεβαιωθεί'),
  ('FULL_TIME_HOURS', 40, 'Πλήρης απασχόληση: ώρες εβδομάδας τουλάχιστον (χωρίς ΕΦΚΑ στις προσαυξήσεις)', 'απαλλαγή εισφορών στις προσαυξήσεις υπερεργασίας, υπερωρίας, νυχτερινών, Κυριακών για πλήρη απασχόληση (taxheaven.gr 70013, 72323) -- να επιβεβαιωθεί'),
  ('SEP_TAX', 0.2, 'Φόρος υπερωριών που καταβάλλονται χωριστά (στο καθαρό μετά τον ΕΦΚΑ)', 'παρακράτηση 20% σε αυτοτελή καταβολή πρόσθετων αμοιβών -- να επιβεβαιωθεί'),
  ('REG_MONTHS', 12, 'Δώρα, επίδομα αδείας: πάνω στο φορολογητέο αυτών των μηνών του έτους', 'απόφαση της μισθοδοσίας'),
  ('PAYS_YEAR', 14, 'Αναγωγή σε ετήσιο (μισθοί του έτους)', 'απόφαση της μισθοδοσίας'),
  ('FMY_RED_FROM', 12000, 'Μείωση φόρου: μειώνεται πάνω από αυτό το ετήσιο ποσό', 'ΚΦΕ άρθρα 15, 16 όπως ισχύουν από 2026 (ν. 5246/2025; taxrevenue.gr, katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('FMY_RED_PCT', 0.02, 'Μείωση φόρου: 20 € ανά 1.000 € πάνω από FMY_RED_FROM', 'ΚΦΕ άρθρα 15, 16 όπως ισχύουν από 2026 (ν. 5246/2025; taxrevenue.gr, katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('FMY_RED_EXTRA', 220, 'Μείωση φόρου: για κάθε παιδί πάνω από τα 5', 'ΚΦΕ άρθρα 15, 16 όπως ισχύουν από 2026 (ν. 5246/2025; taxrevenue.gr, katharosmisthos.gr) -- να επιβεβαιωθεί'),
  ('NIGHT_FROM', 22, 'Νυχτερινή εργασία: από την ώρα', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('NIGHT_TO', 6, 'Νυχτερινή εργασία: έως την ώρα (της επόμενης ημέρας)', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('NIGHT_PCT', 0.25, 'Προσαύξηση νυχτερινής εργασίας', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('SUNDAY_PCT', 0.75, 'Προσαύξηση εργασίας Κυριακής', 'εργατική νομοθεσία (νυχτερινή εργασία 22:00-06:00 +25%, Κυριακή +75%) -- να επιβεβαιωθεί'),
  ('SICK_WAIT_PCT', 0.5, 'Ασθένεια, 1η-3η ημέρα (αναμονή): ποσοστό του ημερομισθίου που πληρώνει ο εργοδότης', 'ν. 4558/1930, ΑΚ 657-658, e-ΕΦΚΑ εγκύκλιος 1/2026 (hli.gov.gr, kepea.gr, taxheaven.gr 51852) -- να επιβεβαιωθεί'),
  ('SICK_EFKA_DAY1', 18.61, 'Ασθένεια: επίδομα e-ΕΦΚΑ ημέρας, 4η-15η ημέρα (ανώτατο)', 'ν. 4558/1930, ΑΚ 657-658, e-ΕΦΚΑ εγκύκλιος 1/2026 (hli.gov.gr, kepea.gr, taxheaven.gr 51852) -- να επιβεβαιωθεί'),
  ('SEV_NOTICE_PCT', 0.5, 'Αποζημίωση απόλυσης με έγγραφη προειδοποίηση: ποσοστό της κλίμακας', 'ν. 2112/1920, ν. 3198/1955, ν. 4093/2012, ν. 4808/2021 (gov.gr: πώς υπολογίζεται η αποζημίωση απόλυσης) -- να επιβεβαιωθεί'),
  ('SEV_OLD_CAP', 2000, 'Αποζημίωση απόλυσης: πλαφόν αποδοχών της πρόσθετης (προϋπηρεσία 17+ ετών στις 12/11/2012)', 'ν. 2112/1920, ν. 3198/1955, ν. 4093/2012, ν. 4808/2021 (gov.gr: πώς υπολογίζεται η αποζημίωση απόλυσης) -- να επιβεβαιωθεί'),
  ('MAT_EFKA_PCT', 0.5, 'Μητρότητα: επίδομα e-ΕΦΚΑ, ποσοστό του ημερομισθίου (1/25)', 'ν. 4808/2021, e-ΕΦΚΑ επίδομα κυοφορίας-λοχείας 2026 (50% τεκμαρτού ημερομισθίου, +10% ανά προστατευόμενο μέλος έως 40%) -- να επιβεβαιωθεί'),
  ('MAT_EFKA_MIN', 12.87, 'Μητρότητα: επίδομα e-ΕΦΚΑ ημέρας, κατώτατο', 'ν. 4808/2021, e-ΕΦΚΑ επίδομα κυοφορίας-λοχείας 2026 (50% τεκμαρτού ημερομισθίου, +10% ανά προστατευόμενο μέλος έως 40%) -- να επιβεβαιωθεί'),
  ('MAT_EFKA_MAX', 55.25, 'Μητρότητα: επίδομα e-ΕΦΚΑ ημέρας, ανώτατο (χωρίς προσαυξήσεις)', 'ν. 4808/2021, e-ΕΦΚΑ επίδομα κυοφορίας-λοχείας 2026 (50% τεκμαρτού ημερομισθίου, +10% ανά προστατευόμενο μέλος έως 40%) -- να επιβεβαιωθεί'),
  ('MAT_EFKA_MEMBER', 0.1, 'Μητρότητα: προσαύξηση επιδόματος ανά προστατευόμενο μέλος', 'ν. 4808/2021, e-ΕΦΚΑ επίδομα κυοφορίας-λοχείας 2026 (50% τεκμαρτού ημερομισθίου, +10% ανά προστατευόμενο μέλος έως 40%) -- να επιβεβαιωθεί'),
  ('MAT_EFKA_MEMBER_MAX', 0.4, 'Μητρότητα: ανώτατη προσαύξηση για προστατευόμενα μέλη', 'ν. 4808/2021, e-ΕΦΚΑ επίδομα κυοφορίας-λοχείας 2026 (50% τεκμαρτού ημερομισθίου, +10% ανά προστατευόμενο μέλος έως 40%) -- να επιβεβαιωθεί'),
  ('LEAVE_ALW_MAX', 0.5, 'Επίδομα αδείας: ανώτατο, μέρος του μισθού (μισός μισθός)', 'ν. 4504/1966, ΑΝ 539/1945 (επίδομα αδείας ίσο με τις αποδοχές αδείας, έως μισό μισθό; kepea.gr) -- να επιβεβαιωθεί'),
  ('YOUTH_TO', 20000, 'Νέοι: τα κλιμάκια του φόρου κάτω από αυτό το ετήσιο ποσό με μειωμένο συντελεστή', 'ΚΦΕ άρθρο 15 όπως ισχύει από 2026 (ν. 5246/2025: έως 25 ετών 0%, 26-30 ετών 9% έως 20.000) -- να επιβεβαιωθεί'),
  ('YOUTH1_AGE', 25, 'Νέοι: έως αυτή την ηλικία YOUTH1_RATE', 'ν. 5246/2025 -- να επιβεβαιωθεί'),
  ('YOUTH1_RATE', 0, 'Νέοι έως YOUTH1_AGE: συντελεστής έως YOUTH_TO', 'ν. 5246/2025 -- να επιβεβαιωθεί'),
  ('YOUTH2_AGE', 30, 'Νέοι: έως αυτή την ηλικία YOUTH2_RATE', 'ν. 5246/2025 -- να επιβεβαιωθεί'),
  ('YOUTH2_RATE', 0.09, 'Νέοι έως YOUTH2_AGE: συντελεστής έως YOUTH_TO', 'ν. 5246/2025 -- να επιβεβαιωθεί'),
  ('RETRO_TAX', 0.2, 'Αναδρομικά: συντελεστής παρακράτησης φόρου (ο οριστικός με τροποποιητική δήλωση του έτους τους)', 'ν. 4172/2013 άρθρο 60 (παρακράτηση 20% στα αναδρομικά) -- να επιβεβαιωθεί'),
  ('SICK_EFKA_DAY2', 34.20, 'Ασθένεια: επίδομα e-ΕΦΚΑ ημέρας, από τη 16η ημέρα (ανώτατο)', 'ν. 4558/1930, ΑΚ 657-658, e-ΕΦΚΑ εγκύκλιος 1/2026 (hli.gov.gr, kepea.gr, taxheaven.gr 51852) -- να επιβεβαιωθεί')
) v (name, value, descr, source)
where not exists (select 1 from py_param p where p.name = v.name and p.year = 2026);
-- (the night and the Sundays of 2026, the sickness: after the first run of this file, added then)

-- the sickness: the days the employer pays in a working year by the days of service (BAND on SERVICE_DAYS): up to
-- 10 days none, the first year half a month (12.5 days of 1/25), then a month (25) -- rows to be added for more
insert into py_scale (model_code, name, year, key1, band_from, rate, descr)
select 1, 'SICK_LIMIT', 2026, 0, v.band_from, v.rate, v.descr from (values
  (0, 0, 'Έως 10 ημέρες υπηρεσίας: καμία'),
  (11, 12.5, '1ο εργασιακό έτος: μισός μισθός (12,5 ημερομίσθια)'),
  (366, 25, 'Από το 2ο εργασιακό έτος: ένας μισθός (25 ημερομίσθια)')
) v (band_from, rate, descr)
where not exists (select 1 from py_scale s where s.model_code = 1 and s.name = 'SICK_LIMIT');

-- the maternity: the days (of 30 a month) of its leave the employer pays (MAT_LIMIT by SERVICE_DAYS): half a
-- month under a year of service, a month from it
insert into py_scale (model_code, name, year, key1, band_from, rate, descr)
select 1, 'MAT_LIMIT', 2026, 0, v.band_from, v.rate, v.descr from (values
  (0, 15, 'Κάτω από 1 έτος: μισός μήνας (15 ημέρες)'),
  (365, 30, 'Από 1 έτος: ένας μήνας (30 ημέρες)')
) v (band_from, rate, descr)
where not exists (select 1 from py_scale s where s.model_code = 1 and s.name = 'MAT_LIMIT');

-- the annual leave: its days (key: the days of a week, C('DAYS_WEEK', 5)) by its calendar year of service
-- (LEAVE_DAYS on SERVICE_CY), by 10 years with the employer (LEAVE_SEN on SERVICE_YEARS), by its years in all
-- (LEAVE_TOTAL on SERVICE_YEARS + C('PRIOR_YEARS', 0)): the most of them
insert into py_scale (model_code, name, year, key1, band_from, rate, descr)
select 1, v.name, 2026, v.k, v.band_from, v.rate, v.descr from (values
  ('LEAVE_DAYS', 5, 0, 0, 'Πενθήμερο: πριν την πρόσληψη'),
  ('LEAVE_DAYS', 5, 1, 20, 'Πενθήμερο, 1ο ημερολογιακό έτος: 20 (αναλογία των μηνών)'),
  ('LEAVE_DAYS', 5, 2, 21, 'Πενθήμερο, 2ο ημερολογιακό έτος: 21 (αναλογία των μηνών)'),
  ('LEAVE_DAYS', 5, 3, 22, 'Πενθήμερο, από το 3ο ημερολογιακό έτος: 22'),
  ('LEAVE_DAYS', 6, 0, 0, 'Εξαήμερο: πριν την πρόσληψη'),
  ('LEAVE_DAYS', 6, 1, 24, 'Εξαήμερο, 1ο ημερολογιακό έτος: 24 (αναλογία των μηνών)'),
  ('LEAVE_DAYS', 6, 2, 25, 'Εξαήμερο, 2ο ημερολογιακό έτος: 25 (αναλογία των μηνών)'),
  ('LEAVE_DAYS', 6, 3, 26, 'Εξαήμερο, από το 3ο ημερολογιακό έτος: 26'),
  ('LEAVE_SEN', 5, 0, 0, 'Πενθήμερο: κάτω από 10 έτη στον εργοδότη'),
  ('LEAVE_SEN', 5, 10, 25, 'Πενθήμερο: 10 έτη στον ίδιο εργοδότη'),
  ('LEAVE_SEN', 6, 0, 0, 'Εξαήμερο: κάτω από 10 έτη στον εργοδότη'),
  ('LEAVE_SEN', 6, 10, 30, 'Εξαήμερο: 10 έτη στον ίδιο εργοδότη'),
  ('LEAVE_TOTAL', 5, 0, 0, 'Πενθήμερο: κάτω από 12 έτη συνολικά'),
  ('LEAVE_TOTAL', 5, 12, 25, 'Πενθήμερο: 12 έτη συνολικά'),
  ('LEAVE_TOTAL', 5, 25, 26, 'Πενθήμερο: 25 έτη συνολικά'),
  ('LEAVE_TOTAL', 6, 0, 0, 'Εξαήμερο: κάτω από 12 έτη συνολικά'),
  ('LEAVE_TOTAL', 6, 12, 30, 'Εξαήμερο: 12 έτη συνολικά'),
  ('LEAVE_TOTAL', 6, 25, 31, 'Εξαήμερο: 25 έτη συνολικά')
) v (name, k, band_from, rate, descr)
where not exists (select 1 from py_scale s where s.model_code = 1 and s.name = v.name);

-- the severance pay (type 7): its months by the whole years of service (SEV_MONTHS), the months of the notice
-- (SEV_NOTICE_MONTHS: what the payslip shows), its tax (SEV_TAX, by bands on the amount)
insert into py_scale (model_code, name, year, key1, band_from, rate, descr)
select 1, v.name, 2026, 0, v.band_from, v.rate, v.descr from (values
  ('SEV_MONTHS', 0, 0, 'Έως 12 μήνες (δοκιμαστική περίοδος): καμία'),
  ('SEV_MONTHS', 1, 2, '1 έως 4 έτη: 2 μισθοί'),
  ('SEV_MONTHS', 4, 3, '4 έως 6 έτη: 3 μισθοί'),
  ('SEV_MONTHS', 6, 4, '6 έως 8 έτη: 4 μισθοί'),
  ('SEV_MONTHS', 8, 5, '8 έως 10 έτη: 5 μισθοί'),
  ('SEV_MONTHS', 10, 6, '10 έτη: 6 μισθοί'),
  ('SEV_MONTHS', 11, 7, '11 έτη: 7 μισθοί'),
  ('SEV_MONTHS', 12, 8, '12 έτη: 8 μισθοί'),
  ('SEV_MONTHS', 13, 9, '13 έτη: 9 μισθοί'),
  ('SEV_MONTHS', 14, 10, '14 έτη: 10 μισθοί'),
  ('SEV_MONTHS', 15, 11, '15 έτη: 11 μισθοί'),
  ('SEV_MONTHS', 16, 12, '16 έτη και πάνω: 12 μισθοί'),
  ('SEV_NOTICE_MONTHS', 0, 0, 'Έως 12 μήνες: καμία προειδοποίηση'),
  ('SEV_NOTICE_MONTHS', 1, 1, '1 έως 2 έτη: 1 μήνας'),
  ('SEV_NOTICE_MONTHS', 2, 2, '2 έως 5 έτη: 2 μήνες'),
  ('SEV_NOTICE_MONTHS', 5, 3, '5 έως 10 έτη: 3 μήνες'),
  ('SEV_NOTICE_MONTHS', 10, 4, '10 έτη και πάνω: 4 μήνες'),
  ('SEV_TAX', 0, 0, 'ΚΦΕ άρθρο 15 παρ. 3: αποζημίωση απόλυσης 0% έως 60.000, 10% έως 100.000, 20% έως 150.000, 30% πάνω -- να επιβεβαιωθεί'),
  ('SEV_TAX', 60000, 0.1, 'Από 60.000: 10%'),
  ('SEV_TAX', 100000, 0.2, 'Από 100.000: 20%'),
  ('SEV_TAX', 150000, 0.3, 'Από 150.000: 30%')
) v (name, band_from, rate, descr)
where not exists (select 1 from py_scale s where s.model_code = 1 and s.name = v.name);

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
  (115, 'Προσαυξήσεις υπερωριών', 'I'),
  (120, 'Νυχτερινή προσαύξηση', 'E'),
  (125, 'Προσαύξηση Κυριακών', 'E'),
  (130, 'Bonus', 'E'),
  (135, 'Έκτακτες παροχές', 'E'),
  (140, 'Δώρο Χριστουγέννων', 'E'),
  (150, 'Δώρο Πάσχα', 'E'),
  (160, 'Επίδομα αδείας', 'E'),
  (180, 'Αφαίρεση ημερών ασθένειας', 'E'),
  (181, 'Ασθένεια: ημέρες εργοδότη, υπόλοιπο έτους', 'I'),
  (182, 'Ασθένεια: ημέρες αναμονής (1η-3η)', 'I'),
  (183, 'Ασθένεια: ημέρες 4η-15η', 'I'),
  (184, 'Ασθένεια: ημέρες από 16η', 'I'),
  (185, 'Αποδοχές ασθένειας (εργοδότης)', 'E'),
  (187, 'Επίδομα ασθένειας e-ΕΦΚΑ (αφαιρείται)', 'I'),
  (189, 'Αφαίρεση ημερών χωρίς αποδοχές', 'E'),
  (190, 'Αφαίρεση ημερών άδειας μητρότητας', 'E'),
  (191, 'Μητρότητα: ημέρες εργοδότη', 'I'),
  (192, 'Μητρότητα: επίδομα e-ΕΦΚΑ ημέρας', 'I'),
  (193, 'Μητρότητα: e-ΕΦΚΑ των ημερών εργοδότη (αφαιρείται)', 'I'),
  (195, 'Αποδοχές μητρότητας (εργοδότης)', 'E'),
  (197, 'Μητρότητα: συμπληρωματική ΔΥΠΑ (εκτίμηση)', 'I'),
  (610, 'Άδεια: ημέρες του έτους', 'I'),
  (611, 'Άδεια: ημέρες που πάρθηκαν στο έτος', 'I'),
  (612, 'Άδεια: μεταφορά από το προηγούμενο έτος', 'I'),
  (613, 'Άδεια: ημέρες από τη μεταφορά', 'I'),
  (614, 'Άδεια: μεταφορά που μένει (έως 31/3)', 'I'),
  (615, 'Άδεια: υπόλοιπο ημερών του έτους', 'I'),
  (616, 'Άδεια: διαθέσιμες ημέρες', 'I'),
  (620, 'Άδεια: ημέρες αναλογίας του έτους', 'I'),
  (621, 'Άδεια: ημέρες που οφείλονται', 'I'),
  (630, 'Αποζημίωση αδείας που δεν ελήφθη', 'E'),
  (700, 'Αναδρομικά: διαφορά μηνός', 'I'),
  (705, 'Αναδρομικά: μήνες (με τα δώρα)', 'I'),
  (710, 'Αναδρομικά', 'E'),
  (631, 'Επίδομα αδείας αναλογίας', 'E'),
  (500, 'Αποζημίωση απόλυσης', 'E'),
  (501, 'Αποζημίωση: μηνιαίες αποδοχές (× 14/12)', 'I'),
  (505, 'Αποζημίωση: μισθοί της κλίμακας', 'I'),
  (506, 'Αποζημίωση: μήνες προειδοποίησης', 'I'),
  (510, 'Πρόσθετη αποζημίωση (προϋπηρεσία 2012)', 'E'),
  (260, 'Συμψηφισμός αναδρομικών', 'D'),
  (200, 'Ακαθάριστες αποδοχές', 'I'),
  (210, 'Ασφαλιστέες αποδοχές', 'I'),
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
  (6, 'Επίδομα αδείας'),
  (7, 'Αποζημίωση απόλυσης'),
  (8, 'Αποζημίωση αδείας (αποχώρηση)'),
  (9, 'Αναδρομικά'),
  (10, 'Έκτακτες παροχές')
) v (code, descr)
where not exists (select 1 from py_type t where t.code = v.code);

insert into py_type_item (type_code, item_code, formula)
select v.t, v.i, v.f from (values
  (1, 100, q'[SALARY]'),
  (1, 110, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * (IN('HOURS_UE') * (1 + P('UE_PCT')) + LEAST(IN('HOURS'), GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * (1 + P('OVT_PCT')) + GREATEST(0, IN('HOURS') - GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * (1 + P('OVT_PCT2'))), 2)]'),
  (1, 115, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * (IN('HOURS_UE') * P('UE_PCT') + LEAST(IN('HOURS'), GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * P('OVT_PCT') + GREATEST(0, IN('HOURS') - GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * P('OVT_PCT2')), 2)]'),
  (1, 120, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * NIGHT_HOURS * P('NIGHT_PCT'), 2)]'),
  (1, 125, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * SUNDAY_HOURS * P('SUNDAY_PCT'), 2)]'),
  (1, 180, q'[-ROUND(SALARY / 25 * (IN('SICK_D3') + IN('SICK_D') + IN('SICK_D16')), 2)]'),
  (1, 181, q'[GREATEST(0, BAND('SICK_LIMIT', SERVICE_DAYS) - IN_WY('SICK_D3') - IN_WY('SICK_D') - IN_WY('SICK_D16'))]'),
  (1, 182, q'[LEAST(IN('SICK_D3'), [181])]'),
  (1, 183, q'[LEAST(IN('SICK_D'), [181] - [182])]'),
  (1, 184, q'[LEAST(IN('SICK_D16'), [181] - [182] - [183])]'),
  (1, 187, q'[ROUND(([183] * P('SICK_EFKA_DAY1') + [184] * P('SICK_EFKA_DAY2')) * C('SICK_EFKA', 1), 2)]'),
  (1, 185, q'[GREATEST(0, ROUND(SALARY / 25 * ([182] * P('SICK_WAIT_PCT') + [183] + [184]), 2) - [187])]'),
  (1, 189, q'[-ROUND(SALARY / 30 * LEAST(IN('UNPAID_D'), 30), 2)]'),
  (1, 190, q'[-ROUND(SALARY / 30 * LEAST(IN('MAT_D'), 30), 2)]'),
  (1, 191, q'[LEAST(IN('MAT_D'), GREATEST(0, BAND('MAT_LIMIT', SERVICE_DAYS) - IN_12M('MAT_D')))]'),
  (1, 192, q'[CASE WHEN IN('MAT_D') > 0 THEN ROUND(LEAST(P('MAT_EFKA_MAX'), GREATEST(P('MAT_EFKA_MIN'), SALARY / 25 * P('MAT_EFKA_PCT'))) * (1 + LEAST((CHILDREN + C('MAT_MEMBERS', 0)) * P('MAT_EFKA_MEMBER'), P('MAT_EFKA_MEMBER_MAX'))) * C('MAT_EFKA', 1), 2) ELSE 0 END]'),
  (1, 193, q'[ROUND([191] * [192], 2)]'),
  (1, 195, q'[GREATEST(0, ROUND(SALARY / 30 * [191], 2) - [193])]'),
  (1, 197, q'[GREATEST(0, -[190] - [195] - ROUND([192] * IN('MAT_D'), 2))]'),
  (1, 610, q'[ROUND(GREATEST(BAND('LEAVE_DAYS', SERVICE_CY, C('DAYS_WEEK', 5)) * CASE WHEN SERVICE_CY < 3 THEN CY_MONTHS / 12 ELSE 1 END, BAND('LEAVE_SEN', SERVICE_YEARS, C('DAYS_WEEK', 5)), BAND('LEAVE_TOTAL', SERVICE_YEARS + C('PRIOR_YEARS', 0), C('DAYS_WEEK', 5))), 1)]'),
  (1, 611, q'[IN_Y('LEAVE_D') + IN('LEAVE_D')]'),
  (1, 612, q'[GREATEST(0, LAST_Y(615))]'),
  (1, 613, q'[LEAST([612], IN_Y('LEAVE_D', 3) + CASE WHEN MONTH <= 3 THEN IN('LEAVE_D') ELSE 0 END)]'),
  (1, 614, q'[CASE WHEN MONTH <= 3 THEN [612] - [613] ELSE 0 END]'),
  (1, 615, q'[[610] - ([611] - [613])]'),
  (1, 616, q'[[614] + [615]]'),
  (1, 200, q'[[100] + [110] + [120] + [125] + [180] + [185] + [189] + [190] + [195]]'),
  (1, 210, q'[[200] - CASE WHEN HOURS_WEEK >= P('FULL_TIME_HOURS') THEN [115] + [120] + [125] ELSE 0 END]'),
  (1, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (1, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (1, 350, q'[[200] - [310]]'),
  (1, 400, q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (1, 260, q'[LEAST(OWED_BACK, GREATEST(0, [200] - [310] - [400]))]'),
  (1, 900, q'[[200] - [310] - [400] - [260]]'),
  (1, 910, q'[[200] + [320]]'),
  (2, 110, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * (IN('HOURS_UE') * (1 + P('UE_PCT')) + LEAST(IN('HOURS'), GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * (1 + P('OVT_PCT')) + GREATEST(0, IN('HOURS') - GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * (1 + P('OVT_PCT2'))), 2)]'),
  (2, 115, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * (IN('HOURS_UE') * P('UE_PCT') + LEAST(IN('HOURS'), GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * P('OVT_PCT') + GREATEST(0, IN('HOURS') - GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * P('OVT_PCT2')), 2)]'),
  (2, 200, q'[[110]]'),
  (2, 210, q'[[200] - CASE WHEN HOURS_WEEK >= P('FULL_TIME_HOURS') THEN [115] ELSE 0 END]'),
  (2, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (2, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (2, 350, q'[[200] - [310]]'),
  (2, 400, q'[ROUND([350] * P('SEP_TAX'), 2)]'),
  (2, 900, q'[[200] - [310] - [400]]'),
  (2, 910, q'[[200] + [320]]'),
  (3, 130, q'[IN('AMOUNT')]'),
  (3, 200, q'[[130]]'),
  (3, 210, q'[[200]]'),
  (3, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (3, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (3, 350, q'[[200] - [310]]'),
  (3, 400, q'[ROUND([350] * P('BONUS_TAX'), 2)]'),
  (3, 900, q'[[200] - [310] - [400]]'),
  (3, 910, q'[[200] + [320]]'),
  (4, 140, q'[ROUND(SALARY * IN('RATIO', 1) * (1 + P('DORA_PROS')), 2)]'),
  (4, 200, q'[[140]]'),
  (4, 210, q'[[200]]'),
  (4, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (4, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (4, 350, q'[[200] - [310]]'),
  (4, 400, q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (4, 900, q'[[200] - [310] - [400]]'),
  (4, 910, q'[[200] + [320]]'),
  (5, 150, q'[ROUND(SALARY / 2 * IN('RATIO', 1) * (1 + P('DORA_PROS')), 2)]'),
  (5, 200, q'[[150]]'),
  (5, 210, q'[[200]]'),
  (5, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (5, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (5, 350, q'[[200] - [310]]'),
  (5, 400, q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (5, 900, q'[[200] - [310] - [400]]'),
  (5, 910, q'[[200] + [320]]'),
  (6, 610, q'[ROUND(GREATEST(BAND('LEAVE_DAYS', SERVICE_CY, C('DAYS_WEEK', 5)) * CASE WHEN SERVICE_CY < 3 THEN CY_MONTHS / 12 ELSE 1 END, BAND('LEAVE_SEN', SERVICE_YEARS, C('DAYS_WEEK', 5)), BAND('LEAVE_TOTAL', SERVICE_YEARS + C('PRIOR_YEARS', 0), C('DAYS_WEEK', 5))), 1)]'),
  (6, 160, q'[ROUND(LEAST(SALARY * P('LEAVE_ALW_MAX'), SALARY / 25 * [610] * 6 / C('DAYS_WEEK', 5)) * IN('RATIO', 1), 2)]'),
  (6, 200, q'[[160]]'),
  (6, 210, q'[[200]]'),
  (6, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (6, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (6, 350, q'[[200] - [310]]'),
  (6, 400, q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (6, 900, q'[[200] - [310] - [400]]'),
  (6, 910, q'[[200] + [320]]'),
  (7, 501, q'[ROUND((SALARY + IN('SEV_EXTRA')) * P('PAYS_YEAR') / 12, 2)]'),
  (7, 505, q'[BAND('SEV_MONTHS', SERVICE_YEARS)]'),
  (7, 506, q'[BAND('SEV_NOTICE_MONTHS', SERVICE_YEARS) * IN('SEV_NOTICE')]'),
  (7, 500, q'[ROUND([501] * [505] * (IN('SEV') + IN('SEV_NOTICE') * P('SEV_NOTICE_PCT')), 2)]'),
  (7, 510, q'[ROUND(IN('SEV_OLD_MONTHS') * LEAST(IN('SEV_OLD_SALARY'), P('SEV_OLD_CAP')), 2)]'),
  (7, 200, q'[[500] + [510]]'),
  (7, 310, q'[0]'),
  (7, 320, q'[0]'),
  (7, 350, q'[[200]]'),
  (7, 400, q'[ROUND(SCALE('SEV_TAX', [350]), 2)]'),
  (7, 900, q'[[200] - [310] - [400]]'),
  (7, 910, q'[[200] + [320]]'),
  (8, 620, q'[ROUND(GREATEST(BAND('LEAVE_DAYS', SERVICE_CY, C('DAYS_WEEK', 5)), BAND('LEAVE_SEN', SERVICE_YEARS, C('DAYS_WEEK', 5)), BAND('LEAVE_TOTAL', SERVICE_YEARS + C('PRIOR_YEARS', 0), C('DAYS_WEEK', 5))) * CY_MONTHS / 12, 1)]'),
  (8, 621, q'[(GREATEST(0, [620] - IN_Y('LEAVE_D') - IN('LEAVE_D')) + IN('LEAVE_CARRY')) * IN('LEAVE_END')]'),
  (8, 630, q'[ROUND(SALARY / 25 * [621] * 6 / C('DAYS_WEEK', 5), 2)]'),
  (8, 631, q'[GREATEST(0, ROUND(LEAST(SALARY * P('LEAVE_ALW_MAX'), SALARY / 25 * [620] * 6 / C('DAYS_WEEK', 5)) * IN('LEAVE_END') - IN('LEAVE_ALW_PAID'), 2))]'),
  (8, 200, q'[[630] + [631]]'),
  (8, 210, q'[[200]]'),
  (8, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (8, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (8, 350, q'[[200] - [310]]'),
  (8, 400, q'[ROUND([350] * FMY_AVG((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (8, 900, q'[[200] - [310] - [400]]'),
  (8, 910, q'[[200] + [320]]'),
  (9, 700, q'[ROUND(IN('RETRO_DIFF') + CASE WHEN IN('RETRO_OLD') > 0 THEN SALARY - IN('RETRO_OLD') ELSE 0 END, 2)]'),
  (9, 705, q'[IN('RETRO_MONTHS') + IN('RETRO_GIFTS')]'),
  (9, 710, q'[ROUND([700] * [705], 2)]'),
  (9, 200, q'[[710]]'),
  (9, 210, q'[[200]]'),
  (9, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (9, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (9, 350, q'[[200] - [310]]'),
  (9, 400, q'[ROUND([350] * P('RETRO_TAX'), 2)]'),
  (9, 900, q'[[200] - [310] - [400]]'),
  (9, 910, q'[[200] + [320]]'),
  (10, 135, q'[IN('AMOUNT')]'),
  (10, 200, q'[[135]]'),
  (10, 210, q'[[200]]'),
  (10, 310, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (10, 320, q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (10, 350, q'[[200] - [310]]'),
  (10, 400, q'[ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (10, 900, q'[[200] - [310] - [400]]'),
  (10, 910, q'[[200] + [320]]')
) v (t, i, f)
where not exists (select 1 from py_type_item x where x.type_code = v.t and x.item_code = v.i)
  -- (the type 10 only when it is that of έκτακτες παροχές: a type 10 of its own, made before, stays as it is)
  and (v.t <> 10 or exists (select 1 from py_type t where t.code = 10 and t.descr = 'Έκτακτες παροχές'));

-- (the formulas of before, where nobody changed them since: to those of now -- the ΕΦΚΑ on 210, the overtime of
-- the law, its tax and that of the gifts)
begin
  for u in (select * from (values
  (1, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (1, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (2, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (2, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (3, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (3, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (4, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (4, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (5, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (5, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (6, 310, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERG'), 2)]'),
  (6, 320, q'[ROUND(LEAST([200], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]', q'[ROUND(LEAST([210], P('EFKA_CEIL')) * P('EFKA_ERGOD'), 2)]'),
  (2, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND([350] * P('SEP_TAX'), 2)]'),
  (4, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (5, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (6, 400, q'[ROUND([350] * FMY_AVG(SALARY * (1 - P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (6, 160, q'[ROUND(SALARY / 2 * IN('RATIO', 1), 2)]', q'[ROUND(LEAST(SALARY * P('LEAVE_ALW_MAX'), SALARY / 25 * [610] * 6 / C('DAYS_WEEK', 5)) * IN('RATIO', 1), 2)]'),
  (1, 615, q'[[610] - [611]]', q'[[610] - ([611] - [613])]'),
  (1, 900, q'[[200] - [310] - [400]]', q'[[200] - [310] - [400] - [260]]'),
  (3, 400, q'[ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND([350] * P('BONUS_TAX'), 2)]'),
  (4, 400, q'[ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (5, 400, q'[ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (6, 400, q'[ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (8, 400, q'[ROUND(FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS') + [350]) - FMY((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('REG_MONTHS')), 2)]', q'[ROUND([350] * FMY_AVG((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]'),
  (1, 200, q'[[100] + [120] + [125]]', q'[[100] + [110] + [120] + [125] + [180] + [185] + [189] + [190] + [195]]'),
  (1, 200, q'[[100]]', q'[[100] + [110] + [120] + [125] + [180] + [185] + [189] + [190] + [195]]'),
  (1, 200, q'[[100] + [110] + [120] + [125]]', q'[[100] + [110] + [120] + [125] + [180] + [185] + [189] + [190] + [195]]'),
  (1, 200, q'[[100] + [110] + [120] + [125] + [180] + [185]]', q'[[100] + [110] + [120] + [125] + [180] + [185] + [189] + [190] + [195]]'),
  (2, 110, q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * P('OVT_RATE') * IN('HOURS'), 2)]', q'[ROUND(SALARY / 25 / (HOURS_WEEK / 6) * (IN('HOURS_UE') * (1 + P('UE_PCT')) + LEAST(IN('HOURS'), GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * (1 + P('OVT_PCT')) + GREATEST(0, IN('HOURS') - GREATEST(0, P('OVT_LIMIT') - OVT_HOURS_YEAR)) * (1 + P('OVT_PCT2'))), 2)]'),
  -- (the gifts, the leave allowance: as a salary of their month, as the payslips of the payroll offices)
  (4, 400, q'[ROUND([350] * FMY_AVG((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (5, 400, q'[ROUND([350] * FMY_AVG((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]'),
  (6, 400, q'[ROUND([350] * FMY_AVG((SALARY - LEAST(SALARY, P('EFKA_CEIL')) * P('EFKA_ERG')) * P('PAYS_YEAR')), 2)]', q'[ROUND(FMY([350] * P('PAYS_YEAR')) / P('PAYS_YEAR'), 2)]')
            ) v (t, i, old_f, new_f)) loop
    update py_type_item set formula = u.new_f where type_code = u.t and item_code = u.i and formula = u.old_f;
  end loop;
end;
/
-- each type checked: its formulas, their order
begin
  for t in (select code from py_type order by code) loop
    py_core.check_type(t.code);
  end loop;
end;
/
-- the runs calculated, not paid, with fewer items than their type now (new items of this file): calculated again
begin
  for x in (select distinct to_number(substr(ref, 1, instr(ref, '/') - 1)) id from py_check where what = 'ITEMS') loop
    begin
      py_core.calculate(x.id);
    exception
      when others then
        dbms_output.put_line('Μισθοδοσία ' || x.id || ': να υπολογιστεί ξανά -- ' || sqlerrm);
    end;
  end loop;
end;
/
commit;
