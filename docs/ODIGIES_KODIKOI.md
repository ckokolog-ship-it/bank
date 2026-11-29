# Οδηγίες: αν ξεχάσεις έναν κωδικό

Για σχεδόν κάθε κωδικό του εργαστηρίου υπάρχει τρόπος να βάλεις **νέο χωρίς να ξέρεις τον παλιό**, αρκεί να έχεις
**root** στο μηχάνημα ή **`/ as sysdba`** στη βάση (ως oracle, χωρίς κωδικό).

Ο κανόνας είναι ο ίδιος παντού: ο νέος κωδικός **ζητείται κρυφά**. Δεν γράφεται στη γραμμή εντολών (μένει στο history
και φαίνεται στο `ps`), ούτε σε αρχείο του repo, ούτε στο chat.

| Κωδικός | Πού είναι | Αν τον ξεχάσεις |
|---|---|---|
| chris, root (Linux) | κάθε VM | [§1](#1-λογαριασμοί-του-linux-chris-root) |
| SYS, SYSTEM | κάθε βάση (BANK, BANKRAC, EMCDB, FREE) | [§2](#2-sys-και-system-των-βάσεων) |
| BANK, MM, PROPO (χρήστες της βάσης) | BANKPDB, MMPDB, PROPOPDB | [§3](#3-οι-χρήστες-των-εφαρμογών-στη-βάση-bank-mm-propo) |
| login της τράπεζας, του mini market, του PROPO, του Cafe POS | στις βάσεις τους | [§4](#4-οι-χρήστες-που-κάνουν-login-στις-εφαρμογές) |
| SYSMAN, εγγραφή των agents | Enterprise Manager | [§5](#5-enterprise-manager) |
| τυχαία μυστικά (βάση του Cafe POS, κλειδιά του auth του PROPO) | Secrets του k3s | [§6](#6-ό-τι-δεν-ξέρει-κανείς) |

---

## 1. Λογαριασμοί του Linux (chris, root)

**Ξέχασες τον chris αλλά ξέρεις τον root:**

```bash
su -
passwd chris
```

**Ξέχασες και τον root:** από την **κονσόλα του VirtualBox** του VM (όχι από ssh):

1. Επανεκκίνηση του VM. Στο μενού του GRUB πάτα **`e`**.
2. Στη γραμμή που ξεκινά με **`linux`**, πήγαινε στο τέλος και πρόσθεσε **` rd.break`**. Πάτα **Ctrl-X**.
3. Στο prompt `switch_root:/#`:

   ```bash
   mount -o remount,rw /sysroot
   chroot /sysroot
   passwd root
   passwd chris
   touch /.autorelabel      # το SELinux ξαναμαρκάρει τα αρχεία στο boot
   exit
   exit
   ```

Το πρώτο boot μετά αργεί μερικά λεπτά, λόγω του relabel. Οι βάσεις ξεκινούν μόνες τους μετά.

## 2. SYS και SYSTEM των βάσεων

Δεν χρειάζεσαι τον παλιό κωδικό. Ως **oracle**, στη βάση που είναι **primary**:

| Βάση | Πού | Πριν από το `sqlplus` |
|---|---|---|
| BANK (Data Guard) | **db1** (ή όποιος είναι primary) | |
| BANKRAC | **rac1** | |
| EMCDB | **em1** | `export ORACLE_SID=EMCDB` |
| FREE | **forms1** | `export ORACLE_SID=FREE` |

```bash
sqlplus / as sysdba
```

```sql
password sys
password system
```

Το `password` ρωτά τον νέο κωδικό κρυφά, δύο φορές.

- **Data Guard:** η αλλαγή στον primary πάει μόνη της στο password file του db2 και του db3, μαζί με το redo.
  Έλεγχος: `echo "show configuration" | dgmgrl -silent /` → `SUCCESS`. Αν κάποιο μέλος γράψει `ORA-01017`, αντέγραψε το
  password file του db1 σε αυτό, όπως στο [ODIGIES_DG §7](ODIGIES_DG.md).
- **RAC:** το password file είναι στο ASM, κοινό για τους δύο κόμβους. Αρκεί ο ένας.
- **EMCDB:** ο SYS της χρειάζεται μόνο για αλλαγές στον EM (§5).

## 3. Οι χρήστες των εφαρμογών στη βάση (BANK, MM, PROPO)

Ως oracle στον **db1** (ο primary):

```bash
sqlplus / as sysdba
```

```sql
alter session set container = BANKPDB;      -- MMPDB για τον MM, PROPOPDB για τον PROPO
password bank                               -- mm, propo
```

Ο κωδικός όμως είναι **αποθηκευμένος και αλλού**. Μετά την αλλαγή, ενημέρωσε κάθε θέση, αλλιώς οι εφαρμογές δεν συνδέονται:

| Πού | Πώς |
|---|---|
| Forms και Reports της τράπεζας (wallet στο forms1) | ως oracle στο forms1: ξανά `forms/bk_wallet.sh` (ζητά τον νέο κωδικό) |
| Forms του mini market (wallet στο forms1) | ως oracle στο forms1: ξανά `tools/linux/mm_wallet.sh` του mini-market |
| k3s, τράπεζα | `sudo k3s kubectl -n bank delete secret bk-db`, μετά `sudo ~/bank-k8s/deploy.sh <tag>` (τον ζητά) |
| k3s, mini market | `sudo ~/mm-k3s/deploy.sh <tag> --password` |
| k3s, PROPO | `sudo k3s kubectl -n propo delete secret propo-db`, μετά `sudo ~/propo-k3s/deploy.sh <tag>` (τον ζητά) |

Το `<tag>` είναι το τρέχον. Το βλέπεις με `sudo k3s kubectl -n <namespace> get deploy -o wide` (στη στήλη IMAGES, μετά το `:`).

## 4. Οι χρήστες που κάνουν login στις εφαρμογές

### Τράπεζα (φόρμες, σελίδες, REST)

Τον κωδικό τον αλλάζει **ένας άλλος ADMIN**, από τη φόρμα `BK_USERS` ή από τις σελίδες (Χρήστες). Αν δεν υπάρχει
άλλος ADMIN, ως oracle στον db1:

```bash
sqlplus / as sysdba
```

```sql
alter session set container = BANKPDB;
accept p char prompt 'Νέος κωδικός: ' hide
declare
  v_id number;
begin
  select id into v_id from bank.bk_user where username = 'admin';
  bank.bk_auth.set_password(v_id, '&p');
  bank.bk_auth.unlock(v_id);
end;
/
undefine p
```

### Mini market

Ένας άλλος ADMIN από τη φόρμα των χρηστών. Αλλιώς, ως oracle στον db1:

```sql
alter session set container = MMPDB;
accept p char prompt 'Νέος κωδικός: ' hide
exec mm.mm_auth.set_password('admin', '&p')
exec mm.mm_auth.unlock('admin')
undefine p
```

### PROPO

Με το εργαλείο `AuthAdmin`, μέσα στο pod του auth (k3s1, ως chris):

```bash
sudo k3s kubectl -n propo exec -it deploy/auth-api -- java -cp "/app/classes:/app/lib/*" propo.auth.AuthAdmin reset-password chris
```

Υπάρχουν επίσης `unlock chris` και `reset-2fa chris` (αν χάθηκε το κινητό του 2FA). Με Docker Compose, το ίδιο κάνει το
`./auth-admin.sh reset-password chris` του PROPOApplication.

### Cafe POS

Ένας άλλος ιδιοκτήτης από τους «Χρήστες». Αν δεν υπάρχει άλλος (k3s1, ως chris):

```bash
sudo k3s kubectl -n cafe exec -it deploy/cafe-server -- java -cp /app/cafe-pos-server.jar cafe.tools.ResetPassword admin
```

Ζητά τον νέο κωδικό κρυφά, ξεκλειδώνει τον λογαριασμό και κλείνει τις παλιές συνδέσεις. Τα δεδομένα μένουν όπως είναι.
Αυτό υπάρχει από το PR του cafe-pos για το `ResetPassword`.

## 5. Enterprise Manager

**SYSMAN** (ο χρήστης της κονσόλας), ως oracle στο em1. Το `config oms` ρωτά κρυφά τον SYS της EMCDB και τον νέο κωδικό
του SYSMAN:

```bash
E=/u01/app/oracle/middleware/oms_home/bin/emctl
$E stop oms
$E config oms -change_repos_pwd -use_sys_pwd
$E start oms
```

Μετά, ο SYSMAN αλλάζει και στους agents που τον χρησιμοποιούν για τις βάσεις (κονσόλα: **Setup → Security →
Named Credentials**), αν έχεις αποθηκεύσει εκεί τον SYSMAN.

**Ο κωδικός εγγραφής των agents** (τον ζητά το `em_agent.sh`): στην κονσόλα, **Setup → Security → Registration
Passwords → Add Registration Password**. Φτιάχνεις έναν καινούργιο, και τον χρησιμοποιείς στον επόμενο agent.

**Ο weblogic του EM:** η αλλαγή του είναι πιο σύνθετη και σπάνια χρειάζεται, γιατί ο EM δεν τον ζητά στην καθημερινή
δουλειά.

## 6. Ό,τι δεν ξέρει κανείς

Κάποια μυστικά **δεν τα ξέρει κανείς**, και δεν χρειάζεται να τα ξέρει:

| Μυστικό | Αν χαθεί |
|---|---|
| ο κωδικός της βάσης του Cafe POS (Secret `cafe-db`) | είναι μόνο στο cluster. Η PostgreSQL τον κρατά και στη δική της βάση, οπότε **μην** σβήσεις το Secret όσο υπάρχει η βάση |
| τα κλειδιά του auth του PROPO (Secret `propo-auth-keys`) | ξαναφτιάχνονται, αλλά τότε όλοι κάνουν ξανά login και ξαναστήνουν το 2FA ([docs/AUTH.md](https://github.com/ckokolog-ship-it/PROPOApplication/blob/main/docs/AUTH.md) του PROPOApplication) |
| το token και το kubeconfig του k3s | μόνο στους κόμβους. Ποτέ δεν μοιράζονται |
