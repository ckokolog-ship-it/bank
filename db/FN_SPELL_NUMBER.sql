-- FN_SPELL_NUMBER.sql -- ένα ποσό ολογράφως, η συνάρτηση του Χρήστου από τα χρόνια του 9i (σε πραγματικό σύστημα).
-- Μπαίνει εδώ όπως ήταν, για να συγκριθεί με τη bk_report.amount_words (SPELL_COMPARE.sql). Αλλαγές:
--   1. χωρίς το όνομα του schema μπροστά (ήταν του συστήματος όπου έτρεχε): εδώ ανήκει στον BANK·
--   2. «ΤΕΣΣΕΡΕΙΣ» -> «ΤΕΣΣΕΡΙΣ», «ΔΕΚΑΤΕΣΣΕΡΕΙΣ» -> «ΔΕΚΑΤΕΣΣΕΡΙΣ» (ορθογραφία). Οι λέξεις είναι σε θέσεις
--      σταθερού πλάτους (10 και 14 χαρακτήρες: SUBSTR), οπότε η πιο κοντή λέξη παίρνει ένα κενό παραπάνω.
-- tp 0: ονομαστική («χίλια ευρώ»)· tp 1: γενική («χιλίων ευρώ»).
--
--   sqlplus bank@localhost:1521/FREEPDB1 @FN_SPELL_NUMBER.sql
CREATE OR REPLACE FUNCTION Fn_Spell_Number (
   num   NUMBER,
   tp    NUMBER DEFAULT 0
)
   RETURN VARCHAR2 IS
   num1   VARCHAR2 (20 CHAR);
   dek    NUMBER (2);
   ak     VARCHAR2 (20 CHAR);
   dk     VARCHAR2 (3 CHAR);
   ak1    VARCHAR2 (250 CHAR);
   dk1    VARCHAR2 (250 CHAR);
   nom    VARCHAR2 (5 CHAR);
   pros   VARCHAR2 (7 CHAR);

   FUNCTION spellnum (
      num     NUMBER,
      akdek   NUMBER
   )
      RETURN VARCHAR2 IS
      sentence   VARCHAR2 (200 CHAR);
      word       VARCHAR2 (50 CHAR);
      numbers    VARCHAR2 (150 CHAR);
      numstr     VARCHAR2 (15 CHAR);
      curpos     NUMBER;
      curnum     NUMBER (1);
      numlen     NUMBER;
      currency   VARCHAR2 (15 CHAR);
      pos        NUMBER;
      s1         VARCHAR2 (15 CHAR);
      s2         VARCHAR2 (15 CHAR);
      nflag1     NUMBER;
      nflag2     NUMBER;

      PROCEDURE fillnumvar (
         what      NUMBER,
         str       VARCHAR2,
         numflag   NUMBER
      ) IS
      BEGIN
         IF what = 0 THEN
            IF curnum > 0 THEN
               IF numflag = 0 THEN
                  IF tp = 0 THEN
                     numbers := 'ΜΙΑ       ΔΥΟ        ΤΡΕΙΣ     ΤΕΣΣΕΡΙΣ  ΠΕΝΤΕ      ΕΞΙ        ΕΠΤΑ      ΟΚΤΩ       ΕΝΝΕΑ';
                  ELSE
                     numbers := 'ΜΙΑ       ΔΥΟ        ΤΡΙΩΝ     ΤΕΣΣΑΡΩΝ  ΠΕΝΤΕ      ΕΞΙ        ΕΠΤΑ      ΟΚΤΩ       ΕΝΝΕΑ';
                  END IF;
               ELSIF numflag = 1 THEN
                  IF tp = 0 THEN
                     numbers := 'ΧΙΛΙΑ';
                  ELSE
                     numbers := 'ΧΙΛΙΩΝ';
                  END IF;
               ELSIF numflag = 2 THEN
                  IF tp = 0 THEN
                     numbers := 'ΕΝΑ       ΔΥΟ        ΤΡΙΑ      ΤΕΣΣΕΡΑ   ΠΕΝΤΕ      ΕΞΙ        ΕΠΤΑ      ΟΚΤΩ       ΕΝΝΕΑ';
                  ELSE
                     numbers := 'ΕΝΟΣ      ΔΥΟ        ΤΡΙΩΝ     ΤΕΣΣΑΡΩΝ  ΠΕΝΤΕ      ΕΞΙ        ΕΠΤΑ      ΟΚΤΩ       ΕΝΝΕΑ';
                  END IF;
               END IF;

               numlen := 10;
               word := RTRIM (SUBSTR (numbers, ((curnum - 1) * numlen) + 1, numlen)) || ' ' || str;

               IF (LENGTH (numstr) > 1) AND (TO_NUMBER (SUBSTR (numstr, curpos - 1, 1)) = 1) AND numflag <> 1 THEN
                  IF curpos - 1 > 0 THEN
                     word := str;
                  END IF;
               END IF;
            ELSIF LENGTH (str) > 0 THEN
               word := str;
            END IF;
         ELSIF what = 1 THEN
            IF curnum > 0 THEN
               IF numflag = 0 THEN
                  IF tp = 0 THEN
                     numbers := 'ΔΕΚΑ          ΕΝΤΕΚΑ        ΔΩΔΕΚΑ        ΔΕΚΑΤΡΕΙΣ     ΔΕΚΑΤΕΣΣΕΡΙΣ  ΔΕΚΑΠΕΝΤΕ     ΔΕΚΑΕΞΙ       ΔΕΚΑΕΠΤΑ      ΔΕΚΑΟΚΤΩ      ΔΕΚΑΕΝΝΕΑ     ΕΙΚΟΣΙ';
                  ELSE
                     numbers := 'ΔΕΚΑ          ΕΝΤΕΚΑ        ΔΩΔΕΚΑ        ΔΕΚΑΤΡΙΩΝ     ΔΕΚΑΤΕΣΣΑΡΩΝ  ΔΕΚΑΠΕΝΤΕ     ΔΕΚΑΕΞΙ       ΔΕΚΑΕΠΤΑ      ΔΕΚΑΟΚΤΩ      ΔΕΚΑΕΝΝΕΑ     ΕΙΚΟΣΙ';
                  END IF;
               ELSE
                  IF tp = 0 THEN
                     numbers := 'ΔΕΚΑ          ΕΝΤΕΚΑ        ΔΩΔΕΚΑ        ΔΕΚΑΤΡΙΑ      ΔΕΚΑΤΕΣΣΕΡΑ   ΔΕΚΑΠΕΝΤΕ     ΔΕΚΑΕΞΙ       ΔΕΚΑΕΠΤΑ      ΔΕΚΑΟΚΤΩ      ΔΕΚΑΕΝΝΕΑ     ΕΙΚΟΣΙ';
                  ELSE
                     numbers := 'ΔΕΚΑ          ΕΝΤΕΚΑ        ΔΩΔΕΚΑ        ΔΕΚΑΤΡΙΩΝ     ΔΕΚΑΤΕΣΣΑΡΩΝ  ΔΕΚΑΠΕΝΤΕ     ΔΕΚΑΕΞΙ       ΔΕΚΑΕΠΤΑ      ΔΕΚΑΟΚΤΩ      ΔΕΚΑΕΝΝΕΑ     ΕΙΚΟΣΙ';
                  END IF;
               END IF;

               numlen := 14;
               curnum := TO_NUMBER (SUBSTR (numstr, curpos + 1, 1));
               word := SUBSTR (numbers, ((curnum) * numlen) + 1, numlen);
            END IF;
         ELSIF what = 2 THEN
            IF curnum > 0 THEN
               numbers := 'ΕΙΚΟΣΙ    ΤΡΙΑΝΤΑ   ΣΑΡΑΝΤΑ   ΠΕΝΗΝΤΑ   ΕΞΗΝΤΑ    ΕΒΔΟΜΗΝΤΑ ΟΓΔΟΝΤΑ   ΕΝΕΝΗΝΤΑ';
               numlen := 10;
               word := SUBSTR (numbers, ((curnum - 2) * numlen) + 1, numlen);
            END IF;
         ELSIF what = 3 THEN
            IF curnum > 0 THEN
               IF numflag = 0 THEN
                  IF tp = 0 THEN
                     numbers := 'ΕΚΑΤΟ       ΔΙΑΚΟΣΙΕΣ   ΤΡΙΑΚΟΣΙΕΣ  ΤΕΤΡΑΚΟΣΙΕΣ  ΠΕΝΤΑΚΟΣΙΕΣ ΕΞΑΚΟΣΙΕΣ   ΕΠΤΑΚΟΣΙΕΣ  ΟΚΤΑΚΟΣΙΕΣ  ΕΝΝΙΑΚΟΣΙΕΣ';
                  ELSE
                     numbers := 'ΕΚΑΤΟ       ΔΙΑΚΟΣΙΩΝ   ΤΡΙΑΚΟΣΙΩΝ  ΤΕΤΡΑΚΟΣΙΩΝ  ΠΕΝΤΑΚΟΣΙΩΝ ΕΞΑΚΟΣΙΩΝ   ΕΠΤΑΚΟΣΙΩΝ  ΟΚΤΑΚΟΣΙΩΝ  ΕΝΝΙΑΚΟΣΙΩΝ';
                  END IF;
               ELSE
                  IF tp = 0 THEN
                     numbers := 'ΕΚΑΤΟ       ΔΙΑΚΟΣΙΑ    ΤΡΙΑΚΟΣΙΑ   ΤΕΤΡΑΚΟΣΙΑ   ΠΕΝΤΑΚΟΣΙΑ  ΕΞΑΚΟΣΙΑ    ΕΠΤΑΚΟΣΙΑ   ΟΚΤΑΚΟΣΙΑ   ΕΝΝΙΑΚΟΣΙΑ';
                  ELSE
                     numbers := 'ΕΚΑΤΟ       ΔΙΑΚΟΣΙΩΝ   ΤΡΙΑΚΟΣΙΩΝ  ΤΕΤΡΑΚΟΣΙΩΝ  ΠΕΝΤΑΚΟΣΙΩΝ ΕΞΑΚΟΣΙΩΝ   ΕΠΤΑΚΟΣΙΩΝ  ΟΚΤΑΚΟΣΙΩΝ  ΕΝΝΙΑΚΟΣΙΩΝ';
                  END IF;
               END IF;

               numlen := 12;
               word := SUBSTR (numbers, ((curnum - 1) * numlen) + 1, numlen);

               IF (curnum = 1) AND ((TO_NUMBER (SUBSTR (numstr, curpos + 1, 2))) > 0) THEN
                  word := RTRIM (word) || 'Ν';
               END IF;
            END IF;
         END IF;

         word := RTRIM (word);
      END;
   BEGIN
      sentence := '';

      IF num <> 0 THEN
         currency := '';
         numstr := LTRIM (RTRIM (TO_CHAR (num)));

         IF LENGTH (numstr) <= 15 THEN
            curpos := LENGTH (numstr);
            pos := 1;

            LOOP
               word := '';

               IF SUBSTR (numstr, curpos, 1) <> '-' THEN
                  curnum := TO_NUMBER (SUBSTR (numstr, curpos, 1));

                  IF MOD (pos, 3) = 1 THEN
                     IF pos = 1 THEN
                        IF akdek = 0 THEN
                           nflag1 := 2;
                           nflag2 := 2;
                        ELSE
                           nflag1 := 2;
                           nflag2 := 2;
                        END IF;

                        s1 := '';
                        s2 := '';
                     ELSIF pos = 4 THEN
                        IF tp = 0 THEN
                           s1 := '';
                           s2 := 'ΧΙΛΙΑΔΕΣ';
                        ELSE
                           s1 := '';
                           s2 := 'ΧΙΛΙΑΔΩΝ';
                        END IF;
                        nflag1 := 1;
                        nflag2 := 0;
                     ELSIF pos = 7 THEN
                        IF tp = 0 THEN
                           s1 := 'ΕΚΑΤΟΜΜΥΡΙΟ';
                           s2 := 'ΕΚΑΤΟΜΜΥΡΙΑ';
                        ELSE
                           s1 := 'ΕΚΑΤΟΜΜΥΡΙΟΥ';
                           s2 := 'ΕΚΑΤΟΜΜΥΡΙΩΝ';
                        END IF;
                        nflag1 := 2;
                        nflag2 := 2;
                     ELSIF pos = 10 THEN
                        IF tp = 0 THEN
                           s1 := 'ΔΙΣΕΚΑΤΟΜΜΥΡΙΟ';
                           s2 := 'ΔΙΣΕΚΑΤΟΜΜΥΡΙΑ';
                        ELSE
                           s1 := 'ΔΙΣΕΚΑΤΟΜΜΥΡΙΟΥ';
                           s2 := 'ΔΙΣΕΚΑΤΟΜΜΥΡΙΩΝ';
                        END IF;
                        nflag1 := 2;
                        nflag2 := 2;
                     ELSIF pos = 13 THEN
                        IF tp = 0 THEN
                           s1 := 'Τρισεκατομμύριο';
                           s2 := 'Τρισεκατομμύρια';
                        ELSE
                           s1 := 'ΤΡΙΣΕΚΑΤΟΜΜΥΡΙΟΥ';
                           s2 := 'ΤΡΙΣΕΚΑΤΟΜΜΥΡΙΩΝ';
                        END IF;
                        nflag1 := 2;
                        nflag2 := 2;
                     END IF;

                     IF (curnum > 1) THEN
                        fillnumvar (0, s2, nflag2);
                     ELSIF (curnum = 1) AND (LENGTH (numstr) = pos) THEN
                        fillnumvar (0, s1, nflag1);
                     ELSIF (TO_NUMBER (SUBSTR (numstr, curpos - 2, 2)) > 0) THEN
                        fillnumvar (0, s2, nflag2);
                     ELSIF (curnum = 1) AND (LENGTH (numstr) > pos) THEN
                        IF ((TO_NUMBER (SUBSTR (numstr, curpos - 2, 2)) = 0)) THEN
                           fillnumvar (0, s1, nflag1);
                        END IF;
                     END IF;
                  ELSIF MOD (pos, 3) = 2 THEN
                     IF curnum > 1 THEN
                        fillnumvar (2, '', 0);
                     ELSIF pos = 5 THEN
                        fillnumvar (1, '', 0);
                     ELSE
                        fillnumvar (1, '', 2);
                     END IF;
                  ELSIF MOD (pos, 3) = 0 THEN
                     IF pos = 6 THEN
                        fillnumvar (3, '', 0);
                     ELSE
                        fillnumvar (3, '', 1);
                     END IF;
                  END IF;
               ELSE
                  word := 'ΜΕΙΟΝ ';
               END IF;

               curpos := curpos - 1;
               pos := pos + 1;
               sentence := LTRIM (RTRIM (word)) || ' ' || LTRIM (RTRIM (sentence));

               IF curpos < 1 THEN
                  EXIT;
               END IF;
            END LOOP;
         END IF;

         sentence := LTRIM (RTRIM (sentence)) || ' ' || currency;
      END IF;

      RETURN (sentence);
   END;
BEGIN
   num1 := TO_CHAR (num, '999999999999990D00');
   dek := INSTR (num1, SUBSTR (TO_CHAR (0.0, 'fm0D0'), 2, 1));
   ak := SUBSTR (num1, 1, dek - 1);
   dk := SUBSTR (num1, dek + 1, 2);
   ak1 := NULL;
   dk1 := NULL;
   pros := '';
   nom := 'Ευρώ';

   IF num1 < 0 THEN
      pros := 'ΜΕΙΟΝ ';
   ELSE
      pros := '';
   END IF;

   IF TO_NUMBER (ak) <> 0 THEN
      ak1 := spellnum (ABS (TO_NUMBER (ak)), 0);
   ELSIF TO_NUMBER (ak) = 0 THEN
      ak1 := 'ΜΗΔΕΝ';
   END IF;

   ak1 := LTRIM (RTRIM (ak1)) || ' ' || nom;

   IF TO_NUMBER (dk) > 0 THEN
      dk1 := ' ' || 'ΚΑΙ' || ' ' || RTRIM (spellnum (TO_NUMBER (dk), 1)) || ' ';

      IF dk = 1 THEN
         IF tp = 0 THEN
            dk1 := dk1 || 'Λεπτό';
         ELSE
            dk1 := dk1 || 'Λεπτού';
         END IF;
      ELSE
         IF tp = 0 THEN
            dk1 := dk1 || 'Λεπτά';
         ELSE
            dk1 := dk1 || 'Λεπτών';
         END IF;
      END IF;
   END IF;

   RETURN (pros || ak1 || dk1);
END;
/
show errors function fn_spell_number
