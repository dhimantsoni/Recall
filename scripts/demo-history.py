#!/usr/bin/env python3
"""Backdates believable review history in a simulator collection, for screenshots.

Seed the demo decks first (Debug build, launch argument -seedDemo YES), quit Recall,
then run on that collection:

    scripts/demo-history.py "<app data>/Library/Application Support/Recall/User 1/collection.anki2"

About three quarters of the cards become review cards with a few months of answers
behind them; the rest stay new. Simulator only: never point this at a real collection.
"""
import random
import sqlite3
import sys
import time

DAY = 86400
random.seed(7)

db = sqlite3.connect(sys.argv[1])
crt = db.execute("select crt from col").fetchone()[0]
now = int(time.time())
today = (now - crt) // DAY

cards = [row[0] for row in db.execute("select id from cards order by id")]
random.shuffle(cards)
studied = cards[: int(len(cards) * 0.75)]

used = set()
for cid in studied:
    # Learn the card 20–110 days ago, then review it at growing intervals.
    day = -random.randint(20, 110)
    ivl, factor, reps, lapses = 1, 2500, 0, 0
    entries = [(day, 3, 1, 0, 0)]  # (day, ease, ivl, lastIvl, type)
    reps += 1
    day += ivl
    while day <= 0:
        if random.random() < 0.1:
            ease, new_ivl, kind = 1, 1, 1
            lapses += 1
            factor = max(1300, factor - 200)
        else:
            ease = random.choices([2, 3, 4], [1, 7, 2])[0]
            new_ivl = max(ivl + 1, round(ivl * {2: 1.2, 3: factor / 1000, 4: factor / 1000 * 1.3}[ease]))
            kind = 1
        entries.append((day, ease, new_ivl, ivl, kind))
        reps += 1
        ivl = new_ivl
        day += ivl
    # Some cards are due today, so the deck list and review screen have work in them.
    due = today - random.randint(0, 2) if random.random() < 0.35 else today + day
    for day, ease, new_ivl, last_ivl, kind in entries:
        stamp = (now + day * DAY - random.randint(600, 6 * 3600)) * 1000 + random.randint(0, 999)
        while stamp in used:  # revlog ids must be unique
            stamp += 1
        used.add(stamp)
        db.execute(
            "insert into revlog (id, cid, usn, ease, ivl, lastIvl, factor, time, type)"
            " values (?, ?, -1, ?, ?, ?, ?, ?, ?)",
            (stamp, cid, ease, new_ivl, last_ivl, factor, random.randint(2500, 14000), kind),
        )
    db.execute(
        "update cards set type = 2, queue = 2, due = ?, ivl = ?, factor = ?, reps = ?, lapses = ?,"
        " left = 0, mod = ?, usn = -1 where id = ?",
        (due, ivl, factor, reps, lapses, now, cid),
    )

db.commit()
print(f"{len(studied)} cards given history; {db.execute('select count(*) from revlog').fetchone()[0]} reviews")
