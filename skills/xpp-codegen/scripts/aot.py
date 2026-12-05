"""Look up D365 F&O objects in PackagesLocalDirectory without scanning every file.

Usage:
  python -I aot.py models                      custom models on this machine (layer >= 8): package, model, layer, display name
  python -I aot.py find    <Name> [AxType]     file path(s) of an object, e.g. find SubledgerJournalTransferCommand AxClass
  python -I aot.py methods <Name>              every method and delegate of each object with that name, with its access modifier
  python -I aot.py lines   <Name> <text>       lines of each object with that name that contain <text> (regex), with line numbers
  python -I aot.py label   <text>              en-US labels whose text contains <text>: label ID and text

Root: env AOT_ROOT, else ~/.claude/references/models/PackagesLocalDirectory if it exists, else K:/AosService/PackagesLocalDirectory.
"""
import os, re, sys

SKIP = ('bin', 'Descriptor', 'XppMetadata', 'Resources')


def root():
    r = os.environ.get('AOT_ROOT')
    if r:
        return r
    ref = os.path.expanduser('~/.claude/references/models/PackagesLocalDirectory')
    return ref if os.path.isdir(ref) else 'K:/AosService/PackagesLocalDirectory'


def model_dirs():
    for pkg in os.scandir(root()):
        if not pkg.is_dir() or pkg.name.startswith(('$', '.')):
            continue
        try:
            for m in os.scandir(pkg.path):
                if m.is_dir() and m.name not in SKIP:
                    yield m.path
        except OSError:
            pass


def read(p):
    return open(p, encoding='utf-8', errors='replace').read()


def models():
    for pkg in os.scandir(root()):
        d = os.path.join(pkg.path, 'Descriptor')
        if not os.path.isdir(d):
            continue
        for f in os.scandir(d):
            if not f.name.endswith('.xml'):
                continue
            x = read(f.path)
            layer = int((re.search(r'<Layer>(\d+)', x) or [0, 0])[1])
            if layer >= 8:
                name = (re.search(r'<Name>([^<]*)', x) or [0, f.name[:-4]])[1]
                disp = (re.search(r'<DisplayName>([^<]*)', x) or [0, ''])[1]
                print(f'{pkg.name}\t{name}\t{layer}\t{disp}')


def find(name, axtype=None):
    hits = []
    for m in model_dirs():
        try:
            types = [axtype] if axtype else [t.name for t in os.scandir(m) if t.is_dir() and t.name.startswith('Ax')]
        except OSError:
            continue
        for t in types:
            p = os.path.join(m, t, name + '.xml')
            if os.path.isfile(p):
                hits.append(p)
    return hits


SIG = re.compile(r'^\s*(?:\[[^\]]*\]\s*)*((?:public|protected|private|internal|static|final|abstract|delegate|client|server|display|edit)\b[^\n{;]*\([^)]*\))', re.M)


def methods(path):
    for block in re.findall(r'<Source><!\[CDATA\[(.*?)\]\]></Source>', read(path), re.S):
        m = SIG.search(block)
        if m:
            print(' '.join(m.group(1).split()))


def lines(path, rx):
    r = re.compile(rx, re.I)
    for i, line in enumerate(open(path, encoding='utf-8', errors='replace'), 1):
        if r.search(line) and not line.strip().startswith('///'):
            print(f'{i}: {line.rstrip()}')


def label(text):
    r = re.compile(re.escape(text), re.I)
    for m in model_dirs():
        d = os.path.join(m, 'AxLabelFile', 'LabelResources', 'en-US')
        if not os.path.isdir(d):
            continue
        for f in os.scandir(d):
            fid = f.name.split('.')[0]
            for line in open(f.path, encoding='utf-8-sig', errors='replace'):
                if '=' in line and not line.startswith(' ;'):
                    k, v = line.rstrip('\n').split('=', 1)
                    if r.search(v):
                        print(f'{k if k.startswith("@") else f"@{fid}:{k}"}\t{v}')


def main(a):
    if not a:
        sys.exit(__doc__)
    cmd = a[0]
    if cmd == 'models':
        return models()
    if len(a) < 2:
        sys.exit(__doc__)
    if cmd == 'label':
        return label(a[1])
    hits = find(a[1], a[2] if cmd == 'find' and len(a) > 2 else None)
    if not hits:
        sys.exit(f'{a[1]}: not found under {root()}')
    if cmd == 'find':
        print('\n'.join(hits))
    elif cmd in ('methods', 'lines') and (cmd == 'methods' or len(a) > 2):
        for h in hits:
            print(f'# {h}')
            methods(h) if cmd == 'methods' else lines(h, a[2])
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main(sys.argv[1:])
