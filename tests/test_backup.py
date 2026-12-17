"""test_backup.py -- the backups with RMAN (backup/): bash -n; the disk of em1 on the i9 (off first), NFS only to the
four database hosts with root_squash, the client with hard and nofail; rman_setup.sh only on db1 and db2 after
/backup, the policies of RMAN, the timers; rman_backup.sh backs up only on the primary, catalogs first, no password.
Runs everywhere.

    python3 -m pytest -q tests/test_backup.py
"""
import glob
import os
import re
import subprocess

BK = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'backup')
DOCS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs')


def text(name, d=BK):
    with open(os.path.join(d, name), encoding='utf-8') as f:
        return f.read()


def test_the_shell_scripts_parse():
    files = glob.glob(os.path.join(BK, '*.sh'))
    assert len(files) == 9
    for f in files:
        subprocess.run(['bash', '-n', f], check=True)
        assert os.access(f, os.X_OK), f


def test_disk():
    s = text('disk.ps1')
    assert "D:\\Oracle\\backup" in s and '500' in s
    assert 'Standard' in s or 'createmedium' in s
    assert re.search(r'running', s, re.I)  # refuses a running em1


def test_nfs_server():
    s = text('nfs_server.sh')
    assert 'set -euo pipefail' in s and 'em1' in s
    assert 'mkfs.xfs' in s and 'LABEL=backup' in s and 'nofail' in s
    for ip in ('192.168.178.221', '192.168.178.222', '192.168.178.231', '192.168.178.232'):
        assert ip in s
    assert 'root_squash' in s and 'no_root_squash' not in s
    assert '*(rw' not in s  # never to everyone


def test_nfs_client():
    s = text('nfs_client.sh')
    assert '192.168.178.236' in s and '"$EM:$MNT $MNT nfs' in s
    for o in ('hard', '_netdev', 'nofail'):
        assert o in s
    assert 'soft' not in s  # a soft mount can corrupt a backup


def test_rman_setup():
    s = text('rman_setup.sh')
    assert 'die "as root' in s and 'db1|db2|db3|dbdr)' in s and 'findmnt -n /backup' in s
    for c in ('recovery window of 7 days', 'controlfile autobackup on',
              'applied on all standby backed up 1 times', 'enable block change tracking', "'BASIC'"):
        assert c in s, c
    assert '[ "$ROLE" = PRIMARY ] && RETENTION=' in s  # RMAN-05021 on the standby
    assert 'PRIMARY|PHYSICALSTANDBY)' in s and 'sudo systemctl start oracle-bank' in s
    assert 'User=oracle' in s
    # db3 and dbdr have no /backup: their timer must still run (December 2026: the disk of dbdr full, ORA-00257)
    assert 'RequiresMountsFor=/backup' not in s
    assert "POLICY='configure archivelog deletion policy to applied on all standby;'" in s
    assert 'fra_check.sh --fix' in s and "rman-bank-check.timer" in s and "OnCalendar=*-*-* *:40" in s
    for t in ("'Sun *-*-* 01:30' level0", "'Mon..Sat *-*-* 01:30' level1", "'*-*-* 00/4:15' arch"):
        assert t in s, t


def test_rman_backup():
    s = text('rman_backup.sh')
    assert 'database_role' in s and '"$ROLE" = PRIMARY' in s
    assert "recovery window of 7 days;\ncatalog start with '$DEST/' noprompt;\ncrosscheck backup;\n$WHAT" in s
    assert 'delete noprompt obsolete' in s and 'exit 1' in s
    assert "-name '*.log' -mtime +30 -delete" in s  # the logs do not grow for ever
    # / as sysdba: never a password
    assert not re.search(r'target\s+\S+/\S+@', s) and 'password' not in s.lower()


def test_rman_backup_standby_without_backup_folder():
    s = text('rman_backup.sh')
    assert 'if [ "$ROLE" != PHYSICALSTANDBY ]; then' in s and 'admin/rman_logs' in s
    assert "configure archivelog deletion policy to applied on all standby;'" in s
    assert "applied on all standby backed up 1 times to device type disk;'" in s
    assert '[ "$DB" = BANK ] && POLICY=' in s  # the RAC and EMCDB keep their own
    assert s.index('ROLE=${ANS%%:*}') < s.index('LOG=$LOGS/')  # the role known before the log is placed


def test_fra_check():
    s = text('fra_check.sh')
    assert 'id -un)" = oracle' in s and 'NLS_LANG=AMERICAN_AMERICA' in s
    for c in ('v$recovery_file_dest', 'USE_DB_RECOVERY_FILE_DEST', "ARCHIVELOG DELETION POLICY",
              '$ORACLE_HOME/dbs', 'show configuration', 'logger -t fra_check', '-ge 85'):
        assert c in s, c
    # never rm of a log, never a forced delete, never the policy of the primary loosened by --fix
    assert not re.search(r'\brm\s', s) and 'force' not in s
    assert 'never under what is used + 1 GB' in s and '$(( USED + 1073741824 ))' in s
    assert 'password' not in s.lower()


def test_the_doc():
    d = text('ODIGIES_BACKUP.md', DOCS)
    for c in ('disk.ps1', 'nfs_server.sh', 'nfs_client.sh', 'rman_setup.sh --now', 'restore database validate',
              'list backup summary', 'rman_setup_rac.sh --now', 'actimeo=0', 'rman_setup_em.sh --now'):
        assert c in d, c


def test_rac():
    c = text('nfs_client.sh')
    assert 'rac1|rac2) DIR=BANKRAC; OPTS="$OPTS,actimeo=0"' in c and 'acregmax=0' in c
    s = text('rman_setup_rac.sh')
    assert 'die "as root' in s and 'rac1|rac2)' in s and 'acregmax=0' in s
    for c in ('recovery window of 7 days', "configure snapshot controlfile name to '+DATA/",
              'backed up 1 times to device type disk', "using file ''+DATA''", 'BK_DB=$DB'):
        assert c in s, c
    assert 'applied on all standby' not in s  # no standby for the RAC
    assert 'database_role || status from v$database, v$instance' in s and '|| :' not in s  # ORA-01745
    for t in ("'Sun *-*-* 02:30' level0", "'Mon..Sat *-*-* 02:30' level1", "'*-*-* 00/4:45' arch"):
        assert t in s, t
    b = text('rman_backup.sh')
    # one node backs up: the lowest open instance
    assert "min(instance_number) from gv$instance where status = 'OPEN'" in b and 'PRIMARY:OTHER' in b
    assert 'DEST=${BK_BACKUP_DEST:-/backup/$DB}' in b and 'DB=${BK_DB:-BANK}' in b


def test_emcdb():
    s = text('rman_setup_em.sh')
    assert 'die "as root' in s and '"$(hostname -s)" = em1' in s and 'findmnt -n /backup' in s
    # archive log mode: EM stopped first, started again
    assert s.index('stop oms -all') < s.index('alter database archivelog') < s.index('EM started again')
    assert 'startup mount' in s and "log_mode || '/' || status" in s and '|| :' not in s
    for c in ('recovery window of 7 days', 'backed up 1 times to device type disk', 'BK_DB=$DB',
              "using file ''$ORACLE_BASE/oradata/$DB/bct_$DB.chg'' reuse"):
        assert c in s, c
    for t in ("'Sun *-*-* 03:30' level0", "'Mon..Sat *-*-* 03:30' level1", "'*-*-* 00/4:30' arch"):
        assert t in s, t
    assert "/usr/bin/bash -c" in s  # oracle-em through bash (SELinux)
    # the unit fixed and a down EMCDB started before the check (em1 after a boot: ORA-01034)
    assert s.index('the unit oracle-em through bash') < s.index('systemctl start oracle-em ||') < s.index('case $STATE in')
    h = open(os.path.join(BK, '..', 'em', 'em_host.sh'), encoding='utf-8').read()
    assert "ExecStart=/usr/bin/bash -c '$ORACLE_HOME/bin/dbstart" in h
    assert not re.search(r'^Exec\w*=\$ORACLE_HOME', h, re.M)


def test_rman_status_only_reads():
    s = text('rman_status.sh')
    assert 'set -uo pipefail' in s and '"$(id -un)" = oracle' in s
    for h in ('db1|db2|db3|dbdr) DB=BANK', 'rac1|rac2) DB=BANKRAC', 'em1) DB=EMCDB'):
        assert h in s, h
    for c in ('report need backup;', 'report obsolete;', 'backup_count = 0', 'v$backup_set', 'restore database validate;'):
        assert c in s, c
    # it changes nothing: no delete, no configure, no backup, no alter
    body = '\n'.join(l for l in s.splitlines() if not l.lstrip().startswith('#'))
    for w in ('delete ', 'configure ', 'backup incremental', 'alter system', 'alter database', 'shutdown', 'crosscheck'):
        assert w not in body.lower(), w


def test_the_doc_of_the_checks():
    d = text('ODIGIES_BACKUP_ELEGXOS.md', DOCS)
    for c in ('rman_status.sh', 'restore database validate;', 'report need backup;', 'delete obsolete;',
              'crosscheck backup;', 'delete expired backup;', 'RMAN-08137', 'ποτέ με `rm`', 'v$rman_backup_job_details'):
        assert c in d, c
    assert 'sudo -iu oracle /usr/local/bin/rman_status.sh' in d and 'sudo -iu oracle rman_status.sh' not in d
    assert 'delete force' in d and 'Μην** χρησιμοποιήσεις `delete force`' in d


def test_backup_mounts_by_itself_after_a_power_cut():
    # the hosts may start before em1: the automount mounts /backup at the first use, not only at the boot
    c = text('nfs_client.sh')
    assert 'x-systemd.automount' in c and 'systemd-escape -p --suffix=automount' in c and 'nofail' in c
    assert c.index('systemctl restart "$AUTO"') < c.index('ls "$MNT/$DIR"')
    a = open(os.path.join(BK, '..', 'k8s', 'autostart.ps1'), encoding='utf-8').read()
    assert 'New-ScheduledTaskTrigger -AtStartup' in a and '--type headless' in a and "-split ';'" in a
    assert 'Get-Credential' in a and '-Password' in a and 'ConvertTo-SecureString' not in a   # no password in a file
    assert 'runs already' in a and 'Start-Sleep -Seconds $DelaySec' in a


def test_autostart_one_run_at_a_time():
    # two runs after the restarts of the updates: one started db3 and lost its log line
    a = open(os.path.join(BK, '..', 'k8s', 'autostart.ps1'), encoding='utf-8').read()
    assert "Global\\VirtualBoxVmsAutostart" in a and '$mutex.WaitOne(0)' in a
    assert 'catch { }' in a and 'runs already (since' in a and '[$PID]' in a


def test_rman_backup_tells_the_mini_market():
    # after a level 0 or level 1 of the primary (not arch, not the standby): mm_core.backup_done in MMPDB/MM,
    # Y or N; a database without it (the RAC, EMCDB) not an error; serveroutput after the change of container
    s = text('rman_backup.sh')
    assert 'TELL=${BK_BACKUP_TELL-MMPDB:MM}' in s
    body = s[s.index('tell() {'):s.index('\n}\n', s.index('tell() {'))]
    assert '[ "$ROLE" = PRIMARY ] && [ "$KIND" != arch ]' in body
    assert body.index('alter session set container') < body.index('set serveroutput on')
    assert 'mm_core.backup_done(:1, :2)' in body and 'ORA-65011' in body
    assert "text=${2//\\'/\\'\\'}" in body                     # a ' in the text doubled
    tail = s[s.index('# RMAN: its errors in the log'):]
    assert tail.index('tell N') < tail.index('exit 1') < tail.index('tell Y')
    assert 'MMPDB' in text('ODIGIES_BACKUP.md', DOCS) and 'backup_done' in text('ODIGIES_BACKUP.md', DOCS)


def test_rman_restore_test_touches_nothing_of_bank():
    s = text('rman_restore_test.sh')
    assert 'set -uo pipefail' in s and '"$(id -un)" = oracle' in s
    assert 'db1|db2|rac1|rac2) die' in s  # never next to BANK itself
    assert 'case $R in /backup|/backup/*) die' in s  # never on the disk of the backups
    # the copy reaches no one: no listener, no role triggers (bank_rw, ...), no jobs
    for p in ("local_listener='$DEAD'", "remote_listener=''", 'job_queue_processes=0', '_system_trig_enabled=false',
              'db_unique_name=BKTEST', "db_create_file_dest='$R'"):
        assert p in s, p
    # its control file autobackup off before anything changes its structure (else in /backup/BANK, BANK's DBID)
    assert s.index('configure controlfile autobackup off;') < s.index('disable block change tracking') \
        < s.index('rename file') < s.index('set newname for database to new')
    # every file in $R before it opens; the open after that check
    assert s.index("where f not like '$R/%';") < s.index('alter database open resetlogs')
    # dropped by removing its folder: never DROP DATABASE (its control file names BANK's files), never a backup
    body = '\n'.join(l for l in s.splitlines() if not l.lstrip().startswith('#')).lower()
    for w in ('drop database', 'including backups', 'delete noprompt', 'delete backup', 'delete obsolete', 'crosscheck'):
        assert w not in body, w
    assert 'rm -rf --one-file-system "$R"' in s
    # up or not: asked of the instance, not by a process name (pgrep missed it on db3: the copy stayed up)
    # only the backup pieces (BANK_*, %d_%T_%U) and autobackups (cf_*): not logs/ (RMAN-07517 for each log)
    assert "catalog start with '$SRC/' noprompt" not in s and s.count("catalog start with '$SRC/BANK_' noprompt;") == 2
    # a failure keeps its alert log out of $R (removed with the copy: ORA-03113 at the open, no trace left)
    assert s.index('keep_alert\n  if [ "$MODE" = --keep ]') > 0 and 'ALERT_COPY=$HOME/rman_restore_test.alert.log' in s
    # MAXIMUM AVAILABILITY came with the control file: ORA-16072 at the open, unless performance first
    assert s.index('set standby database to maximize performance') < s.index('alter database open resetlogs')
    assert 'pgrep' not in s and "grep -qE '^ *(STARTED|MOUNTED|OPEN)'" in s
    # removes only a folder it made (its mark), the newest autobackup by its date (cf_c-<DBID>-<date>-<NN>)
    assert 'touch "$R/.rman_restore_test"' in s and 'if [ -f "$R/.rman_restore_test" ]; then rm -rf' in s
    assert "sort -t- -k3,3 -k4,4" in s
    assert 'switch datafile all;' in s and 'switch tempfile all;' in s
    # the size from the backups: v$datafile says 0 for files not on this host (db3: needs 0 MB)
    assert 'from v\\$backup_datafile' in s and 'from v\\$datafile) /' not in s
    assert 'v\\$backup_redolog' in s and 'RESTORE OK' in s and 'RESTORE NOT OK' in s
    d = text('ODIGIES_BACKUP.md', DOCS)
    assert 'sudo -iu oracle rman_restore_test' not in d  # the PATH of oracle has no /usr/local/bin
    for c in ('sudo -iu oracle /usr/local/bin/rman_restore_test.sh --check', 'RESTORE_DIR=', 'RESTORE_UNTIL=', '--keep', '--drop', 'RESTORE OK',
              'drop database'):
        assert c in d, c
