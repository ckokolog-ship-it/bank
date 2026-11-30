# Oracle RAC στο εργαστήριο (i9)

Ένα **RAC δύο κόμβων**: μία βάση, δύο instances σε δύο VMs, που γράφουν μαζί στους ίδιους δίσκους (ASM). Αν πέσει ο ένας
κόμβος, οι συνδέσεις του πηγαίνουν στον άλλο. Τρέχει στο i9 (Intel i9-12900H, 64 GB), **ξεχωριστά** από το Data Guard
του laptop ([ODIGIES_DG.md](ODIGIES_DG.md)). Λογισμικό: Grid Infrastructure και βάση 26ai (23.26.1) Enterprise Edition.

| | Public | VIP | Interconnect |
|---|---|---|---|
| rac1 | 192.168.178.231 | .233 (rac1-vip) | 10.10.10.1 (rac1-priv) |
| rac2 | 192.168.178.232 | .234 (rac2-vip) | 10.10.10.2 (rac2-priv) |
| SCAN | .235 (rac-scan) | | |

- **Public:** η κάρτα που γεφυρώνεται στο FRITZ!Box.
- **VIP:** μια διεύθυνση που ο Clusterware μεταφέρει στον άλλο κόμβο όταν πέσει ο δικός της.
- **SCAN:** το ένα όνομα με το οποίο συνδέονται οι εφαρμογές, όποιοι κόμβοι κι αν τρέχουν.
- **Interconnect:** ένα internal network του VirtualBox (`racpriv`) μόνο για τους δύο κόμβους. Από εδώ περνά το Cache Fusion.

Οι .231–.235 πρέπει να είναι **έξω από το DHCP** του FRITZ!Box: Home Network → Network → Network Settings → IPv4 Settings.

Τα βήματα, ένα PR για καθένα:

1. **Τα VMs, οι κοινοί δίσκοι, το δίκτυο, το ssh** (αυτός ο οδηγός, §1–§5).
2. Το Grid Infrastructure: Clusterware και ASM (`gridSetup.sh -silent`).
3. Τα disk groups DATA και RECO, το λογισμικό της βάσης και στους δύο κόμβους, και η RAC βάση με PDB (dbca).
4. Η τράπεζα στο RAC και δοκιμές: πτώση κόμβου και ενημέρωση κόμβο-κόμβο.

## 0. Το i9

- **Χωρίς Hyper-V/VBS**, αλλιώς το VirtualBox τρέχει πάνω από τον hypervisor των Windows και είναι πολύ αργό. Σε PowerShell ως
  Administrator, το `Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard |
  Select-Object VirtualizationBasedSecurityStatus` πρέπει να δείχνει **0**.
- VirtualBox 7.1.
- Η κάρτα για το bridge είναι αυτή με IP 192.168.178.x, εδώ η `Realtek USB 5GbE Family Controller`. Δες τη λίστα με
  `VBoxManage list bridgedifs`.
- Σε έναν φάκελο, π.χ. `D:\RAC`:
  - το ISO του Oracle Linux 9;
  - το `LINUX.X64_2326100_grid_home.zip` και το `LINUX.X64_2326100_db_home.zip`;
  - τα `vms.ps1` και `rac_disks.ps1`.

  Τα δύο scripts τα παίρνεις από το forms1. Στο forms1, ως oracle:
  ```bash
  cd ~/bank && git pull && cp k8s/vms.ps1 rac/rac_disks.ps1 /tmp/ && chmod 644 /tmp/vms.ps1 /tmp/rac_disks.ps1
  ```
  Στο i9:
  ```powershell
  scp chris@192.168.178.200:/tmp/vms.ps1 chris@192.168.178.200:/tmp/rac_disks.ps1 D:\RAC\
  ```

## 1. Τα VMs (i9)

Στο `D:\RAC`, σε PowerShell, **στο ίδιο παράθυρο** και όχι με `powershell -File`:

```powershell
cd D:\RAC
Set-ExecutionPolicy -Scope Process Bypass -Force
.\vms.ps1 -Iso "D:\RAC\OracleLinux-R9-U8-x86_64-dvd.iso" -Names rac1,rac2 -MemoryMB 12288 -Cpus 4 -DiskGB 100 -Adapter "Realtek USB 5GbE Family Controller"
```

- Κάθε VM έχει 12 GB μνήμη, 4 vCPU και δίσκο 100 GB. Ο δίσκος μεγαλώνει όσο γεμίζει.
- Το script ζητά έναν **καινούργιο** κωδικό για τον chris και τον root.
- Η εγκατάσταση θέλει 10–15 λεπτά.

Μετά, στην **κονσόλα** κάθε VM, login ως chris:
- `sudo whoami` πρέπει να απαντήσει `root`. Αν πει «not in the sudoers file», γράψε `su -` (με παύλα), μετά
  `usermod -aG wheel chris`, `exit`, `exit`, και ξανά login.
- `ip -4 addr | grep 192.168` δείχνει την IP που πήρε από το DHCP. **Σημείωσέ τη.**

## 2. Οι κοινοί δίσκοι και το interconnect (i9)

**Σβήσε και τα δύο VMs** (`sudo shutdown -h now`). Μετά:

```powershell
.\rac_disks.ps1
```

- Προσθέτει σε κάθε VM μια δεύτερη κάρτα στο internal network `racpriv`.
- Φτιάχνει τρεις **κοινούς δίσκους**, σταθερού μεγέθους (shareable):
  - CRS, 10 GB: το registry του cluster και το voting file;
  - DATA, 40 GB;
  - RECO, 20 GB.

  Τους συνδέει και στα δύο VMs. Γράφονται ολόκληροι, περίπου 70 GB, και θέλουν μερικά λεπτά.

Ξεκίνα τα δύο VMs.

## 3. Τα αρχεία στα VMs

**Από το i9**, το zip του grid **μόνο στο rac1**, στην IP του DHCP που σημείωσες:

```powershell
scp "D:\RAC\LINUX.X64_2326100_grid_home.zip" chris@<IP του rac1>:
```

**Από το forms1** (ως oracle), τα scripts:

```bash
scp rac/rac_host.sh rac/rac_ssh.sh chris@<IP του rac1>:
scp rac/rac_host.sh chris@<IP του rac2>:
```

## 4. Κάθε κόμβος (κονσόλα)

Το script αλλάζει την IP, οπότε το ssh θα κοπεί. Γι' αυτό τρέξ' το **από την κονσόλα του VirtualBox**.

**rac1:**
```bash
sudo bash ~/rac_host.sh 1 ~/LINUX.X64_2326100_grid_home.zip
```

**rac2:**
```bash
sudo bash ~/rac_host.sh 2
```

Τι κάνει:
- όνομα και IPs (public .231/.232, interconnect 10.10.10.1/.2);
- το `/etc/hosts` με κόμβους, VIPs και SCAN;
- το πακέτο προαπαιτούμενων και τις ομάδες του ASM;
- το firewall: ο άλλος κόμβος και το interconnect είναι trusted, και η θύρα 1521 ανοιχτή για τους clients;
- τους κοινούς δίσκους ως `/dev/oracleasm/crs1`, `data1`, `reco1`, ιδιοκτησίας `oracle:asmadmin`;
- στο rac1, αποσυμπιέζει το grid στο `/u01/app/23.0.0/grid`.

Στο τέλος βλέπεις τα τρία `/dev/oracleasm/...`. Από εδώ και πέρα δουλεύεις με ssh στις .231 και .232. Σβήσε και το zip:
`rm ~/LINUX.X64_2326100_grid_home.zip`.

## 5. ssh ανάμεσα στους κόμβους (rac1)

Ο installer του grid αντιγράφει το home του στο rac2 και τρέχει εντολές εκεί ως `oracle`, χωρίς κωδικό. Στο rac1:

```bash
sudo bash ~/rac_ssh.sh
```

Ζητά τον κωδικό του chris στο rac2: μία φορά για το scp, μία για το ssh και μία για το sudo εκεί. Στο τέλος δείχνει `rac2` και
`rac1`, δηλαδή ο oracle πήγε από το rac1 στο rac2 και πίσω χωρίς κωδικό.

### Αν κάτι πάει στραβά

| Μήνυμα | Τι κάνεις |
|--------|-----------|
| `not the 3 shared disks` | Τα VMs ξεκίνησαν πριν από το `rac_disks.ps1`, ή αυτό δεν τελείωσε. Ξαναέλεγξε με `lsblk` |
| `no second card` | Το `rac_disks.ps1` δεν έβαλε τη δεύτερη κάρτα. Τρέξ' το ξανά με τα VMs σβηστά |
| `ssh of oracle without a password did not work` | Τρέξε ξανά το `rac_ssh.sh` |

## 6. Το Grid Infrastructure (rac1)

Ο **Clusterware** ενώνει τους δύο κόμβους σε cluster. Το **ASM** διαχειρίζεται τους κοινούς δίσκους. Από το forms1 (ως oracle):

```bash
cd ~/bank && git pull
scp rac/rac_grid.sh chris@192.168.178.231:
```

Στο **rac1** (ssh στην .231):

```bash
sudo bash ~/rac_grid.sh
```

1. **Έλεγχοι:** το grid έχει αποσυμπιεστεί, ο oracle μπαίνει στο rac2 χωρίς κωδικό, και ο κοινός δίσκος φαίνεται και στους δύο κόμβους.
2. **Ο κωδικός του ASM** (SYS και ASMSNMP), δύο φορές. **Χωρίς `@`, `"` και `/`**, γιατί σπάνε τα εργαλεία. Μπαίνει σε ένα
   response file που διαβάζει μόνο ο oracle και σβήνεται στο τέλος.
3. **cluvfy:** ο έλεγχος των προαπαιτούμενων. Η αναφορά του γράφεται στο `/u01/app/oracle/rac_grid/cluvfy.txt`. Σε εργαστήριο
   κάποια αποτυγχάνουν (swap, DNS για το SCAN), και αυτό δεν σταματά την εγκατάσταση.
4. **`gridSetup.sh -silent`** (10–20 λεπτά): αντιγράφει το λογισμικό στο rac2 και ρυθμίζει το cluster `rac`, με SCAN `rac-scan`,
   τα VIPs και το disk group **CRS** στο `/dev/oracleasm/crs1`.
5. **Τα scripts του root:** πρώτα στο rac1 (ξεκινά το cluster) και μετά στο rac2 (μπαίνει στο cluster). Για το rac2 ζητά τον
   κωδικό του chris και του sudo εκεί. Το `root.sh` θέλει 5–10 λεπτά σε κάθε κόμβο.
6. **Τα configuration tools.**
7. **Τι τρέχει:** στο τέλος δείχνει το `crsctl stat res -t`, το SCAN και το ASM.

Στο τέλος πρέπει να δεις:

```
CRS-4537: Cluster Ready Services is online
...
ora.asm  ONLINE ONLINE rac1 / rac2
ora.rac1.vip  ONLINE ONLINE rac1
ora.rac2.vip  ONLINE ONLINE rac2
ora.scan1.vip ONLINE ONLINE ...
```

Έλεγχος, ως oracle (`sudo su - oracle`):

```bash
crsctl stat res -t
olsnodes -n -s
asmcmd lsdg
```

### Αν κάτι πάει στραβά

| Μήνυμα | Τι κάνεις |
|--------|-----------|
| `gridSetup.sh: <νούμερο>` | Το log είναι στο `/u01/app/oraInventory/logs/GridSetupActions*/gridSetupActions*.log`. Στείλε μου τις τελευταίες 50 γραμμές |
| το `root.sh` του rac1 αποτυγχάνει | `sudo tail -50 /u01/app/oracle/crsdata/rac1/crsconfig/rootcrs_rac1_*.log` |
| `PRVG-…` / `INS-…` στο cluvfy | Στείλε μου το `grep -B2 -A6 FAILED /u01/app/oracle/rac_grid/cluvfy.txt` |

## 7. Η RAC βάση (rac1)

**Από το i9**, το zip της βάσης στο rac1:

```powershell
scp "D:\RAC\LINUX.X64_2326100_db_home.zip" chris@192.168.178.231:
```

**Από το forms1** (ως oracle):

```bash
cd ~/bank && git pull
scp rac/rac_db.sh chris@192.168.178.231:
```

**Στο rac1:**

```bash
sudo bash ~/rac_db.sh ~/LINUX.X64_2326100_db_home.zip
```

1. **Disk groups:** το **DATA** στο `data1` και το **RECO** στο `reco1`, με external redundancy, mounted και στους δύο κόμβους.
2. **Το λογισμικό της βάσης** στο `/u01/app/oracle/product/26ai/dbhome_1`:
   - το zip αποσυμπιέζεται στο rac1;
   - το `runInstaller -silent` για τους κόμβους rac1 και rac2 το αντιγράφει μόνο του στο rac2;
   - το `root.sh` τρέχει και στους δύο. Για το rac2 ζητά τον κωδικό του chris και του sudo.
3. **dbca** (30–60 λεπτά): η **RAC** CDB **`BANKRAC`**, με instances **`BANKRAC1`** (rac1) και **`BANKRAC2`** (rac2) και το PDB
   **`BANKPDB`**. Τα αρχεία μπαίνουν στο `+DATA`, το recovery area και τα archived logs στο `+RECO`.
   Το **dbca ζητά τους κωδικούς** (SYS, SYSTEM, PDB). Βάλε έναν ισχυρό κωδικό, χωρίς `@` και `"`.
4. **Το περιβάλλον του oracle:** μετά το login είσαι στη βάση (`db`). Με την εντολή `grid` πας στο ASM και το Clusterware, και με
   `db` γυρίζεις πίσω.
5. **Τι τρέχει:**

```
Instance BANKRAC1 is running on node rac1
Instance BANKRAC2 is running on node rac2
   INST_ID INSTANCE_NAME    HOST_NAME        STATUS
         1 BANKRAC1         rac1.home.lan    OPEN
         2 BANKRAC2         rac2.home.lan    OPEN
```

Έλεγχος, ως oracle (`sudo su - oracle`) σε οποιονδήποτε κόμβο:

```bash
srvctl status database -db BANKRAC
sqlplus system@//rac-scan.home.lan:1521/BANKPDB
```

Η σύνδεση μέσω **SCAN** πηγαίνει σε όποιο instance έχει λιγότερο φόρτο.

## 8. Δοκιμή: πτώση κόμβου

1. Στο rac1 (ως oracle): `sqlplus system@//rac-scan.home.lan:1521/BANKRAC_BANKPDB` και
   `select instance_name from v$instance;`. Ξανασυνδέσου μέχρι να πέσεις στο **BANKRAC2**.
2. VirtualBox: **rac2 → Close → Power Off**.
3. Το επόμενο `select` στο ίδιο sqlplus βγάζει σφάλμα (η σύνδεση χάθηκε). Μια νέα σύνδεση πηγαίνει στο **BANKRAC1**.
4. Με `srvctl status database -db BANKRAC` βλέπεις ότι το BANKRAC2 δεν τρέχει. Με `crsctl stat res -t` βλέπεις ότι
   ο **VIP του rac2 τρέχει πλέον στο rac1**. Γι' αυτό οι clients του παίρνουν αμέσως «refused» αντί να περιμένουν timeout.
5. Ξεκίνα το rac2. Σε 3–5 λεπτά το BANKRAC2 και ο VIP επιστρέφουν μόνα τους.

Στο βήμα 3 η εφαρμογή **βλέπει** σφάλμα. Με την υπηρεσία `bank_rac` (§9) και **Application Continuity** δεν το βλέπει:
η σύνδεση συνεχίζει στο άλλο instance και η συναλλαγή ξαναπαίζεται.

## 9. Η τράπεζα στο RAC

Ένα αντίγραφο του `BANK` από τον **db1** (τον primary του Data Guard στο laptop) στο `BANKPDB` του RAC. Η τράπεζα συνεχίζει στον
db1, και το RAC είναι το εργαστήριο.

**Από το forms1** (ως oracle):

```bash
cd ~/bank && git pull
scp rac/db1_export.sh rac/rac_bank.sh chris@192.168.178.221:
```

**Στον db1:**

```bash
sudo bash ~/db1_export.sh
```

- Το `expdp` ζητά τον κωδικό του **SYSTEM του db1**. Αν έχει `@`, γράψ' τον μέσα σε διπλά εισαγωγικά.
- Το `scp` ζητά τον κωδικό του **chris στο rac1**.
- Στέλνει στο rac1 το dump, τα αρχεία του AI και το `rac_bank.sh`.

**Στο rac1:**

```bash
sudo bash ~/rac_bank.sh
```

1. Τα αρχεία του AI πηγαίνουν στο `/u01/app/oracle/bank` **και των δύο κόμβων**, γιατί οποιοδήποτε instance μπορεί να τα διαβάσει.
2. `impdp` στο `BANKPDB`. Ζητά τον κωδικό του **SYSTEM του BANKRAC**, αυτόν του dbca. Ο `BANK` έρχεται με τον κωδικό που είχε.
3. Τα δικαιώματα που δεν μεταφέρει το Data Pump: `DBMS_CRYPTO`, οι κατάλογοι και το ACL προς το Ollama.
4. Η υπηρεσία **`bank_rac`**, και στα δύο instances, με **Transparent Application Continuity**:
   - `failovertype AUTO`: η συνεδρία ενός κόμβου που πέφτει συνεχίζει στον άλλο και η συναλλαγή της ξαναπαίζεται;
   - `commit_outcome`: η εφαρμογή μαθαίνει αν το commit της πρόλαβε;
   - `drain_timeout`: σε προγραμματισμένη στάση, οι συνδέσεις μεταφέρονται ήσυχα;
   - FAN (ONS): ειδοποιήσεις για τα pools των εφαρμογών.
5. Στο τέλος: τα αντικείμενα, όσα είναι invalid (πρέπει να μην υπάρχει κανένα), τα μοντέλα του AI, οι λογαριασμοί, και το connect
   string για εφαρμογές:

```
jdbc:oracle:thin:@(DESCRIPTION=(CONNECT_TIMEOUT=5)(TRANSPORT_CONNECT_TIMEOUT=3)(RETRY_COUNT=20)(RETRY_DELAY=3)(ADDRESS=(PROTOCOL=TCP)(HOST=192.168.178.235)(PORT=1521))(CONNECT_DATA=(SERVICE_NAME=bank_rac)))
```

Για τον βοηθό AI πάνω στο RAC, πρόσθεσε τις .231 και .232 στον κανόνα του firewall των Windows για το Ollama.
Σε PowerShell ως Administrator:
`Set-NetFirewallRule -DisplayName "Ollama bank DG" -RemoteAddress 192.168.178.221,192.168.178.222,192.168.178.231,192.168.178.232`.

Επόμενο βήμα: το bk-api με Application Continuity (pool με replay και FAN), και δοκιμή πτώσης κόμβου με συναλλαγές σε εξέλιξη.

## 10. Disaster recovery: ο standby της BANKRAC στο DR site (racdr)

Το RAC προστατεύει από την πτώση ενός κόμβου, όχι από την απώλεια του i9 ή του σπιτιού. Ο **racdr** (192.168.182.231)
είναι ένας **physical standby** της BANKRAC, **single instance**, στο **DR site**: άλλο σπίτι, άλλο δίκτυο
(192.168.182.x), ενωμένο με το lab από το **IPsec LAN-LAN των δύο FRITZ!Box** (περίπου 7 ms, MTU 1390).

| Μέλος | Πού | Ρόλος | Redo |
|---|---|---|---|
| `BANKRAC` (BANKRAC1, BANKRAC2) | rac1, rac2 (i9) | primary | |
| `BANKRAC_DR` (BANKRAC) | racdr (DR site) | physical standby | **ASYNC** |

Το VM φτιάχνεται στον υπολογιστή του DR με το `k8s/vms.ps1` (`-Names racdr -MemoryMB 12288 -Cpus 4 -DiskGB 200`, με
την κάρτα του δικτύου 192.168.182.x), σταθερή IP 192.168.182.231/24 με gateway 192.168.182.1. Από το racdr:
`ping -M do -s 1300 192.168.178.231` πρέπει να απαντά.

### 10.1 Τα αρχεία

Το zip της βάσης, από τα Windows του DR (είναι στο `C:\RAC`):

```powershell
scp C:\RAC\LINUX.X64_2326100_db_home.zip chris@192.168.182.231:
```

Από το **forms1** (ως oracle):

```bash
cd ~/bank && git pull
scp dg/db_host.sh rac/racdr.sh chris@192.168.182.231:
for h in 192.168.178.231 192.168.178.232; do scp rac/racdr_primary.sh chris@$h: ; done
```

### 10.2 Το λογισμικό στον racdr (ως chris)

```bash
sudo BK_NAME=racdr BK_SID=BANKRAC BK_GW=192.168.182.1 BK_DNS=192.168.182.1 bash ~/db_host.sh 192.168.182.231 ~/LINUX.X64_2326100_db_home.zip
```

Το όνομα `racdr`, τα ονόματα του lab στο `/etc/hosts` (και του RAC: rac1, rac2, τα VIPs, το SCAN), το λογισμικό 26ai.

### 10.3 Η πλευρά του RAC

Στον **rac1 και στον rac2** (και στους δύο: το RMAN του racdr μπαίνει μέσω του SCAN σε όποιο instance τύχει, και από εκεί
συνδέεται πίσω ως `BANKRAC_DR`· χωρίς αυτό στον rac2: `ORA-12154`), ως chris: ο racdr στο `/etc/hosts` και το
`BANKRAC_DR` στο `tnsnames.ora`:

```bash
sudo bash ~/racdr_primary.sh
```

Στον **rac1**, μία φορά: η BANKRAC έτοιμη για Data Guard (force logging, standby redo logs και των δύο threads, τα
αρχεία του Broker στο ASM, ο Broker και στα δύο instances, flashback), και το password file της (από το ASM) στο home του
chris:

```bash
sudo bash ~/racdr_primary.sh --primary
scp ~/orapwBANKRAC chris@192.168.182.231: && rm ~/orapwBANKRAC
```

### 10.4 Ο standby στον racdr (ως chris)

```bash
sudo bash ~/racdr.sh
```

Βάζει MTU 1390, listener, `tnsnames.ora`, το password file, και κάνει **RMAN DUPLICATE … FOR STANDBY FROM ACTIVE
DATABASE** από το RAC, μέσα από το IPsec (20–60 λεπτά). Ζητά **δύο φορές τον SYS** της BANKRAC (τον ίδιο).

Στον **rac1**, ο Broker (η διαμόρφωση `bankrac`, ο racdr σε ASYNC):

```bash
sudo bash ~/racdr_primary.sh --broker
```

Στον **racdr** ξανά, για το flashback:

```bash
sudo bash ~/racdr.sh
```

Έλεγχος (rac1, ως chris· το `dgmgrl` είναι μόνο στο περιβάλλον του oracle):

```bash
sudo -iu oracle bash -c 'echo "show configuration" | dgmgrl -silent /'
sudo -iu oracle bash -c 'echo "show database bankrac_dr" | dgmgrl -silent /'
```

`BANKRAC` primary, `bankrac_dr` physical standby, **SUCCESS**· στο δεύτερο `Transport Lag` και `Apply Lag` λίγα
δευτερόλεπτα. Η πρώτη φορά (30/11/2026): το RMAN από το RAC στο DR site μέσω του IPsec, και μετά 0 δευτερόλεπτα και τα
δύο.

### 10.5 Αν χαθεί το RAC

Στον racdr (ως oracle, `export ORACLE_SID=BANKRAC`): `dgmgrl /`, `failover to BANKRAC_DR;`. Η BANKRAC ανοίγει στο DR
site, single instance. Όταν γυρίσει το RAC: `reinstate database BANKRAC;` (με το flashback), και μετά switchover πίσω.

Δοκιμή χωρίς απώλεια, όπως στο Data Guard της BANK: `validate database BANKRAC_DR;`, `switchover to BANKRAC_DR;`, και
πίσω `switchover to BANKRAC;`.
