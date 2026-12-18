"""Τι παίζει ο Chrome, όπως το βλέπουν τα Windows.

Ο Chrome δηλώνει στα Windows ό,τι παίζει (System Media Transport Controls: το ίδιο που βλέπεις στο αναδυόμενο
της έντασης, με τίτλο και play/pause). Εδώ το ρωτάμε κάθε λίγο, χωρίς extension στον Chrome.

watch(on_start, on_stop): καλεί on_start όταν ένα βίντεο παίζει για start_after δευτερόλεπτα, και on_stop όταν
δεν παίζει τίποτα για stop_after δευτερόλεπτα (μια μικρή παύση, ένα buffering, δεν κόβουν την εγγραφή).

Τα ερωτήματα στα Windows (winrt) γίνονται σε δικό τους thread: έτσι δεν μπλέκουν με το COM του pywinauto ή
με άλλες βιβλιοθήκες του κύριου thread.
"""
import asyncio
import concurrent.futures
import sys
import time

PLAYING = 4                       # GlobalSystemMediaTransportControlsSessionPlaybackStatus.PLAYING
STATUS = {0: 'κλειστό', 1: 'ανοιχτό', 2: 'αλλάζει', 3: 'σταματημένο', 4: 'παίζει', 5: 'σε παύση'}


def _manager_class():
    try:
        from winrt.windows.media.control import GlobalSystemMediaTransportControlsSessionManager as M
        import winrt.windows.foundation.collections  # noqa: F401  (για να διαβάζεται η λίστα των sessions)
        return M
    except ImportError:
        pass
    try:
        from winsdk.windows.media.control import GlobalSystemMediaTransportControlsSessionManager as M
        return M
    except ImportError:
        sys.exit('Λείπουν τα πακέτα των Windows: pip install -r requirements.txt (μόνο σε Windows 10/11)')


async def _query(apps):
    mgr = await _manager_class().request_async()
    out = []
    for s in mgr.get_sessions():
        app = s.source_app_user_model_id or ''
        if apps and not any(a in app.lower() for a in apps):
            continue
        info = s.get_playback_info()
        status = int(info.playback_status) if info is not None else 0
        title = ''
        try:
            props = await s.try_get_media_properties_async()
            title = props.title or ''
        except Exception:  # (κάποιες σελίδες δεν δίνουν τίτλο)
            pass
        out.append((app, status, title))
    return out


class Sessions:
    """Τα sessions των εφαρμογών apps (κομμάτι του ονόματος, π.χ. 'chrome'), από ένα δικό τους thread."""

    def __init__(self, apps):
        self.apps = [a.lower() for a in apps]
        self.pool = concurrent.futures.ThreadPoolExecutor(1, thread_name_prefix='smtc')

    def get(self):
        return self.pool.submit(lambda: asyncio.run(_query(self.apps))).result(timeout=10)

    def close(self):
        self.pool.shutdown(wait=False)


class Debounce:
    """Από το «παίζει / δεν παίζει» κάθε στιγμής στο «ξεκίνα / σταμάτα» της εγγραφής."""

    def __init__(self, start_after=1.0, stop_after=3.0):
        self.start_after = start_after
        self.stop_after = stop_after
        self.recording = False
        self.play_since = None
        self.last_play = None

    def update(self, playing, now):
        if playing:
            self.last_play = now
            if self.play_since is None:
                self.play_since = now
            if not self.recording and now - self.play_since >= self.start_after:
                self.recording = True
                return 'start'
        else:
            self.play_since = None
            if self.recording and now - self.last_play >= self.stop_after:
                self.recording = False
                return 'stop'
        return None


def list_sessions(apps=()):
    """Τι βλέπουν τα Windows τώρα: για να δεις το όνομα της εφαρμογής (π.χ. Chrome) και αν «παίζει»."""
    s = Sessions(apps)
    try:
        rows = s.get()
    finally:
        s.close()
    if not rows:
        print('Τίποτα. Βάλε ένα βίντεο να παίζει στον Chrome (με ήχο) και ξανατρέξε.')
    for app, status, title in rows:
        print(f'{app:40} {STATUS.get(status, status):12} {title}')


def watch(on_start, on_stop, apps=('chrome',), interval=0.5, start_after=1.0, stop_after=3.0):
    """Τρέχει ως το Ctrl+C· αν γράφει εκείνη τη στιγμή, σταματά πρώτα την εγγραφή."""
    s = Sessions(apps)
    d = Debounce(start_after, stop_after)
    print(f'Περιμένω βίντεο σε: {", ".join(apps)} (Ctrl+C για τέλος)')
    errors = 0
    try:
        while True:
            try:
                rows = s.get()
                errors = 0
            except Exception as e:  # (τα Windows δεν απάντησαν αυτή τη φορά)
                errors += 1
                if errors in (1, 10):
                    print('! τα Windows δεν απάντησαν:', e)
                time.sleep(interval)
                continue
            playing = [r for r in rows if r[1] == PLAYING]
            what = d.update(bool(playing), time.monotonic())
            if what == 'start':
                print(time.strftime('%H:%M:%S'), '▶ παίζει:', playing[0][2] or playing[0][0])
                on_start()
            elif what == 'stop':
                print(time.strftime('%H:%M:%S'), '■ σταμάτησε')
                on_stop()
            time.sleep(interval)
    except KeyboardInterrupt:
        print('\nΤέλος.')
        if d.recording:
            on_stop()
    finally:
        s.close()


def add_args(p):
    p.add_argument('--app', action='append', default=None,
                   help="κομμάτι του ονόματος της εφαρμογής (προεπιλογή: chrome· π.χ. --app chrome --app msedge)")
    p.add_argument('--start-after', type=float, default=1.0, help='δευτερόλεπτα που πρέπει να παίζει πριν ξεκινήσει (1)')
    p.add_argument('--stop-after', type=float, default=3.0, help='δευτερόλεπτα χωρίς βίντεο πριν σταματήσει (3)')
    p.add_argument('--list', action='store_true', help='δείξε τι βλέπουν τα Windows τώρα και βγες')
