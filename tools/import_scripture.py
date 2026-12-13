"""Rebuild the offline library from verified source downloads. See assets/scripture/SOURCES.txt."""
from pathlib import Path
from zipfile import ZipFile
import gzip
import hashlib
import json
import sys
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/scripture'
EDITIONS = dict(uthmani='quran-uthmani', yazir='tr.yazir', pickthall='en.pickthall', tafsir='ar.jalalayn')
BIBLES = dict(tr='turytc', en='engwebp', ar='arb-vd', heb='hebwlc', grc='grcmt')


def source(directory, name, url):
    hashes = dict(line.split()[::-1] for line in (ROOT / 'tools/scripture.sha256').read_text().splitlines())
    target = directory / name
    if not target.exists():
        urllib.request.urlretrieve(url, target)
    if hashlib.sha256(target.read_bytes()).hexdigest() != hashes[name]:
        raise ValueError(f'New edition of {name}. Review source, licensing and numbering before updating hashes.')
    return target


def write(name, items):
    content = json.dumps(items, ensure_ascii=False, separators=(',', ':')).encode()
    # No binary timestamps or platform-specific filename.
    with (OUT / (name + '.json.gz')).open('wb') as stream:
        with gzip.GzipFile(filename='', fileobj=stream, mode='wb', mtime=0) as archive:
            archive.write(content)


def main(directory):
    directory.mkdir(exist_ok=True, parents=True)
    books = {}
    for language, edition in BIBLES.items():
        path = source(directory, language+'.zip', f'https://ebible.org/Scriptures/{edition}_vpl.zip')
        with ZipFile(path) as f:
            lines = f.read(edition+'_vpl.txt').decode('utf-8-sig').splitlines()
        # Verse indices from the publisher. Never renumber around textual variants.
        corpus = {}
        for line in lines:
            book, reference, text = line.split(' ', 2)
            chapter, verse = map(int, reference.split(':'))
            sections = corpus.setdefault(book, {})
            if text.strip():
                sections.setdefault(chapter, {})[verse] = text
        if language in ('heb', 'grc'):
            books.update(corpus)
        else:
            if len(corpus) != 66 or sum(map(len, corpus.values())) != 1189:
                raise ValueError(edition)
            if language=='tr':
                order = list(corpus)
            write(language, [corpus[k] for k in order])
    write('original', [books[k] for k in order])
    editions = []
    for key, edition in EDITIONS.items():
        path = source(directory, key, 'https://api.alquran.cloud/v1/quran/'+edition)
        editions.append(json.loads(path.read_bytes())['data']['surahs'])
    rows = []
    for s in range(114):
        parallel = [edition[s]['ayahs'] for edition in editions]
        for i, texts in enumerate(zip(*parallel, strict=True), 1):
            if any(a['number'] != len(rows)+1 or a['numberInSurah'] != i or not a['text'].strip() for a in texts):
                raise ValueError((s+1, i))
            rows.append([s+1, i, texts[0]['page'], texts[0]['juz'], *(a['text'] for a in texts)])
    if len(rows)!=6236 or len(set(r[2] for r in rows))!=604:
        raise ValueError('Mushaf')
    write('quran', rows)


if __name__ == '__main__':
    main(Path(sys.argv[1]))
