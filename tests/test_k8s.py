"""test_k8s.py -- the files of the cluster k3s (k8s/): bank.yaml read as YAML (its kinds, its placeholders, the
replicas, the rolling update that keeps 2 ready, the probes: ready by /api/health, alive by the port only, the
sticky cookie of the ATM, no password in it), the Dockerfile (a user not root, the jar), the shell scripts (bash -n).
No cluster, no database: it runs everywhere.

    python3 -m pytest -q tests/test_k8s.py
"""
import os
import re
import subprocess

import pytest

yaml = pytest.importorskip('yaml')
K8S = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'k8s')


def docs():
    with open(os.path.join(K8S, 'bank.yaml'), encoding='utf-8') as f:
        return {d['kind']: d for d in yaml.safe_load_all(f) if d}


def test_the_objects_of_the_bank():
    d = docs()
    assert set(d) == {'Namespace', 'ConfigMap', 'Deployment', 'Service', 'Ingress', 'PodDisruptionBudget',
                      'HorizontalPodAutoscaler'}
    assert all(x['metadata'].get('namespace', 'bank') == 'bank' for x in d.values())
    text = open(os.path.join(K8S, 'bank.yaml'), encoding='utf-8').read()
    assert '@IMAGE@' in text and '@DB_URL@' in text
    # no password in it: no Secret, none in the ConfigMap (the Secret bk-db: made by deploy.sh, asked)
    assert 'Secret' not in d and not [k for k in d['ConfigMap']['data'] if 'PASSWORD' in k]


def test_the_deployment():
    dep = docs()['Deployment']['spec']
    assert dep['replicas'] == 2
    assert dep['strategy']['rollingUpdate'] == {'maxUnavailable': 0, 'maxSurge': 1}
    c = dep['template']['spec']['containers'][0]
    assert c['image'] == '@IMAGE@' and c['imagePullPolicy'] == 'IfNotPresent'
    assert c['readinessProbe']['httpGet']['path'] == '/api/health'
    assert 'tcpSocket' in c['livenessProbe'] and 'httpGet' not in c['livenessProbe']
    assert {e.get('secretRef', {}).get('name') for e in c['envFrom']} >= {'bk-db'}
    assert c['securityContext']['capabilities']['drop'] == ['ALL']
    assert dep['template']['spec']['securityContext']['runAsNonRoot'] is True
    assert docs()['ConfigMap']['data']['BK_DB_URL'] == '@DB_URL@'


def test_the_service_and_the_rest():
    d = docs()
    ann = d['Service']['metadata']['annotations']
    assert ann['traefik.ingress.kubernetes.io/service.sticky.cookie'] == 'true'
    assert d['PodDisruptionBudget']['spec']['minAvailable'] == 1
    hpa = d['HorizontalPodAutoscaler']['spec']
    assert (hpa['minReplicas'], hpa['maxReplicas']) == (2, 4)
    assert d['Ingress']['spec']['rules'][0]['http']['paths'][0]['backend']['service']['name'] == 'bk-api'


def test_the_dockerfile():
    t = open(os.path.join(K8S, 'Dockerfile'), encoding='utf-8').read()
    assert 'USER 10001' in t and 'COPY api/target/bk-api.jar' in t and 'BK_API_BIND=0.0.0.0' in t
    assert not [line for line in t.splitlines() if line.startswith('ENV') and 'PASSWORD' in line.upper()]


@pytest.mark.parametrize('name', ['node.sh', 'ship_image.sh', 'deploy.sh', 'headlamp.sh', 'lab_update.sh'])
def test_the_scripts(name):
    subprocess.run(['bash', '-n', os.path.join(K8S, name)], check=True)


def test_the_lessons_of_the_first_install():
    """what the first install on forms1 taught: node.sh not on forms1 or a machine with Oracle; sudo finds
    /usr/local/bin; the token of k3s checked; k3s by its full path; the files sent as root (no scp of /home/oracle as
    the user); the password of the VMs not printed (the output of unattended install not shown)"""
    node = open(os.path.join(K8S, 'node.sh'), encoding='utf-8').read()
    assert 'forms1*) die' in node and '/etc/oratab' in node
    assert 'secure_path' in node and 'K10*::server:*' in node
    assert '/usr/local/bin/k3s kubectl' in open(os.path.join(K8S, 'deploy.sh'), encoding='utf-8').read()
    ship = open(os.path.join(K8S, 'ship_image.sh'), encoding='utf-8').read()
    assert 'scp' not in ship.split('set -euo pipefail', 1)[1]
    vms = open(os.path.join(K8S, 'vms.ps1'), encoding='utf-8').read()
    assert '$out = & $vbox unattended install' in vms and 'usermod -aG wheel' in vms


def test_lab_update_everything_at_once():
    """lab_update.sh: every project, its own ship.sh and deploy.sh; one ssh (one sudo) a machine; the DR site but
    the Cafe POS (no copy of its PostgreSQL there); the database of the mini market only when db/ changed, and
    stopping there if not OK; the answers at the end"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    for p, ship, kdir, dr in (('bank', 'k8s/ship_image.sh', 'bank-k8s', 'yes'), ('mm', 'k3s/ship.sh', 'mm-k3s', 'yes'),
                              ('propo', 'k3s/ship.sh', 'propo-k3s', 'yes'), ('cafe', 'k3s/ship.sh', 'cafe-k3s', 'no'),
                              ('wheel', 'k3s/ship.sh', 'wheellab-k3s', 'yes')):
        assert re.search(rf'^add {p} +\S+ +\S+ +"{re.escape(ship)}" +{kdir} +{dr} ', t, re.M), p
    assert 'git -C "$d" pull -q --ff-only' in t
    assert "changed_in mm db/" in t and "grep -q '== MM INSTALL OK'" in t
    assert '--no-build ${OPTS[$p]:-} "$DR"' in t                                 # the image of the lab, not built again
    assert t.count('ssh -t ') == 1 and 'sudo bash -c' in t
    assert 'check' in t and "'%{http_code}'" in t
    # what was deployed last remembered: a pull by hand, a deploy that failed, deployed the next time
    assert 'STATE=$HOME_ME/.lab_update' in t and 'old=$(cat "$STATE/$p")' in t and '> "$STATE/$p"' in t
    assert t.index('check\nrc=$?') < t.index('echo "${HEAD_OF[$p]}" > "$STATE/$p"')
    # never deployed by it yet: the commit before the pull remembered first, before the pull -- a deploy that fails
    # (the password of appdr not given) is deployed the next run, not «as it was»
    first = '[ -s "$STATE/$p" ] || echo "$old" > "$STATE/$p"'
    assert first in t and t.index(first) < t.index('git -C "$d" pull -q --ff-only')
    # sudo of forms1 once, at the start, kept alive (a question in the middle was missed)
    assert 'sudo -v ||' in t and 'sudo -n -v' in t and t.index('sudo -v ||') < t.index('== git pull')
    # itself: the bank pulled first whatever was asked, a new copy installed and run at once (once)
    assert t.index('LAB_UPDATE_NEW=1 exec "$SELF" "$@"') < t.index('== git pull')
    assert 'git -C "${DIR[bank]}" pull -q --ff-only' in t and 'old=$LAB_BANK_OLD' in t
    # no password in it: only sudo asks
    assert not re.search(r'(?i)password\s*=', t)


def test_lab_update_installs_the_databases():
    """lab_update.sh: the bank in the primary of Data Guard (BK_DB) and in the RAC (BK_RAC, when the domain has it),
    PROPO in PROPOPDB (PROPO_DB): through the wallet, no password; only when their db/ changed; each checked by its
    last line, and all before any deploy; a missing name: how to add it, not an error; never the standbys"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert "for a in BK_DB BK_RAC; do" in t and "run_sql bank \"$a\" INSTALL.sql '== BANK INSTALL OK'" in t
    assert "run_sql propo PROPO_DB PROPO_SCHEMA.sql '== PROPO: the tables'" in t
    assert 'sqlplus -s /@$2 @$3' in t and 'password' not in t.split('run_sql() {')[1].split('}')[0].lower()
    assert 'changed_in bank db/' in t and 'changed_in propo db/' in t
    first_deploy = t.index('echo "== $p: built and taken to k3s')
    assert t.index("run_sql bank") < first_deploy and t.index("run_sql propo") < first_deploy
    assert 'ALIAS=BK_RAC SECTION=bankrac' in t and 'BANK_DB2' not in t


def test_lab_update_the_book_of_income_and_expenses():
    """lab_update.sh: esoda-exoda (ee): its database in EEPDB through the wallet (EE_DB), when its db/ changed, then
    its ee-api to k3s and the DR site like the others (port 8600); without EE_DB in the wallet: how to add it, and not
    remembered as done. lab_update.ps1: its INSTALL.sql in FREEPDB1, the password of EE asked (hidden)"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert 'add ee    "$ORA/esoda-exoda"      oracle "k3s/ship.sh"       ee-k3s       yes 8600 /api/health' in t
    assert 'ALL=(bank mm propo cafe wheel ee rv)' in t
    assert "changed_in ee db/" in t and "run_sql ee EE_DB INSTALL.sql '== EE INSTALL OK'" in t
    assert t.index("run_sql ee") < t.index('echo "== $p: built and taken to k3s')
    assert '[ "${SHIP[$p]}" = - ] && continue' in t and '[ "${PORT[$p]}" = - ] && continue' in t
    assert 'ALIAS=EE_DB SECTION=ee DBUSER=ee DBHOST=192.168.178.221 SERVICE=ee_rw' in t
    assert '[ "$p" = ee ] && [ -n "$EE_MISSED" ] && continue' in t
    w = open(os.path.join(K8S, '..', 'windows', 'lab_update.ps1'), encoding='ascii').read()
    assert "'ee'    = @{ Dir = 'esoda-exoda'; Url = '' }" in w
    assert "Read-Host 'The password of the user EE (FREEPDB1)' -AsSecureString" in w
    assert "Run-Sql (Join-Path $d 'db') \"ee@$Service\" 'INSTALL.sql' '== EE INSTALL OK' $pw" in w

def test_lab_update_the_appointments():
    """lab_update.sh: ranteuou (rv): its database in RVPDB through the wallet (RV_DB), when its db/ changed, then its
    rv-api to k3s and the DR site like the others (port 8700); without RV_DB in the wallet: how to add it, and not
    remembered as done"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert 'add rv    "$ORA/ranteuou"         oracle "k3s/ship.sh"       rv-k3s       yes 8700 /api/health' in t
    assert 'ALL=(bank mm propo cafe wheel ee rv)' in t and 'bank|mm|propo|cafe|wheel|ee|rv) WANT+=' in t
    assert "changed_in rv db/" in t and "run_sql rv RV_DB INSTALL.sql '== RV INSTALL OK'" in t
    assert t.index("run_sql rv") < t.index('echo "== $p: built and taken to k3s')
    assert 'ALIAS=RV_DB SECTION=rv DBUSER=rv DBHOST=192.168.178.221 SERVICE=rv_rw' in t
    assert '[ "$p" = rv ] && [ -n "$RV_MISSED" ] && continue' in t


def test_lab_update_asks_the_track_too_and_waits():
    """lab_update.sh: the check asks also the page of the deliveries of the mini market (track-gw, 8500), and an
    address that does not answer at once is asked again for up to a minute (a pod just deployed: ContainerCreating)"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert "EXTRA=('mm track 8500 /track/')" in t
    probe = t.split('probe() {')[1].split('\n}')[0]
    assert 'for i in 1 2 3 4 5 6 7; do' in probe and 'sleep 10' in probe and '[ "$code" = 200 ] && break' in probe
    assert 'code=$(probe "$url")' in t


def test_lab_update_of_windows():
    """windows/lab_update.ps1: ASCII (Windows PowerShell 5 reads a file without BOM as ANSI); the mini market
    through the wallet (/@MM_DB), its backup before its database; the password of BANK asked hidden, given to
    SQL*Plus by its input (never on its command line, never in a file); a SQL*Plus that runs (not one emptied
    to 0 bytes); the state of each project only after its steps; the services asked at the end"""
    path = os.path.join(K8S, '..', 'windows', 'lab_update.ps1')
    t = open(path, encoding='ascii').read()
    assert "Run-Sql (Join-Path $d 'db') '/@MM_DB' 'INSTALL.sql' '== MM INSTALL OK'" in t
    assert t.index("'backup.ps1'") < t.index("'/@MM_DB' 'INSTALL.sql'")
    assert "Read-Host 'The password of the user BANK (FREEPDB1)' -AsSecureString" in t
    assert '$in | & $script:Sqlplus -L $login' in t and 'ZeroFreeBSTR' in t
    assert '.Length -eq 0' in t and "-match 'SQL\\*Plus'" in t
    assert "'install_service.ps1'" in t and "'build_forms.ps1'" in t and "'build_reports.ps1'" in t
    assert "start-all.bat silent" in t and 'exit (Check-All)' in t
    for p in ('bank', 'mm', 'propo'):
        assert "Set-Content -Path (Join-Path $State '%s') -Value $Head['%s']" % (p, p) in t


def test_lab_update_of_windows_starts_what_is_down():
    """windows/lab_update.ps1: at the check a service down is started (mm-api: its service; PROPO: start-all.bat;
    the Forms and Reports Servers: one start_forms.cmd for both), then asked again; -NoStart: only said"""
    t = open(os.path.join(K8S, '..', 'windows', 'lab_update.ps1'), encoding='ascii').read()
    assert "Start-Service -Name 'mm-api'" in t and "retro\\oracle\\windows\\start_forms.cmd" in t
    assert "$key = if ($x[0] -in 'forms', 'reports') { 'weblogic' } else { $x[0] }" in t
    assert 'if ($NoStart) { break }' in t
    assert t.index('Start-Down $x[0]') < t.index('$code = Probe $x[1]\n')


def test_lab_update_of_windows_shows_what_its_starters_say():
    """windows/lab_update.ps1: the output of start_forms.cmd and start-all.bat to the screen (| Out-Host): inside a
    function it was part of what Check-All gave back, never shown, and start_forms.cmd failed in silence"""
    t = open(os.path.join(K8S, '..', 'windows', 'lab_update.ps1'), encoding='ascii').read()
    starter = t.split('function Start-Down')[1].split('\nfunction ')[0]
    assert starter.count('2>&1 | Out-Host') == 2 and 'its starter ended with $LASTEXITCODE' in starter


def test_lab_update_of_windows_asks_forms_where_they_listen():
    """windows/lab_update.ps1: WLS_FORMS and WLS_REPORTS listen only on the address of the PC (netstat:
    192.168.178.165:9001, not 127.0.0.1): asked there, the HOST of forms_env.cmd (or -FormsHost), not localhost"""
    t = open(os.path.join(K8S, '..', 'windows', 'lab_update.ps1'), encoding='ascii').read()
    assert 'http://localhost:9001' not in t and 'http://localhost:9012' not in t
    assert '"http://${FormsHost}:9001/forms/frmservlet"' in t and 'forms_env.cmd' in t
    assert """-Pattern '^\\s*set\\s+"?HOST=([^"\\s]+)'""" in t


def test_lab_update_a_new_name_after_its_own_update():
    """lab_update.sh: a project name this copy does not know (added by a newer one: lab_update ee) is not an error
    before the update of itself from the bank; only after it, if still unknown"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert '[a-z]*) UNKNOWN+=("$a") ;;' in t
    said = t.index('[ ${#UNKNOWN[@]} -eq 0 ] || die "unknown: ${UNKNOWN[*]} (bank mm propo cafe wheel ee rv, --no-dr')
    assert t.index('LAB_UPDATE_NEW=1 exec "$SELF" "$@"') < said < t.index('echo "== git pull"')


def test_lab_update_says_what_it_built():
    """lab_update.sh: the output of a ship is kept (only its tail on a failure); what it built is said, with the time:
    the images its ship named ("== the image X", "== the images X, Y"); appdr: the same image, not built again"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert 'echo "   built: $(echo "$out" | built_of) ($((SECONDS - t0))s; commit ${TAG_LAB[$p]})"' in t
    assert 'to appdr ($DR): the same image, not built again' in t
    expr = t.split("built_of() { sed -n '")[1].split("'")[0]
    out = subprocess.run(['sed', '-n', expr], input='== the jar (as oracle)\n== the image localhost/mm/mm-api:bb92401\n'
                         '== to 192.168.178.211\n== the images localhost/propo/a:1, localhost/propo/b:1 (some minutes)\n',
                         capture_output=True, text=True, check=True).stdout.split('\n')
    assert out[:2] == ['localhost/mm/mm-api:bb92401', 'localhost/propo/a:1, localhost/propo/b:1']


def test_lab_update_takes_the_links_of_ee():
    """lab_update.sh: the links of esoda-exoda (/etc/ee-api/link.properties, written by its api/ee_link.sh) to k3s
    (ship.sh --link) when new since they last went; without them: how to make them once"""
    t = open(os.path.join(K8S, 'lab_update.sh'), encoding='utf-8').read()
    assert 'LINK_FILE=/etc/ee-api/link.properties' in t and 'OPTS[ee]=--link' in t
    assert 'sudo -n test "$LINK_FILE" -nt "$STATE/ee-link"' in t
    assert '[ -n "${OPTS[ee]:-}" ] && touch "$STATE/ee-link"' in t
    assert 'sudo ${DIR[ee]}/api/ee_link.sh   (then lab_update --force ee)' in t
    assert t.index('OPTS[ee]=--link') < t.index('out=$(sudo "${DIR[$p]}/${SHIP[$p]}" ${OPTS[$p]:-}')


def test_autostart_never_asleep():
    """autostart.ps1 -Install: the computer never asleep on AC (its VMs froze for hours: ODIGIES_ERGASTIRIO §9),
    unless -KeepSleep"""
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'k8s', 'autostart.ps1'), encoding='utf-8') as f:
        t = f.read()
    inst = t[t.index('if ($Install) {'):t.index("if (-not $Now)")]
    assert 'powercfg /change standby-timeout-ac 0' in inst and 'powercfg /change hibernate-timeout-ac 0' in inst
    assert 'if (-not $KeepSleep)' in inst and '[switch]$KeepSleep' in t
