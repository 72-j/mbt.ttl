#!/usr/bin/env python3
"""compare.sh 差分比较器 · 三律正形(2026-12-04 落仓)

对拍 rdflib 7.6.0 与本仓 corpus_probe,判桶六类 + 数值词面单列轴。
三律(rdflib_account.md 方法论 §2 设计律):
  ① 值面:nq/nt 走 moon 侧 canon 旗(canonical_document);全部两侧线最终
     过**同一渲染器**再比(词法壳/转义拼写差归零,只比词项值)。
  ② 集语义:两侧去重后比(rdflib Dataset=集;moon=语句袋——裸/显式同词面
     双语句并吞差是归一器伪差,非缺陷)。
  ③ 数值词面单列轴:仅词面异的数值行判 NUMERIC_LEXDIFF(词面保真=moon 单侧
     断言面;值等价=双侧断言面)。rdflib 序列化时重写数值词面(`+1`→`1`、
     `1.0e5`→`100000.0`)是其词项损毁弱点,不计 moon 缺陷。
选面律(ADR-TRIG-020):.n3 语料走 n3v2 专职引擎(族内档非 N3 完整引擎)。

用法:python3 diff_oracle.py <corpus_manifest.tsv> <out_rows.tsv>
  manifest 行 = <绝对路径>\t<方言 nq|nt|ttl|trig|n3|n3v2>
"""
import os
import re
import subprocess
import sys
from collections import Counter
from decimal import Decimal, InvalidOperation

MOONTTL = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MOON_RUN = ["moon", "run", "src/bench/corpus_probe", "--target", "native"]
SIZE_CAP = 300_000          # rdflib 大件过慢,跳过(记录)
BNODE_RE = re.compile(r"_:[^\s]+")
NUMERIC_DT = {
    "http://www.w3.org/2001/XMLSchema#integer",
    "http://www.w3.org/2001/XMLSchema#decimal",
    "http://www.w3.org/2001/XMLSchema#double",
}

# ---------- 值面统一渲染器(两侧共用;转义拼写差在此归零) ----------

ECHAR_OUT = {"\\": "\\\\", '"': '\\"', "\n": "\\n", "\r": "\\r"}


def enc_literal(lex: str) -> str:
    r"""词面 → 唯一 N-Quads 拼写:必转四件 + 其余控符 \u 形。"""
    out = []
    for ch in lex:
        if ch in ECHAR_OUT:
            out.append(ECHAR_OUT[ch])
        elif ord(ch) < 0x20 or ord(ch) == 0x7F:
            out.append("\\u%04X" % ord(ch))
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


LINE_RE = re.compile(
    r'^(<[^>]*>|_:\S+)\s+(<[^>]*>|_:\S+)\s+(.+?)'
    r'(\s+(<[^>]*>|_:\S+))?\s*\.$'
)
LIT_RE = re.compile(r'^"((?:[^"\\]|\\.)*)"(?:\^\^<([^>]*)>|@(\S+))?$')
ESC_RE = re.compile(r'\\(u[0-9A-Fa-f]{4}|U[0-9A-Fa-f]{8}|.)', re.S)
ESC_MAP = {"n": "\n", "r": "\r", "t": "\t", "b": "\b", "f": "\f",
           '"': '"', "'": "'", "\\": "\\"}
# IRIREF 内只许 \uXXXX/\UXXXXXXXX 转义(纯语法拼写差:同一 IRI 两种拼写,
# turtle-syntax-uri-02 实证——值面律①对 IRI 体同样成立)
IRI_ESC_RE = re.compile(r'\\(u[0-9A-Fa-f]{4}|U[0-9A-Fa-f]{8})')


def dec_iri(s: str) -> str:
    return IRI_ESC_RE.sub(lambda m: chr(int(m.group(1)[1:], 16)), s)


def dec_escape(s: str) -> str:
    def sub(m):
        e = m.group(1)
        if e[0] in "uU":
            return chr(int(e[1:], 16))
        return ESC_MAP.get(e, e)

    return ESC_RE.sub(sub, s)


def render_line(line: str):
    """N-Quads 线 → 值面元组 (s, p, lit_key, o_or_g_extra) / None=解析拒。

    lit_key:字面量渲染为 enc_literal(解码词面);IRI/bnode 原形(bnode 遮蔽)。
    """
    m = LINE_RE.match(line.strip())
    if not m:
        return None
    s, p, o = m.group(1), m.group(2), m.group(3)
    g = m.group(5)
    s = dec_iri(BNODE_RE.sub("_:B", s))
    p = dec_iri(BNODE_RE.sub("_:B", p))
    if g:
        g = dec_iri(BNODE_RE.sub("_:B", g))
    lm = LIT_RE.match(o)
    if lm:
        o_key = enc_literal(dec_escape(lm.group(1)))
        if lm.group(2):
            o_key += "^^<" + lm.group(2) + ">"
        elif lm.group(3):
            o_key += "@" + lm.group(3)
        else:
            # RDF 1.1 词项同一律:裸字面量 ≡ xsd:string 型(moon 保源形隐式,
            # rdflib 保显式——归一后比)
            o_key += "^^<http://www.w3.org/2001/XMLSchema#string>"
    else:
        o_key = dec_iri(BNODE_RE.sub("_:B", o))
    return (s, p, o_key) + ((g,) if g else ())


# ---------- 数值单列轴 ----------

def numeric_value(term_key: str):
    """字面量键 → (数值, 数据类型) 或 None(非数值行)。"""
    lm = LIT_RE.match(term_key)
    if not lm or not lm.group(2) or lm.group(2) not in NUMERIC_DT:
        return None
    try:
        lex = dec_escape(lm.group(1))
        return (Decimal(lex), lm.group(2))
    except (InvalidOperation, ValueError):
        return None


def numeric_frame(key):
    """(s,p,g?) 帧数值值+数据类型(型别也入帧:同值异型=异词项)。"""
    v = numeric_value(key[2])
    return None if v is None \
        else (key[0], key[1], key[3] if len(key) > 3 else None, v[0], v[1])


# ---------- 两侧采集 ----------

def moon_side(path: str, dialect: str):
    canon = ["canon"] if dialect in ("nq", "nt") else []
    try:
        r = subprocess.run(MOON_RUN + [path, dialect] + canon, cwd=MOONTTL,
                           capture_output=True, text=True, timeout=120)
    except subprocess.TimeoutExpired:
        return dict(errors=-1, timeout=True), [], []
    m = re.search(r"QUADS (\d+) ERRORS (\d+)", r.stderr)
    counts = dict(quads=int(m.group(1)), errors=int(m.group(2))) if m \
        else dict(quads=-1, errors=-1)
    keys = []
    # 只按 \n 切线:moon Serializer 裸 C0 出线合法(ADR-NQ-013 勘误),
    # splitlines() 会把裸 VT/FF 当行界撕碎物理行
    for line in r.stdout.split("\n"):
        if line.strip():
            k = render_line(line)
            if k is None:
                counts["errors"] = max(counts["errors"], 1)
                counts.setdefault("bad_out", []).append(line[:100])
            else:
                keys.append(k)
    return counts, keys, r.stderr.splitlines()[-3:]


def py_side(path: str, dialect: str):
    from rdflib import Dataset
    from rdflib.term import Literal, URIRef, BNode
    ds = Dataset()
    # 注册名=n3('notation3' 在 rdflib 7.6.0 无 Parser 插件——首审计实证)
    fmt = {"nq": "nquads", "nt": "nt", "ttl": "turtle",
           "trig": "trig", "n3": "n3", "n3v2": "n3"}[dialect]
    try:
        ds.parse(path, format=fmt)
    except Exception as e:
        return dict(quads=0, errors=1, err=str(e)[:140]), []
    keys = []
    DEFAULT = "urn:x-rdflib:default"
    for s, p, o, g in ds.quads((None, None, None, None)):
        def rterm(t):
            if isinstance(t, BNode):
                return "_:B"
            if isinstance(t, Literal):
                k = enc_literal(str(t))
                if t.datatype:
                    k += "^^<" + str(t.datatype) + ">"
                elif t.language:
                    k += "@" + t.language
                else:
                    k += "^^<http://www.w3.org/2001/XMLSchema#string>"
                return k
            return "<" + str(t) + ">"
        row = (rterm(s), rterm(p), rterm(o))
        if str(g) != DEFAULT:
            row = row + (rterm(g),)
        keys.append(row)
    return dict(quads=len(keys), errors=0), keys


# ---------- 判桶 ----------

def classify(mc, mkeys, pc, pkeys):
    m_ok, p_ok = mc["errors"] == 0, pc["errors"] == 0
    if mc.get("timeout"):
        return "MOON_TIMEOUT"
    if not m_ok and not p_ok:
        return "BOTH_REJECT"
    if not m_ok:
        return "ACCEPT_REJECT(moon-rejects)"
    if not p_ok:
        return "ACCEPT_REJECT(rdflib-rejects)"
    mset, pset = set(mkeys), set(pkeys)          # ② 集语义 dedup
    if mset == pset:
        return "MATCH"
    # ③ 数值单列轴:仅数值词面异 → 帧同+值等 = 词面差
    mnum = {f for f in map(numeric_frame, mset - pset) if f}
    pnum = {f for f in map(numeric_frame, pset - mset) if f}
    if len(mnum) == len(mset - pset) and len(pnum) == len(pset - mset) \
            and mnum == pnum:
        return "NUMERIC_LEXDIFF"
    return "SET_DIFF" if len(mset) == len(pset) else "COUNT_DIFF"


def main():
    manifest, out_path = sys.argv[1], sys.argv[2]
    buckets = Counter()
    rows = []
    for line in open(manifest, encoding="utf-8"):
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        path, dialect = line.split("\t")
        if not os.path.isfile(path):
            buckets["SKIP_MISSING"] += 1
            continue
        if os.path.getsize(path) > SIZE_CAP:
            buckets["SKIP_SIZE"] += 1
            continue
        mc, mkeys, _ = moon_side(path, dialect)
        pc, pkeys = py_side(path, dialect)
        verdict = classify(mc, mkeys, pc, pkeys)
        buckets[verdict] += 1
        rows.append((verdict, path, dialect,
                     len(set(mkeys)), len(set(pkeys)), mc["errors"], pc["errors"]))
    with open(out_path, "w", encoding="utf-8") as fh:
        for r in rows:
            fh.write("\t".join(str(x) for x in r) + "\n")
    for k, v in buckets.most_common():
        print("%5d  %s" % (v, k))
    print("rows ->", out_path)


if __name__ == "__main__":
    main()
