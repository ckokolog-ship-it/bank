# Οδηγίες: έλεγχος των backups και σβήσιμο με το χέρι

Συμπλήρωμα του [ODIGIES_BACKUP](ODIGIES_BACKUP.md), που περιγράφει πώς στήθηκαν τα backups. Εδώ είναι **τι κοιτάς**
για να ξέρεις ότι τα backups είναι εντάξει, και **πώς σβήνεις** backups με το χέρι, χωρίς να χαλάσεις τίποτα.

| Βάση | Πού τρέχουν οι εντολές (ως oracle) | Φάκελος | Timers |
|---|---|---|---|
| BANK | **db1** (ο primary· μετά από switchover ο db2) | `/backup/BANK` | `rman-bank-*` |
| BANKRAC | **rac1** (ή rac2 όταν ο rac1 είναι κάτω) | `/backup/BANKRAC` | `rman-bankrac-*` |
| EMCDB | **em1** (`export ORACLE_SID=EMCDB`) | `/backup/EMCDB` | `rman-emcdb-*` |

Όλα γίνονται ως `/ as sysdba` και `rman target /`. Δεν χρειάζεται κωδικός.

---

## 1. Με μία εντολή: `rman_status.sh`

Μόνο διαβάζει, δεν αλλάζει τίποτα. Βρίσκει μόνο του σε ποιο μηχάνημα είναι και ποια βάση έχει.

Μία φορά, από το **forms1** (ως oracle):

```bash
cd ~/bank && git pull
for h in 192.168.178.221 192.168.178.222 192.168.178.231 192.168.178.232 192.168.178.236; do scp backup/rman_status.sh chris@$h: ; done
```

και σε κάθε μηχάνημα (ως chris): `sudo install -m 755 ~/rman_status.sh /usr/local/bin/rman_status.sh`

Μετά, όποτε θες (ως chris):

```bash
sudo -iu oracle /usr/local/bin/rman_status.sh              # η εικόνα σε λίγα δευτερόλεπτα
sudo -iu oracle /usr/local/bin/rman_status.sh --validate   # και διαβάζει τα backups σαν restore (λίγα λεπτά)
```

Με όλη τη διαδρομή, γιατί στο login του oracle το `PATH` δεν περιέχει το `/usr/local/bin` (το `.bash_profile`
του oracle βάζει μόνο το Oracle home).

Τι δείχνει:

| Ενότητα | Τι πρέπει να βλέπεις |
|---|---|
| ο ρόλος | `PRIMARY` (στον db2: `PHYSICAL STANDBY`) |
| το τελευταίο backup κάθε είδους | level 0: έως 7 ημέρες· level 1: έως 1 ημέρα· archived logs: έως 4–5 ώρες |
| archived logs χωρίς backup | λίγα, των τελευταίων ωρών· το «hours, the oldest» κάτω από 5 |
| το recovery area | `used_gb` αρκετά κάτω από το `limit_gb` |
| `report need backup` | καμία γραμμή κάτω από τον τίτλο: όλα καλύπτονται από το παράθυρο των 7 ημερών |
| `report obsolete` | ό,τι θα σβήσει το επόμενο `delete obsolete` (λίγα ή κανένα: σβήνονται μετά από κάθε backup) |
| ο φάκελος | το μέγεθος, ο ελεύθερος χώρος του `/backup`, τα τελευταία logs, «no FAILED in the logs» |

## 2. Οι έλεγχοι ένας ένας

### Τα timers και τα logs (ως chris)

```bash
systemctl list-timers 'rman-*' --no-pager                    # πότε τρέχει το επόμενο
systemctl status 'rman-bank@*' --no-pager                     # (rman-bankrac@*, rman-emcdb@*)
journalctl -u rman-bank@level0 -n 50 --no-pager               # το τελευταίο level 0
ls -lt /backup/*/logs/*.log | head -20                         # όλα τα logs, με τη σειρά (στο em1)
grep -l FAILED /backup/*/logs/*.log                            # αν απέτυχε κάποιο (καμία γραμμή: όλα καλά)
ls /backup/*/logs/*level0*                                     # τα level 0 (Κυριακή)
```

Τα logs του **rac2** και του **db2** είναι μικρά: εκεί το backup δεν γίνεται («another instance … backs up», «the standby:
the backups are taken on the primary»). Είναι σωστό.

### Οι εργασίες του RMAN (SQL)

```sql
set lines 200 pages 100
col start_time for a16
col end_time for a16
col size for a10
select input_type, status, to_char(start_time, 'YYYY-MM-DD HH24:MI') start_time,
       to_char(end_time, 'YYYY-MM-DD HH24:MI') end_time, round(elapsed_seconds / 60, 1) min,
       output_bytes_display "size"
  from v$rman_backup_job_details
 where start_time > sysdate - 2
 order by start_time;
```

Το `status` πρέπει να είναι `COMPLETED`. Αν δεις `FAILED` ή `COMPLETED WITH ERRORS`, κοίτα το log της ίδιας ώρας στο
`/backup/<βάση>/logs`.

### Τα archived logs χωρίς backup (SQL)

```sql
select thread#, sequence#, to_char(first_time, 'YYYY-MM-DD HH24:MI') first_time,
       round(blocks * block_size / 1048576) mb, name
  from v$archived_log
 where backup_count = 0 and deleted = 'NO' and status = 'A' and standby_dest = 'NO'
 order by thread#, sequence#;
```

### Μέσα από το RMAN (`rman target /`)

| Εντολή | Τι δείχνει |
|---|---|
| `list backup summary;` | όλα τα backups, ένα ανά γραμμή (`B 0` level 0, `B 1` level 1, `B A` archived logs, `B F` control file / spfile) |
| `list backup of database completed after 'sysdate-1';` | τα backups της βάσης του τελευταίου 24ώρου |
| `list backup of archivelog all completed after 'sysdate-1';` | τα backups των archived logs του τελευταίου 24ώρου |
| `list archivelog all;` | τα archived logs που υπάρχουν στον δίσκο |
| `report need backup;` | ό,τι **δεν** καλύπτεται από το παράθυρο των 7 ημερών (πρέπει να είναι κενό) |
| `report obsolete;` | ό,τι δεν χρειάζεται πια (θα το σβήσει το `delete obsolete`) |
| `restore database preview;` | ποια backups θα χρειάζονταν για restore τώρα (χωρίς να διαβάσει τίποτα) |
| `restore database validate;` | **διαβάζει** τα backups σαν restore, χωρίς να γράψει τίποτα (λίγα λεπτά) |
| `restore archivelog from time 'sysdate-1' validate;` | το ίδιο για τα archived logs |
| `crosscheck backup;` | ελέγχει ότι τα αρχεία που ξέρει το RMAN υπάρχουν στον δίσκο (όσα λείπουν: `EXPIRED`) |
| `list expired backup;` | όσα το RMAN ξέρει αλλά δεν υπάρχουν πια στον δίσκο |
| `show all;` | οι ρυθμίσεις (retention, autobackup, συμπίεση, deletion policy) |

Ο πιο σημαντικός έλεγχος είναι το **`restore database validate`**: ένα backup που δεν διαβάζεται δεν είναι backup.
Κάν' το μία φορά την εβδομάδα, π.χ. τη Δευτέρα, μετά το level 0 της Κυριακής.

Στον Enterprise Manager: η βάση → **Availability → Backup & Recovery → Backup Reports**.

## 3. Σβήσιμο με το χέρι

### Ο κανόνας

**Πάντα μέσα από το RMAN, ποτέ με `rm`.** Το RMAN ξέρει ποια backups χρειάζονται για restore. Ένα `rm` αφήνει το RMAN
να πιστεύει ότι τα αρχεία υπάρχουν, και μπορεί να σβήσεις το level 0 που χρειάζονται τα level 1 που κρατάς.

Τρέχεις τις εντολές στη βάση που παίρνει τα backups: **db1** (BANK), **rac1** (BANKRAC), **em1** (EMCDB), ως oracle,
στο `rman target /`.

Πριν από κάθε σβήσιμο, δες τι θα σβηστεί, με την ίδια εντολή χωρίς `noprompt`. Το RMAN τα δείχνει και ρωτά
`Do you really want to delete the above objects (enter YES or NO)?`. Απαντάς `NO` αν κάτι δεν σου αρέσει.

### Οι συνηθισμένες περιπτώσεις

| Θέλεις να σβήσεις | Εντολή |
|---|---|
| ό,τι δεν χρειάζεται πια για τις 7 ημέρες (αυτό γίνεται ήδη μετά από κάθε backup) | `delete obsolete;` |
| για χώρο, μία φορά: ό,τι δεν χρειάζεται για τις 3 τελευταίες ημέρες | `delete obsolete recovery window of 3 days;` |
| τα backups που έγιναν πριν από 10 ημέρες | `delete backup completed before 'sysdate-10';` |
| ένα συγκεκριμένο backup set (ο αριθμός από το `list backup summary`) | `delete backupset 123;` |
| ένα backup με το tag του | `delete backup tag 'TAG20261128T224204';` |
| τα backups των archived logs πριν από 7 ημέρες | `delete backup of archivelog all completed before 'sysdate-7';` |
| τα archived logs του δίσκου που έχουν ήδη backup | `delete archivelog all backed up 1 times to device type disk;` |
| τα archived logs με backup, παλαιότερα από μία ημέρα | `delete archivelog until time 'sysdate-1' backed up 1 times to device type disk;` |

**Στη BANK (Data Guard)**, τα archived logs σβήνονται μόνο αν έχουν **και** backup **και** έχουν εφαρμοστεί στον
standby (`configure archivelog deletion policy`). Αν το RMAN γράψει `RMAN-08137: archived log not deleted, needed for
standby`, είναι σωστό: ο db2 δεν τα έχει εφαρμόσει ακόμα. **Μην** χρησιμοποιήσεις `delete force` για να τα σβήσεις,
γιατί ο standby θα μείνει πίσω χωρίς τρόπο να τα πάρει. Πρώτα κοίτα αν ο db2 τρέχει
(`echo "show configuration" | dgmgrl -silent /`).

### Αν κάποιος έσβησε αρχεία με `rm` (ή χάθηκε ο δίσκος)

```
crosscheck backup;
crosscheck archivelog all;
list expired backup;
delete expired backup;
delete expired archivelog all;
report need backup;
```

Το `crosscheck` σημειώνει ως `EXPIRED` ό,τι λείπει από τον δίσκο, και το `delete expired` το βγάζει από τη λίστα του
RMAN. Αν μετά το `report need backup` δείχνει γραμμές, πάρε αμέσως ένα level 0 (ως chris):

```bash
sudo systemctl start rman-bank@level0          # στον db1· rman-bankrac@level0 στον rac1, rman-emcdb@level0 στο em1
```

### Τα logs των backups

Σβήνονται μόνα τους μετά από 30 ημέρες. Με το χέρι, στο em1 (ως oracle):

```bash
find /backup/*/logs -name '*.log' -mtime +14 -print          # ποια είναι παλαιότερα από 14 ημέρες
find /backup/*/logs -name '*.log' -mtime +14 -delete         # και τα σβήνεις
```

Τα logs μπορείς να τα σβήνεις με `find` / `rm`, γιατί δεν είναι backups: το RMAN δεν τα ξέρει.

## 4. Αν γεμίσει ο δίσκος των backups

Κάνε τα βήματα με τη σειρά, και μετά από κάθε βήμα δες τον χώρο με `df -h /backup` στο em1:

1. `delete obsolete;` και στις τρεις βάσεις (db1, rac1, em1).
2. Τα logs: `find /backup/*/logs -name '*.log' -mtime +7 -delete`.
3. Μία φορά, μικρότερο παράθυρο: `delete obsolete recovery window of 3 days;`. Αυτό σβήνει μόνο αυτή τη φορά, και
   δεν αλλάζει τη ρύθμιση: τα επόμενα backups κρατούν πάλι 7 ημέρες.
4. Αν δεν φτάνει, πρέπει μεγαλύτερος δίσκος:
   - σβήσε το em1 και άλλαξε το μέγεθος του `em1-backup.vdi` στον i9 (`VBoxManage modifymedium disk … --resize`)·
   - μετά, στο em1, τρέξε `sudo xfs_growfs /backup`.

**Αν γεμίσει το recovery area** μιας βάσης (`ORA-19809`, `ORA-19804`, `ORA-00257: archiver error`), η βάση σταματά να
γράφει. Πρώτα παίρνεις backup των archived logs, και μετά τα σβήνεις:

```bash
sudo systemctl start rman-bank@arch            # (rman-bankrac@arch, rman-emcdb@arch)
```

και στο `rman target /`: `delete archivelog all backed up 1 times to device type disk;`
