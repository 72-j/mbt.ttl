# TriG 用户指南

> 指南：[索引](../README.md) ｜ 方言：[TriG](README.md) ｜ [语法](syntax.md) ｜ [术语](terms/README.md) ｜ [数据类型](datatypes.md) ｜ [对照](comparison.md)

本文面向使用 `gen_trig` 包解析、物化与序列化 TriG 数据的开发者与集成者。文档聚焦三件事：`TriG` 与 `Turtle` / `N-Quads` 的关系、`TrigDialect` 方言开关，以及对外 API 的用法。

> 只想「拿到 RDF 数据去做别的事」？先看仓根 `README.md` 的「快速上手：门面」——根包 `thy1016/moonttl` 的 `parse_turtle` / `parse_trig` / `check` / `format` 一站入口（结构化词项 + 1 基行列诊断）。本指南面向需要细粒度控制（方言档位 / 宽松档 / span 级零拷贝）的集成者。

---

## 1. 格式说明

`TriG` 是 `RDF` 的基于行的“三元组 + 命名图”语法，常用于数据交换与转储。它可视为 `Turtle` 的扩展：在 `Turtle` 基础上增加了命名图块语法。

### 1.1 Triple / Quad / TriG 的区别

| 特性 | N-Triples | N-Quads | TriG |
|---|---|---|---|
| 记录单元 | triple | quad | triple / quad（图块内） |
| 图名 | 不支持，隐含默认图 | 支持 | 支持，可由 `GRAPH` 块说明 |
| 多图组织 | 无 | 平铺四元组 | 分组图块 + 共享图命名 |
| 兼容性 | 无图名的 N-Quads 退化 | TriG 的超集退化 | 向下兼容 `Turtle` 子集 |

示例：

```text
# N-Triples：没有图名
<http://example.org/s> <http://example.org/p> <http://example.org/o> .

# N-Quads：一行一个图名
<http://example.org/s> <http://example.org/p> <http://example.org/o> <http://example.org/g> .

# TriG：使用图块语法
<http://example.org/g> {
  <http://example.org/s> <http://example.org/p> <http://example.org/o> .
}
```

实现者常把 TriG 视为“按图分组的 Quad 集合”。

### 1.2 结构

- 基础记录结构与 `Turtle` 共享：主语 + 谓语 + 宾语 + `.`，支持 `;` / `,` 谓词宾语列表糖。
- 图块由 `<g> { ... }` 或 `GRAPH <g> { ... }` 表示。
- 允许空白节点属性列表 `[...]` 与集合 `(...)`。

### 1.3 组成元素

- `IRI`：形如 `<scheme:path>`。
- `Blank Node`：形如 `_:label` 或 `[...]`。
- `Literal`：形如 `"string"`，可带语言标签或数据类型。
- `Prefixed Name`：`prefix:local`。
- `Graph Block`：`<g> { ... }` / `GRAPH <g> { ... }`。
- `Collection`：`( a b c )`。
- `TripleTerm`：`<<( <s> <p> <o> )>>`（RDF 1.2 引用三元组词项；裸壳 `<< s p o >>` 是 reifier 语法，落 `rdf:reifies` 行而非词项）。

### 1.4 宽松与严格模式

解析器接受 `lenient` 参数，两层验证的分工是：

- **严格档（缺省）**：组装层轻验——IRI 包裹 / 字面量壳（闭定界、短串裸换行）/ 空白节点形态 / 未声明前缀，错误带 **token 级 span**。
- **宽松档**：跳过组装层轻验，语句照常组装；**深验不省**——转义序列 / langtag / 数据类型 / 相对 IRI 仍在物化层把关（W3C 套件 runner 即此口径）。
- 容错导入用宽松档 + 物化层错误通道；要逐 token 拒收用严格档。

---

## 2. 架构说明

`gen_trig` 将语法切分为词法、状态机、切片解析器、验证、物化、序列化等层级，方便在可维护性、性能与语义之间独立权衡。

### 2.1 分层职责

| 文件 | 分层 | 职责 |
|---|---|---|
| `trig.mbt` | 生成契约层 | `TrigEvent`、`TrigState`、`ResetScope`、`TrigContext`、`step()`。 |
| `engine.mbt` | 机械层 | 驱动 `step` 状态机；引擎泛型 bound `TrigLexerSource`；词内尾点裁决与错误恢复。 |
| `lexer_adapter.mbt` / `lexer_mbt` 侧 | 词法层 | TriG / Turtle 词法实现与适配；生成 `TrigEvent`。 |
| `parser_slice.mbt` | 加工层 | 将 `TrigPendingQuad` 的 span 视图组装成 `QuadSpan`，负责验证调度和行号统计。 |
| `actions.mbt` | 业务热路径 | 处理槽位写入与副作用回调。 |
| `materialize_trig.mbt` | 物化层 | `QuadSpan -> QuadEmit`；处理集合链、BNodeProp、图块与 RDF 1.2 引用三元组 / reifier 语义。 |
| `serialize_trig.mbt` | 序列化层 | 展开形（规范交换形）回写 Turtle / TriG 文本。 |
| `serialize_turtle_pretty.mbt` | 序列化层 | 人读形（前缀缩写 + 主语分组 + bnode 内联 + 集合糖；0.5.0 起）。 |

### 2.2 方言开关

本包提供 `TrigDialect`：

- `TrigDialect::TriG`：完整 TriG，接受命名图块。
- `TrigDialect::Turtle`：关闭图块区，`Lbrace` 走未知路径恢复。
- `TrigDialect::N3`：受理面桩（`@keywords` 指令 + 其后 `a` 失效）；N3 全语法走 `gen_n3v2`。

典型入口：

```moonbit
let engine = @gen_trig.TrigEngine::from_bytes(data, dialect=@gen_trig.TrigDialect::TriG)
let slice = @gen_trig.TrigSliceParser::new(engine, data[:])
```

词法事件与 `NQuads` 齐头并进：`TrigEvent` 扩充图块和集合相关事件，不破坏既有分层。

### 2.3 生成状态机核心

- `step()` 获得当前事件后写入 `TrigContext` 的当前槽位，并根据转移表决定下一步状态。
- 循环模板只做：`begin_record` -> `lexer.next()` -> `step()` -> `Effect 分发` -> 错误恢复 -> `finish_at_end()`。
- 词法层的 EOF 会被吞掉成 `None`；不完整四元组由 `finish_at_end` 集中报告。

### 2.4 切片组装与物化分工

- 词法阶段只产出 `Span`，不负责类型语义；类型信息在 `QuadSpan` 中由验证层决定。
- 物化层从 `QuadSpan` 读取子类型，转换为 `QuadEmit` 的结构体表示。
- 序列化层只接受 `QuadEmit`，能写文本，但不参与语法决策。

### 2.5 错误模型

`ParseError` 结构化上报（`to_span()` 给出文档绝对 (offset, len)，无位置变体返回 (0, 0)）：

- `StructSyntaxErr(msg, line, span)`：带有行号的词法/结构错误。
- `SyntaxErr(msg, span)`：纯偏移的结构错误。
- `ValidationErr(msg)`：语义或约束检验失败（物化层深验错，无位置——门面层回落所属语句起点）。
- `IriErr(...)`：`IRI` 解析错误。

---

## 3. API 使用

### 3.1 解析全部输入（TriG 方言）

```moonbit
let input : Array[Byte] = ...
let engine = @gen_trig.TrigEngine::from_bytes(input, dialect=@gen_trig.TrigDialect::TriG)
let slice = @gen_trig.TrigSliceParser::new(engine, input[:])
let (quad_spans, errors) = slice.parse_all()
```

### 3.2 解析全部输入（Turtle 方言）

```moonbit
let engine = @gen_trig.TrigEngine::from_bytes(input, dialect=@gen_trig.TrigDialect::Turtle)
let slice = @gen_trig.TrigSliceParser::new(engine, input[:])
let (quad_spans, errors) = slice.parse_all()
```

### 3.3 逐条解析

```moonbit
let engine = @gen_trig.TrigEngine::from_bytes(input)
let slice = @gen_trig.TrigSliceParser::new(engine, input[:])
match slice.parse_next() {
  Some(Ok(quad)) => ...
  Some(Err(e)) => ...
  None => // 输入结束
}
```

### 3.4 宽松模式

```moonbit
let slice = @gen_trig.TrigSliceParser::new(engine, input[:], lenient=true)
```

宽松档跳过组装层轻验（§1.4 的两层分工），物化层深验照常把关。

### 3.5 物化

物化器要视图 + 前缀账 + 基面（都从切片解析器取；`base_fallback` 兜底无 `@base` 文档的相对 IRI）：

```moonbit
let mat = @gen_trig.TrigMaterializer::new(
  input[:],
  slice.prefixes(),
  bases=slice.bases(),
  base_fallback=Some("file:///abs/path.ttl"),
)
let (emits, materialize_errors) = mat.materialize_all(quad_spans)
```

物化阶段会检查词项子类型、主语合法性、图名类型，并在语义不合法时收集错误。`rdf12?` 开关（缺省开）控制 RDF 1.2 口径（转义标量 + 方向性语言标签）。

### 3.6 序列化

| 输出模型 | 构造器 | 用途 |
|---|---|---|
| Turtle / TriG 展开形 | `TrigSerializer::new(format=TrigFormat::…)` | 规范交换形（全 IRI、N-Triples 词形）。 |
| Turtle / TriG 人读形 | `TurtlePrettySerializer::new(format=…, prefixes=…)` | 前缀缩写 + 主语分组 + `a` 缩写 + 集合糖 + bnode 内联（0.5.0 起；版式契约见包内文档）。 |
| N-Triples / N-Quads | `@gen_nquads.Serializer::new(format=…)` | 线形输出（走 `gen_nquads` 序列化器）。 |

`serialize` 是 **raise 形**（错误域 `ParseError`），不是 `Result`：

```moonbit
let s = @gen_trig.TrigSerializer::new(format=@gen_trig.TrigFormat::TriG)
let output = s.serialize(emits) catch { err => ... }
```

序列化器以字节保真原则原样拷贝已验证输入，不重新编码。

### 3.7 方言与词法扩展点

- 方言档位即语法面定制：`from_bytes(data, dialect=…)` 选 TriG / Turtle（§2.2）。
- 泛型引擎 `TrigEngine::new(lexer, dialect=…)` 的 bound `TrigLexerSource` 未开放跨包实现，外部不以此为扩展点。
- N-Triples / N-Quads 线形输出不需要换包——物化产物 `QuadEmit` 直接喂 `@gen_nquads.Serializer`。

---

## 4. 常见用法

### 4.1 最小使用示例

```moonbit
/// 最小示例：解析 TriG 图块并打印结果数量
fn main {
  let content =
    #|GRAPH <http://example.org/g> {
    #|  <http://example.org/s> <http://example.org/p> <http://example.org/o> .
    #|}
  let data = @utf8.encode(content).to_array()
  let engine = @gen_trig.TrigEngine::from_bytes(
    data,
    dialect=@gen_trig.TrigDialect::TriG,
  )
  let slice = @gen_trig.TrigSliceParser::new(engine, data[:])
  let (quad_spans, errors) = slice.parse_all()
  let mat = @gen_trig.TrigMaterializer::new(
    data[:],
    slice.prefixes(),
    bases=slice.bases(),
    base_fallback=None,
  )
  let (emits, mat_errors) = mat.materialize_all(quad_spans)
  println(
    "parsed \{emits.length()} quads, \{errors.length() + mat_errors.length()} errors",
  )
}
```

### 4.2 解析 TriG

```moonbit
let engine = @gen_trig.TrigEngine::from_bytes(data, dialect=@gen_trig.TrigDialect::TriG)
let slice = @gen_trig.TrigSliceParser::new(engine, data[:])
let (quad_spans, errors) = slice.parse_all()
```

### 4.3 解析 Turtle（关闭图块）

```moonbit
let engine = @gen_trig.TrigEngine::from_bytes(data, dialect=@gen_trig.TrigDialect::Turtle)
let slice = @gen_trig.TrigSliceParser::new(engine, data[:])
let (quad_spans, errors) = slice.parse_all()
```

### 4.4 物化与序列化

```moonbit
let mat = @gen_trig.TrigMaterializer::new(
  data[:],
  slice.prefixes(),
  bases=slice.bases(),
  base_fallback=None,
)
let (emits, mat_errors) = mat.materialize_all(quad_spans)
let s = @gen_trig.TrigSerializer::new(format=@gen_trig.TrigFormat::TriG)
let output = s.serialize(emits) catch { err => ... }
```

---

## 5. 与其他格式的关系

- `Turtle` 是 `N-Triples` 的超集：支持前缀、集合和 BNode 属性列表。
- `TriG` 是 `Turtle` 的超集：在 `Turtle` 基础上增加图块（`GRAPH` 可选关键字）。
- `TriG` 是 `N-Quads` 的“结构加强版”：将多个命名图组织在一个文件中。
- 序列化分工：`gen_trig` 写 Turtle / TriG（展开形 `TrigSerializer` + 人读形 `TurtlePrettySerializer`）；N-Triples / N-Quads 线形走 `gen_nquads.Serializer`。

---

## 6. 约定与稳定性说明

- `TrigDialect` 对外接口稳定；词法器与状态机接口保持作者不变。
- `TrigContext`、`QuadSpan`、槽位栈帧（`Slot` / `AnnotFrame`）属于生成契约；外部应优先使用公开 API。
- 方言差异已封装在词法与状态转移层，物化层保持同一 `QuadEmit` 形态。

---

## 7. FAQ

1. 在什么情况下用 `Turtle` 方言？  
   需要兼容部分 Turtle 输入或固定禁用图块时。  
   注意：`Turtle` 方言遇到 `{` 会按错误处理路径执行，不会解析图块。

2. TriG 中的空白节点与 Turtle 有何不同？  
   本实现一律记录 `BNode` 语义；TriG 允许 `[...]` 进入属性列表，状态机已同步支持。

3. 如何把 TriG 转成 N-Quads？  
   先按 §3.5 物化为 `QuadEmit`，再喂 `@gen_nquads.Serializer::new(format=Quad)` 输出。

4. 集合和列表关系是什么？  
   `(...)` 是 List，扩展为 `rdf:first / rdf:rest` 链；同时支持嵌套、非列表属性等。
