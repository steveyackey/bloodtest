"""Breaks of real repositories of which it is known what fails, against what bloodtest picks for them.

    python3 test/breaks.py replay BLOODTEST        what fails has to have been picked; builds nothing
    python3 test/breaks.py record BLOODTEST REPO COUNT SEED TEST_PROJECT...      adds to test/breaks/REPO.jsonl

What fails when a line changes depends on the repository and not on bloodtest, so it is found out once.
The first line of a record says which repository and commit; the others are one break each. To record
takes a build and a run of all tests per break, and .NET. Repositories are kept in BREAKS_DIR, or in
~/.cache/bloodtest/breaks."""
import glob, json, os, random, re, subprocess, sys, tempfile, time
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
KEPT = os.environ.get('BREAKS_DIR') or os.path.expanduser('~/.cache/bloodtest/breaks')
ENV = {k: v for k, v in os.environ.items() if k != 'CI'}


def git(dir, *args):
    return subprocess.run(['git', '-C', dir, *args], check=True, stdout=subprocess.PIPE, text=True).stdout


def checkout(name, head):
    """The repository at the commit of the record, with nothing in it that a run before left."""
    dir = os.path.join(KEPT, name)
    if not os.path.isdir(os.path.join(dir, '.git')):
        os.makedirs(dir, exist_ok=True)
        git(dir, 'init', '-q')
        git(dir, 'config', 'core.autocrlf', 'false')
        git(dir, 'remote', 'add', 'origin', head['url'])
    if subprocess.run(['git', '-C', dir, 'cat-file', '-e', head['commit'] + '^{commit}'], stderr=subprocess.DEVNULL).returncode:
        git(dir, 'fetch', '-q', '--depth', '1', 'origin', head['commit'])
    git(dir, 'checkout', '-q', '-f', '--detach', head['commit'])
    git(dir, 'clean', '-q', '-f', '-d')
    return dir


def read(path):
    with open(path, newline='', encoding='utf-8') as f:
        return f.read()


def write(path, text):
    with open(path, 'w', newline='', encoding='utf-8') as f:
        f.write(text)


def picked(bloodtest, dir):
    said = subprocess.run([bloodtest, 'list', '--since', 'HEAD', '--json', '--e2e'], cwd=dir, env=ENV, stdout=subprocess.PIPE, text=True).stdout
    return {u['path'] for u in json.loads(said[said.index('{'):])['run']}


def replay(bloodtest):
    wrong = 0
    for record in sorted(glob.glob(os.path.join(HERE, 'breaks', '*.jsonl'))):
        name = os.path.basename(record)[:-len('.jsonl')]
        head, *breaks = [json.loads(line) for line in read(record).splitlines()]
        dir = checkout(name, head)
        start, missed, count = time.time(), 0, 0
        for b in breaks:
            path = os.path.join(dir, b['file'])
            was = read(path)
            end = b['at'] + len(b['old'])
            if was[b['at']:end] != b['old']:
                sys.exit(f"{record}: {b['file']} is not what it was")
            write(path, was[:b['at']] + b['new'] + was[end:])
            try:
                got = picked(bloodtest, dir)
            finally:
                write(path, was)
            count += len(got)
            lost = sorted(set(b['fails']) - got)
            if lost:
                missed += 1
                print(f"MISSED {name} {b['file']}:{b['line']} {b['old']!r} -> {b['new']!r}: {' '.join(lost)}")
        wrong += missed
        print(f"{name}: {len(breaks)} breaks, {sum(len(b['fails']) for b in breaks)} failures, {missed} with a miss; {count} picked, {head['picked']} when recorded; {time.time() - start:.1f} s", flush=True)
        if '--update' in sys.argv and not missed:
            head['picked'] = count
            write(record, '\n'.join(json.dumps(x, ensure_ascii=False) for x in [head, *breaks]) + '\n')
    sys.exit(1 if wrong else 0)


def run(dir, head, projects):
    """Whether a test fails, by the names of classes; None if it does not build. `build` of the record has
    what must be another way for that, as [file, old, new], such as a framework that is not there."""
    kept = [(os.path.join(dir, f), read(os.path.join(dir, f)), old, new) for f, old, new in head.get('build', [])]
    try:
        for path, was, old, new in kept:
            write(path, was.replace(old, new))
        return tested(dir, projects)
    finally:
        for path, was, _, _ in kept:
            write(path, was)


def tested(dir, projects):
    out = {}
    for project in projects:
        with tempfile.TemporaryDirectory() as t:
            subprocess.run(['dotnet', 'test', project, '-f', 'net10.0', '--logger', 'trx;LogFileName=a.trx', '--results-directory', t], cwd=dir, env=ENV, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if not os.path.exists(os.path.join(t, 'a.trx')):
                return None
            root = ET.parse(os.path.join(t, 'a.trx')).getroot()
        ns = {'t': 'http://microsoft.com/schemas/VisualStudio/TeamTest/2010'}
        names = {x.get('id'): x.find('t:TestMethod', ns).get('className') for x in root.findall('.//t:UnitTest', ns)}
        for x in root.findall('.//t:UnitTestResult', ns):
            name = re.split(r'[`+,(]', names[x.get('testId')])[0].split('.')[-1]
            out[name] = out.get(name, False) or x.get('outcome') == 'Failed'
    return out


EDITS = [(' == ', ' != '), (' != ', ' == '), (' < ', ' >= '), (' > ', ' <= '), (' && ', ' || '), (r' \|\| ', ' && '), (r' \+ ', ' - '), (r'\btrue\b', 'false'), (r'\bfalse\b', 'true'), (r'(?<![\w.#])\d{1,5}(?![\w.])', None), (r'"[^"\\\n{}%$]{2,40}"', None)]


def an_edit(text, rnd):
    sites = []
    for pattern, to in EDITS:
        for m in re.finditer(pattern, text):
            line = text[text.rfind('\n', 0, m.start()) + 1:m.start()]
            if '//' in line or re.match(r'\s*(\*|#|using |namespace|\[assembly)', line):
                continue
            new = to or (m[0][:-1] + 'Q"' if m[0][0] == '"' else str(int(m[0]) + 1))
            sites.append((m.start(), m[0], new))
    return rnd.choice(sites) if sites else None


def record(bloodtest, name, count, seed, projects):
    path = os.path.join(HERE, 'breaks', name + '.jsonl')
    head, *breaks = [json.loads(line) for line in read(path).splitlines()]
    dir = checkout(name, head)
    said = json.loads(subprocess.run([bloodtest, 'list', '--all', '--json'], cwd=dir, env=ENV, stdout=subprocess.PIPE, text=True).stdout)
    files = {}
    for u in said['run']:
        for c in re.findall(r'\b(?:class|record)\s+(\w+)', read(os.path.join(dir, u['path']))) if u['path'].endswith('.cs') else []:
            files.setdefault(c, []).append(u['path'])
    once, twice = run(dir, head, projects), run(dir, head, projects)
    if once is None or twice is None:
        sys.exit('it does not build as it is')
    sound = {c for c in once if not once[c] and not twice.get(c, True) and len(files.get(c, [])) == 1}
    code = [f for f in git(dir, 'ls-files', '*.cs').splitlines()]
    rnd = random.Random(seed)
    known = {(b['file'], b['at'], b['new']) for b in breaks}
    while count > 0:
        file = rnd.choice(code)
        full = os.path.join(dir, file)
        was = read(full)
        edit = an_edit(was, rnd)
        if not edit or (file, edit[0], edit[2]) in known:
            continue
        at, old, new = edit
        known.add((file, at, new))
        count -= 1
        write(full, was[:at] + new + was[at + len(old):])
        try:
            got = picked(bloodtest, dir)
            ran = run(dir, head, projects)
        finally:
            write(full, was)
        fails = sorted({files[c][0] for c in sound if ran and ran.get(c, True)})
        if not fails:
            continue
        breaks.append({'file': file, 'line': was.count('\n', 0, at) + 1, 'at': at, 'old': old, 'new': new, 'fails': fails})
        head['picked'] += len(got)
        write(path, '\n'.join(json.dumps(x, ensure_ascii=False) for x in [head, *breaks]) + '\n')
        print(f"{file}:{breaks[-1]['line']} {old} -> {new}: {len(fails)} fail, {len(got)} picked{'' if set(fails) <= got else ', MISSED ' + ' '.join(set(fails) - got)}", flush=True)


if len(sys.argv) > 2 and sys.argv[1] == 'replay':
    replay(os.path.abspath(sys.argv[2]))
elif len(sys.argv) > 6 and sys.argv[1] == 'record':
    record(os.path.abspath(sys.argv[2]), sys.argv[3], int(sys.argv[4]), int(sys.argv[5]), sys.argv[6:])
else:
    sys.exit(__doc__)
