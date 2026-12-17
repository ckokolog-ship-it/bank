# Το Oracle wallet του Forms: πώς το διαχειρίζομαι

17 Δεκεμβρίου 2026

## Τι είναι το wallet και πού βρίσκεται

Το wallet κρατά, κρυπτογραφημένους, τους κωδικούς των χρηστών της βάσης για τα Forms και τα Reports. Έτσι η σύνδεση γίνεται με `/@ALIAS` και κανένας κωδικός δεν γράφεται σε `formsweb.cfg`, `cgicmd.dat` ή σε σελίδα.

| Τι | Πού (στον forms1) |
| --- | --- |
| το wallet | `/u01/app/oracle/config/domains/forms_domain/config/fmwconfig/forms_wallet` (`cwallet.sso`, `ewallet.p12`) |
| `tnsnames.ora` (τα aliases) | `.../forms_domain/config/fmwconfig/tnsnames.ora` |
| `sqlnet.ora` | ίδιος φάκελος: `WALLET_LOCATION` δείχνει στο wallet, `SQLNET.WALLET_OVERRIDE = TRUE` |
| `TNS_ADMIN` | στο `default.env` των Forms = ο φάκελος `config/fmwconfig` |
| `mkstore` | `/u01/app/oracle/middleware/oracle_common/bin/mkstore` (θέλει Java: `JAVA_HOME`) |

Κάθε alias χρειάζεται **δύο** πράγματα: ένα credential στο wallet (χρήστης + κωδικός) και μια εγγραφή στο `tnsnames.ora` (πού είναι η βάση). Αν λείπει το ένα, η σύνδεση αποτυγχάνει.

## Τα aliases του wallet

| Alias | Χρήστης | Βάση / service | Το βάζει | Το χρησιμοποιεί |
| --- | --- | --- | --- | --- |
| `BK_DB` | `bank` | BANKPDB μέσω Data Guard | `forms/bk_wallet.sh` | Forms/Reports τράπεζας (`config=bank`) |
| `BK_RAC` | `bank` | BANKPDB στο RAC | `bk_wallet.sh` με `ALIAS=BK_RAC` | τράπεζα στο RAC |
| `MM_DB` | `mm` | MMPDB | `tools/linux/mm_wallet.sh` (mini market) | Forms/Reports του mini market |
| `PROPO_DB` | `propo` | PROPOPDB, service `propo_rw` | `bk_wallet.sh` με `ALIAS=PROPO_DB` | Forms του PROPO |
| `EE_DB` | `ee` | EEPDB | `bk_wallet.sh` με `ALIAS=EE_DB` | έσοδα–έξοδα |
| `RV_DB` | `rv` | RVPDB | `bk_wallet.sh` με `ALIAS=RV_DB` | ραντεβού |

Μετά το `bk_wallet.sh`, το `dg/apps_forms.sh` ξαναγράφει την εγγραφή του alias στο `tnsnames.ora` ώστε να δείχνει σε όλο το Data Guard (db1, db2, db3, dbdr). Έτσι μετά από switchover τα Forms βρίσκουν μόνα τους τον νέο primary.

## Η σειρά που ζητάει κωδικούς το mkstore

Το `mkstore` δεν λέει πάντα καθαρά *ποιον* κωδικό ζητάει. Η σειρά είναι:

| Ενέργεια | 1ος | 2ος | 3ος | 4ος |
| --- | --- | --- | --- | --- |
| νέο wallet (`-create`) | wallet | wallet (ξανά) | — | — |
| `-listCredential` | wallet | — | — | — |
| `-createCredential` | χρήστη βάσης | χρήστη βάσης (ξανά) | wallet | — |
| `-modifyCredential` | χρήστη βάσης | χρήστη βάσης (ξανά) | wallet | — |
| `bk_wallet.sh` όταν το alias υπάρχει ήδη | wallet (για τον έλεγχο) | χρήστη βάσης | χρήστη βάσης (ξανά) | wallet |
| `-deleteCredential` | wallet | — | — | — |

- **Κωδικός wallet**: ένας για όλο το wallet. Τον όρισες όταν φτιάχτηκε. Αν τον ξεχάσεις, το wallet δεν ανοίγει για αλλαγές: φτιάχνεις νέο και ξαναβάζεις όλα τα aliases.
- **Κωδικός χρήστη βάσης**: αυτός με τον οποίο μπαίνει ο χρήστης (π.χ. `propo`) στη βάση. Πρέπει να είναι ίδιος με τη βάση και με το Secret του k3s.

Αν μπερδέψεις τη σειρά, το mkstore μπορεί να αποθηκεύσει λάθος κωδικό χωρίς σφάλμα. Το καταλαβαίνεις μετά, από το ORA-01017.

## Συνηθισμένες εργασίες

Όλα στον forms1, ως `oracle`. Για τις εντολές με το χέρι:

```
MK=/u01/app/oracle/middleware/oracle_common/bin/mkstore
W=/u01/app/oracle/config/domains/forms_domain/config/fmwconfig/forms_wallet
```

| Θέλω να… | Εντολή |
| --- | --- |
| δω ποια aliases υπάρχουν | `$MK -wrl $W -listCredential` |
| αλλάξω τον κωδικό ενός alias (π.χ. άλλαξε στη βάση) | `cd ~/bank && ALIAS=PROPO_DB DBUSER=propo SERVICE=propo_rw bash forms/bk_wallet.sh` (κάνει `modifyCredential`) ή `$MK -wrl $W -modifyCredential PROPO_DB propo` |
| προσθέσω νέο alias | `ALIAS=… DBUSER=… SERVICE=… SECTION=… bash forms/bk_wallet.sh` (κάνει `createCredential`, tnsnames, ενότητα στο `formsweb.cfg`, κλειδί στο `cgicmd.dat`) |
| στρέψω ένα alias σε όλο το Data Guard | `ALIAS=PROPO_DB SERVICE=propo_rw CHECK=propo_ticket bash dg/apps_forms.sh` |
| σβήσω ένα alias | `$MK -wrl $W -deleteCredential <ALIAS>` |

Μετά από κάθε αλλαγή, **μία φορά ως chris**: `sudo systemctl restart weblogic-forms`. Το WLS\_REPORTS διαβάζει το wallet και το `sqlnet.ora` μόνο όταν ξεκινά.

Σειρά όταν αλλάζει κωδικός χρήστη:

1. Στη βάση: `password <χρήστης>` (στο PDB του, ως sysdba).
2. Στο Secret του k3s (`docs/ODIGIES_KODIKOI.md` §3).
3. Στο wallet: `bk_wallet.sh` όπως παραπάνω.
4. `sudo systemctl restart weblogic-forms` και έλεγχος.

## Έλεγχος και σφάλματα

Έλεγχος ενός alias, ως oracle στον forms1:

```
export TNS_ADMIN=/u01/app/oracle/config/domains/forms_domain/config/fmwconfig
sqlplus /@PROPO_DB
```

Αν μπει χωρίς να ζητήσει κωδικό, το alias είναι σωστό. Για να βρεις αν φταίει ο κωδικός ή το wallet, δοκίμασε πρώτα τον χρήστη χωρίς wallet: `sqlplus propo@//192.168.178.221:1521/propo_rw`.

| Σφάλμα | Τι σημαίνει | Τι κάνω |
| --- | --- | --- |
| ORA-01017 | ο κωδικός στο wallet δεν ταιριάζει με της βάσης | ξανά `bk_wallet.sh` (modifyCredential) με τη σωστή σειρά κωδικών |
| ORA-12154 | το alias δεν υπάρχει στο `tnsnames.ora` ή λάθος `TNS_ADMIN` | `grep -i PROPO_DB $TNS_ADMIN/tnsnames.ora`, μετά `apps_forms.sh` |
| ORA-12514 | η βάση δεν έχει αυτό το service (π.χ. `propo_rw` μόνο στον primary) | `show configuration` στο Data Guard, `lsnrctl services` στον primary |
| ORA-00257 | η βάση είναι κολλημένη (γέμισε η FRA), όχι πρόβλημα wallet | δες το doc «Βάσεις, χρήστες και διευθύνσεις», ενότητα ελέγχων |
| `/@ALIAS` ζητάει κωδικό | λείπει credential για αυτό το alias ή λάθος `sqlnet.ora` | `$MK -wrl $W -listCredential`, `grep WALLET $TNS_ADMIN/sqlnet.ora` |
| το mkstore βγάζει «wrong password» | λάθος κωδικός **wallet** | δεν αλλάζει τίποτα· ξανά με τον σωστό |

## Ασφάλεια και backup

- Κωδικοί **ποτέ** σε chat, email, αρχεία, git ή doc. Μπαίνουν μόνο στις ερωτήσεις του mkstore.
- Ο φάκελος `forms_wallet` ανήκει στον oracle με δικαιώματα `600` στα αρχεία (`ls -l $W`). Μην τον κάνεις αναγνώσιμο από άλλους χρήστες.
- Το `cwallet.sso` ανοίγει **χωρίς** κωδικό (auto-login). Όποιος το αντιγράψει μπορεί να μπει στις βάσεις, οπότε το backup του φυλάγεται όσο και ένας κωδικός.
- Backup πριν από αλλαγές: `cp -p $W/cwallet.sso $W/cwallet.sso.$(date +%F).bak` και το ίδιο για το `ewallet.p12`. Τα `bk_wallet.sh` και `apps_forms.sh` κρατούν ήδη `.bak` για το `tnsnames.ora`, το `sqlnet.ora` και τα config.
- Τα αρχεία του wallet και τα `.bak` δεν μπαίνουν ποτέ στο repo.
- Αν υποψιαστείς ότι διέρρευσε το wallet: άλλαξε τους κωδικούς των χρηστών στη βάση και ξαναβάλε τους στο wallet και στα Secrets του k3s.
