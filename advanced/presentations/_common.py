"""Общие настройки презентаций углублённого курса: путь к построителю слайдов базового курса."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "presentations", "tools"))
from deck import Deck  # noqa: E402

FOOTER = "DevOps для инженеров. Углублённый уровень"


def new_deck(label):
    return Deck(sys.argv[1], label, footer=FOOTER)


def save(d):
    d.save(sys.argv[2])
    print("slides:", d.n)
