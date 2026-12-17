# Οδηγίες: backups της BANK με RMAN (στον δίσκο του em1)

Τα backups της βάσης **BANK** του Data Guard (db1, db2: όλα τα PDBs της, `BANKPDB`, `PROPOPDB`, `MMPDB`) πάνε σε
**άλλον υπολογιστή** από τις βάσεις: σε έναν δίσκο 500 GB του em1, στο D: του i9, που το em1 μοιράζει με NFS.

| Πότε | Τι | Πού |
|---|---|---|
| Κυριακή 01:30 | level 0: όλη η βάση και τα archived logs | `/backup/BANK` |
| Δευτέρα–Σάββατο 01:30 | level 1 cumulative: ό,τι άλλαξε από το level 0 (block change tracking: γρήγορο) | `/backup/BANK` |
| κάθε 4 ώρες (:15) | τα archived logs που δεν έχουν backup | `/backup/BANK` |

- Retention: **recovery window 7 ημερών**. Μετά από κάθε backup το `delete obsolete` σβήνει από το `/backup` ό,τι δεν
  χρειάζεται πια για επαναφορά σε οποιοδήποτε σημείο των τελευταίων 7 ημερών (backups, archived logs, autobackups του
  control file). Στην πράξη μένουν 1–2 level 0 και τα level 1 / archived logs από τότε. Τα logs στο `logs/`: 30 ημέρες.
- Το control file και το spfile: autobackup μετά από κάθε backup (`/backup/BANK/cf_*`).
- Συμπιεσμένα (BASIC: χωρίς επιπλέον άδεια), 2 κανάλια.
- Τα timers είναι **και στους δύο** (db1, db2), αλλά backup παίρνει **μόνο ο primary**: μετά από switchover ή
  failover, ο άλλος μόνος του. Πριν από κάθε backup γίνεται `catalog` του κοινού φακέλου, ώστε ο primary του τώρα
  να ξέρει και τα backups του primary του πριν. Ο primary σβήνει ένα archived log μόνο όταν έχει εφαρμοστεί σε όλους
  τους standby **και** έχει backup. Οι standby σβήνουν όσα έχουν εφαρμοστεί, γιατί οι db3 και dbdr δεν έχουν `/backup`
  και δεν βλέπουν backups. Η πολιτική μπαίνει ξανά ανάλογα με τον ρόλο σε κάθε εκτέλεση, οπότε ακολουθεί και τα
  switchover.
- Κάθε ώρα (:40) το `fra_check.sh` ελέγχει τον δίσκο, το recovery area και το Data Guard (§6α).

Κανένας κωδικός: όλα ως `/ as sysdba` από τον oracle του κάθε μηχανήματος.

## 1. Ο δίσκος (Windows του i9, με το em1 σβηστό)

Σβήσε το em1 (`sudo shutdown -h now` στο em1, ή από το VirtualBox), και στο PowerShell, στο repo:

```powershell
cd C:\bank; git pull
powershell -ExecutionPolicy Bypass -File .\backup\disk.ps1
```

Φτιάχνει το `D:\Oracle\backup\em1-backup.vdi` (dynamic: μεγαλώνει όσο γεμίζει, έως 500 GB) και το βάζει στο em1
(SATA θύρα 1). Αρνείται αν το em1 τρέχει. Άλλο μέγεθος ή φάκελος: `-SizeGB 800 -Folder E:\backup`.

Μετά άναψε το em1.

## 2. Τα scripts στα μηχανήματα (forms1, ως oracle)

```bash
cd ~/bank && git pull
scp backup/nfs_server.sh chris@192.168.178.236:
for h in 192.168.178.221 192.168.178.222; do scp backup/nfs_client.sh backup/rman_setup.sh backup/rman_backup.sh backup/fra_check.sh chris@$h: ; done
for h in 192.168.178.223 192.168.182.221; do scp backup/rman_setup.sh backup/rman_backup.sh backup/fra_check.sh chris@$h: ; done
```

Οι db3 (192.168.178.223) και dbdr (192.168.182.221) δεν έχουν `/backup`. Παίρνουν μόνο το `rman_setup.sh`, που τους
βάζει να σβήνουν τα logs που έχουν εφαρμοστεί, και τον έλεγχο της ώρας. Εκεί: `sudo bash ~/rman_setup.sh`.

## 3. Το NFS στο em1 (ως chris)

```bash
sudo bash ~/nfs_server.sh
```

- Βρίσκει τον άδειο δίσκο (100 GB και πάνω, χωρίς partitions), τον κάνει XFS με label `backup` και τον βάζει στο
  `/backup` (στο `/etc/fstab`, με `nofail`: χωρίς τον δίσκο το em1 ανάβει κανονικά).
- Φάκελοι `/backup/BANK`, `/backup/BANKRAC`, `/backup/EMCDB` (με `logs/`), του oracle (uid 54321 σε όλα).
- Το μοιράζει **μόνο** στους db1, db2, rac1, rac2 (`/etc/exports`, `root_squash`), και ανοίγει το NFS στο firewalld
  μόνο για αυτούς.

Έλεγχος: `df -h /backup` και `exportfs -v`.

## 4. Το NFS και το RMAN στον db1 και στον db2 (ως chris, σε κάθε έναν)

```bash
sudo bash ~/nfs_client.sh
sudo bash ~/rman_setup.sh
```

Στον **primary** (συνήθως ο db1) και ένα πρώτο level 0 τώρα (λίγα λεπτά):

```bash
sudo bash ~/rman_setup.sh --now
```

- `nfs_client.sh`: το `/backup` του em1 στο `/etc/fstab` (NFS 4.2, `hard`, `_netdev,nofail`), mount, και έλεγχος ότι
  ο oracle γράφει στο `/backup/BANK`.
- `rman_setup.sh`: το `configure` του RMAN (retention, autobackup, συμπίεση, deletion policy των archived logs), το
  block change tracking, το `rman_backup.sh` στο `/usr/local/bin`, και τα timers του systemd.

Έλεγχος:

```bash
systemctl list-timers 'rman-bank-*'
ls -lh /backup/BANK /backup/BANK/logs
```

## 5. Έλεγχος των backups (στον primary, ως oracle)

Όλοι οι έλεγχοι, το `rman_status.sh` (μία εντολή σε κάθε μηχάνημα) και το σβήσιμο με το χέρι:
**[ODIGIES_BACKUP_ELEGXOS](ODIGIES_BACKUP_ELEGXOS.md)**.

```bash
rman target /
```

```sql
list backup summary;
report need backup;
restore database validate;          -- διαβάζει τα backups σαν restore, χωρίς να γράψει τίποτα
restore archivelog all validate;
exit
```

Στον Enterprise Manager: η βάση BANK_DB1 → **Availability → Backup & Recovery → Backup Reports**.

Ένα backup με το χέρι (ως chris): `sudo systemctl start rman-bank@level1` (ή `level0`, `arch`), και η κατάστασή του:
`systemctl status rman-bank@level1`, `journalctl -u rman-bank@level1 -n 50`, και το log του στο `/backup/BANK/logs`.

**Το mini market το βλέπει:** μετά από κάθε level 0 ή level 1 του primary, το `rman_backup.sh` γράφει στη βάση του mini market
(PDB `MMPDB`, σχήμα `MM`: `mm_core.backup_done`) αν πήγε καλά ή όχι. Η σελίδα του προϊσταμένου και οι ειδοποιήσεις του δείχνουν
αυτό («Το τελευταίο backup της βάσης …»). Στο log: `== MMPDB/MM told: Y`. Άλλο PDB ή κανένα: `BK_BACKUP_TELL=<PDB>:<σχήμα>` ή
`BK_BACKUP_TELL=` στο `Environment=` του `rman-bank@.service`. Όπου δεν υπάρχει το MMPDB (RAC), δεν γράφει τίποτα.

## 6. Αν κάτι πάει στραβά

| Μήνυμα | Τι σημαίνει |
|---|---|
| `/backup/BANK is not writable` | δεν είναι mounted το `/backup`: `findmnt /backup`· στο em1 `systemctl status nfs-server` |
| `the standby: the backups are taken on the primary` | φυσιολογικό στον standby (level0/level1) |
| `FAILED: …log` | λάθος του RMAN: το log λέει ποιο (`RMAN-…`, `ORA-…`) |
| `ORA-19809` / `ORA-19804` | γέμισε το recovery area: `delete noprompt archivelog all;` στον primary, μετά ένα `arch` |
| `ORA-00257` στον primary | γέμισε το recovery area του primary, γιατί κρατά logs για έναν standby που είναι κάτω ή πίσω: §6α |
| `no /backup/BANK here` (db3, dbdr) | φυσιολογικό: ο standby σβήνει μόνο τα logs του, με log στο `/u01/app/oracle/admin/rman_logs` |

| `/backup without actimeo=0` (rac1, rac2) | τρέξε ξανά το νέο `nfs_client.sh` |
| `ORA-27054` (RAC) | το `/backup` χωρίς `actimeo=0`: όπως πάνω |
| `ORA-00245` (RAC) | το snapshot control file όχι σε κοινό δίσκο: ξανά `rman_setup_rac.sh` |

## 6α. Ο χώρος των archived logs: `fra_check.sh`

Τρέχει μόνο του κάθε ώρα (:40) σε κάθε μέλος του Data Guard. Με το χέρι, ως chris:

```bash
sudo -iu oracle /usr/local/bin/fra_check.sh          # μόνο διαβάζει
sudo -iu oracle /usr/local/bin/fra_check.sh --fix    # και διορθώνει ό,τι είναι ασφαλές
```

| Έλεγχος | `[!]` όταν | `--fix` |
|---|---|---|
| ο δίσκος του recovery area | ≥ 85% | — |
| το recovery area | ό,τι δεν ελευθερώνεται (used − reclaimable) ≥ 85% του ορίου | — |
| το όριο του recovery area | μεγαλύτερο από όσο δίνει ο δίσκος (used + ελεύθερος): ο δίσκος γεμίζει πρώτα | 80% αυτού που δίνει ο δίσκος (ποτέ κάτω από used + 1 GB) |
| `log_archive_dest_1` | όχι `USE_DB_RECOVERY_FILE_DEST` (άδειο: τα logs μπορεί να πάνε στο `$ORACLE_HOME/dbs`) | το βάζει, αν είναι άδειο |
| logs στο `$ORACLE_HOME/dbs` | υπάρχουν (εκτός recovery area: δεν σβήνονται ποτέ μόνα τους) | standby: RMAN σβήνει όσα έχουν εφαρμοστεί |
| η πολιτική του RMAN | primary χωρίς «backed up», standby με «backed up» | standby: `applied on all standby` |
| το Data Guard (μόνο στον primary) | `show configuration` όχι `SUCCESS` | — (μόνο το λέει) |

Ένα `[!]` γράφεται στο journal (`journalctl -t fra_check`) και το unit φαίνεται failed (`systemctl --failed`).

**Τι έγινε τον Δεκέμβριο 2026:** ο δίσκος του dbdr γέμισε, επειδή τα logs του έπεφταν στο `$ORACLE_HOME/dbs` και η
πολιτική ήθελε backup που ο dbdr δεν βλέπει. Η βάση του σταμάτησε, ο db1 κρατούσε κάθε log για τον dbdr και γέμισε το
recovery area του. Αποτέλεσμα: `ORA-00257` και όλες οι εφαρμογές σταματημένες.

Αν ξαναγίνει:

1. Στον primary, ως oracle, κερδίζεις χρόνο: `alter system set db_recovery_file_dest_size=<τρέχον + λίγα>G scope=both;`
   (όσο χωράει ο δίσκος, `df -h /`).
2. `dgmgrl -silent / "show configuration"`: ποιος standby είναι κάτω (`ORA-1034`) ή πίσω.
3. Στον standby: `df -h /`. Αν είναι γεμάτος, σβήνεις με RMAN, **ποτέ με `rm`**, τα logs που έχουν εφαρμοστεί
   (`select max(sequence#) from v$archived_log where applied = 'YES';`, μετά
   `delete noprompt archivelog until sequence <εκείνο − 10> thread 1;`). Μετά `startup mount` και `fra_check.sh --fix`.
4. Στον primary ξανά `show configuration`: όταν ο standby φτάσει στο `SUCCESS`, το recovery area αδειάζει μόνο του.

## 7. Το RAC: BANKRAC (rac1, rac2)

Ίδια λογική με τη BANK, στον φάκελο `/backup/BANKRAC`, μία ώρα αργότερα (να μη γράφουν μαζί στον δίσκο του em1):

| Πότε | Τι |
|---|---|
| Κυριακή 02:30 | level 0 |
| Δευτέρα–Σάββατο 02:30 | level 1 cumulative |
| κάθε 4 ώρες (:45) | τα archived logs και των δύο threads |

- Τα timers είναι και στους δύο κόμβους· το backup το παίρνει **ένας**: το ανοιχτό instance με τον μικρότερο αριθμό
  (το `BANKRAC1` του rac1· το `BANKRAC2` όταν ο rac1 είναι κάτω).
- Το `/backup` στους κόμβους του RAC με `actimeo=0` (το θέλει η Oracle για RAC σε NFS: αλλιώς `ORA-27054`).
- Το snapshot control file και το block change tracking στο `+DATA` (κοινά και για τα δύο instances).
- Δεν υπάρχει standby: τα archived logs σβήνονται μόλις έχουν backup.

Από το **forms1** (ως oracle):

```bash
cd ~/bank && git pull
for h in 192.168.178.231 192.168.178.232; do scp backup/nfs_client.sh backup/rman_setup_rac.sh backup/rman_backup.sh chris@$h: ; done
```

Στον **rac2** και μετά στον **rac1** (ως chris):

```bash
sudo bash ~/nfs_client.sh
sudo bash ~/rman_setup_rac.sh
```

και στον rac1 ένα πρώτο level 0 τώρα: `sudo bash ~/rman_setup_rac.sh --now`

Έλεγχος (rac1, ως oracle): `rman target /`, `list backup summary;`, `restore database validate;` — και
`ls -lh /backup/BANKRAC /backup/BANKRAC/logs`. Στον rac2 τα timers τρέχουν και γράφουν «another instance … backs up».

## 8. Η βάση του EM: EMCDB (em1)

Στο em1 ο δίσκος είναι τοπικός (`/backup`, χωρίς NFS), φάκελος `/backup/EMCDB`:

| Πότε | Τι |
|---|---|
| Κυριακή 03:30 | level 0 |
| Δευτέρα–Σάββατο 03:30 | level 1 cumulative |
| κάθε 4 ώρες (:30) | τα archived logs |

- Το `dbca` του `em_host.sh` έφτιαξε την EMCDB **χωρίς archive log**. Το `rman_setup_em.sh` το ανοίγει μία φορά:
  σταματά τον EM (`emctl stop oms -all`), κάνει restart τη βάση σε mount, `alter database archivelog`, την ανοίγει και
  ξεκινά ξανά τον EM. **Η κονσόλα του EM είναι κάτω για 5–10 λεπτά.** Αν δεν υπάρχει recovery area, βάζει
  `/u01/app/oracle/fast_recovery_area` (20 GB).
- Διορθώνει και το `oracle-em.service` για το SELinux (μέσα από το bash, όπως στο Data Guard), ώστε η βάση να ανεβαίνει
  μόνη της με το em1.

Από το **forms1** (ως oracle):

```bash
cd ~/bank && git pull
scp backup/rman_setup_em.sh backup/rman_backup.sh chris@192.168.178.236:
```

Στο **em1** (ως chris):

```bash
sudo bash ~/rman_setup_em.sh --now
```

Έλεγχος (em1, ως oracle): `export ORACLE_SID=EMCDB`, `rman target /`, `list backup summary;`,
`restore database validate;`. Και η κονσόλα: `https://em1.home.lan:7803/em`.

## 9. Δοκιμαστική επαναφορά: η BANK από τα backups, σε άλλο μηχάνημα

Το `restore database validate` (§5) δείχνει ότι τα backups **διαβάζονται**. Το `rman_restore_test.sh` κάνει ολόκληρη
την **επαναφορά**: φέρνει τη BANK από το `/backup/BANK` σε ένα αντίγραφο (`BKTEST`), την ανοίγει, μετρά τους κύριους
πίνακες κάθε PDB, και μετά σβήνει το αντίγραφο. Αυτή είναι η απόδειξη ότι τα backups φέρνουν πίσω τη βάση. Καλό είναι
να γίνεται μία φορά τον μήνα, και μετά από κάθε αλλαγή στα backups.

**Πού:** στον **db3**, που είναι στον i9 δίπλα στο em1 και έχει ήδη το Oracle home της BANK και το `/backup`. Όχι στον
db1, db2 (το script αρνείται). Το em1 μόνο αν έχει Oracle home της ίδιας έκδοσης με τη BANK (`ORACLE_HOME=…`). Θέλει ελεύθερο χώρο όσο τα datafiles της BANK και
περίπου 2 GB μνήμη. Ο standby του db3 συνεχίζει κανονικά.

Από το **forms1** (ως oracle):

```bash
cd ~/bank && git pull
scp backup/rman_restore_test.sh chris@192.168.178.223:
```

Στον **db3** (ως chris):

```bash
sudo install -m 755 ~/rman_restore_test.sh /usr/local/bin/
sudo -iu oracle /usr/local/bin/rman_restore_test.sh --check      # χώρος και μνήμη: «OK: there is room here»
sudo -iu oracle /usr/local/bin/rman_restore_test.sh              # η επαναφορά (17/12: 22 GB σε 13 λεπτά)
```

Στο τέλος πρέπει να γράψει `== RESTORE OK: BANK came back from /backup/BANK`, και πριν από αυτό κάθε PDB με τους
πίνακές του (`BANK.BK_ENTRY … rows, last id …`, `MM.MM_DOC`, `EE.EE_ENTRY`, `RV.RV_APPT`, …). Οι αριθμοί είναι της
στιγμής του τελευταίου archived log που έχει backup (το πολύ 4 ώρες πριν), οπότε μπορεί να είναι λίγο μικρότεροι από
της ζωντανής βάσης.

- `--check`: μόνο ο έλεγχος. Επαναφέρει το control file για να δει το μέγεθος των datafiles και το σβήνει.
- Άλλος δίσκος: `RESTORE_DIR=/u02/restore_test` (ποτέ στο `/backup`: εκεί είναι τα backups).
- Σε άλλη ώρα: `RESTORE_UNTIL='2026-12-16 18:00:00'` (point-in-time).
- `--keep`: το αντίγραφο μένει ανοιχτό για να το δεις (`ORACLE_SID=BKTEST sqlplus / as sysdba`). Μετά: `--drop`.
- `--drop`: σβήνει ένα αντίγραφο που έμεινε (από `--keep`, ή από μια εκτέλεση που σταμάτησε).

Το αντίγραφο **δεν το βλέπει κανείς** και **δεν πειράζει τίποτα**:

- δεν δηλώνεται σε listener, και τα triggers του είναι κλειστά. Χωρίς αυτά, ανοιχτό με RESETLOGS θα ήταν PRIMARY και θα
  άνοιγε τα `bank_rw`, `ee_rw`, `rv_rw` δίπλα στον standby. Επίσης δεν τρέχει jobs·
- το autobackup του control file του κλείνει πριν από οτιδήποτε. Αλλιώς, με το ίδιο DBID, θα έγραφε στο `/backup/BANK`·
- όλα του τα αρχεία (datafiles, logs, control file, archived logs) είναι στο `RESTORE_DIR`. Πριν ανοίξει, ελέγχει ότι
  κανένα δεν είναι αρχείο της BANK. Το σβήσιμο είναι `shutdown abort` και διαγραφή του φακέλου, **ποτέ `drop database`**:
  πριν από την επαναφορά, το control file του γράφει τα αρχεία της ίδιας της BANK·
- τα backups μόνο τα διαβάζει.

| Μήνυμα | Τι κάνεις |
|---|---|
| `NOT enough room` | άλλος δίσκος (`RESTORE_DIR=`) ή μεγαλύτερος δίσκος στον db3 |
| `no autobackup of the control file` | δεν έχει γίνει ακόμα backup: `rman_setup.sh --now` στον primary (§4) |
| `BKTEST already runs` / `… exists` | έμεινε αντίγραφο από πριν: `--drop` |
| `ORA-16072` στο άνοιγμα | το protection mode του Data Guard ήρθε με το control file· το script το γυρίζει σε MAXIMUM PERFORMANCE πριν ανοίξει (αν το βλέπεις, παλιά έκδοση του script) |
| `it did not open` / `did not start` | το τέλος του alert log φαίνεται, και ολόκληρο στο `~oracle/rman_restore_test.alert.log` |
| `RESTORE NOT OK` | ένα PDB δεν άνοιξε ή ένας πίνακας λείπει: το `ORA-` δίπλα του. Ξανά με `--keep` για να το δεις |
