# MoonTTL

MoonTTL 是一个使用 MoonBit 语言编写的高性能 RDF 解析与序列化库。本项目参考自 Rust 生态中的优秀库 Oxttl，旨在为 MoonBit 生态提供一套标准化、轻量级的语义网数据处理引擎。

## 特性

  - **门面一站入口**（根包 `thy1016/moonttl`，0.6.0 起）：结构化词项 `Term` / `Triple` / `Quad` /
    `Literal` + `parse_turtle` / `parse_trig` / `parse_ntriples` / `parse_nquads` / `parse_n3`
    / `check`（全部诊断按偏移排序）/ `format`（五语法，展开形 + 人读形）——「拿到 RDF 数据就去做
    别的事」的默认入口（见下方「快速上手」）。
  - **多格式支持**：完整支持 Turtle, TriG, N-Triples, N-Quads 和 N3 格式的解析与序列化——
    现役三方言：**N-Quads/N-Triples**（`gen_nquads`）、**TriG/Turtle**（`gen_trig`，Turtle 由运行时方言开关裁决）、
    **N3**（`gen_n3v2`，含公式/规则/操作符谓词/集合/属性列表）。
  - **RDF 1.2 兼容**：全面支持最新的 RDF 1.2 国际标准规范；每方言带语法版本开关
    （`rdf12`：转义标量口径 + 方向性语言标签 `--ltr/--rtl`；1.1 侧显式关闭）。
    开关住在**物化层**（`Materializer::new`，缺省 `true` = RDF 1.2 语义）——
    持 1.1 严格契约（成对代理转义 `\uD83D\uDE00` 形）的文档**必须显式传
    `rdf12 = false`** 才被放行。文本中的 `VERSION 1.2` 指令由引擎记录、
    **不改变语义口径**——开关只由调用方显式设定。
  - **高性能**：基于状态机的词法分析器设计，双词法器（MoonBit `Lexermoon` / C FFI `Lexerc`）同字母表、
    逐 token parity 钉死；提供分层基准（词法 / 转换 / 状态机 / 完整引擎）。
  - **生成器纪律**：三方言均由**表/TOML 数据**驱动生成（生成契约 = Trait / 枚举 / Context；
    Actions / EffectHandler / Supervisor 三面接线），生成物 `*.mbt` 禁手编、有黄金对拍门。
  - **轻量级**：专注于核心解析功能，保持依赖最小化。

## 安装

确保你的环境中已经安装了 MoonBit 工具链。本仓验证时的工具链版本：

- moon `0.1.20261117` / moonc `v0.10.21+06da1ed44` / moonrun `0.1.20261117`
- 安装与更新：<https://www.moonbitlang.com/download/>

在你的 `moon.mod` 中添加依赖（TOML 形）：

```toml
name = "your_username/your_project"
version = "0.1.0"

import {
  "thy1016/moonttl@0.6.0",
}
```

### 平台与目标支持

- **库本体**（门面根包 `thy1016/moonttl` 与 `gen_nquads` / `gen_trig` / `gen_n3v2`）：native 与 wasm 双后端全支持，纯 MoonBit 零 FFI。
- **读文件的可执行件**（`src/cmd` / `src/examples` / `src/bench` / quicktest 数据面）：依赖 `moonbitlang/async/fs`，而 js / wasm-gc 后端无文件 API——这些包声明 `supported_targets: "+native+wasm"`（js / wasm-gc 独排）。
- CI（GitHub Actions `.github/workflows/test.yaml`）持续执行：static 门（`check --deny-warn` / `fmt` / `.mbti` 漂移 / 覆盖率棘轮 / 复核面）+ 三 OS 矩阵（Linux / macOS / Windows）× 双 target（wasm / native）全量测试。

## 快速上手：门面（根包 `thy1016/moonttl`）

「拿到 RDF 数据就去做别的事」用根包门面：**结构化词项 + 五语法一站式入口**，错误带 1 基行列。
词法 / 语法 / 验证 / 序列化全部复用各 `gen_*` 包——门面只做「内部零拷贝管线 → 自有字符串数据模型」
的装配与错误定位翻译，不新造任何方言语义；细粒度控制（宽松档 / 方言档位 / span 级零拷贝）仍走各 `gen_*` 包。

数据模型（自有字符串，不借用输入缓冲）：

- `Term`：`Iri(String)` / `BlankNode(String)` / `Literal(Literal)` / `TripleTerm(Triple)` / `Variable(String)`
- `Triple { subject, predicate, object }`；`Quad { subject, predicate, object, graph : Term? }`（`None` = 默认图）
- `Literal { value, datatype, language : String?, direction : BaseDirection? }`（`datatype` 恒在位，
  简单字面量 = `xsd:string`；构造器 `Literal::new` / `::typed` / `::lang`）
- `Syntax`：`Turtle` / `TriG` / `NTriples` / `NQuads` / `N3`；错误面 `MoonttlError::{Parse(message, line, column, offset), Term(message)}`

```moonbit
// 解析：五语法各一入口（Turtle / TriG / N3 可传 base 兜底相对 IRI）
let quads = @moonttl.parse_turtle("@prefix ex: <http://e/> .\nex:s ex:p \"v\"@en .")
// quads(0).object == Literal{ value: "v", language: Some("en"), … }

// 体检：一次收齐全部诊断（按偏移排序；空数组 = 合法文档）——编辑器 / CI --check 场景
let issues = @moonttl.check(text, syntax=@moonttl.Syntax::TriG)
for issue in issues {
  println(issue.to_string()) // "line 2, column 9: Raw line break in short string literal"
}

// 格式化：五语法写出；缺省展开形（全 IRI / N-Triples 词形），pretty = 人读形（仅 Turtle / TriG）
let nquads = @moonttl.format(quads, syntax=@moonttl.Syntax::NQuads)
let turtle = @moonttl.format(quads, prefixes=[("ex", "http://e/")], pretty=true)
```

口径：

- **解析产物**：前缀名已按 `@prefix` 展开、相对引用已按 `@base` / `base` 解析、字面量转义已解码、
  数值 / 布尔已展为带数据类型的字面量、匿名节点与集合由物化层合成标签（`_:genid<偏移>`，文档内稳定）。
  括号壳 `<<( s p o )>>` 是三元组词项；裸壳 `<< s p o >>` 是 reifier 语法（落 `rdf:reifies` 行，非词项）。
- **定位**：`parse_*` 抛**首个**（偏移最小）错，`check` 回全部。组装层轻验错（未声明前缀 / 词法面 /
  短串裸换行）定位到 **token**；物化层深验错（转义 / langtag / 相对 IRI 无 base）管线内无位置，
  回落**所属语句起点**。字面量里的裸换行本身算一行（编辑器视角）。
- **无损保证**：带图名只能走 TriG / N-Quads，含变量只能走 N3，越界即抛 `MoonttlError::Term`；
  非法词项（IRI 体禁字符 / 非绝对 IRI / 空白节点标签 / 变量名 / 语言标签 / 方向无标签）同样拒收，
  不静默降级。
- **人读形**：`TurtlePrettySerializer` 版式契约——前缀缩写 + 主语分组 + `a` 缩写 + 集合糖 + bnode 内联
  （糖只落主语块的末谓词位，其余结构宾语降级为标签块）；词项词形原样（数字 / 布尔糖不回缩）。

## 命令行工具

### 从字符串解析

```bash
moon run src/cmd/main -- "<http://example.org/s> <http://example.org/p> <http://example.org/o> ."
```

### 从文件解析

```bash
echo '<http://example.org/s> <http://example.org/p> <http://example.org/o> .' > test.nq
moon run src/cmd/main -- -f test.nq
```

### 详细输出模式

```bash
moon run src/cmd/main -- -v -f test.nq
```

## 命令行选项

- `-f, --file <path>` - 指定输入文件路径
- `-v, --verbose` - 启用详细输出模式
- `<input>` - 直接输入 N-Quads 格式的字符串

## N-Quads 格式说明

N-Quads 是一种简洁的 RDF 四元组格式，每行一个语句：


<subject> <predicate> <object> <graph> .


其中 graph 部分可选，默认为默认图。

示例：

```
<http://example.org/s> <http://example.org/p> <http://example.org/o> .

```

## 示例代码

```moonbit
let content = "<http://example.org/s> <http://example.org/p> <http://example.org/o> .\n"
let data = @utf8.encode(content).to_array()

let lexer = @lib.Lexer::Lexer(
  @lib.RdfLexer::RdfLexer(@lib.RdfMode::NTriples, false, []),
  data,
  true,
  @lib.MIN_BUFFER_SIZE,
  @lib.MAX_BUFFER_SIZE,
  Some(b"#"),
  0,
  0,
)

let logger = @lib.make_console_logger()

let machine = @lib.NQuadsRecognizer::{
  current_state: @lib.NQuadsState::ExpectSubject,
  stack: [@lib.NQuadsState::ExpectSubject],
  emit_quad: false,
  temp_literal: None,
  lenient: false,
  debug_logger: logger,
  last_range: @lib.Range::default(),
  errors: [],
}

let context = @lib.RdfContext::NQuadsRecognizerContext(@lib.NQuadsRecognizerContext::{
  with_graph_name: true,
  lexer_options: { base_iri: None },
})

let generic_machine = @lib.GenericStateMachine::GenericStateMachine(
  machine,
  context,
  debug_logger=logger,
)
let parser = @lib.Parser::{
  lexer,
  engine: generic_machine,
  context,
  errors: [],
}


for ;; {
  match parser.parse_next() {
    Some(Ok(quad)) => println("Parsed: \{quad}")
    Some(Err(e)) => println("Error: \{e}")
    None => break
  }
}
```

## 用户文档（`guides/`）

面向使用者的 RDF 文本格式指南（**中文**，三方言同构、每页带导航）：**入口 = [`guides/README.md`](./guides/README.md)**
—— N3 / TriG / N-Quads 各自的**语法说明 · 术语总览 · 数据类型 · 跨格式对照**。
读代码注释 / 提交信息 / CI 报错时，先看 **[`guides/terminology.md`](./guides/terminology.md)**（"黑话 → 大白话"对照）。
指南为原创文本、适用本项目 Apache-2.0；W3C 测试**语料**（`./.rdf-tests/**`）另有其许可，见
[`.rdf-tests/README.md`](./.rdf-tests/README.md)。

## 项目结构

```
src/
├── *.mbt             # 门面（根包 thy1016/moonttl）：结构化词项 + parse_* / check / format 一站入口
├── gen_nquads/       # N-Quads/N-Triples 解析器（生成契约 + 用户层；含词法器/物化/序列化/套件）
├── gen_trig/         # TriG/Turtle 解析器（同上；TriG 超集 + Turtle 方言开关）
├── gen_n3v2/         # N3 解析器（同上；公式/规则/量化/路径/@keywords）
├── cmd/main/         # 命令行工具（`moon run src/cmd/main -- <file>`）
├── examples/         # 三方言可运行示例：nquads / trig / n3
├── bench/            # 基准程序
└── pbtgen/    # 快测机（表驱动的模型执行对照）
```

每个方言包内并列五卷文档（`const.md` 红线 / `spec.md` 结构事实 / `adr.md` 决策 /
`todo.md` 路线账本 / `ctx.md` 整改上下文；`gen_n3v2` 另有 `architecture.md` 一页导读）；
生成面（表源/生成器）在主仓 `rdf`、`skelgen`。


## Examples

### 解析 N-Quads 文件

运行示例程序：

```bash
moon run src/examples/nquads
```
输出示例：


```text
Written N-Quads content to: ./example.nq
Parsing N-Quads file...
[1] Quad<http://example.org/s1, http://example.org/p1, http://example.org/o1>
[2] Quad<http://example.org/s2, http://example.org/p2, http://example.org/o2>
[3] Quad<http://example.org/s3, http://example.org/p3, http://example.org/o3>
[4] Error: InvalidTurtleToken - Unexpected end of input turtle .

=== Summary ===
Total quads parsed: 3
```


该示例展示了：
- 从字符串创建 N-Quads 内容并写入文件
- 从文件读取并解析为二进制数据
- 使用词法分析器和状态机解析 RDF 四元组
- 错误处理和结果汇总

### 解析 TriG 文件（图块 / GRAPH / Turtle 方言）

```bash
moon run src/examples/trig
```

八个 case 覆盖：基础默认图、`@prefix`/`@base`、命名图与 `GRAPH` 关键字、集合与嵌套、
相对 IRI 按 base 解析、**Turtle 方言**（禁图块区）、序列化旋钮（Strict/Drop）、`@` 风格指令。
管线：`TrigEngine::from_bytes` → `TrigSliceParser` → `TrigMaterializer` → `TrigSerializer`。

### 人读形 Turtle 序列化（`TurtlePrettySerializer`）

`TrigSerializer` 是展开形（全 IRI、一行一三元组 = 规范交换形）；需要人读形
（前缀缩写 + 主语分组 + bnode 内联 + 集合糖 + `a` 缩写）时用
`TurtlePrettySerializer`：

```moonbit
let ser = @gen_trig.TurtlePrettySerializer::new(
  prefixes=[("ex", "http://example/")],  // 调用方供表（零自动补）
)
let out = ser.serialize(quads)  // 版式契约见金罐；verify=true 开自检
```

版式契约（块间空行、4 空格缩进、全 IRI 码点序排序、字面量 verbatim、
保守 local 校验不过即退全 IRI）由金罐逐字节钉死；`verify=true` 时产出
过自家 parser 并做同构自检。安全条款：`a` 缩写限顶层非 bnode 宾位、
集合糖限块内末谓词位、bnode 按文档级作用域分析。

### 解析 N3 文件（公式 / 规则 / 操作符 / `@keywords`）

```bash
moon run src/examples/n3
```

六个 case 覆盖：朴素三元组、`@prefix`+`@base`、**公式 `{ ... }` + 规则 `=>`**、
**集合 `( ... )` 与属性列表 `[ ... ]`**（fresh `_:genid*`）、**操作符谓词 `=>` / `<=` / `=`**、
`@keywords a .` 与 `a` → `rdf:type`。管线：`N3Engine::from_bytes` → `N3SliceParser` →
`N3Materializer` → `N3Serializer`。

### 测试与验证

```bash
moon test                     # 全模块：576/576（默认档）；--target native 591/591
moon test src/gen_nquads      # 183/183（W3C N-Quads 89/89、rdf12-nt 29/29、rdf12-nq 27/27、ntriples 72/72、c14n 41/41 + 41/41）
moon test src/gen_trig        # 124/124（rdf-trig 357/357、rdf-turtle 316/316、rdf12 36/36 + 75/75）
moon test src/gen_n3v2        # 125/125（turtle 316/316、rdf12 75/75、N3Tests neg 23ok/0miss + pos+eval 205 clean）
```

版本沿革见 `CHANGELOG.md`（对外）；变更日志口径：0.3.0 起 `QuadEmit` 为
`TermKind` + 逐位 kind/view 平化形态（破坏性 API 变更，迁移见 CHANGELOG）。

三方言的**生成物**（`nquads.mbt` / `trig.mbt` / `n3.mbt`）都有黄金对拍门：钉死头横幅 ts、
经工具链 `moon fmt` 后与 check-in 产物**逐字节**相等且强幂等（`n3.mbt` 由 `rdf/n3gen` 的 G9 门把关）。

 ### 许可证声明

  W3C 测试套件中的测试文件在以下两种许可证下分发，使用时由被许可方二选一：

  - W3C 3-clause BSD License — 允许修改和集成到开发工具中，但禁止对修改后的测试断言性能声明或规范一致性。
  - W3C Test Suite License — 要求测试文件保持未修改状态，方可对外发布性能声明。

  本项目在开发测试和 CI 回归测试中采用 BSD 许可证 使用这些测试用例，并根据项目需求对测试框架进行了适配包装。如需了解
  完整版权条款，请参阅 W3C Test Suites Licenses 官方页面。

  **语料位置与许可分流**：测试语料在 `./.rdf-tests/**`（顶层 dot 目录 ⇒ **留在仓库、不进发布包**）；
  该目录下第三方语料适用其**自带的 W3C dual license**（条款全文见 `.rdf-tests/LICENSE.md` 与 `.rdf-tests/**/LICENSE*`），
  **不适用**本项目根 `LICENSE` 的 Apache-2.0。

  **未修改声明**：仓库内**原始测试文件逐字节未改**（本轮迁移只换位置；`.rdf-tests/SHA256SUMS` + `ci/release-check.sh`
  对其做完整性校核）；新增派生件 = `all_combined.nq` / `all_combined_nt.nt`（脚本拼接）；收录为**子集**
  （逐条见 `.rdf-tests/README.md` 的 Modifications & attribution）。

  **无背书声明**：下文套件通过计数是本项目**自测结果**，只表示本方实现能通过相应用例，
  **不代表 W3C 认证、合规认定或任何形式的背书**；W3C 名称与商标不得用于本项目的广告或宣传。

  ### 测试覆盖范围

  当前 W3C 测试套件的覆盖情况：

   测试类别            总数    通过    状态
  ━━━━━━━━━━━━━━━━━━  ━━━━━━  ━━━━━━  ━━━━━━━━━━━━━
   N-Quads（段级）     89      89      ✅ 全部通过
  ──────────────────  ──────  ──────  ─────────────
   N-Triples（循环读） 72      72      ✅ 全部通过
  ──────────────────  ──────  ──────  ─────────────
   rdf12-nt / rdf12-nq 29 / 27 29 / 27 ✅ 全部通过
  ──────────────────  ──────  ──────  ─────────────
   TriG / Turtle       357 / 316 357 / 316 ✅ 全部通过
  ──────────────────  ──────  ──────  ─────────────
   rdf12-trig / -turtle 36 / 75 36 / 75 ✅ 全部通过
  ──────────────────  ──────  ──────  ─────────────
   N3Tests（neg/pos+eval）23ok/205clean 23ok/205clean ✅ 全部通过

  ## 性能基准

  ### 基准测试环境

   项目        版本/说明
  ━━━━━━━━━━  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━
   CPU         Intel/AMD (测试环境)
  ──────────  ────────────────────────────
   内存        8GB+
  ──────────  ────────────────────────────
   测试文件    1000 条 N-Quads (约 100KB)

  ### 性能对比
  ```
   实现                  解析时间    每秒解析     每条耗时
  ━━━━━━━━━━━━━━━━━━━━  ━━━━━━━━━━  ━━━━━━━━━━━  ━━━━━━━━━━━
   MoonTTL (MoonBit)     0.56 ms     1,786,445    0.00056 ms
  ────────────────────  ──────────  ───────────  ───────────
   Oxigraph (Rust)       0.77 ms     1,294,934    0.00077 ms
  ────────────────────  ──────────  ───────────  ───────────
   rdflib (Python)       17.89 ms    55,900       0.0179 ms
  ────────────────────  ──────────  ───────────  ───────────
   Apache Jena (Java)    2,734 ms    36,576       0.0273 ms
  ────────────────────  ──────────  ───────────  ───────────
   no-brain-scan (C)     0.16 ms     6,250,000    0.0002 ms

  ### MoonTTL 性能分析

  === MoonBit 解析 test_1000.nq ===
  文件: test_1000.nq
  文件大小: 103670 bytes

  === 性能数据 ===
  Lexer:       515.532 µs (5000 tokens)
  ParserE:     575.14 µs (1000 quads)
  验证:        1448.353 µs (1000 quads, 0 errors)
  物化:        310.314 µs (1000 quads, 0 errors)

  === 总计 ===
  总时间:      1.76 ms
  三元组数量:  1000
  每秒解析:    568,612
  每三元组:    0.0018 ms

  ```
  ### 运行基准测试

  ```bash
  cd src/bench
  ./run_all.sh
  ```

  ### 性能优化特性

  - 零拷贝设计：词法分析器基于字节数组切片，避免不必要的内存分配
  - 状态机驱动：使用有限状态机进行语法解析，保证 O(n) 时间复杂度
  - 前瞻解析：减少函数调用开销
  - 批量物化：验证和物化分离，支持批量处理
  - 错误恢复：遇到错误自动跳过当前行，继续解析后续内容

  ## 贡献指南

  欢迎贡献代码、报告问题或提出建议！

  1. Fork 本仓库
  2. 创建您的特性分支 (git checkout -b feature/amazing-feature)
  3. 提交您的更改 (git commit -m 'Add some amazing feature')
  4. 推送到分支 (git push origin feature/amazing-feature)
  5. 开启一个 Pull Request

  ## 开发环境设置

  # 克隆仓库
  git clone https://github.com/thy1016/moonttl.git
  cd moonttl

  # 安装依赖
  moon update

  # 运行测试
  moon test

  # 构建项目
  moon build


## 许可证

本项目采用以下许可证：

* Apache License, Version 2.0, ([LICENSE-APACHE](../LICENSE-APACHE) or
  `<http://www.apache.org/licenses/LICENSE-2.0>`)


您可自行选择适用的许可证。

## 贡献

除非您另有明确声明，否则您有意提交给 MoonTTL 的任何贡献（按 Apache-2.0 许可证的定义）均应按上述方式双重许可，不附加任何其他条款或条件。

## 性能实测（2026-09-23）与对端口径

- **本机实测**（口径 = `--target native --release` · 10k 语料）：**6.137 ms / 1.630M triples·s⁻¹**（0.000614 ms/三元）。
- **同机同档实测（2026-09-25，本机 Ryzen 7 5700G，`--target native --release`，同为 in-process 只量解析面）**：本实现 **0.00057 ms/三元**（10k 档 5.697 ms）vs **Oxigraph 0.5.11 0.00077 ms/三元**（10k 档 7.689 ms）⇒ **≈1.35×**。**读法要紧**：对端**只解析**，本实现是**解析 + 四门深验 + 物化（不建图）**——即本实现做更多事仍更快。旧叙事"≈3.3×–3.5×"基于 Oxigraph **公开读数 0.0020**（500k 语料 / 异机），本机实测对端比它快 2.6×，故该公开读数**不再作对端代表值**；复现条件（命令 / 探针件 / 冷缓存 / 机指纹）见 `perf-review.txt`。
- **档位分档（B2）**：**基准档 = Deep**（上表与对外数字均按 Deep）；`Light` 档（**关两把开关：组装层轻验 + 物化层四门深验**，逐方言同名不同义见 `const.md` §X 第 1 条）实测省幅 **n3v2 ≈19–21%**（合成 10k · 同进程交替 A/B · 带不交叠，两复跑）、**nquads ≈12.5%**（同法）、**trig ≈19–21%**（三次复跑，后两次判带不交叠；首轮因 light 一记离群判交叠，已留痕）。**默认仍为 Deep**：性能不换深验；`Light` 需调用方显式选择（口径见 `src/gen_nquads/const.md` §X）。

```moonbit
// 严格（默认，不变）
let slice = @nquads.SliceParser::new(engine, data)
let (quads, errs) = slice.parse_all()
let (emits, merrs) = mat.materialize_all(quads)          // 默认 Deep

// 轻验（显式；只要速度时用）
let slice = @nquads.SliceParser::new(engine, data, mode=@nquads.ValidateMode::Light)
let (quads, errs) = slice.parse_all()
let (emits, merrs) = @nquads.materialize_all(quads)   // nquads 物化 = 自由函数；n3v2/trig 走方法并接 `mode=`
// n3v2 / trig 同形：`N3SliceParser::new(...)` / `TrigSliceParser::new(...)` 亦接 `mode=`
```

- **单一声明源**：数字、判据体、复现条件（target / 冷缓存 / 命令 / 机器指纹）与沿革勘误一律见 `perf-review.txt`（面四）；本 README 只引用，不另立数字。
  （沿革：旧账面"5–6×"系**预估投影**，非实测；自 2026-09-23 起以 `perf-review.txt` 为准。）

## 第三方来源与许可

测试数据与派生断言的第三方来源（W3C rdf-tests / Apache Jena / Oxigraph）及其许可、我们的遵守方式，
集中见 **`THIRD_PARTY_NOTICES.md`**；本仓自身许可见 `LICENSE`（Apache-2.0）。
（W3C 语料要求**测试文件保持未修改**——本仓以逐字节副本 + `SHA256SUMS` 锁版满足。）
