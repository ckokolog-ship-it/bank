"""test_dg.py -- the scripts of Data Guard (dg/): bash -n; db_host.sh refuses forms1 and the k3s nodes, wants root,
installs software only, Enterprise Edition, into the home of 26ai; no password in it. Runs everywhere.

    python3 -m pytest -q tests/test_dg.py
"""
import glob
import os
import re
import subprocess

DG = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'dg')


def text(name):
    with open(os.path.join(DG, name), encoding='utf-8') as f:
        return f.read()


def test_the_shell_scripts_parse():
    files = glob.glob(os.path.join(DG, '*.sh'))
    assert files
    for f in files:
        subprocess.run(['bash', '-n', f], check=True)


def test_db_host():
    s = text('db_host.sh')
    assert 'set -euo pipefail' in s
    assert re.search(r'forms1\*\|k3s\*\) die', s)
    assert 'id -u' in s and 'die "as root' in s
    assert 'INSTALL_DB_SWONLY' in s and re.search(r'installEdition EE', s)
    assert '/u01/app/oracle/product/26ai/dbhome_1' in s
    assert 'oracle-ai-database-preinstall-26ai' in s and 'oracle-database-preinstall-23ai' in s
    assert '-silent' in s and 'root.sh' in s
    assert not re.search(r'(?i)password\s*=', s)


def test_db_host_refuses_without_arguments():
    r = subprocess.run(['bash', os.path.join(DG, 'db_host.sh')], capture_output=True, text=True)
    assert r.returncode != 0


def test_vms_ps1_splits_the_names():
    # powershell -File passes -Names db1,db2 as the one string 'db1,db2' (it made a VM 'db1,db2')
    with open(os.path.join(DG, '..', 'k8s', 'vms.ps1'), encoding='utf-8') as f:
        s = f.read()
    assert "-split ','" in s and 'Resolve-Path $Iso' in s


def test_primary():
    s = text('primary.sh')
    assert re.search(r'db1\) ;;', s) and 'die "as root' in s
    assert '-createAsContainerDatabase true' in s and '-pdbName BANKPDB' in s and '-enableArchive true' in s
    # the passwords: asked by dbca, never on its command line
    assert not re.search(r'-(sys|system|pdbAdmin)Password', s)
    for want in ('force logging', 'flashback on', 'add standby logfile', 'standby_file_management = AUTO',
                 'dg_broker_start = TRUE', "db_unique_name='%s'", 'BANK_DB1_DGMGRL', 'oracle-bank'):
        assert want in s or want.replace('BANK_DB1', '${UNIQUE}') in s, want


def test_export_and_import():
    e, i = text('export.sh'), text('import.sh')
    assert 'forms1*) ;;' in e and 'expdp' in e and 'schemas=BANK' in e and 'flashback_time' in e
    assert 'db1) ;;' in i and 'impdp' in i and 'PRIMARY' in i
    # what Data Pump does not carry: the grant of SYS, the directories, the ACL
    for want in ('dbms_crypto', 'bk_models', 'bk_docs', 'append_host_ace', 'compile_schema'):
        assert want in i, want
    # never a password on the command line (expdp, impdp ask)
    assert not re.search(r'(?i)(system|bank)/\S', e + i)


def test_standby_and_broker():
    s, b = text('standby.sh'), text('broker.sh')
    assert 'db2|db3|dbdr) ;;' in s and 'for standby from active database' in s and "db_unique_name = '$UNIQUE'" in s
    assert 'orapw$SID' in s and 'BANK_DB2_DGMGRL' in s.replace('${UNIQUE}', 'BANK_DB2')
    # RMAN asks the passwords: never on its command line
    assert 'rman target sys@BANK_DB1 auxiliary sys@$UNIQUE ' in s and not re.search(r'sys/\S', s)
    assert 'db1) ;;' in b and 'create configuration bank' in b and 'enable configuration' in b
    assert 'dgmgrl -silent /' in b


def test_running_asked_to_the_instance():
    # 26ai names its processes otherwise: pgrep missed a running standby and standby.sh began a duplicate again
    for f in ('primary.sh', 'standby.sh'):
        s = text(f)
        assert 'pgrep' not in s and 'select status from v$instance' in s, f
    s = text('standby.sh')
    assert "set state='APPLY-OFF'" in s and "set state='APPLY-ON'" in s


def test_fsfo_and_observer():
    f, o = text('fsfo.sh'), text('observer.sh')
    for want in ("LogXptMode = 'FASTSYNC'", 'MaxAvailability', 'FastStartFailoverTarget', 'enable fast_start failover',
                 'FastStartFailoverAutoReinstate = TRUE'):
        assert want in f, want
    assert 'forms1*) ;;' in o and 'mkstore' in o and 'createCredential BANK_DB1 sys' in o
    assert 'dgmgrl -silent /@BANK_DB1' in o and 'start observer' in o and 'Restart=always' in o
    # the wallet: never a password in clear
    assert not re.search(r'sys/\S', f + o)


def test_observer_check_reads_all():
    # grep -q in a pipe with pipefail: a connection that worked counted as failed
    o = text('observer.sh')
    assert 'tee /dev/stderr | grep -q' not in o and 'grep -qi "bank_db2" <<<"$OUT"' in o


def test_the_listener_starts_with_the_database():
    # after a power off of db1 the database came up, its listener not: the reinstate could not reach it
    for f in ('primary.sh', 'standby.sh', 'oracle_unit.sh'):
        s = text(f)
        assert "ExecStartPre=-/usr/bin/bash -c '$ORACLE_HOME/bin/lsnrctl start'" in s, f
        assert s.index('ExecStartPre=-') < s.index("ExecStart=/usr/bin/bash -c '$ORACLE_HOME/bin/dbstart"), f
        # SELinux: systemd never runs a file of /u01 itself (203/EXEC on db2)
        assert not re.search(r'^Exec\w*=-?\$ORACLE_HOME', s, re.M), f


def test_observer_knows_the_host_names():
    # the broker starts a database by the host name of its static entry (db2.home.lan): ORA-12545 on forms1
    o = text('observer.sh')
    assert '192.168.178.222 db2.home.lan' in o and '192.168.178.221 db1.home.lan' in o


def test_active_data_guard_and_the_services():
    s = text('adg.sh')
    assert "mk('bank_rw')" in s and "mk('bank_ro')" in s
    assert 'after startup on database' in s and 'open read only' in s
    # bank_rw only on the primary; the apply stopped and started again around the open
    assert "if r = 'PRIMARY' then" in s and "down('bank_rw')" in s
    assert s.index("APPLY-OFF") < s.index('alter database open read only') < s.index("APPLY-ON")


def test_adg_switches_the_log_from_the_root():
    s = text('adg.sh')
    assert s.index('alter session set container = CDB$ROOT;') < s.index('alter system archive log current;')


def test_local_listener_by_address():
    # LISTENER_BANK (dbca) went to db2 with the spfile; its tnsnames.ora did not know it: bank_ro not registered
    assert "(HOST=db1.home.lan)(PORT=1521))'' scope = both" in text('primary.sh')
    s = text('standby.sh')
    assert s.count("local_listener = '(ADDRESS=(PROTOCOL=TCP)(HOST=$H.home.lan)(PORT=1521))'") == 2


def test_the_applications_to_bank_rw():
    a = text('apps_forms.sh')
    assert 'SERVICE_NAME = $SERVICE' in a and 'SERVICE=${SERVICE:-bank_rw}' in a and 'ALIAS=${ALIAS:-BK_DB}' in a
    assert '192.168.178.221' in a and '192.168.178.222' in a and '192.168.178.223' in a and '192.168.182.221' in a   # db3, dbdr
    # another application (the mini market) with its own alias, service and table of the check
    assert 'ALIAS=MM_DB SERVICE=mm_rw CHECK=mm_item' in a and 'from $CHECK' in a
    assert '.bak' in a and 'RETRY_COUNT' in a and 'PRIMARY' in a
    with open(os.path.join(DG, '..', 'k8s', 'deploy.sh'), encoding='utf-8') as f:
        d = f.read()
    url = re.search(r"DG_URL='([^']*)'", d).group(1)
    # through the sed of deploy.sh (# its delimiter) and into YAML
    assert '#' not in url and '&' not in url and 'SERVICE_NAME=bank_rw' in url and 'DB_URL=${BK_DB_URL:-$DG_URL}' in d


def test_apps_forms_replaces_only_its_entry(tmp_path):
    # the awk of apps_forms.sh: BK_DB out (its parentheses to the end), MM_DB and the rest kept
    a = text('apps_forms.sh')
    prog = a[a.index("awk -v a=\"$ALIAS\" '") + len("awk -v a=\"$ALIAS\" '"):]
    prog = prog[:prog.index("' \"$TNS\"")]
    t = tmp_path / 't.ora'
    t.write_text('MM_DB =\n  (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = forms1)(PORT = 1521))\n'
                 '    (CONNECT_DATA = (SERVICE_NAME = FREEPDB1)))\n\nBK_DB =\n  (DESCRIPTION = (ADDRESS = '
                 '(PROTOCOL = TCP)(HOST = forms1.home.lan)(PORT = 1521))\n    (CONNECT_DATA = (SERVICE_NAME = '
                 'FREEPDB1)))\nX = (DESCRIPTION = (CONNECT_DATA = (SID = Y)))\n')
    out = subprocess.run(['awk', '-v', 'a=BK_DB', prog, str(t)], capture_output=True, text=True, check=True).stdout
    assert 'BK_DB' not in out and 'MM_DB =' in out and 'X = (DESCRIPTION' in out and out.count('FREEPDB1') == 1


def test_a_pdb_for_another_application():
    s = text('pdb.sh')
    assert 'create pluggable database %s admin user %sadmin identified by' in s and 'save state' in s
    assert "mk('${PFX}_rw')" in s and "mk('${PFX}_ro')" in s and 'after startup on database' in s
    assert "if r = 'PRIMARY' then" in s and 'PRIMARY' in s and 'BANKPDB is the bank' in s
    # a PDB from the seed has no USERS
    assert 'create tablespace users' in s and 'default tablespace users' in s
    # the password: asked, through stdin, never an argument
    assert 'read -rsp' in s and not re.search(r'sqlplus[^|\n]*identified by', s)


def test_another_schema_to_its_pdb():
    e = text('schema_export.sh')
    assert 'forms1*) ;;' in e and 'schemas="$SCHEMA"' in e and 'flashback_time=systimestamp' in e
    assert 'die "the bank: dg/export.sh' in e and 'TNS_ADMIN=$DP/tns expdp' in e and 'schema_import.sh' in e
    i = text('schema_import.sh')
    assert 'database_role' in i and "open_mode = 'READ WRITE'" in i and 'BANKPDB is the bank' in i
    assert 'impdp system@$PDB' in i and 'drop user $NAME cascade' in i and 'compile_schema' in i
    # what Data Pump does not carry, for MM: DBMS_CRYPTO (the logins), DATA_PUMP_DIR (the backups)
    assert 'grant execute on sys.dbms_crypto to mm;' in i and 'grant read, write on directory data_pump_dir to mm;' in i
    for s in (e, i):
        assert not re.search(r'(?i)identified by|password=', s), 'the passwords: asked by expdp / impdp only'


def test_db3_the_third_member():
    st = text('standby.sh')
    assert 'db2|db3|dbdr) ;;' in st and 'UNIQUE=BANK_${H^^}' in st
    assert 'BANK_DB2' not in st.split('cat > "$NET/tnsnames.ora"')[0].split('UNIQUE=')[1].split('\n')[0]
    assert 'HOST = $H.home.lan' in st and 'auxiliary sys@$UNIQUE' in st and 'BANK_DB3 = (DESCRIPTION' in st
    assert 'db2.home.lan)(PORT=1521))' not in st          # the address of the host, not db2's
    h = text('db_host.sh')
    assert '192.168.178.223 db3.home.lan db3 # bank-hosts' in h and '.223 (db3)' in h
    t = text('third.sh')
    assert 'db1|db2|db3) ;;' in t and '--broker' in t and 'db3) IP=192.168.178.223' in t
    assert "add database %s as connect identifier is %s;" in t and 'U=BANK_${M^^}' in t
    assert "LogXptMode = 'ASYNC'" in t and "enable database %s;" in t
    assert '$TNS.before-$M' in t
    for f in ('adg.sh', 'oracle_unit.sh'):
        assert 'db1|db2|db3|dbdr)' in text(f), f
    d = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs', 'ODIGIES_DG.md'), encoding='utf-8').read()
    for c in ('## 15. Disaster recovery', '-Names db3', '192.168.178.223/24', 'third.sh --broker', 'failover to BANK_DB3;',
              'disable fast_start failover force;'):
        assert c in d, c


def test_the_flashback_waits_for_the_member_line():
    # 'Connected to "BANK_DB3"' matched "bank_db3" before the broker knew db3: the flashback tried too early
    s = text('standby.sh')
    assert 'grep -qiE "^[[:space:]]+${UNIQUE,,} - "' in s and 'grep -qi "${UNIQUE,,}"' not in s
    v = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'k8s', 'vms.ps1'), encoding='utf-8').read()
    assert 'chroot /mnt/sysimage usermod -aG wheel $User' in v


def test_the_applications_find_db3():
    # after a failover to db3 (the i9) every application finds the primary there by itself
    d = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'k8s', 'deploy.sh'), encoding='utf-8').read()
    assert '(HOST=192.168.178.222)(PORT=1521))(ADDRESS=(PROTOCOL=TCP)(HOST=192.168.178.223)(PORT=1521))' in d
    doc = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs', 'ODIGIES_DG.md'), encoding='utf-8').read()
    for c in ('### 15.10', 'validate database BANK_DB3;', 'disable fast_start failover;', 'switchover to BANK_DB3;',
              'switchover to BANK_DB1;', 'enable fast_start failover;'):
        assert c in doc, c
    assert doc.index('switchover to BANK_DB3;') < doc.rindex('switchover to BANK_DB1;') < doc.rindex('enable fast_start failover;')


def test_the_dr_drill_disables_fsfo_before_the_validate():
    # validate database BANK_DB3 said "No" while FSFO was on (db3 is not its target)
    doc = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs', 'ODIGIES_DG.md'), encoding='utf-8').read()
    sec = doc[doc.index('### 15.10'):doc.index('### 15.11')]
    assert sec.index('disable fast_start failover;') < sec.index('validate database BANK_DB3;') < sec.index('switchover to BANK_DB3;')


def test_dbdr_the_member_at_the_dr_site():
    t = text('third.sh')
    assert 'dbdr) IP=192.168.182.221' in t and 'db3|dbdr) M=$a' in t
    # the new member the last address of BANKPDB, whatever the last one was
    assert 'awk -v host="$M"' in t and "sub(/\\)\\)\\)$/, \"))\")" in t
    s = text('standby.sh')
    assert 'BANK_DBDR = (DESCRIPTION' in s and 'third.sh dbdr --broker' in s
    h = text('db_host.sh')
    assert '192.168.182.221 dbdr.home.lan dbdr # bank-hosts' in h and 'BK_MTU' in h and '802-3-ethernet.mtu' in h
    doc = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs', 'ODIGIES_DG.md'), encoding='utf-8').read()
    for c in ('## 16.', '-Names dbdr', '192.168.182.221/24', 'third.sh dbdr --broker', 'BK_NAME=dbdr'):
        assert c in doc, c


def test_third_rac_the_rac_names_on_every_member():
    t = text('third.sh')
    assert '--rac) RAC=1 ;;' in t and 'db1|db2|db3|dbdr) ;;' in t
    assert 'BANKRAC = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = rac-scan.home.lan)' in t
    assert 'BANKRAC_DR = (DESCRIPTION = (ADDRESS = (PROTOCOL = TCP)(HOST = racdr.home.lan)' in t
    for ip in ('192.168.178.233 rac1-vip', '192.168.178.234 rac2-vip', '192.168.178.235 rac-scan', '192.168.182.231 racdr'):
        assert ip in t, ip
    # the --rac part stops before the member steps: no BANK_DB3 by mistake
    assert t.index('if [ -n "$RAC" ]; then\n  echo') < t.index('exit 0\nfi\n\nif [ -n "$BROKER" ]')


def test_ergastirio_the_full_dr_drill():
    doc = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs', 'ODIGIES_ERGASTIRIO.md'),
               encoding='utf-8').read()
    sec = doc[doc.index('## 12.'):]
    order = ('disable fast_start failover;', 'switchover to BANK_DBDR;', 'dbdr PRIMARY', 'switchover to BANKRAC_DR;',
             'switchover to BANKRAC;', 'switchover to BANK_DB1;', 'enable fast_start failover;',
             'show fast_start failover;', 'db1 PRIMARY')
    at = 0
    for c in order:     # in this order, each after the one before
        at = sec.index(c, at) + len(c)
    # the FSFO of the RAC stays off (no observer): the warning of the drill
    assert 'ORA-16819' in sec and 'disable fast_start failover;` → `SUCCESS`' in sec
    assert sec.count('hostname') >= 5 and 'third.sh --rac' in sec


def test_dr_switch_the_drill_at_once():
    """dr_switch.sh: on forms1; the passwords of SYS read -s, to dgmgrl on stdin (not an argument, not a file); the
    order of §12 (Fast-Start Failover off before the BANK goes to dbdr, on again after it is back on db1); a
    validate before every switchover; the Forms and mm-api restarted; the applications asked"""
    t = text('dr_switch.sh')
    assert 'read -rsp' in t and "printf 'connect sys/\"%s\"@%s\\n'" in t
    assert 'NLS_LANG=AMERICAN_AMERICA.AL32UTF8' in t                 # (dgmgrl in Greek: nothing to grep)
    to_dr = t[t.index('\nto-dr)'):t.index('\nback)')]
    assert to_dr.index('fsfo "$BP" disable') < to_dr.index('switch "$BP" "$PW_BANK" BANK_DBDR')
    assert 'switch "$RP" "$PW_RAC" BANKRAC_DR' in to_dr and 'forms' in to_dr and 'apps' in to_dr
    back = t[t.index('\nback)'):]
    assert back.index('BANKRAC || die') < back.index('BANK_DB1 || die') < back.index('fsfo BANK_DB1 enable')
    assert "grep -Eqi 'Ready for Switchover:[[:space:]]*Yes'" in t
    assert 'systemctl restart weblogic-forms mm-api' in t
    assert 'rm -rf "$TNSD"' in t and 'unset PW_BANK PW_RAC' in t
    subprocess.run(['bash', '-n', os.path.join(DG, 'dr_switch.sh')], check=True)


def test_dr_switch_proves_the_data():
    """dr_switch: dr_proof save before the BANK leaves (before Fast-Start Failover off), compare after the Forms on
    the DR site and after back; never stopping the drill"""
    t = text('dr_switch.sh')
    to_dr = t[t.index('\nto-dr)'):t.index('\nback)')]
    assert to_dr.index('proof save') < to_dr.index('fsfo "$BP" disable')
    assert to_dr.index('forms; proof compare;') < to_dr.index('apps')
    back = t[t.index('\nback)'):]
    assert back.index('forms\n    proof compare') < back.index('back in the lab')
    assert 'dr_proof "$1" || true' in t


def _fake_sqlplus(tmp_path, rows, files):
    """a sqlplus of the wallet without a database: BK_DB unknown (ORA-12154); the others answer by the SQL asked"""
    f = tmp_path / 'sqlplus'
    f.write_text(f'''#!/bin/bash
sql=$(cat)
[ "$1" = BK_DB ] && {{ echo "ORA-12154: TNS:could not resolve the connect identifier"; exit 1; }}
case $sql in
  *server_host*) echo "  dbdr PRIMARY" ;;
  *"max("*) echo "  7" ;;
  *"from rv_file"*) echo "  {files}" ;;
  *"count(*)"*) echo "  {rows}:-" ;;
  *) echo "SP2-0042: unknown"; exit 1 ;;
esac
''')
    f.chmod(0o755)
    return str(f)


def test_dr_proof(tmp_path):
    """dr_proof: the note (ids and counts, mode 600), an alias not in the wallet left out; compare: OK when the same,
    exit 1 and [!] when a row or a file of the appointments differs"""
    note = tmp_path / 'note'
    script = os.path.join(DG, 'dr_proof.sh')

    def run(mode, rows=5, files='3:100:100:42'):
        env = dict(os.environ, DR_PROOF_FILE=str(note), DR_PROOF_SQLPLUS=_fake_sqlplus(tmp_path, rows, files))
        return subprocess.run(['bash', script, mode], env=env, capture_output=True, text=True)

    r = run('save')
    assert r.returncode == 0, r.stderr
    assert 'BK_DB: left out' in r.stdout and 'noted' in r.stdout
    assert oct(note.stat().st_mode & 0o777) == '0o600'
    lines = note.read_text().splitlines()
    assert lines[0].startswith('# dr_proof ')
    assert 'RV_DB rv_file id 7 3:100:100:42' in lines and 'EE_DB ee_entry id 7 5:-' in lines
    assert not any(line.startswith('BK_DB') for line in lines)
    r = run('compare')
    assert r.returncode == 0 and 'nothing lost' in r.stdout and 'RV_DB: dbdr PRIMARY' in r.stdout
    r = run('compare', rows=4)
    assert r.returncode == 1 and '[!] MM_DB' in r.stdout
    r = run('compare', files='3:100:90:42')                          # a file not whole on the other side
    assert r.returncode == 1 and '[!] RV_DB     rv_file' in r.stdout and 'ee_entry' in r.stdout
    note.write_text(note.read_text() + 'RV_DB dual dummy 1 1:-\n')    # not of its own tables: never asked
    r = run('compare')
    assert r.returncode == 1 and 'not of dr_proof' in r.stderr
    assert run('nothing').returncode == 2
