# 差分对拍 · rdflib 7.6.0 弱点账

语料先行役（2026-12-03）差分审计定谳：判桶修正与对拍方法论。moon 侧 = `corpus_probe`
（本目录）；rdflib 侧 = `Dataset.parse` + `serialize(format='nquads')`。仲裁 = W3C 规范文，
**非 rdflib 多数**——本账记录 oracle 自身弱点，红桶逐族归因后方知哪些是 moon 缺陷。

## 一、序列化器（nquads 输出面）

1. **公式项发明语法 = 真违例**：notation3 公式序列化成 `{_:Formula6}` 壳、`_:_:` 双下划线
   内部标签、四词一行（`example-lots_of_graphs` 尾三行实证）——N-Quads 文法不存在这些形。
   moon 侧序列化器原则性拒（TermKind 门），是对向。
2. **裸 C0 控符出线 = 非规范形，非违例（2026-12-04 勘误）**：literal 值内 NUL / VT / SO /
   DEL（`LITERAL1_ascii_boundaries`）、退格 / 换页（`special_chars`）照写不转义——W3C
   正例 literal_ascii_boundaries.nt **裸控符在册**（STRING_LITERAL_QUOTE 字符类仅拒 `"`、
   `\`、LF、CR 裸形），文法合法，仅失 canonical 面（规范形须转义）。moon 直通同律，
   合法化通道不触发（ADR-NQ-013 触发律不含 C0）。
3. **非规范空格 = 非规范形，非违例**：行尾双空格 + `.`——WS* 容忍，文法合法，仅非规范形。

## 二、解析器过收（W3C Approved 负例照收）

五件 W3C Approved 负例（`rdft:TestTurtleNegativeSyntax` ×4 / `TestTrigNegativeSyntax` ×1，
manifest 在册）rdflib 全收、moon 全拒（moon 对）：turtle-syntax-bad-struct-07（bnode 作谓语）/
struct-14 / LITERAL2_with_langtag_and_datatype / bad-numeric-escape-03 /
trig-syntax-bad-struct-14。

## 三、数值词面重写 = 词项损毁

词面是词项身份（RDF 1.1 term equality = lexical + datatype 双等）。rdflib 序列化时重写：
`+1`→`"1"`、`1.0e5`→`"100000.0"`、`1e+6`→`"1000000.0"`、`123^^double`→`"123.0"`
（n3-writer-test-27 罐全族）。后果：① round-trip 词面损毁；② **异词面异词项塌同**——
`"1"` 与 `"+1"` 两词项被并吞为一。moon 保 `+1.0` / `1e6` / `+1` 原词面（对）。

另：Dataset = 集合语义，裸 / 显式同词面双语句并吞一（moon = 语句袋保双，22 vs 15 同罐）。
**对拍归一器必须 dedup**——此族 COUNT_DIFF 全为归一器伪差，非缺陷。

## 四、N3 面 = 窄域

rdflib notation3 拒 `'…'` / `'''…'''`（rdf-test-08 / n3-writer-test-02）——cwm 旧立场；
本仓套件索引已蓄意翻案 pos（parser_index.tsv:176）。moon gen_n3v2 收 = 对向
（域界裁定见 gen_trig/adr.md ADR-TRIG-020）。

## 五、灰区（双可辩，不计谁对）

1. `@base <example:>` 非层叠 scheme：rdflib 拒（"no slash after colon"），moon lenient 收
   （schema_only_base.ttl/.n3）。
2. 相对 @base 基解析异（既有账，承前役）。

## 方法论沉淀

1. **判桶修正**：本账各族（裸控符 / 公式壳 / 数值重写 / 集语义并吞 / W3C 负例过收）在原审计
   桶里 SET_DIFF / COUNT_DIFF / ACCEPT_REJECT 混布——**对拍红 ≠ moon 错**。逐族归因后，
   90 件语料终读数：moon 真缺陷 = 线形越狱族（ADR-NQ-013，**2026-12-04 已修**——合法化通道
   落地，族内五罐差分对 rdflib 全 MATCH）+ BOM 缺（ADR-NQ-014，**2026-12-04 已修**——位置 0
   律三引擎同咽喉，issue156.n3 CODE 0）；其余 = rdflib
   弱点或灰区。
2. **compare.sh 设计律**（挂账）：moon 侧走值面（canonical_document）+ 集语义 dedup +
   数值词面单列轴（词面保真断言 moon 单侧；值等价断言双侧）。
