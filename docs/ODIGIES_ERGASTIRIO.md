# Το εργαστήριο: χάρτης, APIs, Forms και στήσιμο των περιβαλλόντων Oracle

Ένα κείμενο για όλο το εργαστήριο. Δείχνει τι τρέχει πού, πώς μιλάς με κάθε εφαρμογή, και με ποια σειρά στήνονται
τα περιβάλλοντα Oracle. Τις λεπτομέρειες τις έχουν οι αναλυτικές οδηγίες κάθε κομματιού. Εδώ υπάρχει ο σύνδεσμος
προς αυτές και τα βασικά.

**Περιεχόμενα**

1. [Τα μηχανήματα](#1-τα-μηχανήματα)
2. [Οι βάσεις](#2-οι-βάσεις)
3. [Οι εφαρμογές και οι θύρες](#3-οι-εφαρμογές-και-οι-θύρες)
4. [Τα APIs στο k3s](#4-τα-apis-στο-k3s)
5. [Οι Forms και οι κλήσεις τους στη βάση](#5-οι-forms-και-οι-κλήσεις-τους-στη-βάση)
6. [Το στήσιμο των περιβαλλόντων Oracle, με τη σειρά](#6-το-στήσιμο-των-περιβαλλόντων-oracle-με-τη-σειρά)
7. [Οι κωδικοί: πού βρίσκεται ο καθένας](#7-οι-κωδικοί-πού-βρίσκεται-ο-καθένας)
8. [Ο έλεγχος της ημέρας](#8-ο-έλεγχος-της-ημέρας)
9. [Προβλήματα που έχουμε ήδη δει](#9-προβλήματα-που-έχουμε-ήδη-δει)
10. [Μετά από διακοπή ρεύματος](#10-μετά-από-διακοπή-ρεύματος)
11. [Το DR site: οι εφαρμογές (appdr)](#11-το-dr-site-οι-εφαρμογές-appdr)
12. [Η πλήρης δοκιμή DR: όλα στο DR site και πίσω](#12-η-πλήρης-δοκιμή-dr-όλα-στο-dr-site-και-πίσω)
13. [Μετά από merge: όλα μαζί (`k8s/lab_update.sh`)](#13-μετά-από-merge-όλα-μαζί-k8slab_updatesh)

---

## 1. Τα μηχανήματα

Τα VMs τρέχουν σε VirtualBox, σε δύο υπολογιστές με Windows:

| Υπολογιστής | IP | VMs | Άλλα |
|---|---|---|---|
| **lenovo-p51** | 192.168.178.54 | **forms1** (το VM «OracleLinux9»), **db1**, **db2**, **k3s1**, **k3s2**, **k3s3** | Ollama, το LLM του βοηθού ταμία (θύρα 11434· [ODIGIES_AI §7](ODIGIES_AI.md)) |
| **i9** | | **em1**, **rac1**, **rac2**, **db3** | ο δίσκος των backups (`D:\Oracle\backup\em1-backup.vdi`, [ODIGIES_BACKUP §1](ODIGIES_BACKUP.md)) |
| **DR site** (άλλο σπίτι) | 192.168.182.47 | **racdr**, **dbdr** | στο δίκτυο 192.168.182.x, ενωμένο με το lab από το IPsec των δύο FRITZ!Box ([ODIGIES_RAC §10](ODIGIES_RAC.md)) |

Τα backups των βάσεων του lenovo (db1, db2) γράφονται στον δίσκο του i9. Έτσι, αν χαλάσει ο lenovo, τα backups δεν
χάνονται μαζί με τις βάσεις. Τα VMs ανοίγουν και κλείνουν από τον VirtualBox Manager του κάθε υπολογιστή (στον
lenovo και με TightVNC).

| Μηχάνημα | IP | Τι τρέχει | Οδηγίες |
|---|---|---|---|
| **forms1** | 192.168.178.200 | WebLogic με Forms και Reports 14, η βάση FREE (`FREEPDB1`), Docker (εκεί χτίζονται τα images), ο observer του Data Guard | [ODIGIES_FORMS](ODIGIES_FORMS.md), [ODIGIES_DG §9](ODIGIES_DG.md) |
| **db1** | 192.168.178.221 | η βάση **BANK**, συνήθως primary του Data Guard (`BANK_DB1`) | [ODIGIES_DG](ODIGIES_DG.md) |
| **db2** | 192.168.178.222 | η βάση **BANK**, συνήθως standby (`BANK_DB2`), Active Data Guard | [ODIGIES_DG](ODIGIES_DG.md) |
| **rac1**, **rac2** | 192.168.178.231, .232 | η RAC βάση **BANKRAC** (Grid Infrastructure, ASM: `+DATA`, `+RECO`) | [ODIGIES_RAC](ODIGIES_RAC.md) |
| rac-scan | 192.168.178.235 | το όνομα SCAN του RAC (`rac-scan.home.lan`) | |
| **em1** | 192.168.178.236 | Enterprise Manager 24ai και η βάση του (**EMCDB**). Έχει και τον δίσκο των backups (`/backup`, NFS) | [ODIGIES_EM](ODIGIES_EM.md), [ODIGIES_BACKUP](ODIGIES_BACKUP.md) |
| **db3** | 192.168.178.223 | standby της BANK για DR (ASYNC), στον i9 | [ODIGIES_DG §15](ODIGIES_DG.md) |
| **racdr** | 192.168.182.231 | standby της BANKRAC (single instance, ASYNC), στο DR site | [ODIGIES_RAC §10](ODIGIES_RAC.md) |
| **dbdr** | 192.168.182.221 | standby της BANK (ASYNC), στο DR site | [ODIGIES_DG §16](ODIGIES_DG.md) |
| **k3s1**, **k3s2**, **k3s3** | 192.168.178.211, .212, .213 | το cluster του k3s (k3s1: ο server) με όλες τις εφαρμογές web | [ODIGIES_K8S](ODIGIES_K8S.md) |

Όλα τα μηχανήματα έχουν Oracle Linux. Ο χρήστης σύνδεσης είναι ο **chris**, και τα scripts τρέχουν με `sudo`. Ο
χρήστης **oracle** (uid 54321 σε όλα) δεν έχει `sudo`.

## 2. Οι βάσεις

| Βάση | Πού | PDBs | Υπηρεσίες (για σύνδεση) | Ποιος τη χρησιμοποιεί |
|---|---|---|---|---|
| **BANK** (Data Guard) | db1 / db2 | `BANKPDB` | `bank_rw` (στον primary), `bank_ro` (στον standby) | η τράπεζα: φόρμες, bk-api, ATM, reports |
| | | `PROPOPDB` | `propo_rw` | PROPO στο k3s (Αποθήκευση στη βάση, auth) |
| | | `MMPDB` | `mm_rw`, `mm_ro` | mini market: φόρμες, mm-api στο k3s |
| | | `EEPDB` | `ee_rw` | έσοδα–έξοδα: ee-api στο k3s (χρήστης EE) |
| | | `RVPDB` | `rv_rw` | ραντεβού ιατρείου: rv-api στο k3s (χρήστης RV), και τα αρχεία των ασθενών (ακτινογραφίες, βίντεο, PDF) μέσα στη βάση |
| **BANKRAC** | rac1 / rac2 | `BANKPDB` | `bank_rac` (`rac-scan.home.lan:1521`) | η τράπεζα στο RAC |
| **EMCDB** | em1 | `EMREP` | | το repository του Enterprise Manager |
| **FREE** | forms1 | `FREEPDB1` | | τα schemas του WebLogic (RCU) και η αρχική βάση της τράπεζας |
| PostgreSQL 16 | k3s (`cafe-db`) | | `cafe-db:5432` μέσα στο cluster | Cafe POS |

Η σύνδεση στο Data Guard δίνει **και τους δύο** hosts, με τη σειρά. Έτσι απαντά όποιος είναι primary, χωρίς αλλαγή
μετά από switchover ή failover:

```
(DESCRIPTION=(CONNECT_TIMEOUT=5)(RETRY_COUNT=20)(RETRY_DELAY=3)
  (ADDRESS_LIST=(LOAD_BALANCE=off)(FAILOVER=on)
    (ADDRESS=(PROTOCOL=TCP)(HOST=192.168.178.221)(PORT=1521))
    (ADDRESS=(PROTOCOL=TCP)(HOST=192.168.178.222)(PORT=1521)))
  (CONNECT_DATA=(SERVICE_NAME=bank_rw)))
```

Η ίδια μορφή ισχύει για τις `propo_rw`, `mm_rw`, `ee_rw` και `rv_rw` ([ODIGIES_DG §11–14](ODIGIES_DG.md)).

## 3. Οι εφαρμογές και οι θύρες

Στο k3s κάθε εφαρμογή ανοίγει τη θύρα της σε **κάθε** κόμβο (ServiceLB), οπότε δουλεύει από .211, .212 και .213.

| Εφαρμογή | Διεύθυνση | Στο k3s | Βάση | Repo |
|---|---|---|---|---|
| **Τράπεζα** (σελίδες, REST, ATM) | `http://192.168.178.211/` (θύρα 80, Traefik) | namespace `bank` | BANK (`bank_rw`) | bank |
| **PROPO** | `http://192.168.178.211:3000/` | namespace `propo` | BANK (`propo_rw`) | PROPOApplication |
| **Mini market** | `http://192.168.178.211:8300/` | namespace `mm` | BANK (`mm_rw`) | mini-market |
| **Cafe POS** | `http://192.168.178.211:8100/` | namespace `cafe` | PostgreSQL στο cluster | cafe-pos |
| **WheelLab** | `http://192.168.178.211:8200/` | namespace `wheellab` | καμία | WheelLab |
| **Έσοδα–έξοδα** | `http://192.168.178.211:8600/` | namespace `ee` | BANK (`ee_rw`) | esoda-exoda |
| **Ραντεβού** (ιατρείο) | `http://192.168.178.211:8700/web/` | namespace `rv` | BANK (`rv_rw`) | ranteuou |
| Forms (τράπεζα) | `http://forms1.home.lan:9001/forms/frmservlet?config=bank&form=BK_MAIN` | | BANK | bank |
| Forms (mini market) | `http://forms1.home.lan:9001/forms/frmservlet?config=mm&form=MM_MAIN` | | BANK (`MM_DB` → `mm_rw`) | mini-market |
| Reports | `http://forms1.home.lan:9012/reports/rwservlet?bank` (και `?mm`) | | | bank, mini-market |
| Enterprise Manager | `https://em1.home.lan:7803/em` (χρήστης SYSMAN) | | EMCDB | bank (`em/`) |

Κάθε εφαρμογή στο k3s ανεβαίνει με τον ίδιο τρόπο. Στο **forms1** το `ship.sh` χτίζει το image με Docker και το
στέλνει σε κάθε κόμβο. Στο **k3s1** το `deploy.sh <tag>` το εφαρμόζει. Tag είναι το commit.

| Εφαρμογή | forms1 (chris) | k3s1 (chris) |
|---|---|---|
| Τράπεζα | `sudo -iu oracle git -C bank pull && sudo ~oracle/bank/k8s/ship_image.sh` | `sudo ~/bank-k8s/deploy.sh <tag>` |
| PROPO | `sudo -iu oracle git -C PROPOApplication pull && sudo ~oracle/PROPOApplication/k3s/ship.sh` | `sudo ~/propo-k3s/deploy.sh <tag>` |
| Mini market | `sudo -iu oracle git -C mini-market pull && sudo ~oracle/mini-market/k3s/ship.sh` | `sudo ~/mm-k3s/deploy.sh <tag>` |
| Cafe POS | `cd ~/cafe-pos && git pull && sudo ./k3s/ship.sh` | `sudo ~/cafe-k3s/deploy.sh <tag>` |
| WheelLab | `cd ~/wheellab && git pull && sudo ./k3s/ship.sh` | `sudo ~/wheellab-k3s/deploy.sh <tag>` |
| Έσοδα–έξοδα | `sudo -iu oracle git -C esoda-exoda pull && sudo ~oracle/esoda-exoda/k3s/ship.sh` | `sudo ~/ee-k3s/deploy.sh <tag>` |
| Ραντεβού | `sudo -iu oracle git -C ranteuou pull && sudo ~oracle/ranteuou/k3s/ship.sh` | `sudo ~/rv-k3s/deploy.sh <tag>` |

Στο forms1 η τράπεζα, το PROPO, το mini market, τα έσοδα–έξοδα και τα ραντεβού είναι στο σπίτι του **oracle** (`~oracle/...`): το `git pull` γίνεται
ως oracle, και το `ship.sh` από τον **chris** με `sudo` και όλη τη διαδρομή (ο oracle δεν έχει `sudo`). Το Cafe POS και
το WheelLab είναι στο σπίτι του chris. Το connect string της βάσης είναι στο `deploy.sh`, που το φέρνει στο k3s1 το
`ship.sh`: μετά από μια αλλαγή του, πάντα `ship` και μετά `deploy`.

Συνήθως όλα αυτά τα κάνει μία εντολή, το `lab_update` (§13).

Κάθε `deploy.sh` έχει επίσης `--status` (τα pods και σε ποιον κόμβο τρέχουν) και `--undo` (επιστροφή στην
προηγούμενη έκδοση).

## 4. Τα APIs στο k3s

Όλα μιλούν JSON. Όλα έχουν `GET /api/health` χωρίς σύνδεση. Οι εφαρμογές με χρήστες θέλουν πρώτα
`POST /api/auth/login`, και μετά κάθε κλήση με `Authorization: Bearer <token>`.

| Εφαρμογή | Login | Το token στην απάντηση | Διάρκεια | Πλήρης αναφορά |
|---|---|---|---|---|
| Τράπεζα | `POST /api/auth/login {username, password}` | `token` | 12 ώρες | [ODIGIES_WEB §5](ODIGIES_WEB.md) |
| PROPO | `POST /api/auth/login {username, password}` (με 2FA και `/api/auth/mfa`) | `accessToken` | 15 λεπτά (`/api/auth/refresh`) | PROPOApplication: `docs/API_REFERENCE.md`, `docs/AUTH.md`, και ζωντανά στο `/docs` |
| Mini market | `POST /api/auth/login {username, password}` | `token` | 12 ώρες | mini-market: `docs/ODIGIES_REST.md` |
| Cafe POS | `POST /api/auth/login {username, password}` ή `POST /api/auth/pin` | `token` | 12 ώρες | cafe-pos: `server/src/main/java/cafe/App.java` (οι διαδρομές) |
| WheelLab | χωρίς login | | | WheelLab: `docs/api.md` |
| Έσοδα–έξοδα | `POST /api/auth/login {username, password}` (ο κωδικός ελέγχεται στο bk-api) | `token` | 12 ώρες | esoda-exoda: `docs/ODIGIES.md`, `api/.../Api.java` (οι διαδρομές) |
| Ραντεβού | `POST /api/auth/login {username, password}` (ο κωδικός ελέγχεται στο bk-api) | `token` | 12 ώρες από την τελευταία χρήση | ranteuou: `docs/ODIGIES.md` §9, `api/src/main/java/rv/api/Api.java` |

### Ένα παράδειγμα με κάθε εφαρμογή

Ο κωδικός ζητείται χωρίς να φαίνεται, και δεν γράφεται στην εντολή ή στο history:

```bash
login() {  # login <διεύθυνση> <χρήστης> <πεδίο του token>
  local pw; read -rsp "κωδικός του $2: " pw; echo
  printf '{"username":"%s","password":"%s"}' "$2" "$pw" \
    | curl -s -X POST "$1/api/auth/login" -H 'Content-Type: application/json' --data-binary @- \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['$3'])"
}

# Τράπεζα: η εργάσιμη ημέρα και 5 πελάτες
T=$(login http://192.168.178.211 admin token)
curl -s http://192.168.178.211/api/day -H "Authorization: Bearer $T"
curl -s "http://192.168.178.211/api/customers?limit=5" -H "Authorization: Bearer $T"

# PROPO: τα αποθηκευμένα δελτία (σελίδες των 50)
T=$(login http://192.168.178.211:3000 chris accessToken)
curl -s "http://192.168.178.211:3000/api/store/tickets?start=0&size=50" -H "Authorization: Bearer $T"

# Mini market: είδη και το ταμείο T1
T=$(login http://192.168.178.211:8300 admin token)
curl -s "http://192.168.178.211:8300/api/items?q=γάλα&limit=10" -H "Authorization: Bearer $T"
curl -s http://192.168.178.211:8300/api/pos/T1 -H "Authorization: Bearer $T"

# Cafe POS: η σάλα και οι ανοιχτές παραγγελίες
T=$(login http://192.168.178.211:8100 admin token)
curl -s http://192.168.178.211:8100/api/floor -H "Authorization: Bearer $T"
curl -s http://192.168.178.211:8100/api/orders/open -H "Authorization: Bearer $T"

# WheelLab: χωρίς login (τα σώματα των POST: docs/api.md του WheelLab)
curl -s http://192.168.178.211:8200/api/health

# Έσοδα–έξοδα: οι εγγραφές του μήνα και οι αναφορές της χρονιάς (χρήστης του bank, με ρόλο εδώ)
T=$(login http://192.168.178.211:8600 chris token)
curl -s "http://192.168.178.211:8600/api/entries?from=2026-12-01&to=2026-12-31" -H "Authorization: Bearer $T"
curl -s "http://192.168.178.211:8600/api/reports?year=2026" -H "Authorization: Bearer $T"

# Ραντεβού: το πρόγραμμα της ημέρας και οι ασθενείς του demo (χρήστης του bank, με ρόλο εδώ)
T=$(login http://192.168.178.211:8700 chris token)
curl -s "http://192.168.178.211:8700/api/agenda?from=2026-12-14&to=2026-12-15" -H "Authorization: Bearer $T"
curl -s "http://192.168.178.211:8700/api/clients?q=lab" -H "Authorization: Bearer $T"
```

### Τράπεζα (`bk-api`, θύρα 80)

| Ομάδα | Κλήσεις |
|---|---|
| Σύνδεση | `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/auth/me` |
| Ημέρα | `GET /api/day`, `POST /api/day/close` (M), `GET /api/check` |
| Πελάτες | `GET /api/customers?q=&limit=&offset=`, `GET /api/customers/{id}`, `POST /api/customers`, `POST /api/customers/{id}` |
| Λογαριασμοί | `GET /api/accounts`, `GET /api/accounts/{id}`, `POST /api/accounts`, `…/holders`, `…/status`, `…/od-limit`, `…/close`, `…/branch`, `…/statement?from=&to=`, `…/interest`, `…/limits` |
| Κινήσεις | `POST /api/movements {kind: DEP, WDR, TRF, OUT, INC}`, `GET /api/entries/{id}`, `POST /api/entries/{id}/reverse` |
| Προϊόντα | `GET /api/products`, `POST /api/products/{code}/rates`, `…/currencies` |
| Δάνεια | `GET /api/loans`, `GET /api/loans/{id}`, `GET /api/loans/quote`, `POST /api/loans`, `…/prepay`, `…/payoff` |
| Νομίσματα | `GET /api/fx`, `GET /api/fx/{code}`, `GET /api/fx/convert`, `POST /api/fx`, `POST /api/fx/{code}/rates` |
| Υποκαταστήματα, ATM | `GET /api/branches`, `POST /api/branches`, `POST /api/atms/{code}/branch`, και οι σελίδες του ATM στο `/atm/` |
| Κανόνες, χρήστες | `GET/POST /api/rules`, `GET/POST /api/users` (ADMIN) |

Τα λάθη έχουν τη μορφή `{"error": "BK-119", "message": "..."}`, με status 400 (κανόνας), 401, 403, 404 ή 423 (κλειδωμένος).

### PROPO (θύρα 3000)

Μπροστά είναι ένα nginx (`web`). Αυτό στέλνει το `/api/` στο gateway, και το gateway στα services των παιχνιδιών:
`lotto-api`, `tzoker-api`, `kino-api`, `super3-api`, `eurojackpot-api` και άλλα. Το `/api/auth/` πάει στο `auth-api`
(λογαριασμοί στη βάση) και το `/api/store/` στο `propo-api` (τα δελτία στη βάση).

| Ομάδα | Κλήσεις (ενδεικτικά) |
|---|---|
| Σύνδεση | `/api/auth/login`, `…/mfa`, `…/refresh`, `…/logout`, `…/me`, `…/password`, `…/totp/*`, `…/users` (admin) |
| Παιχνίδια | `/api/lotto/*`, `/api/tzoker/*`, `/api/kino/*`, `/api/eurojackpot/*`, `/api/extra5/*`, `/api/super3/*`, `/api/propo/*`, `/api/propogoal/*`, `/api/proto/*` |
| Μεγάλα συστήματα (σελίδες) | `…/build-paged` → `{id, total}`, και μετά `…/page?id=&start=&size=` |
| Κληρώσεις, διαλογές | `/api/draws/<παιχνίδι>/latest`, `/api/diaoges/*` |
| Δελτία στη βάση | `GET /api/store/tickets?game=&format=&from=&to=&minColumns=&maxColumns=&start=0&size=50`, `GET /api/store/tickets/{id}?as=web\|desktop`, `POST /api/store/tickets`, `DELETE /api/store/tickets/{id}`, `GET /api/store/draws/{game}` |

Όλη η λίστα, με παραδείγματα, είναι στο `docs/API_REFERENCE.md` του PROPOApplication. Ζωντανά υπάρχει στο
`http://192.168.178.211:3000/docs` (OpenAPI).

### Mini market (`mm-api`, θύρα 8300)

| Ομάδα | Κλήσεις (ενδεικτικά) |
|---|---|
| Είδη, αποθήκες | `GET /api/items?q=`, `GET /api/items/{barcode ή κωδικός}`, `GET/POST /api/warehouses`, `GET /api/expiry` |
| Ταμείο | `GET /api/pos`, `GET /api/pos/{ταμείο}`, `…/open`, `…/scan`, `…/lines/{id}`, `…/customer`, `…/points`, `…/pay`, `…/void`, `…/close`, `…/receipt/{id}` |
| Παραστατικά | `GET/POST /api/docs`, `…/lines`, `…/post`, `…/cancel`, `…/credit`, `GET /api/doc-types` |
| Πελάτες, προμηθευτές | `GET /api/customers`, `GET /api/suppliers`, καρτέλες `GET /api/ledger/{item\|customer\|supplier}/{id}` |
| Πληρωμές, παραγγελίες | `GET/POST /api/payments`, `GET/POST /api/orders`, `…/pick`, `…/confirm` |
| Απογραφές | `GET/POST /api/counts`, `…/scan`, `…/post` |
| Αναφορές | `/api/reports/sales`, `…/vat`, `…/profit`, `…/stock-value`, `…/trial-*`, `GET /api/day`, `GET /api/chart` |

Οι ρόλοι είναι `CASHIER`, `MANAGER` και `ADMIN`. Όλη η λίστα είναι στο `docs/ODIGIES_REST.md` του mini-market.

### Cafe POS (θύρα 8100)

| Ομάδα | Κλήσεις |
|---|---|
| Σύνδεση | `POST /api/auth/login`, `POST /api/auth/pin`, `GET /api/auth/staff`, `GET /api/auth/me`, `POST /api/auth/logout`, `POST /api/auth/password` |
| Χρήστες, βάρδιες | `GET/POST /api/users`, `GET /api/roles`, `GET /api/shifts/current`, `POST /api/shifts`, `…/movements`, `…/close` |
| Σάλα | `GET /api/floor`, `POST /api/areas`, `POST /api/tables`, `GET /api/tables/qr` |
| Κατάλογος | `GET /api/menu` (και `/api/menu/en`), `POST /api/categories`, `POST /api/items`, `POST /api/modifier-groups`, `POST /api/stations` |
| Παραγγελίες | `GET /api/orders/open`, `POST /api/orders`, `GET /api/orders/{id}`, `…/lines`, `…/payments`, `…/move`, `…/merge`, `…/cancel` |
| Μπαρ, κουζίνα | `GET /api/stations/{id}/queue`, `POST /api/stations/{id}/ready`, `POST /api/lines/{id}/status`, και ζωντανά το `/api/events` |
| QR πελάτη (χωρίς login) | `GET /api/public/tables/{token}`, `POST /api/public/tables/{token}/requests` |
| Αποθήκη | `/api/stock/items`, `…/low`, `…/receipts`, `…/counts`, `…/recipes`, `GET/POST /api/suppliers` |
| Αναφορές, αντίγραφα | `GET /api/reports`, `GET /api/receipts`, `GET /api/audit`, `GET/POST /api/backups`, `/api/mydata` |

### WheelLab (θύρα 8200)

Δεν έχει login. Ο server δεν κρατά δεδομένα χρηστών: κάθε κλήση φέρνει όλο το δελτίο.

| Ομάδα | Κλήσεις |
|---|---|
| MatchX | `POST /api/matchx/count`, `…/build`, `…/check`, `…/check-lines` |
| ΛΟΤΤΟ, ΚΙΝΟ, My Games | `POST /api/pick/count`, `…/build`, `…/check`, `…/check-lines`, `…/position`, `…/analysis`, `…/frequency`, `…/parse`, `…/text` |
| Σελίδες γραμμών | `GET /api/lines?id=&start=&size=` (από ένα `build`) |

## 5. Οι Forms και οι κλήσεις τους στη βάση

Οι Forms δεν περνούν από τα REST APIs. Συνδέονται **κατευθείαν στη βάση** και καλούν πακέτα PL/SQL. Έτσι ισχύουν οι
ίδιοι κανόνες και οι ίδιοι έλεγχοι με το web, γιατί το bk-api και το mm-api καλούν τα ίδια πακέτα.

### Έσοδα–έξοδα (`ee-api`, θύρα 8600)

Βιβλίο εσόδων–εξόδων με ΦΠΑ, μήνες που κλείνουν, και συνδέσεις: τα Ζ του mini market, η μισθοδοσία και οι κινήσεις
της τράπεζας. Ρόλοι `VIEW`, `EDIT`, `ADMIN`.

| Ομάδα | Κλήσεις |
|---|---|
| Σύνδεση | `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/me`, `GET /api/lists` |
| Εγγραφές | `GET /api/entries?from&to&kind&category_id&partner_id&q&status`, `GET /api/entries/{id}`, `POST /api/entries`, `POST /api/entries/{id}`, `…/cancel` |
| Αναφορές, μήνες | `GET /api/reports?year`, `GET /api/periods?year`, `POST /api/periods/{έτος}/{μήνας}/close` (ή `open`) |
| Συναλλασσόμενοι, κατηγορίες, χρήστες | `GET/POST /api/partners`, `GET/POST /api/categories`, `GET/POST /api/users` |
| Συνδέσεις (ADMIN) | `GET /api/link`, `POST /api/link/run {code: MM, PY, BK}`, `…/settings`, `…/accounts` |
| Κινήσεις τράπεζας | `GET /api/bank/moves?status`, `POST /api/bank/moves/{id}/entry`, `…/link`, `…/ignore`, `…/reopen` |

### Ραντεβού (`rv-api`, θύρα 8700)

Ραντεβού ιατρείου, καρτέλα ασθενή, αρχεία εξετάσεων (ακτινογραφίες, υπέρηχοι, PDF) με μικρογραφίες, σχόλια, σύγκριση
εξετάσεων, φαρμακευτική αγωγή και αλλεργίες. Οι σελίδες: `/web/`. Ρόλοι `VIEW` (μόνο ημερολόγιο), `DESK` (γραμματεία),
`DOCTOR` (και αρχεία, αγωγή), `ADMIN` (και ρυθμίσεις, χρήστες).

| Ομάδα | Κλήσεις |
|---|---|
| Σύνδεση | `POST /api/auth/login`, `…/logout`, `GET /api/me`, `GET /api/lists` |
| Ημερολόγιο | `GET /api/agenda?from&to&resource_id`, `GET /api/slots?resource_id&day&service_id`, `POST /api/appts`, `…/move`, `…/status`, `…/note` |
| Ασθενείς | `GET /api/clients?q`, `GET /api/clients/{id}` (καρτέλα: ραντεβού, και για DOCTOR αρχεία, σχόλια, αγωγή, αλλεργίες), `POST /api/clients`, `…/{id}`, `…/active` |
| Αρχεία (DOCTOR) | `POST /api/clients/{id}/files` και `POST /api/files/{id}/chunk?offset=` (κομμάτια ως 8 MB), `…/done`, `…/ticket` → `GET …/content?t=`, `POST /api/clients/{id}/thumbs`, `…/hide`, `…/note` |
| Σχόλια, αγωγή (DOCTOR) | `POST /api/files/{id}/comments`, `POST /api/comments/{id}/drop`, `POST /api/clients/{id}/meds`, `POST /api/meds/{id}/stop`, `POST /api/clients/{id}/allergies` |
| Ρυθμίσεις (ADMIN) | `GET /api/setup`, `POST /api/resources`, `…/hours`, `POST /api/services`, `POST /api/off`, `POST /api/settings`, `GET/POST /api/users` |

Τα λάθη: `{"error": "RV-1xx", "message": "..."}` (ο πίνακας στο `docs/ODIGIES.md` §8 του ranteuou).

### Η σύνδεση

- **Τράπεζα:** `config=bank` στο `formsweb.cfg`. Ο χρήστης και ο κωδικός της βάσης είναι στο **wallet** του domain
  (`forms/bk_wallet.sh`), όχι στο URL. Ο χρήστης της εφαρμογής κάνει login στη φόρμα `BK_LOGIN`
  (`bk_auth.login`). Η βάση είναι η `bank_rw`.
- **Mini market:** `config=mm`. Το alias `MM_DB` στο `tnsnames.ora` του domain δείχνει στη `mm_rw`, με τον κωδικό
  στο wallet (`tools/linux/mm_wallet.sh` του mini-market).
- Ο desktop client: `java -jar frmsal.jar -url "http://forms1.home.lan:9001/forms/frmservlet?config=bank&form=BK_MAIN"`.

### Τράπεζα: ποια φόρμα καλεί τι

Όλες οι φόρμες μοιράζονται τη βιβλιοθήκη `BK_UI.pls`. Αυτή κάνει τον έλεγχο της σύνδεσης (`bk_auth.check_token`),
τα δικαιώματα (`bk_auth.at_least`), τα κείμενα (`bk_text.t`) και τα μηνύματα λάθους. Τα λάθη της βάσης
`BK-1xx` εμφανίζονται όπως είναι.

| Φόρμα | Τι κάνει | Κλήσεις στη βάση |
|---|---|---|
| `BK_LOGIN`, `BK_MAIN`, `BK_MENU` | σύνδεση, η αρχική οθόνη, το μενού (menu module) | `bk_auth.login`, `bk_auth.logout`, `bk_core.open_day` |
| `BK_CUSTOMERS` | πελάτες | `bk_core.new_customer`, `bk_core.afm_ok` |
| `BK_ACCOUNTS` | λογαριασμοί, καρτέλα | `bk_core.open_account`, `set_status`, `set_od_limit`, `set_account_branch`, `accrue`, `close_account`, `reverse` |
| `BK_MOVE` | κινήσεις | `bk_core.deposit`, `withdraw`, `transfer`, `transfer_out`, `transfer_in` |
| `BK_DAY` | ημέρα, κλείσιμο | `bk_core.open_day`, `close_day` |
| `BK_RULES` | κανόνες κινήσεων | `bk_core.set_rule`, `remove_rule` |
| `BK_PRODUCTS` | προϊόντα, επιτόκια | `bk_core.set_rate`, `set_currencies` |
| `BK_CARDS` | χρεωστικές κάρτες | `bk_core.new_card`, `set_card_status`, `bk_auth.new_pin` |
| `BK_CCARDS` | πιστωτικές κάρτες | `bk_core.cc_open`, `cc_purchase`, `cc_pay`, `cc_set_limit` |
| `BK_LOANS` | δάνεια | `bk_core.ln_quote`, `ln_rate`, `ln_open`, `ln_prepay`, `ln_payoff` |
| `BK_FX` | νομίσματα | `bk_core.set_currency`, `set_fx_rate`, `fx_convert` |
| `BK_BRANCHES` | υποκαταστήματα | `bk_core.set_branch` |
| `BK_ATMS` | ATM | `bk_core.atm_fill`, `set_atm_branch`, `set_atm_notes` |
| `BK_USERS` | χρήστες | `bk_auth.create_user`, `set_password`, `set_role`, `set_active`, `unlock`, `bk_core.set_user_branch` |
| `BK_AI` | ύποπτες κινήσεις (ML) | `bk_ai.scan`, `train`, `review`, `model_info` |
| `BK_SEARCH` | αναζήτηση με το νόημα (Vector) | `bk_vec.fill_hits`, `category_of`, `model_info` |
| `BK_ASSIST` | βοηθός ταμία (RAG) | `bk_rag.ask`, `refresh`, `info` |

Τα πακέτα είναι στο `db/`: `BK_CORE.sql`, `BK_AUTH.sql`, `BK_AI.sql`, `BK_VECTOR.sql`, `BK_RAG.sql`, `BK_TEXT.sql`.
Εξηγούνται στο [ODIGIES_VASI §8](ODIGIES_VASI.md) και στο [ODIGIES_AI](ODIGIES_AI.md). Οι φόρμες φτιάχνονται από το
`forms/mkforms.py` και μεταγλωττίζονται με το `forms/build_forms.sh` ([ODIGIES_FORMS](ODIGIES_FORMS.md)).

### Mini market

Οι φόρμες είναι οι `MM_MAIN`, `MM_LOGIN`, `MM_POS`, `MM_ITEMS`, `MM_KITS`, `MM_CUSTOMERS`, `MM_INVOICES`,
`MM_PAYMENTS`, `MM_LEDGER`, `MM_CARDS`, `MM_PROMOS`, `MM_RESERVATIONS` και `MM_REPORTS`. Καλούν:

- **`mm_auth`**: `login`, `logout`, `check_token`, `may_use`, `create_user`, `set_password`, `set_role`,
  `set_active`, `unlock`, `set_place`.
- **`mm_core`**:

  | Θέμα | Κλήσεις |
  |---|---|
  | Ταμείο | `open_z`, `close_z`, `pay`, `find_item` |
  | Παραστατικά | `new_doc`, `add_line`, `delete_line`, `post_doc`, `cancel_doc`, `delete_doc`, `credit_note`, `invoice_from`, `add_note`, `deliver_note` |
  | Πληρωμές | `set_payment`, `cancel_payment` |
  | Κάρτες με serial | `load_serial`, `sell_serial`, `release_serial`, `reveal_pin` |
  | Κιτ, παραλλαγές | `assemble_kit`, `set_component`, `make_variant` |
  | Κρατήσεις | `new_reservation`, `reserve`, `take_deposit`, `cancel_reservation`, `pick`, `set_ready`, `deliver` |
  | Προσφορές | `new_promo`, `promo_item` |
  | myDATA | `mydata_queue` |
  | Παραγγελίες | `order_missing` |
  | Έλεγχοι | `afm_ok`, `ean_ok` |

Λεπτομέρειες: `docs/ODIGIES_FORMS.md` του mini-market.

### Reports

Τα reports τρέχουν από τον Reports Server του forms1: `http://forms1.home.lan:9012/reports/rwservlet?bank` (και `?mm`).
Η τράπεζα τα ανοίγει από τη φόρμα των λογαριασμών ([ODIGIES_REPORTS](ODIGIES_REPORTS.md)).

## 6. Το στήσιμο των περιβαλλόντων Oracle, με τη σειρά

Κάθε βήμα έχει τις αναλυτικές του οδηγίες. Εδώ είναι η σειρά, το μηχάνημα, τι κάνεις και πώς το ελέγχεις. Τα
scripts **ζητούν** τους κωδικούς (δεν φαίνονται) και δεν τους γράφουν σε αρχεία του repo.

| # | Τι | Πού | Οδηγίες | Έλεγχος |
|---|---|---|---|---|
| 1 | **forms1**: Oracle Linux, Java, η βάση FREE, WebLogic Infrastructure, Forms και Reports 14, RCU, το domain | forms1 | PROPOApplication: `docs/ORACLE_FORMS.md` (§1–9) | `http://forms1.home.lan:9001/forms/frmservlet` |
| 2 | Το σχήμα της τράπεζας | forms1 → FREEPDB1 | [ODIGIES_VASI §1](ODIGIES_VASI.md) (`db/INSTALL.sql`) | `select * from bk_check` |
| 3 | Οι φόρμες και τα reports της τράπεζας | forms1 | [ODIGIES_FORMS](ODIGIES_FORMS.md), [ODIGIES_REPORTS](ODIGIES_REPORTS.md) | η φόρμα `BK_MAIN` |
| 4 | **Data Guard**: τα VMs db1, db2, το λογισμικό 26ai, η βάση BANK στον db1 | Windows, db1 | [ODIGIES_DG §1–5](ODIGIES_DG.md) (`dg/db_host.sh`, `dg/primary.sh`) | `select database_role from v$database` |
| 5 | Το σχήμα BANK από το forms1 στον db1 (Data Pump) | forms1 → db1 | [ODIGIES_DG §6](ODIGIES_DG.md) (`dg/export.sh`, `dg/import.sh`) | `bk_check` στον db1 |
| 6 | Ο standby, ο Broker, Fast-Start Failover, ο observer | db2, db1, forms1 | [ODIGIES_DG §7–10](ODIGIES_DG.md) | `dgmgrl`: `show configuration` → SUCCESS |
| 7 | Active Data Guard, οι υπηρεσίες `bank_rw` / `bank_ro`, οι εφαρμογές στη νέα βάση | db1, db2, forms1 | [ODIGIES_DG §11–12](ODIGIES_DG.md) | `lsnrctl status`: οι υπηρεσίες |
| 8 | Τα PDBs `PROPOPDB` και `MMPDB` | db1 | [ODIGIES_DG §13–14](ODIGIES_DG.md) (`dg/pdb.sh`) | `show pdbs` |
| 9 | **RAC**: τα VMs, οι κοινοί δίσκοι, Grid Infrastructure, η βάση BANKRAC, η τράπεζα στο RAC | i9, rac1, rac2 | [ODIGIES_RAC](ODIGIES_RAC.md) (`rac/*.sh`) | `srvctl status database -db BANKRAC` |
| 10 | **k3s**: τα VMs, οι κόμβοι, οι εφαρμογές | Windows, k3s1-3, forms1 | [ODIGIES_K8S](ODIGIES_K8S.md), και §3 εδώ | `k3s kubectl get pods -A` |
| 11 | **Enterprise Manager**: το VM em1, η EMCDB, ο OMS, οι agents, οι στόχοι | i9, em1, όλα | [ODIGIES_EM](ODIGIES_EM.md) (`em/*.sh`) | η κονσόλα, όλοι οι στόχοι πράσινοι |
| 12 | **Backups**: ο δίσκος στο em1, το NFS, το RMAN για BANK, BANKRAC, EMCDB | i9, em1, db1/2, rac1/2 | [ODIGIES_BACKUP](ODIGIES_BACKUP.md) (`backup/*.sh`), έλεγχος και σβήσιμο: [ODIGIES_BACKUP_ELEGXOS](ODIGIES_BACKUP_ELEGXOS.md); δοκιμαστική επαναφορά στον db3: [ODIGIES_BACKUP §9](ODIGIES_BACKUP.md) | `rman_status.sh`, `rman_restore_test.sh` |

Κάποια βήματα μπορούν να γίνουν και με άλλη σειρά. Το RAC (9) δεν εξαρτάται από το Data Guard. Το k3s (10) θέλει τις
βάσεις μόνο για τις εφαρμογές που τις χρησιμοποιούν. Ο EM (11) έρχεται αφού υπάρχουν οι βάσεις που θα παρακολουθεί, και
τα backups (12) αφού υπάρχουν οι βάσεις και το em1.

## 7. Οι κωδικοί: πού βρίσκεται ο καθένας

Κανένας κωδικός δεν μπαίνει σε αρχείο του repo, ούτε στη γραμμή εντολών. Οι κωδικοί δεν γράφονται ούτε στο chat.

| Κωδικός | Πού βρίσκεται |
|---|---|
| SYS / SYSTEM των βάσεων | τον ζητά το `dbca` (στο στήσιμο). RMAN, backups και Data Guard τοπικά δουλεύουν ως `/ as sysdba`, χωρίς κωδικό |
| BANK, MM, PROPO, EE, RV (χρήστες των εφαρμογών) | Forms και `lab_update`: στο wallet του domain (`BK_DB`, `MM_DB`, `PROPO_DB`, `EE_DB`, `RV_DB`). k3s: στα Secrets (`bk-db`, `mm-db`, `propo-db`, `ee-db`, `rv-db`), που τα ζητά το `deploy.sh` |
| Έσοδα–έξοδα: οι συνδέσεις | Secret `ee-link` (`/etc/ee-api/link.properties` και `link.key` στο forms1), από το `sudo ~oracle/esoda-exoda/api/ee_link.sh` |
| Cafe POS: βάση | τυχαίος, στο Secret `cafe-db`. Κανείς δεν χρειάζεται να τον ξέρει |
| Cafe POS: admin | τον ζητά το `deploy.sh` μία φορά, και μένει στο Secret `cafe-admin` |
| PROPO: κλειδιά του auth | στο Secret `propo-auth-keys` (ποτέ στη βάση) |
| SYSMAN, weblogic του EM, εγγραφή των agents | τα ζητά το `em_oms.sh` |
| Το k3s token και το kubeconfig | μόνο στους κόμβους. Δεν μοιράζονται |

Αν ξεχάσεις κάποιον: **[ODIGIES_KODIKOI](ODIGIES_KODIKOI.md)**.
Όλες οι βάσεις, οι χρήστες και οι διευθύνσεις σε ένα σημείο: **[LAB_BASEIS_XRISTES](LAB_BASEIS_XRISTES.md)**. Το wallet
του Forms (aliases, σειρά κωδικών του mkstore, σφάλματα): **[ODIGIES_WALLET](ODIGIES_WALLET.md)**.

Όταν ένα script χρειάζεται κωδικό σε αρχείο (π.χ. response file), το αρχείο είναι 600 και σβήνεται με `shred` στο τέλος.

## 8. Ο έλεγχος της ημέρας

```bash
# k3s1: όλα τα pods (οι γραμμές που δεν είναι Running ή Completed θέλουν προσοχή)
sudo k3s kubectl get pods -A | grep -vE 'Running|Completed'

# οι εφαρμογές απαντούν (από οποιοδήποτε μηχάνημα)
for u in http://192.168.178.211/api/health http://192.168.178.211:3000/api/health \
         http://192.168.178.211:8300/api/health http://192.168.178.211:8100/api/health \
         http://192.168.178.211:8200/api/health http://192.168.178.211:8600/api/health \
         http://192.168.178.211:8700/api/health; do
  printf '%-45s ' "$u"; curl -s -o /dev/null -w '%{http_code}\n' --max-time 5 "$u"
done

# db1 (ως oracle): το Data Guard
echo "show configuration" | dgmgrl -silent /

# rac1 (ως oracle): το RAC
srvctl status database -db BANKRAC

# em1: ο EM και ο χώρος των backups
sudo -iu oracle /u01/app/oracle/middleware/oms_home/bin/emctl status oms
df -h /backup; ls -lt /backup/*/logs | head

# τα backups: ποια timers τρέχουν (σε db1, db2, rac1, rac2, em1)
systemctl list-timers 'rman-*' --no-pager
```

Στον Enterprise Manager όλα αυτά φαίνονται σε μία σελίδα: **Targets → All Targets**, και στη βάση **Availability →
Backup & Recovery**.

## 9. Προβλήματα που έχουμε ήδη δει

| Τι βλέπεις | Αιτία | Λύση |
|---|---|---|
| Μετά από boot η βάση δεν ανεβαίνει, και το `journalctl -u oracle-bank` γράφει `203/EXEC … Permission denied` | το SELinux δεν αφήνει το systemd να τρέξει απευθείας αρχεία του `/u01` | `dg/oracle_unit.sh` (db1, db2)· στο em1 το `backup/rman_setup_em.sh` διορθώνει το `oracle-em` |
| `ORA-01034` σε script του RMAN | η βάση δεν τρέχει (π.χ. αμέσως μετά από boot) | `sudo systemctl start oracle-bank` (ή `oracle-em`), και ξανά το script |
| `RMAN-05021` στον standby | το retention δεν ορίζεται σε standby control file | (διορθώθηκε: το retention μπαίνει μόνο στον primary) |
| `ORA-27054` στο RAC | το `/backup` χωρίς `actimeo=0` | ξανά το `backup/nfs_client.sh` |
| Ένα pod με `ErrImageNeverPull` | το image δεν έφτασε σε αυτόν τον κόμβο | ξανά το `ship.sh` από το forms1 |
| `read-only file system` σε Secret του k3s | mount στο `/run/secrets` | τα Secrets μπαίνουν αλλού (π.χ. `/etc/<app>`) |
| Μια εντολή «δεν βρίσκεται» ή «unknown user oracle» | είσαι σε άλλο μηχάνημα (π.χ. το MobaXterm έκλεισε ένα tab) | `hostname` πριν από κάθε βήμα |
| `em1 does not answer on 4903` (em_agent.sh), ή «emctl: No such file» | ο OMS του EM είναι κάτω· το `emctl` του είναι στο `/u01/app/oracle/middleware/oms_home/bin` | `sudo -iu oracle /u01/app/oracle/middleware/oms_home/bin/emctl start oms` (5–10 λεπτά) |
| Ο Data Guard γράφει `ORA-16853` (apply lag) μετά από boot του standby | ο standby καλύπτει τη διαφορά | περιμένεις λίγα λεπτά, μετά `SUCCESS` |
| Το MobaXterm μένει σε μαύρη οθόνη ενώ τα VMs «τρέχουν»· στην κονσόλα `systemd-coredump … systemd-journald`, `Watchdog timeout`, και στο `dmesg` `rcu_preempt kthread starved for N jiffies` (N/1000 = δευτερόλεπτα) | ο **υπολογιστής κοιμήθηκε** (αναστολή) με τα VMs ανοιχτά: πάγωσαν όλα μαζί για ώρες (DR site, 11/12: 3 ώρες) | στα Windows ποτέ αναστολή στο ρεύμα (`autostart.ps1 -Install` το βάζει, §10)· τώρα: επανεκκίνηση των VMs, ή `sudo systemctl restart systemd-journald sshd` σε καθένα, μετά ο έλεγχος της ημέρας (§8) |
| Ένα VM «κολλάει» ενώ τα άλλα δουλεύουν: στην κονσόλα `rcu: INFO: rcu_preempt self-detected stall`, `BUG: workqueue lockup`, `starved for N jiffies … ->cpu=2` (μία vCPU μόνο), και το `uptime` δείχνει load γύρω στο 1 χωρίς δουλειά. Στο `VBox.log` του VM: `HMR3Init: Attempting fall back to NEM: VT-x is not available` | το VirtualBox **δεν έχει το VT-x**: τρέχει πάνω στο Hyper-V των Windows (NEM), που κρατά ανοιχτό το «Ακεραιότητα μνήμης» (Memory integrity, VBS). Μια vCPU μένει ώρες χωρίς χρόνο (appdr, 14/12: 9,5 ώρες) | Windows: Ασφάλεια των Windows → Ασφάλεια συσκευής → Απομόνωση πυρήνα → **Ακεραιότητα μνήμης: Ανενεργό**· ως Admin `bcdedit /set hypervisorlaunchtype off`· κανένα από τα `Hyper-V`, `VirtualMachinePlatform`, `HypervisorPlatform` (`Get-WindowsOptionalFeature -Online`)· επανεκκίνηση. Έλεγχος: `(Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard).VirtualizationBasedSecurityStatus` δίνει `0`, και στο `VBox.log` κάθε VM `VT-x w/ nested paging`. Το ξανανοίγει μερικές φορές ένα Windows Update: ο ίδιος έλεγχος |

## 10. Μετά από διακοπή ρεύματος

Οι υπολογιστές ανάβουν μόνοι τους όταν έρθει το ρεύμα (ρύθμιση του BIOS). Μέσα στα VMs σχεδόν όλα ξεκινούν μόνα τους: οι
βάσεις (`oracle-bank`, `oracle-em`, το Clusterware του RAC), ο OMS και οι agents, το k3s με όλα τα pods, τα Forms, τα
timers των backups. Τα **VMs** όμως δεν ξεκινούν μόνα τους με τα Windows: αυτό το κάνει το **`k8s/autostart.ps1`**.

### Μία φορά, σε κάθε υπολογιστή (PowerShell, στον φάκελο με το `autostart.ps1`)

```powershell
# lenovo-p51: οι βάσεις πρώτα, μετά το forms1, μετά το k3s
powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Install -Order "db1,db2;OracleLinux9;k3s1,k3s2,k3s3"

# i9: το em1 πρώτα (ο δίσκος των backups), μετά το RAC, μετά ο db3
powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Install -Order "em1;rac1,rac2;db3"

# DR site
powershell -ExecutionPolicy Bypass -File .\autostart.ps1 -Install -Order "racdr,dbdr;appdr"
```

- Τα ονόματα είναι αυτά του **VirtualBox Manager** (στον lenovo το forms1 λέγεται `OracleLinux9`).
- Το `;` χωρίζει τις ομάδες, που ξεκινούν με τη σειρά, με 2 λεπτά ανάμεσα (`-DelaySec`). Το `,` βάζει VMs στην ίδια
  ομάδα: ξεκινούν μαζί.
- Ζητά **τον κωδικό του χρήστη των Windows**, μία φορά. Η εργασία τρέχει ως αυτός ο χρήστης (τα VMs του VirtualBox είναι
  δικά του), και χωρίς να κάνει κανείς login. Τον κωδικό τον κρατούν τα Windows, όχι κάποιο αρχείο.
- Ένα VM που τρέχει ήδη το αφήνει όπως είναι.
- Βάζει και τον υπολογιστή να **μην κοιμάται ποτέ όσο είναι στο ρεύμα** (`powercfg`: αναστολή και αδρανοποίηση 0· η
  οθόνη σβήνει κανονικά). Ένας υπολογιστής σε αναστολή παγώνει όλα τα VMs του (§9). `-KeepSleep`: όχι αυτό.

Δοκιμή χωρίς επανεκκίνηση: `Start-ScheduledTask -TaskName 'VirtualBox VMs autostart'`, και μετά το `autostart.log` δίπλα
στο script. Αφαίρεση: `-Remove`.

### Το `/backup` γίνεται mount μόνο του

Μετά από διακοπή ρεύματος, οι db1, db2, db3 και ο rac1/rac2 μπορεί να ξεκινήσουν πριν από το em1. Το `/backup` είναι
ρυθμισμένο με **automount** (`backup/nfs_client.sh`): γίνεται mount την πρώτη φορά που θα το χρειαστεί ένα backup,
όποτε κι αν ανέβει το em1. Για τους hosts που στήθηκαν πριν από αυτό, μία φορά σε καθέναν (ως chris):
`sudo bash ~/nfs_client.sh` (το νέο, από το forms1).

### Έλεγχος μετά το ρεύμα (σε 10–15 λεπτά)

Ο [έλεγχος της ημέρας](#8-ο-έλεγχος-της-ημέρας) (§8): τα pods, το `show configuration` του Data Guard, το RAC, ο EM.
Αν ο Data Guard γράφει `WARNING` για λίγα λεπτά, οι standbys καλύπτουν τη διαφορά. Δεν γίνεται failover όταν πέφτουν όλα
μαζί: ο db1 ξεκινά ξανά ως primary.

Ένα μικρό **UPS** για τον lenovo (εκεί είναι ο primary) καλύπτει τα σύντομα τρεμοπαίγματα του ρεύματος, που είναι και
τα πιο συχνά.

## 11. Το DR site: οι εφαρμογές (appdr)

Στο DR site (192.168.182.x, το άλλο σπίτι) υπάρχουν ήδη οι βάσεις: ο **dbdr** (BANK, [ODIGIES_DG §16](ODIGIES_DG.md)) και
ο **racdr** (BANKRAC, [ODIGIES_RAC §10](ODIGIES_RAC.md)). Αν χαθεί το lab, χρειάζονται και οι εφαρμογές δίπλα τους. Ο
**appdr** (192.168.182.211) είναι ένα **k3s ενός κόμβου** με την τράπεζα, το mini market, το PROPO, το WheelLab, τα
έσοδα–έξοδα και τα ραντεβού, στις ίδιες θύρες με το lab (80, 8300, 3000, 8200, 8600, 8700).

- Σε κανονική λειτουργία μπορεί να τρέχει κι αυτό: συνδέεται στον primary στο lab μέσω του IPsec (7 ms).
- Το `deploy.sh` κάθε εφαρμογής καταλαβαίνει ότι τρέχει στο appdr (από το όνομα του host) και βάζει πρώτο τον **dbdr** στις
  διευθύνσεις της βάσης. Αν χαθεί το lab, δεν περιμένει πρώτα τα timeouts των τριών διευθύνσεων του lab.
- Το **Cafe POS** δεν μπαίνει εδώ: η βάση του (PostgreSQL) είναι μέσα στο cluster του lab, χωρίς αντίγραφο στο DR site.
- Οι **Forms** (WebLogic) δεν μπαίνουν εδώ: θέλουν δικό τους VM. Ένα επόμενο βήμα, αν χρειαστεί.

### 11.1 Το VM (Windows του DR site, PowerShell)

```powershell
cd C:\RAC
Set-ExecutionPolicy -Scope Process Bypass -Force
.\vms.ps1 -Iso "C:\RAC\OracleLinux-R9-U8-x86_64-dvd.iso" -Names appdr -MemoryMB 12288 -Cpus 4 -DiskGB 80 -Adapter "Realtek Gaming USB 2.5GbE Family Controller"
```

### 11.2 Ο κόμβος (κονσόλα του appdr, ως chris)

Από το forms1 (ως oracle): `scp ~/bank/k8s/node.sh chris@<IP του DHCP>:` (η IP του DHCP: `ip -4 addr` στην κονσόλα).
Στην **κονσόλα** του appdr (η IP αλλάζει, μια σύνδεση ssh θα κοπεί):

```bash
sudo BK_NAME=appdr BK_GW=192.168.182.1 BK_DNS=192.168.182.1 BK_MTU=1390 bash ~/node.sh server 192.168.182.211
sudo k3s kubectl get nodes -o wide
```

### 11.3 Το κλειδί ssh του forms1

Τα `ship.sh` στέλνουν τα images με ssh, ως chris. Από το **forms1** (ως chris):

```bash
ssh-copy-id chris@192.168.182.211
ssh chris@192.168.182.211 'sudo -n /usr/local/bin/k3s ctr version >/dev/null && echo import-ok'
```

### 11.4 Οι εφαρμογές (forms1 ως chris, μετά appdr ως chris)

Τα ίδια `ship.sh` με τη διεύθυνση του appdr στο τέλος (μόνο εκείνος ο κόμβος):

```bash
sudo -iu oracle git -C bank pull
sudo ~oracle/bank/k8s/ship_image.sh 192.168.182.211               # appdr: sudo ~/bank-k8s/deploy.sh <tag>
sudo -iu oracle git -C mini-market pull
sudo ~oracle/mini-market/k3s/ship.sh 192.168.182.211               # appdr: sudo ~/mm-k3s/deploy.sh <tag>
sudo -iu oracle git -C PROPOApplication pull
sudo ~oracle/PROPOApplication/k3s/ship.sh --keys 192.168.182.211   # appdr: sudo ~/propo-k3s/deploy.sh <tag>
cd ~/wheellab && git pull && sudo ./k3s/ship.sh 192.168.182.211    # appdr: sudo ~/wheellab-k3s/deploy.sh <tag>
sudo -iu oracle git -C esoda-exoda pull
sudo ~oracle/esoda-exoda/k3s/ship.sh --link 192.168.182.211        # appdr: sudo ~/ee-k3s/deploy.sh <tag>
sudo -iu oracle git -C ranteuou pull
sudo ~oracle/ranteuou/k3s/ship.sh 192.168.182.211                  # appdr: sudo ~/rv-k3s/deploy.sh <tag>
```

(Αυτό το κάνει και το `lab_update`: στέλνει κάθε project που άλλαξε και στον appdr, §13.)

- Το `deploy.sh` ζητά, όπως στο lab, τους κωδικούς των χρηστών BANK, MM, PROPO, EE και RV της βάσης.
- Το PROPO με `--keys`: τα ίδια κλειδιά του auth με το lab, οπότε τα ίδια logins.
- Έλεγχος: `grep -c 192.168.182.221 ~/bank-k8s/deploy.sh` στο appdr (πρέπει 2: η διεύθυνση του dbdr και στις δύο λίστες).

Μετά, από τον browser: `http://192.168.182.211/` (τράπεζα), `:8300`, `:3000`, `:8200`, `:8600`, `:8700/web/`.

### 11.5 Αν χαθεί το lab

1. Failover της BANK στον **dbdr** ([ODIGIES_DG §16.6](ODIGIES_DG.md)) και της BANKRAC στον **racdr**
   ([ODIGIES_RAC §10.5](ODIGIES_RAC.md)).
2. Οι εφαρμογές του appdr βρίσκουν μόνες τους τον νέο primary (`FAILOVER=on`, ο dbdr πρώτος). Αν κολλήσουν σε παλιές
   συνδέσεις: `sudo k3s kubectl -n bank rollout restart deploy` (και `-n mm`, `-n propo`, `-n ee`, `-n rv`).
3. Οι χρήστες ανοίγουν τις διευθύνσεις του appdr (192.168.182.211) αντί για του lab.

Στο autostart του DR site μπαίνει και ο appdr, μετά τις βάσεις: `-Order "racdr,dbdr;appdr"` (§10).


## 12. Η πλήρης δοκιμή DR: όλα στο DR site και πίσω

Η σειρά που δοκιμάστηκε και δούλεψε: η BANK στον **dbdr**, οι εφαρμογές στον **appdr**, η BANKRAC στον **racdr**, και
μετά όλα πίσω. Κανένα δεδομένο δεν χάνεται (switchover, όχι failover). Οι εφαρμογές σταματούν 1–3 λεπτά σε κάθε αλλαγή:
διάλεξε ώρα χωρίς κίνηση.

**Όλα μαζί, με μία εντολή (`dg/dr_switch.sh`), στο forms1 ως chris.** Μία φορά πριν:

```bash
sudo -iu oracle git -C bank pull
sudo install -m 755 ~oracle/bank/dg/dr_switch.sh /usr/local/bin/dr_switch
sudo install -m 755 ~oracle/bank/dg/dr_proof.sh /usr/local/bin/dr_proof
```

Μετά:

| Εντολή | Τι |
|---|---|
| `dr_switch status` | οι δύο configurations (BANK, BANKRAC) και το Fast-Start Failover |
| `dr_switch to-dr` | Fast-Start Failover off, BANK → dbdr, BANKRAC → racdr, Forms και mm-api restart, έλεγχος των εφαρμογών |
| `dr_switch back` | BANKRAC → RAC, BANK → db1, Fast-Start Failover on, Forms και mm-api restart, έλεγχος |
| `dr_switch to-dr --bank` | μόνο η BANK (`--rac`: μόνο η BANKRAC) |
| `dr_proof save` / `dr_proof compare` | η απόδειξη ότι δεν χάθηκε τίποτα (το `dr_switch` τα τρέχει μόνο του) |

- Ζητά τον κωδικό του SYS της BANK και της BANKRAC (Enter: ο ίδιος) μία φορά. Τον δίνει στο `dgmgrl` από την είσοδό του,
  όχι σε αρχείο ή σε όρισμα.
- Πριν από κάθε switchover κάνει `validate`. Αν δεν γράφει «Ready for Switchover: Yes», σταματά εκεί (και ξανανοίγει το
  Fast-Start Failover).
- Μετά από κάθε switchover περιμένει το `SUCCESS` (ως 10 λεπτά).
- Στο τέλος του `back` ελέγχει ότι το Fast-Start Failover είναι **Enabled**: αυτό που ξεχάσαμε στη δοκιμή.
- Για τον έλεγχο των εφαρμογών χρησιμοποιεί το `lab_update --check` (§13).
- **Η απόδειξη των δεδομένων (`dr_proof`)**. Πριν φύγει η BANK, σημειώνει για κάθε εφαρμογή (τράπεζα, mini market,
  PROPO, έσοδα–έξοδα, ραντεβού) το τελευταίο id των κύριων πινάκων της και πόσες γραμμές έχει ως εκεί. Μετά το `to-dr`
  και μετά το `back` ρωτά ξανά τις ίδιες γραμμές: πρέπει να είναι όλες εκεί (`OK`). Ό,τι γράφτηκε στο μεταξύ δεν
  μετρά. Στα **αρχεία των ραντεβού** (ακτινογραφίες, βίντεο, PDF) διαβάζει τα πρώτα και τα τελευταία 2000 bytes του
  καθενός και συγκρίνει τα μεγέθη με αυτά του ανεβάσματος: έτσι φαίνεται ότι τα LOB ήρθαν ολόκληρα στον dbdr. Γράφει
  και πού βρίσκεται τώρα κάθε βάση (`dbdr PRIMARY`). Μέσα από το wallet του domain, χωρίς κωδικό· το σημείωμα
  (`~/.dr_proof`) έχει μόνο αριθμούς. Μια εφαρμογή που δεν είναι στο wallet: «left out».

Τα βήματα ένα ένα, με το χέρι, παρακάτω.

**Πριν από κάθε βήμα: `hostname`.** Τα περισσότερα λάθη της δοκιμής ήταν εντολές στο λάθος μηχάνημα (dbdr αντί για
rac1, rac1 αντί για rac2). Ο πίνακας λέει πού τρέχει το καθένα:

| Βήμα | Μηχάνημα | Ως |
|---|---|---|
| 1. BANK στον dbdr | **db1** | oracle |
| 2. Forms στον dbdr | **forms1** | oracle, μετά chris |
| 3. Οι εφαρμογές του appdr | **appdr** και browser | chris |
| 4. BANKRAC στον racdr | **rac1** | oracle |
| 5. BANKRAC πίσω | **rac1** | oracle |
| 6. BANK πίσω, FSFO ξανά | **db1** | oracle |
| 7. Forms πίσω | **forms1** | oracle, μετά chris |

Από πριν, μία φορά: `sudo bash ~/third.sh --rac` στον db1, db2, db3 και dbdr (ως chris). Βάζει τα `BANKRAC` και
`BANKRAC_DR` στο `tnsnames.ora`, ώστε το `dgmgrl sys@BANKRAC` να δουλεύει και από εκεί (στη δοκιμή, στον dbdr:
`ORA-12154`).

### 12.1 Η BANK στον dbdr (db1, ως oracle)

```bash
hostname                       # db1
dgmgrl sys@BANK_DB1            # ο κωδικός του SYS
```

```
show configuration;
disable fast_start failover;
validate database BANK_DBDR;
switchover to BANK_DBDR;
show configuration;
```

- Πρώτα κλείνει το Fast-Start Failover. Όσο είναι ανοιχτό, το `validate` του dbdr γράφει «Όχι» (μόνο ο db2 είναι στόχος).
- Το `validate` πρέπει να γράφει **Ready for Switchover: Yes**. Αλλιώς σταματάς: `enable fast_start failover;`.
- Το switchover θέλει 3–6 λεπτά (το IPsec). Λίγα λεπτά `WARNING` (`ORA-16854`) στον BANK_DB1, μετά `SUCCESS`.

### 12.2 Οι Forms στον dbdr (forms1)

```bash
hostname                                       # forms1
sudo -iu oracle bash -c 'cd ~/bank && bash dg/apps_forms.sh'    # στο τέλος: dbdr PRIMARY
sudo systemctl restart weblogic-forms
```

Μετά μια κίνηση από τις Forms: γράφεται στον dbdr, στο άλλο σπίτι.

### 12.3 Οι εφαρμογές του appdr

```bash
hostname                                       # appdr
sudo k3s kubectl get pods -A | grep -v Running   # μόνο η επικεφαλίδα
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.182.211/        # 200
curl -sL -o /dev/null -w '%{http_code}\n' http://192.168.182.211:8300/  # 200 (χωρίς -L: 302, στο login: κανονικό)
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.182.211:3000/   # 200
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.182.211:8200/   # 200
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.182.211:8600/api/health   # 200
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.182.211:8700/api/health   # 200
```

Από τον browser: `http://192.168.182.211/`, login, μια κίνηση. Και τα δύο νέα:

- **Ραντεβού** (`http://192.168.182.211:8700/web/`): ένας πελάτης, και **ένα αρχείο του** (ακτινογραφία ή βίντεο) να
  ανοίγει. Το αρχείο έρχεται από τη βάση του dbdr. Μια είσπραξη σε ένα ραντεβού που ολοκληρώθηκε.
- **Έσοδα–έξοδα** (`http://192.168.182.211:8600/`): το βιβλίο, και στη σελίδα «Συνδέσεις» το «τρέξε τώρα»: η είσπραξη
  των ραντεβού γίνεται έσοδο εδώ, και στο DR.

Αν μια εφαρμογή κολλήσει σε παλιά σύνδεση:
`sudo k3s kubectl -n bank rollout restart deploy` (και `-n mm`, `-n propo`, `-n ee`, `-n rv`).

### 12.4 Η BANKRAC στον racdr (rac1, ως oracle)

**Στον rac1**, όχι στον racdr ή στον dbdr: εκεί το `BANKRAC` (χωρίς `third.sh --rac`) δεν υπάρχει.

```bash
hostname                       # rac1
export ORACLE_SID=BANKRAC1
dgmgrl sys@BANKRAC
```

```
show configuration;
validate database BANKRAC_DR;
switchover to BANKRAC_DR;
show configuration;
```

Το RAC κλείνει και τα δύο instances, ο racdr ανοίγει ως primary (single instance). Θέλει 5–10 λεπτά. Τέλος: `SUCCESS`.

- `ORA-01034` όταν συνδέεσαι στον dbdr ή στον racdr με `/`: λάθος `ORACLE_SID` (στον racdr: `BANKRAC`, στον dbdr: `BANK`),
  ή δεν είναι το μηχάνημα που νόμιζες. `hostname`.

### 12.5 Η BANKRAC πίσω (rac1, ως oracle)

```
switchover to BANKRAC;
show configuration;
```

Το dgmgrl δουλεύει από όποιο μέλος: το `dgmgrl sys@BANKRAC` στον rac1, και όταν ο rac1 είναι standby. Τέλος: `SUCCESS`,
και `srvctl status database -db BANKRAC` → δύο instances.

### 12.6 Η BANK πίσω, και το Fast-Start Failover (db1, ως oracle)

```
switchover to BANK_DB1;
enable fast_start failover;
show configuration;
show fast_start failover;
```

Το `show fast_start failover` πρέπει να γράφει **Enabled**, με στόχο τον **BANK_DB2** και τον observer `bank_obs` (forms1).
Αν το ξεχάσεις, το lab μένει χωρίς αυτόματο failover.

**Μόνο εδώ, στη BANK (db1).** Στη configuration `bankrac` (rac1) το Fast-Start Failover μένει **κλειστό**: δεν έχει
observer, και είναι ASYNC. Αν ανοίξει εκεί κατά λάθος, το `show configuration` γράφει για πάντα `WARNING` με
`ORA-16819: fast-start failover observer not started` και «Enabled in Potential Data Loss Mode». Διόρθωση, στο
`dgmgrl sys@BANKRAC` του rac1: `disable fast_start failover;` → `SUCCESS`.

### 12.7 Οι Forms πίσω (forms1)

```bash
hostname                                       # forms1
sudo -iu oracle bash -c 'cd ~/bank && bash dg/apps_forms.sh'    # στο τέλος: db1 PRIMARY
sudo systemctl restart weblogic-forms
```

Και ο έλεγχος της ημέρας (§8): όλα πράσινα.

## 13. Μετά από merge: όλα μαζί (`k8s/lab_update.sh`)

Αντί για `git pull`, `ship.sh` και `deploy.sh` ένα ένα, σε κάθε project και κάθε μηχάνημα, **μία εντολή στο forms1, ως
chris**:

```bash
hostname                                      # forms1
lab_update
```

**Μία φορά πριν**, γιατί ο chris δεν διαβάζει το home του oracle (`Permission denied` με το `bash ~oracle/...`):

```bash
sudo -iu oracle git -C bank pull
sudo install -m 755 ~oracle/bank/k8s/lab_update.sh /usr/local/bin/lab_update
```

Μετά κρατά μόνο του τον εαυτό του ενημερωμένο: όταν το `git pull` φέρει νέο `lab_update.sh`, το αντιγράφει στο
`/usr/local/bin` (η νέα έκδοση τρέχει από την επόμενη φορά).

Τι κάνει, με τη σειρά:

1. `git pull` στα επτά projects: bank, mini market, PROPO, έσοδα–έξοδα, ραντεβού (στο `~oracle`), Cafe POS, WheelLab
   (στο `~chris`). Το bank πρώτο: εκεί είναι το ίδιο το `lab_update`. Όποιο δεν
   άλλαξε από το τελευταίο deploy του (το θυμάται στο `~/.lab_update/`), μένει όπως είναι. Έτσι και ένα `git pull` με το
   χέρι, ή ένα deploy που απέτυχε στη μέση, ανεβαίνει την επόμενη φορά. Με `--no-dr`, ή αν ο appdr δεν απάντησε, δεν το
   θυμάται: την επόμενη φορά ξαναγίνεται.
2. **Mini market:** αν άλλαξε το `db/`, το `INSTALL.sql` στη βάση (`/@MM_DB`). Αν δεν τελειώσει σε `== MM INSTALL OK`,
   σταματά εκεί, πριν από οποιοδήποτε deploy. Αν άλλαξε το `api/`, και το mm-api του forms1.

   **Τράπεζα:** αν άλλαξε το `db/`, το `INSTALL.sql` σε κάθε βάση της:
   - στον **primary του Data Guard** (`/@BK_DB`, η `bank_rw`). Οι standby (db2, dbdr) το παίρνουν μόνοι τους, με τα redo·
   - στον **RAC** (`/@BK_RAC`, η `bank_rac`), αν το domain έχει αυτό το όνομα. Μία φορά, ως oracle:
     `cd ~/bank && ALIAS=BK_RAC SECTION=bankrac DBHOST=rac-scan.home.lan SERVICE=bank_rac bash forms/bk_wallet.sh`
     (ζητά τον κωδικό του BANK στον RAC και του wallet· τίποτα δεν γράφεται σε αρχείο).

   **PROPO:** αν άλλαξε το `db/`, το `PROPO_SCHEMA.sql` στην `PROPOPDB` (`/@PROPO_DB`, η `propo_rw`), αν υπάρχει το όνομα.
   Αν όχι, γράφει πώς μπαίνει μία φορά.

   **Έσοδα–έξοδα** (`ee`, το `~oracle/esoda-exoda`): αν άλλαξε το `db/`, το `INSTALL.sql` στην `EEPDB` (`/@EE_DB`, η
   `ee_rw`). Το ee-api του πάει στο k3s όπως τα άλλα (βήμα 3): **http://192.168.178.211:8600/**. Την πρώτη φορά το
   deploy στον k3s1 (και στον appdr) ζητά τον κωδικό του χρήστη EE της βάσης. Αν λείπει το όνομα, το γράφει, μαζί με το πώς
   μπαίνει μία φορά (ζητά τον κωδικό του EE και του wallet), και δεν το σημειώνει ως έτοιμο: το ξαναδοκιμάζει το επόμενο
   `lab_update`.

   **Ραντεβού** (`rv`, το `~oracle/ranteuou`): αν άλλαξε το `db/`, το `INSTALL.sql` στην `RVPDB` (`/@RV_DB`, η
   `rv_rw`). Χωρίς `demo`: τα δεδομένα του demo (πελάτες «(lab)», αρχεία, αγωγή) μπαίνουν μόνο με το χέρι, μία φορά:
   `sudo -iu oracle bash -c "cd ~/ranteuou/db && NLS_LANG=AMERICAN_AMERICA.AL32UTF8 sqlplus -s /@RV_DB @INSTALL.sql demo < /dev/null"`.
   Το rv-api πάει στο k3s όπως τα άλλα: **http://192.168.178.211:8700/web/**. Την πρώτη φορά το deploy ζητά τον
   κωδικό του χρήστη RV. Αν λείπει το όνομα `RV_DB`, το γράφει, μαζί με το πώς μπαίνει μία φορά (ranteuou:
   `docs/ODIGIES.md` §10), και το ξαναδοκιμάζει το επόμενο `lab_update`.

   Όπως στο mini market: αν μια βάση δεν τελειώσει σε «OK», σταματά πριν από οποιοδήποτε deploy. Οι **φόρμες** και τα
   **reports** της τράπεζας μένουν με το χέρι (θέλουν οθόνη X: session ως oracle με X11). Οι βάσεις των **Windows** (η
   Free του PC) μένουν με το χέρι: το `lab_update` το θυμίζει.
3. Το `ship.sh` κάθε project που άλλαξε: στους τρεις κόμβους του k3s, και (χωρίς νέο build) στον **appdr**, εκτός από το
   Cafe POS (η PostgreSQL του δεν έχει αντίγραφο στο DR site). Για το καθένα γράφει τι έχτισε και σε πόσο:
   `built: localhost/mm/mm-api:bb92401 (95s; commit bb92401)`.
   - Του mini market μαζί και ο λογαριασμός του στο bank (`gl.properties` και το κλειδί του, `/etc/mm-api/gl.key`), αν
     είναι νεότερος από την προηγούμενη φορά (`ship.sh --gl`). Τον γράφει μία φορά το
     `sudo ~oracle/mini-market/api/erp_link.sh`: λογιστική, μισθοδοσία και κοινοί χρήστες.
   - Αν λείπει, το `lab_update` το θυμίζει.
   - Των εσόδων–εξόδων μαζί και οι συνδέσεις του (`/etc/ee-api/link.properties` και `link.key`), αν είναι νεότερες
     (`ship.sh --link`). Τις γράφει μία φορά το `sudo ~oracle/esoda-exoda/api/ee_link.sh`: οι χρήστες `ee_link` στο bank
     και στο mini-market. Αν λείπουν, το `lab_update` το θυμίζει.
4. Τα `deploy.sh`: **ένα ssh στον k3s1 και ένα στον appdr**, το καθένα ζητά τον κωδικό του sudo του chris εκεί μία φορά,
   για όλες τις εφαρμογές.
5. Στο τέλος ρωτά κάθε εφαρμογή στο lab και στο DR site: `OK` ή `FAIL`.

Κωδικοί ζητούνται μόνο από το sudo: στο forms1, στον k3s1, στον appdr. Τίποτα δεν γράφεται σε αρχείο.

| Εντολή | Τι |
|---|---|
| `lab_update mm wheel` | μόνο αυτά (`bank`, `mm`, `propo`, `cafe`, `wheel`, `ee`, `rv`) |
| `lab_update --no-dr` | όχι στον appdr (π.χ. το DR site κλειστό) |
| `lab_update --force mm` | build και deploy, ακόμα κι αν δεν άλλαξε τίποτα |
| `lab_update --check` | μόνο ο έλεγχος: απαντούν όλες; |

### Τα Windows: `windows/lab_update.ps1`

Το ίδιο για το PC, σε **PowerShell ως διαχειριστής** (το mm-api είναι υπηρεσία των Windows, το backup επίσης):

```bat
powershell -ExecutionPolicy Bypass -File C:\Users\chris\eclipse-workspace\bank\windows\lab_update.ps1
```

Τι κάνει, για όποιο project άλλαξε από την τελευταία φορά (το θυμάται στο `%USERPROFILE%\.lab_update`):

| Project | Άλλαξε το | Τι κάνει |
|---|---|---|
| mini market | `db/` | πρώτα **backup** (`db\backup.ps1`), μετά `INSTALL.sql` μέσω του wallet (`/@MM_DB`, χωρίς κωδικό) |
| | `api/` | χτίζει και **ξαναξεκινά** την υπηρεσία mm-api (`api\install_service.ps1`) |
| | `forms/` ή το `MM_TEXT.sql` της βάσης του | οι φόρμες (`forms\build_forms.ps1`) |
| | `reports/` | τα reports (`reports\build_reports.ps1`) |
| τράπεζα | `db/` | `INSTALL.sql` στη `FREEPDB1`: ζητά τον κωδικό του BANK, κρυφά· δεν γράφεται πουθενά |
| PROPO | οτιδήποτε | `start-all.bat silent`: ξαναχτίζει τα containers που άλλαξαν και τα ξεκινά |
| έσοδα–έξοδα | `db/` | `INSTALL.sql` στη `FREEPDB1`: ζητά τον κωδικό του EE, κρυφά. Ο χρήστης φτιάχνεται μία φορά, ως SYSTEM: `db\CREATE_USER.sql` |

Στο τέλος ρωτά τις υπηρεσίες: mm-api (8300), PROPO (3000), Forms (9001), Reports (9012). Τα Forms και Reports τα ρωτά
στη διεύθυνση του PC στο δίκτυο (το `HOST` του `forms_env.cmd`, π.χ. 192.168.178.165): εκεί μόνο ακούνε, όχι στο `localhost`. Όποια δεν απαντά, **την
ξεκινά** και μετά την ξαναρωτά, με επανάληψη για έως ένα λεπτό:
- το mm-api: η υπηρεσία των Windows·
- το PROPO: `start-all.bat silent`·
- Forms και Reports: ο WebLogic, με το `retro\oracle\windows\start_forms.cmd` του PROPOApplication. Ξεκινά μόνο όσα από
  AdminServer, WLS_FORMS και WLS_REPORTS δεν απαντούν, και θέλει λίγα λεπτά.

Το ίδιο κάνει και το `-Check` μόνο του (`-NoStart`: μόνο το λέει, δεν ξεκινά τίποτα). Ένα βήμα που αποτυγχάνει σταματά τα επόμενα, και την επόμενη φορά ξαναγίνεται. Ο Forms και ο Reports Server
δεν θέλουν restart: ένα νέο `.fmx` ή `.rdf` διαβάζεται στο επόμενο άνοιγμα (οι ανοιχτές φόρμες κλείνουν πρώτα).

| Επιλογή | Τι |
|---|---|
| `-Only mm,bank` | μόνο αυτά |
| `-Force bank` | όλα τα βήματά του, ακόμα κι αν δεν άλλαξε |
| `-Check` | μόνο: απαντούν οι υπηρεσίες; (όποια είναι κάτω, την ξεκινά) |
| `-NoStart` | ό,τι είναι κάτω μόνο το λέει, δεν το ξεκινά |
| `-DryRun` | τι θα έκανε, χωρίς να κάνει τίποτα |
| `-SqlPlus <διαδρομή>` | άλλο SQL*Plus (αν αυτό του `dbhomeFree` χάλασε: «This app can't run on your PC», 0 bytes) |

Μόνο του διαλέγει ένα SQL*Plus που τρέχει: όχι άδειο, και να λέει την έκδοσή του. Την **πρώτη φορά** για την
τράπεζα, ο χρήστης BANK: `sqlplus system@FREEPDB1 @CREATE_USER.sql` από τον φάκελο `db` της τράπεζας. Ο οδηγός με τα
βήματα ένα ένα: `ODIGIES_ENIMEROSI.md` του mini market.
