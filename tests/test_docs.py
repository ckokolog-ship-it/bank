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
