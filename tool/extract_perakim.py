#!/usr/bin/env python3
"""Where each perek begins, read out of a local Otzaria library.

`F2` of the schedule-model audit: `R25` lets a rule ask for "the rest of the perek",
and `R18` makes the perek a *derived grouping* over a sefer's primary units — which
needs one number per perek, and those numbers are editorial, not derivable. An even
split would put the wrong perek on the wrong daf and be believed.

Otzaria (https://github.com/Otzaria) keeps its library in one SQLite file, and its
`alt_toc_structure` table carries a `Chapters` table of contents per book — the same
structure Sefaria's export has. Each entry names the perek and the line it starts on,
and that line's `heRef` is a printed reference (`ברכות, יג., טז` = Berachos 13a).
So the map is *read*, not recalled.

    python3 tool/extract_perakim.py                 # -> assets/catalog/perakim.json
    python3 tool/extract_perakim.py --check         # parse, compare, write nothing

**Read-only, and it says what it could not do.** A masechta with no Bavli base book in
the library (Shekalim, Kinnim, Middos — the cycle takes those from Yerushalmi and
Mishnayos) gets no entry, and neither does one whose perakim start on an amud the
catalog cannot hold (Tamid, below). An absent map is a sefer that cannot be asked for
"a perek a day", which is the right answer; a guessed one is not.

Why printed references rather than numbers in the catalog's space: the bundled catalog
counts **dapim**, and a perek that begins on the *second amud* of a daf has no daf of
its own. Storing `17b` keeps the fact; storing `17` would quietly move the boundary one
amud earlier for Berachos 3, Berachos 8, and others.
"""
import argparse
import json
import os
import sqlite3
import sys

VALS = {
    'א': 1, 'ב': 2, 'ג': 3, 'ד': 4, 'ה': 5, 'ו': 6, 'ז': 7, 'ח': 8, 'ט': 9,
    'י': 10, 'כ': 20, 'ך': 20, 'ל': 30, 'מ': 40, 'ם': 40, 'נ': 50, 'ן': 50,
    'ס': 60, 'ע': 70, 'פ': 80, 'ף': 80, 'צ': 90, 'ץ': 90, 'ק': 100, 'ר': 200,
    'ש': 300, 'ת': 400,
}

DEFAULT_DB = os.path.expanduser('~/.local/share/otzaria/books/seforim.db')
DEFAULT_CATALOG = os.path.join('assets', 'catalog', 'catalog.json')
DEFAULT_OUT = os.path.join('assets', 'catalog', 'perakim.json')

#: The Bavli category in Otzaria's library. Everything else in the file is commentary.
BAVLI_CATEGORY = 12


def gematria(text):
    """`יג` -> 13. The refs are Hebrew numerals with geresh/gershayim."""
    letters = [c for c in text if c in VALS]
    value = sum(VALS[c] for c in letters)
    if value == 0:
        raise ValueError(f'no numeral in {text!r}')
    return value


def split_ref(ref):
    """`ברכות, יג., טז` -> ('13a', 'ברכות'); `ברכות, יז:, יב` -> ('17b', 'ברכות').

    The amud marker rides on the *daf* field — `.` for the first amud, `:` for the second — and
    the field after it is the line number, which is not part of the address.
    """
    parts = [p.strip() for p in ref.split(',')]
    if len(parts) < 2:
        raise ValueError(f'not a daf reference: {ref!r}')
    daf_field = parts[1]
    daf = gematria(daf_field)
    amud = 'b' if daf_field.endswith(':') else 'a'
    return f'{daf}{amud}', parts[0]


def catalog_leaves(catalog):
    """The leaves under `shas`, in the order the catalog walks them (the cycle order)."""
    nodes = catalog['nodes']
    out = []

    def walk(node_id):
        for node in nodes:
            if node.get('parentId') != node_id:
                continue
            if node.get('kind') == 'leaf':
                out.append(node)
            else:
                walk(node['id'])

    walk('shas')
    return out


def read_perakim(con):
    """{hebrew title: [(perek name, '17b')]} for every Bavli base book."""
    books = list(con.execute(
        'select b.id, b.heRef from book b '
        'join category_closure cc on cc.descendantId = b.categoryId '
        'where cc.ancestorId = ? and b.isBaseBook = 1 order by b.orderIndex',
        (BAVLI_CATEGORY,),
    ))
    out = {}
    for book_id, title in books:
        rows = con.execute(
            'select t.text, l.heRef from alt_toc_structure s '
            'join alt_toc_entry e on e.structureId = s.id and e.level = 0 '
            'join tocText t on t.id = e.textId '
            'left join line l on l.id = e.lineId '
            'where s.bookId = ? and s.key = ? order by e.id',
            (book_id, 'Chapters'),
        ).fetchall()
        perakim = []
        for name, ref in rows:
            if not ref:
                raise SystemExit(f'{title}: a perek with no line — the toc is broken')
            where, _ = split_ref(ref)
            perakim.append((name, where))
        out[title] = perakim
    return out


def build(catalog, perakim):
    """The asset: per catalog sefer id, the printed ref each perek starts at."""
    sefers = {}
    notes = []
    for leaf in catalog_leaves(catalog):
        title = leaf.get('nameHebrew')
        found = perakim.get(title)
        if not found:
            notes.append(f"{leaf['id']}: no Bavli base book named {title!r}")
            continue
        first_daf = daf_of(found[0][1])
        if first_daf != leaf['unitOffset']:
            # The catalog starts this sefer at a different printed daf than the book
            # does (Tamid: the catalog has 26..33, the printed run starts at 25b). The
            # map cannot be expressed in the catalog's units, so it is refused.
            notes.append(
                f"{leaf['id']}: starts at daf {leaf['unitOffset']} in the catalog but "
                f'{first_daf} in the book'
            )
            continue
        last_daf = leaf['unitOffset'] + leaf['unitCount'] - 1
        bad = [w for _, w in found if not leaf['unitOffset'] <= daf_of(w) <= last_daf]
        if bad:
            notes.append(f"{leaf['id']}: perek starts outside the sefer: {bad}")
            continue
        dafs = [daf_of(w) for _, w in found]
        if len(set(dafs)) != len(dafs):
            # Two perakim on one daf (the second begins on its second amud) is legal
            # in the printed edition and unrepresentable in a daf-counted catalog.
            # The printed refs keep it; a consumer in daf space must not pretend.
            notes.append(
                f"{leaf['id']}: two perakim begin on one daf {dafs} — this sefer is "
                'amud-indexed only'
            )
        sefers[leaf['id']] = [w for _, w in found]
    return sefers, notes


def daf_of(where):
    return int(where[:-1])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--db', default=DEFAULT_DB)
    ap.add_argument('--catalog', default=DEFAULT_CATALOG)
    ap.add_argument('--out', default=DEFAULT_OUT)
    ap.add_argument('--check', action='store_true', help='compare, do not write')
    args = ap.parse_args()

    if not os.path.exists(args.db):
        raise SystemExit(f'no Otzaria library at {args.db}')
    catalog = json.load(open(args.catalog, encoding='utf-8'))
    con = sqlite3.connect(f'file:{args.db}?mode=ro', uri=True)
    perakim = read_perakim(con)
    sefers, notes = build(catalog, perakim)

    payload = {
        'source': (
            'Otzaria seforim.db, alt_toc_structure key=Chapters (Sefaria-derived). '
            'Each entry is the printed reference the perek starts at, as read from the '
            "book's own toc, not recalled."
        ),
        'unit': (
            "printed daf and amud: '17b' is daf 17, second amud. Not a catalog unit "
            'index — the catalog counts dapim, and a perek that begins mid-daf has no '
            'daf of its own (see F12).'
        ),
        'sefers': sefers,
    }

    if args.check:
        current = json.load(open(args.out, encoding='utf-8')) if os.path.exists(args.out) else None
        same = current is not None and current['sefers'] == sefers
        print(f"{len(sefers)} sefers parsed; {'identical' if same else 'DIFFERS'} from {args.out}")
        for note in notes:
            print('  note:', note)
        return 0 if same else 1

    with open(args.out, 'w', encoding='utf-8') as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=1)
        fh.write('\n')
    total = sum(len(v) for v in sefers.values())
    print(f'wrote {args.out}: {len(sefers)} sefers, {total} perakim')
    for note in notes:
        print('  note:', note)
    return 0


if __name__ == '__main__':
    sys.exit(main())
