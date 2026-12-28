# Changelog

本文件面向**使用者**，记录每版对外可见的变化（API / 性能 / 语义修正 / 工程）。
内部战役账（役录、复核面、勘误沿革）见 `todo.md` / `review.md`，不在此重复。

数字单一来源纪律：性能数字一律引用 `perf-review.txt`（面四），本文件只转述、不另立。

## 0.6.0（未发布——发版候令；代码已入库）

本版 = **门面立包 + 引用三元组壳两连修 + 跨包同名统一**（moonttl-vs-abc2midi 评审动刀 ①②，
2026-12-28）。

### 破坏性变更（API 重命名——消费方升钉同步改）

- gen_trig `SerializeFormat` → **`TrigFormat`**：与 gen_nquads 的同名枚举异义撞名
  （`{Turtle, TriG}` vs `{Triple, Quad}`），消费方限定名消歧。
- `LexerSource` → **`TrigLexerSource`** / **`N3LexerSource`**（gen_trig / gen_n3v2 各自）：
  与 gen_nquads 包内 trait 撞名。
- gen_trig / gen_n3v2 的 `ErrOut` 镜像 trait + impl **删除**：单源 gen_nquads
  （`@nquads.ErrOut`；`ParseError` 的 impl 经 `pub impl` + `pub extend` 跨包可见）。
- gen_trig `GraphPolicy` 改 **gen_nquads 单源再导出**：`@trig.GraphPolicy` 旧名仍可用
  （`pub using` 再导出，类型同一）。

### 新 API

- **根包门面 `thy1016/moonttl`**：结构化词项 `Term` / `Triple` / `Quad` / `Literal`
  （自有字符串；前缀已展开 / 转义已解码 / 数值布尔已展 typed / 匿名节点合成标签）
  + `parse_turtle` / `parse_trig` / `parse_ntriples` / `parse_nquads` / `parse_n3`
  （抛**首个**错，1 基行列；`base` 兜底相对 IRI）+ `check`（全部诊断按偏移排序，
  编辑器 / CI `--check` 场景）+ `format`（五语法；缺省展开形，`pretty` 人读形；
  非法词项拒收不静默降级）+ 错误面 `MoonttlError::{Parse(message, line, column, offset), Term}`。
  细粒度控制（宽松档 / 方言档位 / span 级零拷贝）仍走各 `gen_*` 包。

### 语义修正

- **引用三元组壳字面量后缀（严格档误拒）**：`<<( :a :b "o"@en )>>` 的 `@lang` /
  `^^dt` 后缀被共享拆项器当成第 4 项 ⇒ 严格档组装层误报
  "Triple term must have exactly 3 terms"（套件 runner 走宽松档故未现形）；后缀现并入本项。
- **壳内前缀名数据类型坏壳**：`<<( :a :b "o"^^ex:T )>>` 的 `^^` 扫描一律吞到 `>`
  ⇒ 物化产物 `"o"^^:T  )>>`（壳尾 ` )>` 并进字面量）且数据类型永不展开；现按
  IRI / PrefName 分形扫描，数据类型随 `@prefix` 展开（gen_trig / gen_n3v2 镜像同刀）。
- **短串禁裸换行**：`"a␊b"` 按 STRING_LITERAL_QUOTE / SINGLE_QUOTE 字符域拒
  （多行只能走三引号长串），定位到违例字节本身。
- **未闭合字面量的组装层定位**：文件恰止于句点的未闭合字面量（句点被词法吞进
  字面量、又被引擎尾标点剥离回合成 Dot）此前只由物化层揭出且 `ValidationErr` 无位置；
  现由跨包原语 `@nquads.check_literal_shell` 在组装层揭出（带文档绝对 span），三方言
  组装层与物化层双面接入。

### 工程

- 覆盖率 12307/13659 = **901‰**（900 同笔推高）；house 罐族 +7（壳拆项单元 3 +
  壳后缀 4）+ 门面黑盒 17；`gen_guard` 分叉名单 9 → 8（`ErrOut` 撤回分叉）。
- **文件命名统一（abc2midi 同形对照，纯内部重命名零 API 漂移）**：物化/序列化层件
  去方言缀（`materialize_trig`/`materialize_n3`/`materialize_quad` → 各包 `materialize`；
  `serialize_trig`/`serialize_n3`/`serialize_nquads` → 各包 `serialize`；
  `serialize_turtle_pretty` → `serialize_pretty`），`gen_shared` 冗余 `common` 缀五件退
  （`parse`/`lexer`/`materialize`/`types`）；死根 `moon.pkg` 删（`source="src"` 下不入构建图）。
- **注释缩减（abc2midi 口径）**：手写件战役沿革/日期/役次注出代码（86 件 −582 行）；
  `///` API doc、判据注、spec 口径引用保留。

## 0.5.0（2026-12-22）

### 新 API

- **Turtle 人读形序列化器 `TurtlePrettySerializer`**（gen_trig;ONT-1,役七十五,
  moonowl 域递单）：前缀缩写 + 主语分组 + 谓词行（`;` 尾随 / 末行 `.`）+
  bnode 内联（`[ … ]`，恰一次宾位 / 无环 / 深 ≤ 8）+ 集合糖 `( … )` +
  `rdf:type` → `a`。与既有 `TrigSerializer`（展开形 = 规范交换形）并列的
  **表现形**：两角不同、一门钉死（`rows_isomorphic` 往返同构）。旋钮：
  `format`（Turtle/TriG）、`graph_policy`（Strict/Drop 同现役）、`prefixes`
  （调用方供表，零自动补）、`order`（`Sorted` = T1 规范形 / `Input` =
  首现序）、`inline_bnodes` / `collections` / `type_as_a` /
  `literal_per_line`（列表含字面量 ⇒ 一物一行）、`emit_prefixes`
  （All/Used/None）、`verify`（产出过自家 parser + 同构自检）。
  版式契约（块间空行、4 空格缩进、全 IRI 码点序、保守 local 校验不过即退
  全 IRI、字面量 verbatim 不回缩数字/布尔糖）由金罐 J1–J6 逐字节钉死，
  **改版 = 次版本 + 迁移说明**。安全条款三条（J7 语料 674 件往返勘定）：
  ① `rdf:type` 的 `a` 写法限**顶层非 bnode 宾位**（括号体内恒前缀/全
  IRI 形）；② 集合糖限**块内末谓词位**（后随 `;` 续谓词的集合/内联宾位
  一律降级标签块）；③ bnode 分析按**文档级**作用域（TriG 同标签跨图 =
  同一节点）。W3C 语料往返：rdf-turtle 204 过 + 113 跳（parser 拒收件）
  + 0 败 / 317 闭合计数；rdf-trig 225 + 132 + 0 / 357。确定性金罐：
  输入乱序 50 轮同字节 + render∘parse∘render 不动点；变异检验三刀
  （排序比较子 / local 校验 / 环检测各一，罐各必红）。

## 0.4.1（2026-12-04）

本版 = rdf12 三元组词项两连修（拍a + reifier 收口），均为对拍战役咬出的真向量。

### 语义修正

- **三元组词项内嵌字面量合法化域外收口**（拍a，ADR-NQ 域外收口注）：rdf12
  `<<( )>>` 内嵌字面量在主/宾复合位此前越域直进 N-Quads 线（`'` 单壳字面量、
  `"` 壳内 `'` 转义对两个活向量）；现序列化器逐内嵌词项过触发律，任一越域
  最小重编码（`<<( ` 归一形），全合法整段字节保真直通；canonical 面 `'` 壳
  可用性缺口一并收口。
- **reifier 物化侧无声丢收口**（ADR-TRIG-021）：`<<( s p o ~ r )>>` 括号壳
  +reifier 形此前穿解析层、物化侧无声丢 reifier（宾位真向量）；按官方 RDF 1.2
  Turtle 文法 [32]（tripleTerm 无 reifier 位，`~` 只属裸壳 reifiedTriple 与
  语句级 annotation）改为**解析拒**——拒形不丢单词。裸壳 reifier 官律
  （rt-05/06/07：词项值取 R + `rdf:reifies` 行）与语句级注解不变。

### 工程

- `bench/compare.sh` 差分对拍入口落仓补强：抽样总体按路径排序（跨会话确定性）、
  值面渲染器 IRI 体 `\uXXXX` 转义解码；90 件重冻读数 SET/COUNT 双清零、
  moon 真缺陷 = 0（详见 `bench/rdflib_account.md`）。

## 0.4.0（2026-12-04）

本版自 0.3.0 起主线 = 差分测试战役修役（对拍 rdflib/W3C 套件的真缺陷收口）+ 维护期工程面。

### 语义修正

- **序列化字面量合法化通道**（ADR-NQ-013）：跨方言管线（Turtle/TriG/N3 物化 →
  N-Quads 序列化）此前把 Turtle 词法壳（`'''`/`"""` 长壳、`\'` 转义对、裸换行）
  原样直进 N-Quads 线，产出文法非法输出；现序列化器对越域 span 最小重编码
  （壳统一 `"`、raw `"`→`\"`、裸 LF/CR→转义、`\'`→`'`），合法 N-Quads span
  零重编字节保真。差分对 rdflib 五罐全 MATCH。
- **文档头 BOM 容忍**（ADR-NQ-014）：三格式引擎（N-Quads/Turtle 族/N3）接受
  UTF-8 BOM（`EF BB BF`）文档头——位置 0 律（仅文档头；中部 U+FEFF 照旧走
  原文法路径）。规范三面文法无 BOM 产生式=沉默，容忍属宽 intake（生态事实：
  rdflib 收 BOM 头回归罐）。house 九罐补套件正例（W3C 官方套件无 BOM 罐）。

### 新增

- `bench/corpus_probe`：任意方言文件（nq/nt/ttl/trig/n3/n3v2）→ N-Quads 线 CLI
  探针（语料差分役工具，五方言+套件对齐管线）。

- **CI 维护期减负（评审档 2）**：GitHub Actions 收缩为维护期正形——static 四件
  （check --deny-warn / fmt --warn / .mbti 漂移 / CI-6 净检出）+ ubuntu 单腿
  wasm+native 双档（撤 macos/windows 矩阵）；撤活跃期独有八步（coverage/可达
  覆盖/TODO(P0) 三棘轮 + suite/coverage/perf 三复核面 + 文档门 + 锚点漂移门
  ——牙口保留在套件自身断言与本地收口笔，基线/复核表文件留史不再被 CI 消费）；
  新增 `schedule` 周检 cron（周一 02:30 UTC）= 环境漂移周哨（known_good
  warning 定期开火，防六周红复发）。每跑 -3 jobs、时长约 -60%。
- **依赖升钉**：`moonbitlang/async` 0.20.3 → 0.22.4——旧冻结件源码在新工具链
  （moonc 20261117）下被拒（`_get_internal_buffer`/`_direct_read` 私有方法直调
  触 [4015]，`--deny-warn` 全仓 check 红）；升钉后全仓 554/554 + 套件桶全绿，
  库面 API 零变化（async 仅 executable 包 fs 面消费）。
- **工具链已知良好跟升**：moon 0.1.20261117 / moonc v0.10.21 / moonrun
  0.1.20261117（README + CI workflow known_good 同笔；fmt 尾逗号正典波
  `literal.mbt` 6 行随笔归位）。
- **包清单格式迁移**：8 个包（cmd / examples×3 / bench / gen_guard / quicktest×2）的
  `supported_targets` 由弃用的数组形迁为表达式形（`"+native+wasm"`）——行为零变化
  （wasm 构建图任务数逐包等价验证）；旧形在现役工具链触发 deprecated 告警，消费方
  `--deny-warn` 构建随本版转净。
- **README 刷新**（工具链兼容性评审役）：记录验证时工具链版本（moon 0.1.20261104 /
  moonc v0.10.20 / moonrun 0.1.20261104）；安装节依赖示例由弃用的 `moon.mod.json`
  JSON 形改为 `moon.mod` TOML 形；测试读数基线刷新为当前实测（全模块 554/554 缺省档、
  569/569 native；分包 183/111/125）；新增「平台与目标支持」小节（库本体双后端全支持 /
  读文件执行件 js·wasm-gc 独排的因由 / CI 持续验证面）。

## 0.3.0（2026-09-28）

本版跨度 2026-08-21 → 09-28（自 0.2.2 起 261 笔），主线 = 三方言引擎/物化全面重建 +
性能三役（P4 词法 / P2 扫描器直产 / P3 产物模型）。

### 破坏性变更

- **`Iri.authority` 由 `StringView` 改为 `StringView?`**（IRI 解析/解析器面）：语义自此精确区分——**`None` = 无 authority**、**`Some("")` = authority 出现但为空**（如 `file:///a`）；`""` 不再兼作"无"。同笔：`Iri::Iri` 构造器参数同步、`resolve` 的 §5.2.2 三情形按新类型收紧（query 继承只属"空 path 且无 authority"支）。

- **`QuadEmit` 平化**（产物模型 P3）：`Subject` / `Object` / `GraphName` 三个带载荷
  枚举除名，改为 **`TermKind`（8 常量臂：Iri/BNode/PrefName/TripleTerm/Variable/
  Literal/Formula/DefaultGraph）+ 逐位 `s_kind`/`s_view`、`o_kind`/`o_view`、
  `g_kind`/`g_view` 直挂**。每 quad 分配从 5 箱（具名图）降到 1 箱。
  - **图位封闭门**：图名位只接受 `Iri` / `BNode` / `DefaultGraph`；其余 kind
    （如 Literal 塞图名位）一律 `Err`，任何格式/策略（含 Turtle Drop）不豁免。
- **扫描器直产事件**（P2 刀 a）：`Lexermoon::next` 直接产出 `NQuadsEvent?`
  （`Token` 类型仅存 C-FFI 词法器面）；跨包 span 供给走 `last_unknown_span` 单槽。
- 物化/序列化 API 随 `QuadEmit` 形态联动更新（三方言 `materialize_*` /
  `serialize_*` 签名不变，构造/匹配面按 kind 重排）。

### 语义修正

- **语言标签（BCP-47 / RFC 5646）解析：放宽一处、收紧四处**（**口径变更**，非 bug fix）：
  - **放宽**：**4 字母主语言由拒改收**（如 `IWXS`/`abcd`）——依据 **RFC 5646 §2.2.1**；旧口径来自 fuzzer 标注，已重评估退役。
  - **收紧**：补齐变体**上界 8** · 私有使用子标签 **1..8** · 私有使用前缀**须带子标签** · **singleton 唯一性**（大小写不敏感）。
  - **影响面**：`langtag` 解析/校验面（`parse` 与 `parse_and_normalize` 共享 `parse_tag`）；对既有**合法**标签零影响（全量回归）。

### 新增 API

- **`ValidateMode`（`src/gen_nquads`）**：校验档位枚举 **`Light | Deep`**，**默认 `Deep`**——RDF 1.2 深验不因性能让步；
  `Light` = **关两把开关**（组装层轻验 + 物化层四门深验）；逐方言的 `lenient` 同名不同义见 `src/gen_nquads/const.md` §X 第 1 条（nquads 侧 `lenient=true` 即轻验档；n3v2/trig 侧 `lenient` 只跳轻验）——`lenient` 自此只作**内部形参**。
  本版为**新件可用**（枚举 + `is_light` 映射）；入口参数与按档不可达声明按步序落地（口径见 `src/gen_nquads/const.md` §X）。

### 性能

（口径 = `--target native --release` · 10k 语料；复现条件与沿革见 `perf-review.txt`）

- **物化段稳态 −23%**（同探针交错 A/B：293–368 → 214–300 µs）。
- **词法电池 10k 累计 −31%**（1723 → 1114 µs；字节类表驱动 + 热循环局部化 +
  扫描器直产，事件分母新带）。
- 端到端 bench 千行 0.000614 → **0.000565 ms/三元**；对外对端口径仍为
  **≈3.3× 量级参照**（vs Oxigraph 公开读数，非同口径对拍，见 README「性能实测」节）。

### 语义 / 修正

- **N-Quads 环级恢复道入声明面**：`[type_mapping.recovery_close]`（Dot/EOF → All）
  与引擎恢复行为同源落盘，生成器可复现。
- **语言标签 span 语义**：span 恰覆盖子标签；4 位语言拒绝；`X-` 前缀大小写不敏感。
- **PrefName / bnode 冒号混淆修正**：`_:x` 含冒号，形判定先排除 `_:` 再嗅探 PrefName。
- **`@keywords` 表源化**：受理层/声明列表区层/词位全部入表，生成器同源再生。
- **RDF 1.2 注解与 Triple Term**：注解 fresh 语义 + Tail 双生态；TT 黑盒单槽组装。

### 工程 / CI

- CI 双档（wasm + native）× 三 OS；覆盖率棘轮 + 可达命令名分母棘轮；
  perf / coverage / suite 三张复核表逐字节复现门；净检出（crlf）元门。
- 测试规模：**507/507**（默认档）· **521/521**（native 档）。
- W3C 套件：N-Quads 89/89 · TriG 357/357 · Turtle 316/316 · N3Tests
  neg 23ok/0miss + pos+eval 205 clean · rdf12 全绿（四套件逐字钉）。

## 0.2.2（2026-08-21）

基线版。三方言（N-Quads/N-Triples、TriG/Turtle、N3）解析 + 序列化 + 物化；
RDF 1.2 语法开关；双词法器 parity；表/TOML 驱动生成器与黄金对拍门。
