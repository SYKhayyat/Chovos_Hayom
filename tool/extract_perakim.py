#!/usr/bin/env python3
"""Where each perek begins, read out of a local Otzaria library.

`F2` of the schedule-model audit: `R25` lets a rule ask for "the rest of the perek",
and `R18` makes the perek a *derived grouping* over a sefer's primary units — which
needs one number per perek, and those numbers are editorial, not derivable. An even
split would put the wrong perek on the wrong daf and be believed.

Otzaria (https://github.com/Otzaria) keeps its library in one SQLite file, and its
`alt_toc_structure` table carries a table of contents per book — the same structure
Sefaria's export has. Each entry names the perek and the line it starts on, and that
line is addressable:

* **Bavli** — one `Chapters` toc, and the ref is a printed address (`ברכות, יג., טז`).
* **Yerushalmi** — a `Vilna` toc with two levels: the perek, and under it each `דף א.` /
  `דף א:` (daf and amud). So the perek's start amud is the amud its first line falls in,
  which in the Vilna edition is always a boundary — 0 of 297 perakim straddle one.

    python3 tool/extract_perakim.py                 # -> assets/catalog/perakim.json
    python3 tool/extract_perakim.py --check         # parse, compare, write nothing
    python3 tool/extract_perakim.py --yerushalmi-counts   # the daf counts, catalog vs library

**Read-only, and it says what it could not do.** A masechta with no base book in the
library gets no entry (Shekalim, Kinnim, Middos for the Bavli — the cycle takes those
from Yerushalmi and Mishnayos), and neither does one whose perakim do not land in the
catalog's own units (Tamid), or whose toc repeats a daf label for several perakim
(Yerushalmi Shabbos, whose last four perakim are all labelled daf 92). An absent map is
a sefer that cannot be asked for "a perek a day", which is the right answer; a guessed
one is not.

Why printed references rather than numbers in the catalog's space: the bundled catalog
counts **dapim**, and a perek can begin on the *second amud* of a daf. Storing `17b`
keeps the fact; storing `17` would quietly move the boundary an amud earlier — which
would have been wrong for 127 of the Bavli's 306 perakim.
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

#: The two Bavli/Yerushalmi categories in Otzaria's library. Everything else is commentary.
BAVLI_CATEGORY = 12
YERUSHALMI_CATEGORY = 19

#: The one name the two sources spell differently, catalog -> library.
YERUSHALMI_ALIASES = {'ביכורים': 'בכורים'}


def yerushalmi_title(catalog_name):
    """The library's title for a catalog leaf's Hebrew name."""
    return 'תלמוד ירושלמי ' + YERUSHALMI_ALIASES.get(catalog_name, catalog_name)


def gematria(text):
    """`יג` -> 13. The refs are Hebrew numerals with geresh/gershayim."""
    letters = [c for c in text if c in VALS]
    value = sum(VALS[c] for c in letters)
    if value == 0:
        raise ValueError(f'no numeral in {text!r}')
    return value


def bavli_ref(ref):
    """`ברכות, יג., טז` -> '13a'; `ברכות, יז:, יב` -> '17b'.

    The amud marker rides on the *daf* field — `.` first amud, `:` second — and the
    field after it is the line number, which is not part of the address.
    """
    parts = [p.strip() for p in ref.split(',')]
    if len(parts) < 2:
        raise ValueError(f'not a daf reference: {ref!r}')
    daf_field = parts[1]
    return f'{gematria(daf_field)}{"b" if daf_field.endswith(":") else "a"}'


def amud_label(text):
    """`דף יב:` -> '12b'."""
    body = text.replace('דף', '').strip()
    return f'{gematria(body)}{"b" if body.endswith(":") else "a"}'


def daf_of(where):
    return int(where[:-1])


def base_books(con, category):
    """(id, Hebrew title) for the base books of a category, in the order they are read."""
    return list(con.execute(
        'select b.id, b.heRef from book b '
        'join category_closure cc on cc.descendantId = b.categoryId '
        'where cc.ancestorId = ? and b.isBaseBook = 1 order by b.orderIndex',
        (category,),
    ))


def bavli_perakim(con):
    """{title: [printed ref]} for the Bavli, out of each book's `Chapters` toc."""
    out = {}
    for book_id, title in base_books(con, BAVLI_CATEGORY):
        rows = con.execute(
            'select l.heRef from alt_toc_structure s '
            'join alt_toc_entry e on e.structureId = s.id and e.level = 0 '
            'left join line l on l.id = e.lineId '
            'where s.bookId = ? and s.key = ? order by e.id',
            (book_id, 'Chapters'),
        ).fetchall()
        refs = []
        for (ref,) in rows:
            if not ref:
                raise SystemExit(f'{title}: a perek with no line — the toc is broken')
            refs.append(bavli_ref(ref))
        out[title] = refs
    return out


def yerushalmi_perakim(con):
    """{title: (refs, last daf)} for the Yerushalmi, out of each book's `Vilna` toc.

    The toc is not in document order and its daf labels repeat at the end of some
    books, so both lists are sorted by the line they point at and the repetition is
    left for the caller to judge rather than smoothed over here.
    """
    out = {}
    for book_id, title in base_books(con, YERUSHALMI_CATEGORY):
        rows = con.execute(
            'select e.level, t.text, l.lineIndex from alt_toc_structure s '
            'join alt_toc_entry e on e.structureId = s.id '
            'join tocText t on t.id = e.textId '
            'left join line l on l.id = e.lineId '
            'where s.bookId = ? and s.key = ? order by e.id',
            (book_id, 'Vilna'),
        ).fetchall()
        amuds = sorted(
            ((amud_label(text), line or 0) for level, text, line in rows if level == 1),
            key=lambda a: a[1],
        )
        perakim = sorted(
            (((text, line or 0)) for level, text, line in rows if level == 0),
            key=lambda p: p[1],
        )
        if not amuds or not perakim:
            out[title] = ([], None)
            continue
        refs = []
        for _, line in perakim:
            # The amud the perek starts inside. In the Vilna edition every perek starts on
            # an amud boundary, so this is the whole rule; if one ever does not, the
            # bigger-half rule (`R18`) is what the caller would need, and the note below
            # says so rather than pretending.
            starts = [a for a in amuds if a[1] <= line]
            refs.append(starts[-1][0])
        out[title] = (refs, daf_of(amuds[-1][0]))
    return out


def catalog_leaves(catalog, kind):
    """The leaves under `shas` or `yerushalmi`, in the order the catalog walks them."""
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

    walk(kind)
    return out


def check_map(leaf, refs):
    """`None` when the map is usable, else why it is not."""
    if not refs:
        return 'the library has no perakim for it'
    dafs = [daf_of(r) for r in refs]
    first = leaf['unitOffset']
    if dafs[0] != first:
        return f'starts at daf {first} in the catalog but {dafs[0]} in the book'
    last = first + leaf['unitCount'] - 1
    if dafs[-1] > last:
        return f'a perek starts at daf {dafs[-1]}, past the catalog\'s {last}'
    if len(set(refs)) != len(refs):
        repeated = sorted({r for r in refs if refs.count(r) > 1})
        return f'the toc repeats a daf label for several perakim ({", ".join(repeated)})'
    def place(ref):
        return (daf_of(ref), ref[-1])

    if any(place(b) <= place(a) for a, b in zip(refs, refs[1:])):
        return 'the perakim are not in a rising order'
    return None


def build(catalog, bavli, yerushalmi):
    sefers, notes = {}, []
    for leaf in catalog_leaves(catalog, 'shas'):
        refs = bavli.get(leaf.get('nameHebrew'))
        if refs is None:
            notes.append(f"{leaf['id']}: no Bavli base book named {leaf.get('nameHebrew')!r}")
            continue
        why = check_map(leaf, refs)
        notes.append(f"{leaf['id']}: {why}") if why else sefers.__setitem__(leaf['id'], refs)

    for leaf in catalog_leaves(catalog, 'yerushalmi'):
        title = yerushalmi_title(leaf.get('nameHebrew'))
        found = yerushalmi.get(title)
        if found is None:
            notes.append(f"{leaf['id']}: no Yerushalmi base book named {title!r}")
            continue
        refs, _ = found
        why = check_map(leaf, refs)
        notes.append(f"{leaf['id']}: {why}") if why else sefers.__setitem__(leaf['id'], refs)
    return sefers, notes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--db', default=DEFAULT_DB)
    ap.add_argument('--catalog', default=DEFAULT_CATALOG)
    ap.add_argument('--out', default=DEFAULT_OUT)
    ap.add_argument('--check', action='store_true', help='compare, do not write')
    ap.add_argument(
        '--yerushalmi-counts',
        action='store_true',
        help='print the Vilna daf counts the library reports against the catalog',
    )
    args = ap.parse_args()

    if not os.path.exists(args.db):
        raise SystemExit(f'no Otzaria library at {args.db}')
    catalog = json.load(open(args.catalog, encoding='utf-8'))
    con = sqlite3.connect(f'file:{args.db}?mode=ro', uri=True)

    if args.yerushalmi_counts:
        found = yerushalmi_perakim(con)
        bad = 0
        for leaf in catalog_leaves(catalog, 'yerushalmi'):
            title = yerushalmi_title(leaf.get('nameHebrew'))
            _, last = found.get(title, ([], None))
            if last is None:
                print(f'{leaf["id"]:<24} no book')
                bad += 1
                continue
            mark = '' if last == leaf['unitCount'] else '  <<< differs'
            if mark:
                bad += 1
            print(f'{leaf["id"]:<24} catalog {leaf["unitCount"]:>4}  library {last:>4}{mark}')
        print(f'{bad} differ')
        return 0

    sefers, notes = build(catalog, bavli_perakim(con), yerushalmi_perakim(con))
    payload = {
        'source': (
            'Otzaria seforim.db: alt_toc_structure key=Chapters for the Bavli, key=Vilna for the '
            'Yerushalmi. Each entry is the printed reference the perek starts at, read from the '
            "book's own toc, not recalled."
        ),
        'unit': (
            "printed daf and amud: '17b' is daf 17, second amud. Not a catalog unit index — the "
            'catalog counts dapim, and a perek that begins mid-daf has no daf of its own (F12).'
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
