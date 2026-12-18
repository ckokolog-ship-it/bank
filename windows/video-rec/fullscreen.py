"""Ο Chrome μπροστά, μεγιστοποιημένος, και σε πλήρη οθόνη: F11 (ο Chrome) ή το πλήκτρο «f» (το ίδιο το βίντεο).

Μόνο Windows, χωρίς άλλο πακέτο (ctypes). Από τα rec_obs.py / rec_logi.py με --fullscreen:

    --fullscreen f11      ο Chrome σε πλήρη οθόνη (κρύβονται καρτέλες και μπάρα)
    --fullscreen video    το βίντεο σε πλήρη οθόνη (το «f» του YouTube και των περισσότερων players)
    --fullscreen both     και τα δύο
    --exit-fullscreen     όταν σταματήσει η εγγραφή, βγαίνει από την πλήρη οθόνη

Και μόνο του, για δοκιμή, με ένα βίντεο να παίζει στον Chrome:

    python fullscreen.py video         (2 δευτερόλεπτα για να πας στον Chrome, μετά «f»)
    python fullscreen.py f11 --exit    (βγαίνει από το F11)

Αν ο Chrome είναι ήδη σε πλήρη οθόνη δεν πατά τίποτα: το F11 και το «f» εναλλάσσουν, ένα δεύτερο θα τον έβγαζε.
"""
import argparse
import ctypes
import sys
import time

MODES = ('f11', 'video', 'both')

if sys.platform == 'win32':
    from ctypes import wintypes

    user32 = ctypes.WinDLL('user32', use_last_error=True)
    EnumWindowsProc = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    class MONITORINFO(ctypes.Structure):
        _fields_ = [('cbSize', wintypes.DWORD), ('rcMonitor', wintypes.RECT), ('rcWork', wintypes.RECT),
                    ('dwFlags', wintypes.DWORD)]
else:
    user32 = None

SW_RESTORE, SW_MAXIMIZE = 9, 3
KEYEVENTF_KEYUP = 0x0002
VK_F11, VK_ESCAPE, VK_MENU, VK_F = 0x7A, 0x1B, 0x12, 0x46
MONITOR_DEFAULTTONEAREST = 2


def chrome_windows():
    """Τα ορατά παράθυρα του Chrome: (hwnd, τίτλος), πρώτο αυτό που είναι μπροστά."""
    found = []

    def cb(hwnd, _):
        if not user32.IsWindowVisible(hwnd):
            return True
        n = user32.GetWindowTextLengthW(hwnd)
        if n == 0:
            return True
        buf = ctypes.create_unicode_buffer(n + 1)
        user32.GetWindowTextW(hwnd, buf, n + 1)
        title = buf.value
        if title.endswith(' - Google Chrome') or title == 'Google Chrome':
            found.append((hwnd, title))
        return True

    user32.EnumWindows(EnumWindowsProc(cb), 0)
    front = user32.GetForegroundWindow()
    found.sort(key=lambda w: w[0] != front)
    return found


def is_fullscreen(hwnd):
    """Πλήρης οθόνη: το παράθυρο πιάνει ακριβώς όλη την οθόνη του (ένα μεγιστοποιημένο αφήνει τη γραμμή εργασιών)."""
    r = wintypes.RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(r))
    mon = user32.MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST)
    mi = MONITORINFO()
    mi.cbSize = ctypes.sizeof(MONITORINFO)
    if not user32.GetMonitorInfoW(mon, ctypes.byref(mi)):
        return False
    m = mi.rcMonitor
    return (r.left, r.top, r.right, r.bottom) == (m.left, m.top, m.right, m.bottom)


def key(vk):
    user32.keybd_event(vk, 0, 0, 0)
    time.sleep(0.05)
    user32.keybd_event(vk, 0, KEYEVENTF_KEYUP, 0)


def to_front(hwnd):
    """Τα Windows αφήνουν ένα πρόγραμμα να πάρει το παράθυρο μπροστά μόνο σε λίγες περιπτώσεις: ένα Alt πρώτα το επιτρέπει."""
    if user32.IsIconic(hwnd):
        user32.ShowWindow(hwnd, SW_RESTORE)
    user32.keybd_event(VK_MENU, 0, 0, 0)
    user32.keybd_event(VK_MENU, 0, KEYEVENTF_KEYUP, 0)
    user32.SetForegroundWindow(hwnd)
    time.sleep(0.3)
    return user32.GetForegroundWindow() == hwnd


def go_fullscreen(mode='f11'):
    """Ο Chrome μπροστά, μεγιστοποιημένος, και F11 και/ή «f». Επιστρέφει τον τίτλο, ή None αν δεν βρήκε Chrome."""
    wins = chrome_windows()
    if not wins:
        print('   ! πλήρης οθόνη: δεν βρίσκω παράθυρο του Chrome')
        return None
    hwnd, title = wins[0]
    if not to_front(hwnd):
        print(f'   ! πλήρης οθόνη: τα Windows δεν άφησαν το «{title}» να έρθει μπροστά')
    if is_fullscreen(hwnd):
        print('   ⛶ ήδη σε πλήρη οθόνη')
        return title
    user32.ShowWindow(hwnd, SW_MAXIMIZE)
    time.sleep(0.3)
    if mode in ('f11', 'both'):
        key(VK_F11)
        time.sleep(0.8)          # (ο Chrome «ανοίγει» την πλήρη οθόνη με κίνηση)
    if mode in ('video', 'both'):
        key(VK_F)                # (το «f» το πιάνει η σελίδα: όχι αν ο κέρσορας είναι σε πεδίο, π.χ. την αναζήτηση)
    print('   ⛶ πλήρης οθόνη:', {'f11': 'F11', 'video': 'f', 'both': 'F11 + f'}[mode])
    return title


def exit_fullscreen(mode='f11'):
    """Έξω από την πλήρη οθόνη: Esc για το βίντεο, F11 για τον Chrome (το Esc δεν βγάζει από το F11)."""
    wins = chrome_windows()
    if not wins:
        return
    hwnd = wins[0][0]
    if not is_fullscreen(hwnd) or not to_front(hwnd):
        return
    if mode in ('video', 'both'):
        key(VK_ESCAPE)
        time.sleep(0.5)
    if mode in ('f11', 'both') and is_fullscreen(hwnd):
        key(VK_F11)
    print('   ⛶ έξω από την πλήρη οθόνη')


def add_args(p):
    p.add_argument('--fullscreen', choices=MODES,
                   help='όταν ξεκινά το βίντεο: f11 (ο Chrome), video (το «f» του player) ή both')
    p.add_argument('--exit-fullscreen', action='store_true', help='όταν σταματά η εγγραφή, έξω από την πλήρη οθόνη')


def wrap(start, stop, a, first='fullscreen'):
    """Τα start/stop με την πλήρη οθόνη μέσα. first='fullscreen': πρώτα πλήρης οθόνη, μετά εγγραφή (OBS: η εγγραφή
    αρχίζει καθαρή)· first='record': πρώτα η εγγραφή (Logi Capture: το κλικ του πάει στο δικό του παράθυρο)."""
    mode = getattr(a, 'fullscreen', None)
    if not mode or sys.platform != 'win32':
        return start, stop

    def safe(f, *args):
        try:
            f(*args)
        except Exception as e:  # (η πλήρης οθόνη δεν σταματά ποτέ την εγγραφή)
            print('   ! πλήρης οθόνη:', e)

    def start2():
        if first == 'fullscreen':
            safe(go_fullscreen, mode)
            time.sleep(0.5)
            start()
        else:
            start()
            safe(go_fullscreen, mode)

    def stop2():
        stop()
        if a.exit_fullscreen:
            safe(exit_fullscreen, mode)

    return start2, stop2


if __name__ == '__main__':
    if sys.platform != 'win32':
        sys.exit('Μόνο σε Windows.')
    p = argparse.ArgumentParser(description='Ο Chrome σε πλήρη οθόνη (δοκιμή)')
    p.add_argument('mode', nargs='?', default='f11', choices=MODES)
    p.add_argument('--exit', action='store_true', help='έξω από την πλήρη οθόνη')
    p.add_argument('--wait', type=float, default=2, help='δευτερόλεπτα πριν (για να πας στο βίντεο), 2')
    a = p.parse_args()
    time.sleep(a.wait)
    (exit_fullscreen if a.exit else go_fullscreen)(a.mode)
