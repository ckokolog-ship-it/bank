"""(α) Βίντεο στον Chrome → εγγραφή στο OBS Studio.

Όταν ένα βίντεο αρχίζει να παίζει στον Chrome, το OBS ξεκινά εγγραφή· όταν σταματήσει, η εγγραφή σταματά.
Το OBS ελέγχεται από το ενσωματωμένο WebSocket του (OBS 28 και νεότερο): Εργαλεία → Ρυθμίσεις διακομιστή
WebSocket → Ενεργοποίηση. Ο κωδικός του WebSocket: από τη μεταβλητή OBS_WS_PASSWORD, αλλιώς τον ρωτάει.

    python rec_obs.py                 (Chrome, localhost:4455)
    python rec_obs.py --list          (τι βλέπουν τα Windows να παίζει)
    python rec_obs.py --fullscreen video --exit-fullscreen   (και πλήρης οθόνη όσο γράφει: fullscreen.py)
"""
import argparse
import getpass
import os
import sys

import chrome_media
import fullscreen


def connect(host, port):
    try:
        import obsws_python as obs
    except ImportError:
        sys.exit('Λείπει το obsws-python: pip install -r requirements.txt')
    pw = os.environ.get('OBS_WS_PASSWORD')
    if pw is None:
        pw = getpass.getpass('Κωδικός του WebSocket του OBS (κενό αν δεν έχει): ')
    try:
        return obs.ReqClient(host=host, port=port, password=pw, timeout=5)
    except Exception as e:
        sys.exit(f'Δεν συνδέθηκα στο OBS ({host}:{port}): {e}\n'
                 'Είναι ανοιχτό το OBS; Εργαλεία → Ρυθμίσεις διακομιστή WebSocket → Ενεργοποίηση, ίδια θύρα και κωδικός.')


def main():
    p = argparse.ArgumentParser(description='Βίντεο στον Chrome → εγγραφή στο OBS')
    chrome_media.add_args(p)
    fullscreen.add_args(p)
    p.add_argument('--host', default='localhost')
    p.add_argument('--port', type=int, default=4455)
    a = p.parse_args()
    apps = a.app or ['chrome']
    if a.list:
        chrome_media.list_sessions(apps)
        return
    cl = connect(a.host, a.port)
    print('Συνδέθηκα στο OBS', cl.get_version().obs_version)

    def start():
        try:
            if not cl.get_record_status().output_active:
                cl.start_record()
                print('   ● το OBS γράφει')
        except Exception as e:
            print('! το OBS δεν ξεκίνησε εγγραφή:', e)

    def stop():
        try:
            if cl.get_record_status().output_active:
                r = cl.stop_record()
                print('   ■ σώθηκε:', getattr(r, 'output_path', ''))
        except Exception as e:
            print('! το OBS δεν σταμάτησε την εγγραφή:', e)

    start, stop = fullscreen.wrap(start, stop, a, first='fullscreen')
    chrome_media.watch(start, stop, apps, start_after=a.start_after, stop_after=a.stop_after)


if __name__ == '__main__':
    main()
