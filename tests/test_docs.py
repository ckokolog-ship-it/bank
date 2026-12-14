"""test_docs.py -- docs/ODIGIES_ERGASTIRIO.md (the whole lab in one text): its links to the guides of this repo
exist, the scripts it names are in the repo, the forms it lists are the forms of forms/, and no password in it.
Runs everywhere.

    python3 -m pytest -q tests/test_docs.py
"""
import glob
import os
import re

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')


def doc():
    with open(os.path.join(ROOT, 'docs', 'ODIGIES_ERGASTIRIO.md'), encoding='utf-8') as f:
        return f.read()


def test_the_links_exist():
    for link in re.findall(r'\]\(([A-Z_]+\.md)\)', doc()):
        assert os.path.exists(os.path.join(ROOT, 'docs', link)), link


def test_the_scripts_exist():
    for path in set(re.findall(r'`((?:dg|rac|em|backup|k8s|forms|db)/[A-Za-z_*.]+\.(?:sh|sql|py|pls))`', doc())):
        assert glob.glob(os.path.join(ROOT, path)), path


def test_every_form_listed():
    d = doc()
    for f in glob.glob(os.path.join(ROOT, 'forms', 'BK_*.xml')):
        assert '`' + os.path.basename(f)[:-4] + '`' in d, f


def test_the_ports_and_hosts():
    d = doc()
    for a in ('192.168.178.211:3000', '192.168.178.211:8300', '192.168.178.211:8100', '192.168.178.211:8200',
              '192.168.178.221', '192.168.178.222', '192.168.178.231', '192.168.178.236', 'em1.home.lan:7803',
              'lenovo-p51', '192.168.178.54'):
        assert a in d, a


def test_no_password_in_it():
    d = doc()
    # the logins read the password (read -rsp), never on a command line
    assert 'read -rsp' in d
    assert not re.search(r'"password"\s*:\s*"[^"%]', d)
    assert not re.search(r'-p\s*\S*\s*@', d)


def test_the_doc_of_the_passwords():
    with open(os.path.join(ROOT, 'docs', 'ODIGIES_KODIKOI.md'), encoding='utf-8') as f:
        d = f.read()
    for c in ('rd.break', 'touch /.autorelabel', 'password sys', 'bk_wallet.sh', 'delete secret bk-db',
              '--password', 'propo.auth.AuthAdmin reset-password', 'cafe.tools.ResetPassword',
              'change_repos_pwd', 'Registration', "accept p char prompt 'Νέος κωδικός: ' hide"):
        assert c in d, c
    # the new passwords asked hidden: never "identified by" with a value, never a password on a command line
    assert 'identified by' not in d.lower()
    assert not re.search(r'-sys_pwd\s+\S|-new_pwd\s+\S', d)
    for link in re.findall(r'\]\(([A-Z_]+\.md)\)', d):
        assert os.path.exists(os.path.join(ROOT, 'docs', link)), link


def test_the_repos_of_oracle_on_forms1():
    # mini-market and PROPOApplication are in the home of oracle on forms1: cd ~/mini-market (chris) found nothing
    with open(os.path.join(ROOT, 'docs', 'ODIGIES_ERGASTIRIO.md'), encoding='utf-8') as f:
        d = f.read()
    assert 'cd ~/mini-market' not in d and 'cd ~/PROPOApplication' not in d
    assert 'sudo ~oracle/mini-market/k3s/ship.sh' in d and 'sudo ~oracle/PROPOApplication/k3s/ship.sh' in d


def test_the_power_cut_section():
    d = doc()
    for c in ('## 10. Μετά από διακοπή ρεύματος', 'autostart.ps1 -Install -Order "db1,db2;OracleLinux9;k3s1,k3s2,k3s3"',
              '-Order "em1;rac1,rac2;db3"', 'automount'):
        assert c in d, c


def test_the_drill_proves_the_data():
    d = doc()
    sec = d[d.index('## 12. Η πλήρης δοκιμή DR'):d.index('## 13.')]
    for c in ('dg/dr_proof.sh /usr/local/bin/dr_proof', '`dr_proof save` / `dr_proof compare`', 'ολόκληρα στον dbdr',
              ':8700/web/', 'ένα αρχείο του', ':8600/'):
        assert c in sec, c
    assert 'rcu_preempt kthread starved' in d and '-KeepSleep' in d


def test_the_dr_site_applications():
    d = doc()
    for c in ('## 11. Το DR site: οι εφαρμογές (appdr)', 'BK_NAME=appdr', 'node.sh server 192.168.182.211',
              'ship_image.sh 192.168.182.211', 'k3s/ship.sh --keys 192.168.182.211', '-Order "racdr,dbdr;appdr"'):
        assert c in d, c
    k = open(os.path.join(ROOT, 'k8s', 'deploy.sh'), encoding='utf-8').read()
    assert 'if [ "$(hostname -s)" = appdr ]' in k
    # the lab: dbdr the last; appdr: dbdr the first
    lab, dr = re.findall(r"DG_URL='([^']*)'", k)
    assert lab.index('192.168.178.221') < lab.index('192.168.182.221')
    assert dr.index('192.168.182.221') < dr.index('192.168.178.221')
    n = open(os.path.join(ROOT, 'k8s', 'node.sh'), encoding='utf-8').read()
    assert 'NAME=${BK_NAME:-k3s$N}' in n and '802-3-ethernet.mtu "$BK_MTU"' in n
