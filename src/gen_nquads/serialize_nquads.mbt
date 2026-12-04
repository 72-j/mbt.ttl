// ============================================================
// N-Triples / N-Quads 序列化器（分水岭下游：只吃物化模型 QuadEmit）
// ------------------------------------------------------------
// 旋钮设计（正交，不混轴）：
//   format           —— 输出语法：graph 字段允不允许写出来
//   graph_policy     —— format=Triple 时 graph 存在的语义：
//                         Strict = 报错阻断（无损保证，默认）
//                         Drop   = 静默丢弃（有损导出，必须显式选择）
//   only_named_graph —— 行选择（查询语义，独立于格式）：仅输出带图名的行
// 序列化是字节保真回写：词项 span 来自已验证输入，原样拷贝不重编码
// （round-trip 不变量：serialize ∘ parse = 恒等，Drop/行选择除外——它们是有损的显式选择）
// 字面量合法化通道（ADR-NQ-013）：上述保真的文法安全前提 = span 词法域 ⊆ N-Quads 词法域。
// 跨方言管线（gen_trig/gen_n3v2 物化 → 本包序列化）的 literal span 携 Turtle 词法域
// （'''/"""/' 壳、Turtle-only 转义 \'、LONG 壳裸换行），直通会写出文法非法的 N-Quads 线。
// 通道最小重编码：仅触发形重编，`"` 单壳且无触发字节的 span 原样直通（保真不变）。
// 域外收口（拍a，2026-12-04）：rdf12 三元组词项 <<( )>> 内嵌字面量同律合法化——
// 拆分后逐内嵌词项过触发律，全合法整段原样直通（保真不变），任一越域拆解重编码。
// 产物模型：Subject/Object/GraphName 三枚举并入单 TermKind 轴，词项零箱；
// 图位封闭由运行时门钉住（原类型级保证的运行时对应物，沿革见 perf-review.txt）：
// 图名位只许 Iri/BNode/DefaultGraph，其余 kind 报错而非透传
// ============================================================

///|
/// 输出语法
#derive(Debug, Eq)
pub(all) enum SerializeFormat {
  Triple // N-Triples：graph 字段不得出现
  Quad // N-Quads：graph 字段照写
}

///|
// 工具链 `implicit_impl_as_method` 弃用 ⇒ trait 方法显式提升。
pub extend SerializeFormat with Eq::{equal, not_equal}

///|
// 工具链 `implicit_impl_as_method` 弃用 ⇒ trait 方法显式提升。
pub extend SerializeFormat with @moonbitlang/core/debug.Debug::{to_repr}

///|
/// graph 字段策略（仅 format=Triple 时生效；format=Quad 下空转）
#derive(Debug, Eq)
pub(all) enum GraphPolicy {
  Strict // graph 存在 → 报错（拒绝有损）
  Drop // graph 存在 → 丢弃（有损导出）
}

///|
// 工具链 `implicit_impl_as_method` 弃用 ⇒ trait 方法显式提升。
pub extend GraphPolicy with Eq::{equal, not_equal}

///|
// 工具链 `implicit_impl_as_method` 弃用 ⇒ trait 方法显式提升。
pub extend GraphPolicy with @moonbitlang/core/debug.Debug::{to_repr}

///|
pub struct Serializer {
  format : SerializeFormat
  graph_policy : GraphPolicy
  only_named_graph : Bool // 行选择：仅序列化带图名的 quad
}

///|
/// 创建序列化器。默认 N-Triples + Strict：无损是底线，有损必须显式选 Drop
pub fn Serializer::new(
  format~ : SerializeFormat = Triple,
  graph_policy~ : GraphPolicy = Strict,
  only_named_graph~ : Bool = false,
) -> Serializer {
  { format, graph_policy, only_named_graph, }
}

///|
/// 序列化单个 Quad（与批量同口径：同一分派函数）
pub fn Serializer::serialize(
  self : Serializer,
  quad : QuadEmit,
) -> String raise ParseError {
  let buf = StringBuilder()
  self.append_dispatch(quad, buf)
  buf.to_string()
}

///|
/// 批量序列化：遇错即断（Strict 的阻断语义）
pub fn Serializer::serialize_all(
  self : Serializer,
  quads : Array[QuadEmit],
) -> String raise ParseError {
  let buf = StringBuilder()
  for quad in quads {
    self.append_dispatch(quad, buf)
  }
  buf.to_string()
}

///|
/// 字节保真回写：span 原样拷贝。
/// 词项 span 是已验证输入的原文（合法 UTF-8），解码后重编码字节相同；
/// 严禁逐字节 to_char——多字节 UTF-8 会被双重编码成乱码
fn Serializer::append_span(
  _self : Serializer,
  view : ArrayView[Byte],
  buf : StringBuilder,
) -> Unit {
  buf.write_string(@utf8.decode_lossy(Bytes::from_array(view)))
}

///|
/// 序列化主语（BNode 原文回写，含 _: 前缀，不剥不重拼）。
/// 位-种类合法性（运行时门）：
/// 受纳 Iri/BNode/TripleTerm；拒 PrefName/Variable/Literal/Formula
fn Serializer::append_subject(
  self : Serializer,
  kind : TermKind,
  view : ArrayView[Byte],
  buf : StringBuilder,
) -> Unit raise ParseError {
  match kind {
    TermKind::Iri => {
      self.append_span(view, buf)
      ()
    }
    TermKind::BNode => {
      self.append_span(view, buf)
      ()
    }
    // RDF 1.2 引用三元组壳：合法域整段直通，越域拆解重编码（拍a；与宾语位同口径）
    TermKind::TripleTerm => {
      self.append_triple_term(view, buf)
      ()
    }
    // N-Triples/N-Quads 语法无前缀名：解析侧已挡死，此处不可达；
    // 透传会把非法语法写出，故报错钉住不变量
    TermKind::PrefName =>
      raise ParseError::SyntaxErr(
        "Prefixed names are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    // N-Triples/N-Quads 无变量（guides/nquads/terms/variable-reserved.md）：
    // 方言不产出，透传会写出上层语言语法，报错钉住不变量
    TermKind::Variable =>
      raise ParseError::SyntaxErr(
        "Variables are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    // N-Triples/N-Quads 无字面量主语/公式词项（N3 方言专属）：
    // 方言不产出，透传会写出上层语言语法，报错钉住不变量
    TermKind::Literal =>
      raise ParseError::SyntaxErr(
        "Literal subjects are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    TermKind::Formula =>
      raise ParseError::SyntaxErr(
        "Formulas are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    // 位-种类非法组合：DefaultGraph 只许图名位，主语位出现即不变量破坏
    TermKind::DefaultGraph =>
      raise ParseError::SyntaxErr(
        "DefaultGraph is not valid in subject position",
        (0, 0),
      )
  }
}

///|
/// 探测字面量合法化触发（ADR-NQ-013）：真 = 需最小重编码。
/// 触发律三形：①壳首字节非 `"`（' / ''' / """ 壳）；②含 Turtle-only 转义对 \'；
/// ③含裸 LF/CR（`"` 单壳文法本禁，跨方言 LONG span 混入时的兜底）。
/// 免触发 = `"` 单壳且无上述字节 → 原样直通，字节保真不变。
fn literal_needs_legalize(view : ArrayView[Byte]) -> Bool {
  let n = view.length()
  if n == 0 {
    return false
  }
  if view[0] != b'"' {
    return true
  }
  if n >= 3 && view[1] == b'"' && view[2] == b'"' {
    return true // """ 壳（LONG2）
  }
  let mut i = 1
  while i < n {
    let c = view[i]
    if c == b'\\' {
      if i + 1 < n && view[i + 1] == b'\'' {
        return true
      }
      i = i + 2
      continue
    }
    if c == b'\n' || c == b'\r' {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// 字面量最小重编码为 `"` 单壳（触发律见 literal_needs_legalize；仅触发形调用）。
/// 律：壳统一 `"`；内容 raw `"` → \"、raw LF → \n、raw CR → \r、\' → '（去反斜杠）；
/// 其余字节与转义对（ECHAR 共有集 / UCHAR）原样拷贝——逐字节走 Array[Byte] 再整体
/// decode（严禁逐字节 to_char：多字节 UTF-8 会被双重编码，见 append_span 注释）。
/// 后缀（@lang / ^^dt）与壳词法正交，原样透传。
/// 壳内连跑判定：单壳首个未转义同壳字节闭壳；LONG 壳三连同壳字节闭壳（1/2 连为内容）。
fn legalize_literal(view : ArrayView[Byte]) -> Array[Byte] raise ParseError {
  let n = view.length()
  let out : Array[Byte] = []
  let q = view[0]
  let mut shell = 1
  if n >= 3 && view[1] == q && view[2] == q {
    shell = 3
  }
  out.push(b'"')
  let mut i = shell
  let mut closed = false
  while i < n {
    let c = view[i]
    if c == b'\\' {
      if i + 1 < n {
        if view[i + 1] == b'\'' {
          out.push(b'\'') // Turtle-only ECHAR：去反斜杠
        } else {
          out.push(c)
          out.push(view[i + 1]) // ECHAR 共有集 / UCHAR 原样
        }
        i = i + 2
        continue
      }
      raise ParseError::SyntaxErr("dangling escape in literal span", (0, 0))
    }
    if c == q {
      if shell == 1 {
        closed = true
        i = i + 1
        break
      }
      if i + 2 < n && view[i + 1] == q && view[i + 2] == q {
        closed = true
        i = i + 3
        break
      }
      // LONG 壳内容内 1/2 连壳字节：`"` 壳化后 raw " 非法须转义；' 原样合法
      if q == b'"' {
        out.push(b'\\')
      }
      out.push(c)
      i = i + 1
      continue
    }
    if c == b'\n' {
      out.push(b'\\')
      out.push(b'n')
    } else if c == b'\r' {
      out.push(b'\\')
      out.push(b'r')
    } else {
      // ' 壳内容内的 raw "：壳化成 `"` 单壳后裸形会劈裂新壳，须转义
      //（`"` 壳家族的 raw " 在 c==q 臂处理，不到此）
      if c == b'"' {
        out.push(b'\\')
      }
      out.push(c)
    }
    i = i + 1
  }
  if !closed {
    raise ParseError::SyntaxErr("unterminated literal shell in span", (0, 0))
  }
  out.push(b'"')
  // 后缀（@lang / ^^dt）原样拷贝
  while i < n {
    out.push(view[i])
    i = i + 1
  }
  out
}

///|
/// 字面量发射：合法域直通（保真），Turtle-only 形走合法化通道（ADR-NQ-013）
fn Serializer::append_literal(
  _self : Serializer,
  view : ArrayView[Byte],
  buf : StringBuilder,
) -> Unit raise ParseError {
  if literal_needs_legalize(view) {
    let bytes = legalize_literal(view)
    buf.write_string(@utf8.decode_lossy(Bytes::from_array(bytes)))
  } else {
    buf.write_string(@utf8.decode_lossy(Bytes::from_array(view)))
  }
}

///|
/// 三元组词项拆壳（拍a）：`<<( )>>` 界检查 → 内体视图（镜像 canonical 面
/// canonical_triple_term 同形检查；界不合=报错，Strict 阻断语义）。
fn tt_strip_shell(view : ArrayView[Byte]) -> ArrayView[Byte] raise ParseError {
  let len = view.length()
  if len < 6 ||
    view[0] != b'<' ||
    view[1] != b'<' ||
    view[2] != b'(' ||
    view[len - 3] != b')' ||
    view[len - 2] != b'>' ||
    view[len - 1] != b'>' {
    raise ParseError::ValidationErr("serialize: triple term shell mismatch")
  }
  view[3:len - 3]
}

///|
/// 内嵌词项全合法探测（拍a）：字面量臂复用 literal_needs_legalize（触发律
/// 单一事实源：' 壳/""" 三连/\' 对/裸 LF·CR 全族覆盖），嵌套壳递归；畸形
/// 或三词项后有残尾（本包语法外形，如 `~` reifier）判 false——拆解径自会
/// 报错钉住，不静默丢料。
fn tt_inner_all_legal(inner : ArrayView[Byte]) -> Bool {
  let len = inner.length()
  let mut i = 0
  for _ in 0..<3 {
    let r = tt_scan_term(inner, i) catch { _ => return false }
    let (kind, start, next) = r
    match kind {
      TermType::Literal =>
        if literal_needs_legalize(inner[start:next]) {
          return false
        }
      TermType::TripleTerm => {
        let sub = tt_strip_shell(inner[start:next]) catch { _ => return false }
        if !tt_inner_all_legal(sub) {
          return false
        }
      }
      _ => ()
    }
    i = next
  }
  let mut j = i
  while j < len && (inner[j] == b' ' || inner[j] == b'\t') {
    j = j + 1
  }
  j == len
}

///|
/// 三元组词项发射（拍a，ADR-NQ-013 域外收口）：内嵌词项全合法 → 整段
/// 原样直通（原始空白保留，保真不变）；任一越域（实测活向量：单壳 \'
/// 转义对、' 单壳——LONG 壳死于引擎侧壳拆分闸）→ 拆解重编码：`<<( ` 归一
/// 形 + 内嵌字面量走 append_literal（合法化通道天然接入）+ 嵌套壳递归。
/// 残尾（~ 等）报错不丢料。
fn Serializer::append_triple_term(
  self : Serializer,
  view : ArrayView[Byte],
  buf : StringBuilder,
) -> Unit raise ParseError {
  let inner = tt_strip_shell(view)
  if tt_inner_all_legal(inner) {
    self.append_span(view, buf)
    ()
  } else {
    buf.write_string("<<( ")
    let len = inner.length()
    let mut i = 0
    let mut first = true
    for _ in 0..<3 {
      let (kind, start, next) = tt_scan_term(inner, i)
      if !first {
        buf.write_string(" ")
      }
      first = false
      let term = inner[start:next]
      match kind {
        TermType::Literal => self.append_literal(term, buf)
        TermType::TripleTerm => self.append_triple_term(term, buf)
        _ => self.append_span(term, buf)
      }
      i = next
    }
    buf.write_string(" )>>")
    // 残尾检查：全合法探测已含此判，此处防御性复核（报错优于静默丢料）
    let mut j = i
    while j < len && (inner[j] == b' ' || inner[j] == b'\t') {
      j = j + 1
    }
    if j != len {
      raise ParseError::ValidationErr("serialize: triple term trailing content")
    }
    ()
  }
}

///|
/// 序列化宾语。位-种类合法性（运行时门）：受纳 Iri/BNode/Literal/TripleTerm；
/// 拒 PrefName/Variable/Formula；DefaultGraph 同为主语位式非法组合
fn Serializer::append_object(
  self : Serializer,
  kind : TermKind,
  view : ArrayView[Byte],
  buf : StringBuilder,
) -> Unit raise ParseError {
  match kind {
    TermKind::Iri => {
      self.append_span(view, buf)
      ()
    }
    TermKind::BNode => {
      self.append_span(view, buf)
      ()
    }
    TermKind::Literal => {
      self.append_literal(view, buf)
      ()
    }
    // 三元组词项：内嵌词项全合法整段原文回写（round-trip 不变量收窄为
    // 合法域内保真）；越域拆解重编码（拍a，ADR-NQ-013 域外收口）
    TermKind::TripleTerm => {
      self.append_triple_term(view, buf)
      ()
    }
    TermKind::PrefName =>
      raise ParseError::SyntaxErr(
        "Prefixed names are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    TermKind::Variable =>
      raise ParseError::SyntaxErr(
        "Variables are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    // N-Triples/N-Quads 无公式词项（N3 方言专属，n3v2 ADR-002 GraphTerm 不透明）：
    // 方言不产出，透传会写出上层语言语法，报错钉住不变量
    TermKind::Formula =>
      raise ParseError::SyntaxErr(
        "Formulas are not valid in N-Triples/N-Quads",
        (0, 0),
      )
    // 位-种类非法组合：DefaultGraph 只许图名位，宾语位出现即不变量破坏
    TermKind::DefaultGraph =>
      raise ParseError::SyntaxErr(
        "DefaultGraph is not valid in object position",
        (0, 0),
      )
  }
}

///|
/// 写主/谓/宾三元组本体（终结符与 graph 追加与否由分派决定，不在此处）
fn Serializer::append_terms(
  self : Serializer,
  quad : QuadEmit,
  buf : StringBuilder,
) -> Unit raise ParseError {
  self.append_subject(quad.s_kind, quad.s_view, buf)
  buf.write_char(' ')
  self.append_span(quad.predicate, buf)
  buf.write_char(' ')
  self.append_object(quad.o_kind, quad.o_view, buf)
  ()
}

///|
/// per-quad 分派（唯一分派点，单条/批量共用）：
/// 行选择 → 格式 × graph 策略 → 句点终结。append_quad / append_triple 的重复由此收敛。
/// 图位封闭门（类型级保证的运行时对应物）：图名位只许 Iri/BNode/DefaultGraph，
/// 其余 kind 无论格式与策略一律报错——透传会写出非法语法
fn Serializer::append_dispatch(
  self : Serializer,
  quad : QuadEmit,
  buf : StringBuilder,
) -> Unit raise ParseError {
  // 行选择：仅带图名的行（查询语义，独立于格式）
  if self.only_named_graph && quad.g_kind is TermKind::DefaultGraph {
    return ()
  }
  match self.format {
    Quad => {
      // N-Quads：graph 照写
      self.append_terms(quad, buf)
      match quad.g_kind {
        // BNode 图名与 IRI 一样原文回写（字节保真）
        TermKind::Iri | TermKind::BNode => {
          buf.write_char(' ')
          self.append_span(quad.g_view, buf)
        }
        TermKind::DefaultGraph => ()
        // 图位封闭门：结构非法（如 Literal 塞图名位），策略再宽也不放行
        _ =>
          raise ParseError::SyntaxErr(
            "Graph term kind is not valid in graph position (only IRI/blank node/default graph)",
            (0, 0),
          )
      }
      buf.write_string(" .\n")
      ()
    }
    Triple =>
      // N-Triples：graph 字段按策略裁决
      match quad.g_kind {
        TermKind::DefaultGraph => {
          self.append_terms(quad, buf)
          buf.write_string(" .\n")
          ()
        }
        TermKind::Iri | TermKind::BNode =>
          match self.graph_policy {
            Strict =>
              raise ParseError::SyntaxErr(
                "Graph term is not representable in N-Triples (use Quad format or Drop policy)",
                (0, 0),
              )
            Drop => {
              // 有损：显式选择的 Drop
              self.append_terms(quad, buf)
              buf.write_string(" .\n")
              ()
            }
          }
        // 图位封闭门：结构非法，Strict/Drop 之外无处可落
        _ =>
          raise ParseError::SyntaxErr(
            "Graph term kind is not valid in graph position (only IRI/blank node/default graph)",
            (0, 0),
          )
      }
  }
}

///|
test "序列化: Quad 往返（BNode 原文回写 + UTF-8 字节保真）" {
  let subj = @utf8.encode("_:b0").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("\"中文 \\u00e9\"").to_array()
  let graph = @utf8.encode("<http://e.org/g>").to_array()
  let s = Serializer::new(format=Quad)
  let quad : QuadEmit = {
    s_kind: TermKind::BNode,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Literal,
    o_view: obj[:],
    g_kind: TermKind::Iri,
    g_view: graph[:],
  }
  let out = s.serialize(quad)
  assert_eq(
    out, "_:b0 <http://e.org/p> \"中文 \\u00e9\" <http://e.org/g> .\n",
  )
}

///|
test "序列化: N-Triples + Strict（默认）拒绝带图名 quad，单条/批量同阻断" {
  let subj = @utf8.encode("<http://e.org/s>").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("<http://e.org/o>").to_array()
  let graph = @utf8.encode("<http://e.org/g>").to_array()
  let quad : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::Iri,
    g_view: graph[:],
  }
  let s = Serializer::new() // 默认 Triple + Strict
  let rejected_one = try {
    let _ = s.serialize(quad)
    false
  } catch {
    _ => true
  }
  assert_true(rejected_one)
  let rejected_all = try {
    let _ = s.serialize_all([quad])
    false
  } catch {
    _ => true
  }
  assert_true(rejected_all)
}

///|
test "序列化: N-Triples + Drop 显式有损（graph 丢弃，无图名行不受影响）" {
  let subj = @utf8.encode("<http://e.org/s>").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("<http://e.org/o>").to_array()
  let graph = @utf8.encode("<http://e.org/g>").to_array()
  let named : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::Iri,
    g_view: graph[:],
  }
  let plain : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::DefaultGraph,
    g_view: pred[0:0],
  }
  let s = Serializer::new(format=Triple, graph_policy=Drop)
  let out = s.serialize_all([named, plain])
  assert_eq(
    out, "<http://e.org/s> <http://e.org/p> <http://e.org/o> .\n<http://e.org/s> <http://e.org/p> <http://e.org/o> .\n",
  )
}

///|
test "序列化: 行选择 only_named_graph 独立于格式（丢行，不是丢字段）" {
  let subj = @utf8.encode("<http://e.org/s>").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("<http://e.org/o>").to_array()
  let graph = @utf8.encode("<http://e.org/g>").to_array()
  let plain : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::DefaultGraph,
    g_view: pred[0:0],
  }
  let named : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::Iri,
    g_view: graph[:],
  }
  let s = Serializer::new(format=Quad, only_named_graph=true)
  let out = s.serialize_all([plain, named])
  assert_eq(
    out, "<http://e.org/s> <http://e.org/p> <http://e.org/o> <http://e.org/g> .\n",
  )
}

///|
test "序列化: PrefName 不可达不变量（报错而非透传非法语法）" {
  let subj = @utf8.encode("ex:name").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("<http://e.org/o>").to_array()
  let quad : QuadEmit = {
    s_kind: TermKind::PrefName,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::DefaultGraph,
    g_view: pred[0:0],
  }
  let s = Serializer::new(format=Quad)
  let rejected = try {
    let _ = s.serialize(quad)
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "图位封闭门: Literal 塞图名位必须报错（Quad/Triple 同拒，Drop 不放行）" {
  let subj = @utf8.encode("<http://e.org/s>").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("<http://e.org/o>").to_array()
  let lit = @utf8.encode("\"x\"").to_array()
  let bad : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Iri,
    o_view: obj[:],
    g_kind: TermKind::Literal,
    g_view: lit[:],
  }
  // Quad 格式：照写路径上的结构门
  let rejected_quad = try {
    let _ = Serializer::new(format=Quad).serialize(bad)
    false
  } catch {
    _ => true
  }
  assert_true(rejected_quad)
  // Triple 格式：Drop 策略也越不过结构门（有损选择 ≠ 结构放行）
  let rejected_drop = try {
    let _ = Serializer::new(format=Triple, graph_policy=Drop).serialize(bad)
    false
  } catch {
    _ => true
  }
  assert_true(rejected_drop)
}
