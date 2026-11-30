"""test_em.py -- the scripts of Enterprise Manager (em/): bash -n; em_host.sh refuses the other hosts, wants root,
the address of the plan, the names of the lab, 19c on OL9 told it is OL8, dbca asks the passwords (none in the
script); em_oms.sh: on em1 after em_host.sh, the passwords asked and only in a temporary response file (600, deleted),
the keys of the template of the installer itself. Runs everywhere.

    python3 -m pytest -q tests/test_em.py
"""
import glob
import os
import re
import subprocess

EM = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'em')


def text(name):
    with open(os.path.join(EM, name), encoding='utf-8') as f:
        return f.read()


def test_the_shell_scripts_parse():
    files = glob.glob(os.path.join(EM, '*.sh'))
    assert len(files) >= 2
    for f in files:
        subprocess.run(['bash', '-n', f], check=True)


def test_em_host():
    s = text('em_host.sh')
    assert 'set -euo pipefail' in s and 'die "as root' in s
    assert re.search(r'forms1\*\|k3s\*\|db1\|db2\|rac1\|rac2\) die', s)
    assert '192.168.178.236' in s
    for a in ('192.168.178.221 db1', '192.168.178.222 db2', '192.168.178.231 rac1', '192.168.178.232 rac2',
              '192.168.178.235 rac-scan', '192.168.178.200 forms1'):
        assert a in s, a
    assert 'CV_ASSUME_DISTID=OL8' in s and 'INSTALL_DB_SWONLY' in s
    for p in ('7803', '4903', '7102'):
        assert p in s
    # dbca asks the passwords: never in the script or on its command line
    assert '-sysPassword' not in s and '-systemPassword' not in s and '-pdbAdminPassword' not in s
    assert 'oracle-em.service' in s and 'save state' in s
    # what the prerequisites of EM 24ai check, on 19c and 26ai alike, also on a database of before
    assert 'PARAMS="$PARAMS,_allow_insert_with_update_check=TRUE"' in s and '[ "$VER" = 19c ] && PARAMS' not in s
    assert 'sga_target=3584M' in s and 'shared_pool_size=768M' in s and 'pga_aggregate_target=1G' in s
    assert 'shutdown immediate' in s
    # mkswap of Oracle Linux 9 has no -q; each step of the swap again after a stop
    # an inventory of an install that stopped (INS-32035): moved aside, never one that has homes
    assert '[ ! -f /etc/oraInst.loc ]' in s and 'ContentsXML/inventory.xml' in s and 'oraInventory.failed-' in s
    # installed: the home in the inventory, never a file of it (the image of 26ai has bin/oracle from the zip)
    assert 'ContentsXML/inventory.xml" && [ -f /etc/oratab ]' in s and 'if ! installed; then' in s
    assert '[ ! -x "$ORACLE_HOME/bin/oracle" ]' not in s
    assert 'mkswap -q' not in s and 'blkid -t TYPE=swap /swapfile' in s and 'swapon --show' in s


def test_em_oms():
    s = text('em_oms.sh')
    assert 'set -euo pipefail' in s and '[ "$(hostname -s)" = em1 ]' in s and "grep -q '^EMCDB:' /etc/oratab" in s
    for z in ('V1046951-01.zip', 'V1046955-01.zip'):
        assert z in s
    assert '-getResponseFileTemplates' in s and 'new_install.rsp' in s and '-silent -responseFile' in s
    # the passwords: read -s, in a temporary file of 600 deleted at the end, never in the repo
    assert 'read -rsp' in s and 'chmod 600 "$RSP"' in s and 'shred -u "$RSP"' in s and 'trap' in s
    assert 'unset P_SYS P_SYSMAN P_WLS P_NM P_AGENT' in s
    # each password checked as it is given (asked again), SYS as dbca made it and tried on EMREP at once
    assert 'continue' in s and 'if [ "$1" = P_SYS ]' in s and "select 'SYS-OK' from dual" in s and 'sqlplus -s /nolog' in s
    assert not re.search(r'(?i)(PASSWORD)=[A-Za-z0-9]', s), 'no password written in the script'
    # unzipped as root, then given to oracle: the zips may be in a home closed to oracle (700)
    assert 'runuser -u oracle -- unzip' not in s and 'chown -R oracle:oinstall "$STAGE"' in s
    # the places of the template not filled (STATIC_PORTS_FILE=<string>): commented out and said
    assert 's/^([A-Za-z_][A-Za-z0-9_.]*=[[:space:]]*"?<[^>]*>.*)$/#\\1/' in s and 'left out, places of the template' in s
    assert '!$done &&' in s, 'a key of the template more than once: the first line only'
    assert 'DEPLOYMENT_SIZE SMALL' in s and 'SERVICENAME_OR_SID EMREP' in s and 'allroot.sh' in s


def test_em_agent():
    s = text('em_agent.sh')
    assert 'set -euo pipefail' in s and 'die "as root' in s
    assert 'db1|db2|db3|dbdr|racdr|rac1|rac2|forms1) ;;' in s
    assert '192.168.178.236' in s and 'em/install/getAgentImage' in s and 'AgentPull.sh' in s and 'RSPFILE_LOC' in s
    # the port of the agent for em1 only
    assert 'source address=$EM_IP port port=$AGENT_PORT' in s
    # the passwords: read -s, in a temporary file of 600 deleted at the end
    assert 'read -rsp' in s and 'install -o "$OWNER" -m 600 /dev/null "$RSP"' in s and 'shred -u "$RSP"' in s
    assert 'unset P_SYSMAN P_REG' in s and not re.search(r'(?i)PASSWORD=[A-Za-z0-9]', s)
    assert 'root.sh' in s and 'emctl status agent' in s
    # libnsl.so.1 for emdctl; an agent of before that does not run: aside, then again
    assert 'install curl libnsl' in s and '.failed-$(date' in s


def test_the_guide():
    with open(os.path.join(EM, '..', 'docs', 'ODIGIES_EM.md'), encoding='utf-8') as f:
        g = f.read()
    assert 'em_host.sh' in g and 'em_oms.sh' in g and '7803/em' in g and 'tmux' in g
    assert 'LINUX.X64_2326100_db_home.zip' in g, 'the way out when 19c does not install on OL9'
    assert 'em_agent.sh' in g and 'Data Guard Administration' in g and 'password dbsnmp' in g and 'BANKRAC' in g


def test_the_emctl_of_the_oms_home():
    # EM 24ai: the OMS in middleware/oms_home -- middleware/bin/emctl did not exist, EM was never stopped or started
    s = text('em_oms.sh')
    assert '"$MW/oms_home/bin/emctl"' in s and 'emctl_of' in s
    b = open(os.path.join(EM, '..', 'backup', 'rman_setup_em.sh'), encoding='utf-8').read()
    assert '"$MW/oms_home/bin/emctl"' in b and 'EM is down: emctl start oms' in b
    for d in ('ODIGIES_EM.md', 'ODIGIES_ERGASTIRIO.md'):
        t = open(os.path.join(EM, '..', 'docs', d), encoding='utf-8').read()
        assert 'middleware/oms_home/bin/emctl' in t and 'middleware/bin/emctl' not in t, d
