#!/usr/bin/env bash
# compare.sh · rdflib 差分对拍入口(2026-12-04 落仓,拍全役余件)
#
# 语料 = rdflib 真世界件 + 本仓 W3C 套件正例抽样 40(seed=42 确定性);
# 判桶与三律见 diff_oracle.py 头注。冻结读数 = diff_snapshot.tsv(同目录)。
#
# 用法:./compare.sh [rdflib_checkout_root]        # 缺省 /tmp/audit/corpus/rdflib-main
# 依赖:python3 + rdflib 7.6.0;moon 工具链(跑 corpus_probe native)
set -euo pipefail
cd "$(dirname "$0")/../.."                      # 仓根(corpus_probe cwd 约定)

RDFLIB_ROOT="${1:-/tmp/audit/corpus/rdflib-main}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
MANIFEST="$WORK/manifest.tsv"

python3 - "$RDFLIB_ROOT" "$MANIFEST" <<'PY'
import os, random, sys
root, out = sys.argv[1], sys.argv[2]
random.seed(42)                                 # 与 2026-12-03 首审计同籽
ext_map = {'.ttl': 'ttl', '.n3': 'n3v2', '.trig': 'trig', '.nq': 'nq', '.nt': 'nt'}
# 选面律(ADR-TRIG-020):.n3 语料走 n3v2 专职引擎(首审计误走族内档,
# timbl-card.n3 假红——复读定谳后正形)
files = []
for d in ['', 'broken_parse_test', 'contrived', 'longturtle',
          'nquads.rdflib', 'roundtrip', 'owl', 'variants']:
    dd = os.path.join(root, 'test/data', d) if d else os.path.join(root, 'test/data')
    if not os.path.isdir(dd):
        continue
    for f in sorted(os.listdir(dd)):
        ext = os.path.splitext(f)[1]
        if ext in ext_map:
            files.append((os.path.join(dd, f), ext_map[ext]))
suite = []
for sd, dialect in [('.rdf-tests/nquads/rdf-n-quads', 'nq'),
                    ('.rdf-tests/nquads/rdf-n-triples', 'nt'),
                    ('.rdf-tests/trig/rdf-turtle', 'ttl'),
                    ('.rdf-tests/trig/rdf-trig', 'trig')]:
    top = os.path.join(os.getcwd(), sd)
    for dirpath, _, names in os.walk(top):
        for f in sorted(names):
            if 'neg' in f:
                continue
            ext = os.path.splitext(f)[1]
            if ext in ext_map:
                suite.append((os.path.join(dirpath, f), ext_map[ext]))
suite.sort()                    # 总体按路径排序:os.walk 目录序漏 OS 态,不排则
                                # seed=42 抽样随会话漂(2026-12-04 复跑实证:抽样
                                # 换血 40 件中 ~30,冻结读数无从对拍)
files += random.sample(suite, min(40, len(suite)))
with open(out, 'w', encoding='utf-8') as fh:
    for p, d in files:
        fh.write(f"{p}\t{d}\n")
print(f"manifest: rdflib 真世界 {len(files) - min(40, len(suite))} + W3C 抽样 {min(40, len(suite))}")
PY

python3 src/bench/diff_oracle.py "$MANIFEST" src/bench/diff_snapshot.tsv
echo "非 MATCH 明细:"
awk -F'\t' '$1 != "MATCH"' src/bench/diff_snapshot.tsv | cut -f1,3,4,5,7 | sed 's/^/  /'
