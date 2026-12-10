"""Cek sintaks Swift sederhana (tree-sitter) — bukan pengganti compiler."""
import sys, glob
import tree_sitter_swift as ts, tree_sitter as T
lang = T.Language(ts.language())
parser = T.Parser(lang)
bad = 0
for f in sys.argv[1:] or glob.glob('**/*.swift', recursive=True):
    if '/.build/' in f or 'node_modules' in f: continue
    src = open(f, 'rb').read()
    tree = parser.parse(src)
    errs = []
    def walk(n):
        if n.type == 'ERROR' or n.is_missing:
            errs.append(n)
        for c in n.children: walk(c)
    walk(tree.root_node)
    for e in errs[:5]:
        line = e.start_point[0]
        print(f"{f}:{line+1}: {'MISSING '+e.type if e.is_missing else 'ERROR'} :: {src.splitlines()[line].decode()[:120].strip()}")
    bad += len(errs)
print('total issues:', bad)
