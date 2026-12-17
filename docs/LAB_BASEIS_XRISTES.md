# Βάσεις, χρήστες και διευθύνσεις του lab

17 Δεκεμβρίου 2026

Όλες οι βάσεις Oracle του lab ζουν σε **4 CDB** (BANK, BANKRAC, EMCDB, FREE) σε 11 μηχανήματα, με τις εφαρμογές σε PDBs της BANK. Εδώ είναι τα μηχανήματα, οι βάσεις, οι χρήστες και πού κρατιέται ο κωδικός του καθενός. **Κανένας κωδικός δεν γράφεται εδώ.** Πηγή: τα `docs/ODIGIES_ERGASTIRIO.md`, `ODIGIES_DG.md` και `ODIGIES_KODIKOI.md` του repo bank.

## Μηχανήματα και IP

Το lab είναι στο **192.168.178.x** και το DR site στο **192.168.182.x**, ενωμένα με IPsec ανάμεσα στα δύο FRITZ!Box. Σε όλα ο χρήστης σύνδεσης είναι ο `chris` (με `sudo`). Ο `oracle` (uid 54321) δεν έχει `sudo`.

| Μηχάνημα | IP | Υπολογιστής | Τι τρέχει |
| --- | --- | --- | --- |
| forms1 | 192.168.178.200 | lenovo-p51 | WebLogic (Forms, Reports 14), η βάση FREE, Docker, ο observer του Data Guard, **το wallet** |
| db1 | 192.168.178.221 | lenovo-p51 | BANK, συνήθως primary (`BANK_DB1`) |
| db2 | 192.168.178.222 | lenovo-p51 | BANK, συνήθως standby (`BANK_DB2`, Active Data Guard) |
| db3 | 192.168.178.223 | i9 | BANK, standby ASYNC· εδώ τρέχει η δοκιμαστική επαναφορά |
| k3s1, k3s2, k3s3 | 192.168.178.211, .212, .213 | lenovo-p51 | το k3s με όλες τις εφαρμογές web (k3s1: ο server) |
| rac1, rac2 | 192.168.178.231, .232 | i9 | BANKRAC (Grid, ASM `+DATA`, `+RECO`) |
| rac-scan | 192.168.178.235 | — | το SCAN του RAC (`rac-scan.home.lan`) |
| em1 | 192.168.178.236 | i9 | Enterprise Manager, η βάση EMCDB, ο δίσκος των backups (`/backup`, NFS) |
| dbdr | 192.168.182.221 | DR site | BANK, standby ASYNC |
| racdr | 192.168.182.231 | DR site | BANKRAC, standby ASYNC |
| appdr | 192.168.182.211 | DR site | το k3s του DR (οι ίδιες εφαρμογές, έτοιμες) |

Οι υπολογιστές με Windows: lenovo-p51 στο 192.168.178.54 και ο υπολογιστής του DR site στο 192.168.182.47. Τον i9 τον έχεις χωρίς σταθερή IP στις οδηγίες.

## Βάσεις

Η **BANK** (Data Guard) κρατά όλες τις εφαρμογές, μία σε κάθε PDB. Με το Data Guard κάθε PDB υπάρχει σε db1, db2, db3 και dbdr, και απαντά όποιος είναι primary.

| CDB | Μηχανήματα | PDB | Service (σύνδεση) | Εφαρμογή |
| --- | --- | --- | --- | --- |
| BANK | db1, db2, db3, dbdr | BANKPDB | `bank_rw` (primary), `bank_ro` (standby) | τράπεζα: φόρμες, bk-api, ATM, reports |
| BANK | ίδια | PROPOPDB | `propo_rw` | PROPO |
| BANK | ίδια | MMPDB | `mm_rw`, `mm_ro` | mini market |
| BANK | ίδια | EEPDB | `ee_rw` | έσοδα–έξοδα |
| BANK | ίδια | RVPDB | `rv_rw` | ραντεβού ιατρείου (και τα αρχεία των ασθενών) |
| BANKRAC | rac1, rac2, racdr | BANKPDB | `bank_rac` στο `rac-scan.home.lan:1521` | η τράπεζα στο RAC |
| EMCDB | em1 | EMREP | — | το repository του Enterprise Manager |
| FREE | forms1 | FREEPDB1 | `FREEPDB1` | τα schemas του WebLogic (RCU) και η αρχική βάση της τράπεζας |
| PostgreSQL 16 | k3s (`cafe-db`) | — | `cafe-db:5432` μέσα στο cluster | Cafe POS |

Η σύνδεση στο Data Guard δίνει πάντα και τους δύο hosts με τη σειρά (db1 και μετά db2), οπότε δεν αλλάζει μετά από switchover:

```
(DESCRIPTION=(CONNECT_TIMEOUT=5)(RETRY_COUNT=20)(RETRY_DELAY=3)
  (ADDRESS_LIST=(LOAD_BALANCE=off)(FAILOVER=on)
    (ADDRESS=(PROTOCOL=TCP)(HOST=192.168.178.221)(PORT=1521))
    (ADDRESS=(PROTOCOL=TCP)(HOST=192.168.178.222)(PORT=1521)))
  (CONNECT_DATA=(SERVICE_NAME=propo_rw)))
```

## Χρήστες των βάσεων

Κάθε εφαρμογή έχει έναν χρήστη στο PDB της, και ο κωδικός του είναι αποθηκευμένος σε **δύο θέσεις**: στο wallet του forms1 και στο Secret του k3s. Αν αλλάξει στη βάση, αλλάζει και στις δύο.

| Χρήστης | Βάση / PDB | Εφαρμογή | Wallet (forms1) | Secret στο k3s (namespace/όνομα) |
| --- | --- | --- | --- | --- |
| `bank` | BANK / BANKPDB | τράπεζα | `BK_DB` | `bank/bk-db` |
| `bank` | BANKRAC / BANKPDB | τράπεζα στο RAC | `BK_RAC` | — |
| `mm` | BANK / MMPDB | mini market | `MM_DB` | `mm/mm-db` |
| `propo` | BANK / PROPOPDB | PROPO | `PROPO_DB` | `propo/propo-db` |
| `ee` | BANK / EEPDB | έσοδα–έξοδα | `EE_DB` | `ee/ee-db` |
| `rv` | BANK / RVPDB | ραντεβού | `RV_DB` | `rv/rv-db` |
| `SYS`, `SYSTEM` | κάθε CDB | διαχείριση | — | — (τοπικά `/ as sysdba`, χωρίς κωδικό) |
| `SYSMAN` | EMCDB / EMREP | Enterprise Manager | — | — (τον ζητά το `em_oms.sh`) |
| το schema του Cafe POS | PostgreSQL `cafe-db` | Cafe POS | — | `cafe/cafe-db` (τυχαίος, κανείς δεν τον ξέρει) |

Άλλα Secrets που δεν είναι χρήστες βάσης: `propo/propo-auth-keys` (κλειδιά του auth), `cafe/cafe-admin`, `ee/ee-link` (οι συνδέσεις των εσόδων–εξόδων) και `rv/rv-remind` (οι κωδικοί SMS και email των υπενθυμίσεων).

Αν ξεχάσεις έναν κωδικό, ο νέος μπαίνει στον db1 ως oracle (`sqlplus / as sysdba`, `alter session set container = <PDB>;`, `password <χρήστης>`) και μετά στο wallet και στο Secret: `docs/ODIGIES_KODIKOI.md` §3.

## Εφαρμογές και θύρες

| Εφαρμογή | Διεύθυνση | Βάση / χρήστης |
| --- | --- | --- |
| Τράπεζα (web) | `http://<k3s>:80` | BANKPDB / `bank` |
| PROPO | `http://<k3s>:3000` | PROPOPDB / `propo` |
| mini market | `http://<k3s>:8300` | MMPDB / `mm` |
| mini market, παρακολούθηση | `http://<k3s>:8500` | MMPDB / `mm` |
| Cafe POS | `http://<k3s>:8100` | PostgreSQL `cafe-db` |
| Τροχός | `http://<k3s>:8200` | — |
| Έσοδα–έξοδα | `http://<k3s>:8600` | EEPDB / `ee` |
| Ραντεβού | `http://<k3s>:8700/web/` | RVPDB / `rv` |
| Oracle Forms | `http://forms1:9001/forms/frmservlet?config=<ενότητα>` | από το wallet (`/@ALIAS`) |
| Oracle Reports | `http://forms1:9012/reports/rwservlet` | από το wallet |
| Enterprise Manager | `https://em1.home.lan:7803/em` | EMCDB / `SYSMAN` |

`<k3s>` είναι η διεύθυνση του k3s από τον πίνακα «Μηχανήματα και IP». Το DR (racdr, dbdr, appdr) φαίνεται από το σπίτι μέσω του 192.168.182.211.

Οι εφαρμογές του k3s πάνε στον primary με το connect string του Data Guard (db1, db2, db3, dbdr). Μετά από switchover δεν αλλάζει τίποτα σε αυτές.

## Γρήγοροι έλεγχοι

| Τι θέλω να δω | Πού | Εντολή |
| --- | --- | --- |
| ότι ένας χρήστης μπαίνει στη βάση του | οπουδήποτε με sqlplus | `sqlplus propo@//192.168.178.221:1521/propo_rw` (ζητά τον κωδικό) |
| ότι το wallet έχει σωστό κωδικό | forms1, ως oracle | `sqlplus /@PROPO_DB` (ή `BK_DB`, `MM_DB`, `EE_DB`, `RV_DB`) |
| ποιος είναι ο primary και αν είναι υγιές το Data Guard | db1 ή db2, ως oracle | `dgmgrl -silent / "show configuration"` |
| πόσο πίσω είναι ένας standby | db1, ως oracle | `dgmgrl -silent / "show database bank_dbdr"` |
| πόσο γεμάτη είναι η FRA | κάθε db, ως oracle | `select file_type, percent_space_used, percent_space_reclaimable from v$recovery_area_usage;` |
| πόσο γεμάτος είναι ο δίσκος | κάθε μηχάνημα | `df -h /` |
| ότι όλο το lab είναι πάνω | forms1 | `lab_update --check` |

### Τι σημαίνουν τα συνηθισμένα σφάλματα

| Σφάλμα | Σημασία | Τι κάνω |
| --- | --- | --- |
| ORA-01017 | λάθος χρήστης ή κωδικός (π.χ. στο wallet) | ξαναβάζω τον κωδικό στο wallet: δες το doc για το wallet |
| ORA-00257 | γέμισε η FRA του primary, δέχεται μόνο SYSDBA | `show configuration`: συνήθως ένας standby είναι κάτω και ο primary κρατάει τα logs του |
| ORA-1034 σε standby | το instance του standby δεν τρέχει | `df -h /` στον standby, μετά `startup mount` |
| ORA-16855 / ORA-16809 | ο standby είναι πίσω | περιμένω· τα `received`/`applied` στο `v$archived_log` πρέπει να ανεβαίνουν |

Κανόνας: στους standby το `log_archive_dest_1` δείχνει στο `USE_DB_RECOVERY_FILE_DEST` και η πολιτική του RMAN είναι `applied on all standby`, ώστε τα logs που εφαρμόστηκαν να σβήνονται μόνα τους. Ποτέ `rm` σε archive logs ή αρχεία της βάσης.
