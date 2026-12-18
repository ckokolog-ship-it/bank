"""(β) Βίντεο στον Chrome → εγγραφή στο Logi Capture.

Το Logi Capture δεν έχει τρόπο να το ελέγξει άλλο πρόγραμμα· εδώ «πατάμε» το κόκκινο κουμπί της εγγραφής
για σένα. Τρεις τρόποι, ο πρώτος που έχεις ρυθμίσει:

  1. --button "Record"   το κουμπί με το όνομά του (UI Automation): χωρίς ποντίκι, και με το παράθυρο πίσω
                         από άλλα. Τα ονόματα των κουμπιών: python rec_logi.py --list-buttons
  2. --hotkey "^+r"       μια συντόμευση πληκτρολογίου, αν το Logi Capture έχει (σύνταξη pywinauto: ^ Ctrl,
                         + Shift, % Alt)
  3. --calibrate         μία φορά: βάζεις το ποντίκι πάνω στο κόκκινο κουμπί και πατάς Enter· μετά το πρόγραμμα
                         κάνει κλικ εκεί (το ποντίκι γυρίζει αμέσως πίσω, το παράθυρο που δούλευες επίσης)

Ό,τι ρυθμίσεις μένει στο logi_capture.json δίπλα στο πρόγραμμα.

Το ίδιο κουμπί ξεκινά και σταματά την εγγραφή: το πρόγραμμα θυμάται αν γράφει. Αν πατήσεις το κουμπί και
εσύ με το χέρι, θα μπερδευτεί· ξεκίνα το πρόγραμμα με το Logi Capture να ΜΗ γράφει.
"""
import argparse
import ctypes
import json
import os
import sys
import time

sys.coinit_flags = 2              # (το COM του pywinauto: STA, πριν το import του)

import chrome_media  # noqa: E402
import fullscreen  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
CONF = os.path.join(HERE, 'logi_capture.json')
TITLE = r'(?i).*logi\s*capture.*'
user32 = ctypes.windll.user32 if sys.platform == 'win32' else None


class POINT(ctypes.Structure):
    _fields_ = [('x', ctypes.c_long), ('y', ctypes.c_long)]


def cursor():
    pt = POINT()
    user32.GetCursorPos(ctypes.byref(pt))
    return pt.x, pt.y


def window(title=TITLE):
    try:
        from pywinauto import Desktop
    except ImportError:
        sys.exit('Λείπει το pywinauto: pip install -r requirements.txt')
    ws = Desktop(backend='uia').windows(title_re=title, visible_only=False)
    if not ws:
        sys.exit('Δεν βρίσκω το παράθυρο του Logi Capture: είναι ανοιχτό;')
    return ws[0]


def load():
    try:
        with open(CONF, encoding='utf-8') as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


def save(conf):
    with open(CONF, 'w', encoding='utf-8') as f:
        json.dump(conf, f, ensure_ascii=False, indent=2)
    print('Σώθηκε στο', CONF)


def list_buttons(w):
    print(f'Παράθυρο: {w.window_text()!r}')
    for c in w.descendants():
        t = c.element_info.control_type
        if t in ('Button', 'CheckBox', 'Custom', 'Image') and (c.window_text() or c.element_info.automation_id):
            r = c.rectangle()
            print(f'{t:9} όνομα={c.window_text()!r:30} id={c.element_info.automation_id!r:25} '
                  f'θέση=({r.left},{r.top})-({r.right},{r.bottom})')


def calibrate(w):
    input('Βάλε το ποντίκι πάνω στο κόκκινο κουμπί της εγγραφής του Logi Capture (μην κάνεις κλικ) και πάτα Enter... ')
    x, y = cursor()
    r = w.rectangle()
    if not (r.left <= x <= r.right and r.top <= y <= r.bottom):
        sys.exit('Το ποντίκι δεν ήταν μέσα στο παράθυρο του Logi Capture· ξαναδοκίμασε.')
    fx, fy = (x - r.left) / max(1, r.width()), (y - r.top) / max(1, r.height())
    conf = load()
    conf.pop('button', None)
    conf.pop('hotkey', None)
    conf['click'] = [round(fx, 4), round(fy, 4)]
    save(conf)
    print(f'Το κουμπί: στο {fx:.0%} του πλάτους και {fy:.0%} του ύψους του παραθύρου.')


def presser(conf):
    """Η «πίεση» του κουμπιού της εγγραφής, από ό,τι ρυθμίστηκε."""
    if conf.get('button'):
        name = conf['button']

        def by_name():
            w = window()
            b = w.child_window(title_re=name, found_index=0)
            try:
                b.invoke()
            except Exception:                       # (κουμπί χωρίς Invoke: κλικ)
                b.click_input()
        return by_name, f'το κουμπί «{name}»'
    if conf.get('hotkey'):
        from pywinauto.keyboard import send_keys
        keys = conf['hotkey']

        def by_keys():
            send_keys(keys)
        return by_keys, f'τη συντόμευση {keys}'
    if conf.get('click'):
        fx, fy = conf['click']

        def by_click():
            w = window()
            if w.is_minimized():
                w.restore()
            r = w.rectangle()
            x, y = r.left + round(fx * r.width()), r.top + round(fy * r.height())
            back, fg = cursor(), user32.GetForegroundWindow()
            try:
                from pywinauto import mouse
                mouse.click(coords=(x, y))
            finally:
                user32.SetCursorPos(*back)
                if fg:
                    user32.SetForegroundWindow(fg)
        return by_click, 'κλικ στο σημείο που ρύθμισες'
    sys.exit('Δεν έχει ρυθμιστεί πώς πατιέται η εγγραφή: --calibrate, ή --button "όνομα", ή --hotkey "^+r"')


def main():
    if sys.platform != 'win32':
        sys.exit('Μόνο σε Windows.')
    p = argparse.ArgumentParser(description='Βίντεο στον Chrome → εγγραφή στο Logi Capture')
    chrome_media.add_args(p)
    fullscreen.add_args(p)
    p.add_argument('--list-buttons', action='store_true', help='τα κουμπιά του Logi Capture με τα ονόματά τους')
    p.add_argument('--calibrate', action='store_true', help='δείξε με το ποντίκι το κουμπί της εγγραφής (μία φορά)')
    p.add_argument('--button', help='όνομα (regex) του κουμπιού της εγγραφής, από το --list-buttons· σώζεται')
    p.add_argument('--hotkey', help='συντόμευση της εγγραφής, αν το Logi Capture έχει (π.χ. "^+r")· σώζεται')
    p.add_argument('--test', action='store_true', help='πάτα μία φορά την εγγραφή, 3 δευτερόλεπτα, και ξανά')
    a = p.parse_args()
    apps = a.app or ['chrome']
    if a.list:
        chrome_media.list_sessions(apps)
        return
    if a.list_buttons:
        list_buttons(window())
        return
    if a.calibrate:
        calibrate(window())
        return
    if a.button or a.hotkey:
        conf = {'button': a.button} if a.button else {'hotkey': a.hotkey}
        save(conf)
    press, how = presser(load())
    window()                                        # (υπάρχει; αλλιώς βγαίνει εδώ, όχι στο πρώτο βίντεο)
    print('Η εγγραφή του Logi Capture με', how)
    if a.test:
        press(); print('   ● (δοκιμή) γράφει;')
        time.sleep(3)
        press(); print('   ■ (δοκιμή) σταμάτησε;')
        return

    def toggle(word):
        def f():
            try:
                press()
                print('   ' + word)
            except Exception as e:
                print('! δεν πάτησα την εγγραφή του Logi Capture:', e)
        return f

    # (πρώτα η εγγραφή, μετά η πλήρης οθόνη: το κλικ στο Logi Capture φέρνει το δικό του παράθυρο μπροστά)
    start, stop = fullscreen.wrap(toggle('● το Logi Capture γράφει'), toggle('■ το Logi Capture σταμάτησε'), a,
                                  first='record')
    chrome_media.watch(start, stop, apps, start_after=a.start_after, stop_after=a.stop_after)


if __name__ == '__main__':
    main()
