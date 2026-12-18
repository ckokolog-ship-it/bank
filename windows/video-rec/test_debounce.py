"""Η λογική «παίζει → ξεκίνα, σταμάτησε → σταμάτα», χωρίς Windows: python -m pytest test_debounce.py"""
from chrome_media import Debounce


def run(samples, **kw):
    d = Debounce(**kw)
    return [(t, w) for t, playing in samples if (w := d.update(playing, t))]


def test_starts_after_a_second_and_stops_after_three():
    s = [(0, True), (0.5, True), (1.0, True), (1.5, True), (2, False), (3, False), (5, False)]
    assert run(s) == [(1.0, 'start'), (5, 'stop')]


def test_a_short_pause_does_not_cut_the_recording():
    s = [(0, True), (1, True), (2, False), (3, False), (4, True), (5, True), (6, False), (9, False)]
    assert run(s) == [(1, 'start'), (9, 'stop')]


def test_a_blip_does_not_start():
    s = [(0, True), (0.5, False), (1, True), (1.5, False), (10, False)]
    assert run(s) == []
