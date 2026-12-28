// ===== 门面解析入口：五语法 → 结构化四元组 =====
// 管线复用（不新造语义）：Turtle / TriG / N3 走各自引擎 → 切片解析器 → 逐 quad 物化
// → 解码；N-Triples / N-Quads 走 gen_nquads 严格档（验证在组装层，错误自带 span）。
// 错误面：内部 ParseError 的 (offset, len) span 翻译成 1 基行列；物化层的无位置
// ValidationErr 用所属 quad 的起点定位。parse_* 抛**首个**（偏移最小）错；check 回全部。

///|
/// 门面错误：解析错（带定位；定位不明时 line / column / offset 为 0 或 -1）
/// 与词项错（数据模型非法 / 格式化侧不变量破坏）
#derive(Debug, Eq)
pub(all) suberror MoonttlError {
  Parse(message~ : String, line~ : Int32, column~ : Int32, offset~ : Int32)
  Term(message~ : String)
}

///|
pub impl Show for MoonttlError with fn output(
  self : MoonttlError,
  logger : &Logger,
) -> Unit {
  match self {
    Parse(message~, line~, column~, offset~) =>
      if line > 0 {
        logger.write_string("line \{line}, column \{column}: \{message}")
      } else {
        logger.write_string("\{message} (offset \{offset})")
      }
    Term(message~) => logger.write_string(message)
  }
}

///|
// W18（工具链 0.1.20260920 起 `implicit_impl_as_method` 弃用）：trait 方法显式提升。
pub extend MoonttlError with Show::{output, to_string}

///|
/// 语法档位：`format` 的输出开关 / `check` 的输入开关
#derive(Debug, Eq)
pub(all) enum Syntax {
  Turtle
  TriG
  NTriples
  NQuads
  N3
}

///|
/// 字节偏移 → 1 基 (行, 列)；列按 Unicode 码点计。越界 / 负偏移 = (0, 0)
fn locate(data : ArrayView[Byte], offset : Int32) -> (Int32, Int32) {
  if offset < 0 || offset > data.length() {
    return (0, 0)
  }
  let mut line = 1
  let mut line_start = 0
  for i in 0..<offset {
    if data[i] == b'\n' {
      line = line + 1
      line_start = i + 1
    }
  }
  let mut column = 1
  for i in line_start..<offset {
    // 非 UTF-8 续字节 = 一个码点
    if (data[i] & b'\xC0') != b'\x80' {
      column = column + 1
    }
  }
  (line, column)
}

///|
/// 内部 ParseError → 门面解析错：span 起点为偏移；无位置变体 / (0,0) span
/// 回落调用方给的 quad 起点（未知 = -1）
fn parse_issue(
  data : ArrayView[Byte],
  err : @nquads.ParseError,
  fallback_offset : Int32,
) -> MoonttlError {
  let (message, span_offset) = match err {
    @nquads.ParseError::StructSyntaxErr(message, _, (off, len)) =>
      (message, if off == 0 && len == 0 { -1 } else { off })
    @nquads.ParseError::SyntaxErr(message, (off, len)) =>
      (message, if off == 0 && len == 0 { -1 } else { off })
    @nquads.ParseError::ValidationErr(message) => (message, -1)
    @nquads.ParseError::IriErr(message) => (message, -1)
  }
  let offset = if span_offset >= 0 { span_offset } else { fallback_offset }
  let (line, column) = locate(data, offset)
  MoonttlError::Parse(message~, line~, column~, offset~)
}

///|
/// 解码期的词项错 → 配上 quad 起点的解析错
fn decode_issue(
  data : ArrayView[Byte],
  err : MoonttlError,
  offset : Int32,
) -> MoonttlError {
  match err {
    MoonttlError::Term(message~) => {
      let (line, column) = locate(data, offset)
      MoonttlError::Parse(message~, line~, column~, offset~)
    }
    other => other
  }
}

///|
/// quad 起点 = 各槽 span 的最小非负偏移（合成槽为负偏移，不计；全无 = -1）
fn quad_span_start(
  s : @nquads.Span,
  p : @nquads.Span,
  o : @nquads.Span,
  g : @nquads.Span?,
) -> Int32 {
  let mut start = -1
  for cand in [s.0, p.0, o.0] {
    if cand >= 0 && (start < 0 || cand < start) {
      start = cand
    }
  }
  match g {
    Some((off, _)) => if off >= 0 && (start < 0 || off < start) { start = off }
    None => ()
  }
  start
}

///|
fn issue_offset(issue : MoonttlError) -> Int32 {
  match issue {
    MoonttlError::Parse(offset~, ..) => offset
    MoonttlError::Term(_) => -1
  }
}

///|
/// 诊断排序：偏移升序（定位不明者殿后），并列保产生序（稳定插入排序）
fn sorted_issues(issues : Array[MoonttlError]) -> Array[MoonttlError] {
  let ordered : Array[MoonttlError] = []
  for issue in issues {
    let at = issue_offset(issue)
    let mut k = ordered.length()
    while k > 0 && issue_offset(ordered[k - 1]) > at {
      k = k - 1
    }
    ordered.insert(k, issue)
  }
  ordered
}

///|
/// 外部 base（空串 = 无）
fn base_option(base : String) -> String? {
  if base == "" {
    None
  } else {
    Some(base)
  }
}

///|
/// 语句身份键 = 四槽 span 起点（图名缺省 = -1）：两档同引擎同组装，同一 quad 的键相同
fn span_key(
  s : @nquads.Span,
  p : @nquads.Span,
  o : @nquads.Span,
  g : @nquads.Span?,
) -> (Int32, Int32, Int32, Int32) {
  (
    s.0,
    p.0,
    o.0,
    match g {
      Some((off, _)) => off
      None => -1
    },
  )
}

///|
/// 内部错 span 起点；无位置变体 = -1
fn error_offset(err : @nquads.ParseError) -> Int32 {
  let (off, len) = err.to_span()
  if off == 0 && len == 0 {
    -1
  } else {
    off
  }
}

///|
/// Turtle / TriG 全链：严格档组装层 + 宽松档物化层 → 解码。
/// 组装层轻验（未声明前缀 / 相对 IRI / 词法面）只在严格档跑，其错误带 **token 级 span**
/// ——诊断取严格档的；quad 产物取宽松档（套件 runner 同口径），但严格档拒收的语句
/// 不再物化（其无位置的物化错与轻验错是同一问题，免得一条错报两遍）。
/// 深验（转义 / langtag / 数据类型）只在物化层，错误无位置——回落所属语句起点
fn run_trig(
  text : String,
  dialect : @trig.TrigDialect,
  base : String,
) -> (Array[Quad], Array[MoonttlError]) {
  let data = @utf8.encode(text).to_array()
  let view = data[:]
  let strict = @trig.TrigSliceParser::new(
    @trig.TrigEngine::from_bytes(data, dialect~),
    view,
  )
  let (accepted, strict_errors) = strict.parse_all()
  let accepted_keys = accepted.map(fn(span) {
    span_key(span.s, span.p, span.o, span.g)
  })
  let slice = @trig.TrigSliceParser::new(
    @trig.TrigEngine::from_bytes(data, dialect~),
    view,
    lenient=true,
  )
  let (spans, parse_errors) = slice.parse_all()
  let mat = @trig.TrigMaterializer::new(
    view,
    slice.prefixes(),
    bases=slice.bases(),
    base_fallback=base_option(base),
  )
  let quads : Array[Quad] = []
  let issues : Array[MoonttlError] = []
  let reported : Array[String] = []
  for err in strict_errors {
    issues.push(parse_issue(view, err, -1))
    reported.push("\{error_offset(err)}:\{err.message()}")
  }
  // 引擎级错两档同源：严格档未收讫的才补（同错免报两遍）
  for err in parse_errors {
    let key = "\{error_offset(err)}:\{err.message()}"
    if !reported.contains(key) {
      issues.push(parse_issue(view, err, -1))
    }
  }
  for span in spans {
    if !accepted_keys.contains(span_key(span.s, span.p, span.o, span.g)) {
      continue
    }
    let at = quad_span_start(span.s, span.p, span.o, span.g)
    let mut failure : @nquads.ParseError? = None
    let rows = mat.materialize_quad(span) catch {
      e => {
        failure = Some(e)
        []
      }
    }
    match failure {
      Some(err) => {
        issues.push(parse_issue(view, err, at))
        continue
      }
      None => ()
    }
    for row in rows {
      let quad = decode_quad(row) catch {
        e => {
          issues.push(decode_issue(view, e, at))
          continue
        }
      }
      quads.push(quad)
    }
  }
  (quads, issues)
}

///|
/// N-Triples / N-Quads 全链：gen_nquads 严格档（组装层验证，错误自带 span）。
/// 第三个返回值 = 带图名 label 的 quad 数（N-Triples 档据此拒收）
fn run_nquads(text : String) -> (Array[Quad], Array[MoonttlError], Int32) {
  let data = @utf8.encode(text).to_array()
  let view = data[:]
  let engine = @nquads.NQuadsEngine::from_bytes(data)
  let slice = @nquads.SliceParser::new(engine, view, lenient=false)
  let (spans, parse_errors) = slice.parse_all()
  let (rows, materialize_errors) = @nquads.materialize_all(spans)
  let quads : Array[Quad] = []
  let issues : Array[MoonttlError] = []
  for err in parse_errors {
    issues.push(parse_issue(view, err, -1))
  }
  for err in materialize_errors {
    issues.push(parse_issue(view, err, -1))
  }
  let at = 0
  for row in rows {
    let quad = decode_quad(row) catch {
      e => {
        issues.push(decode_issue(view, e, at))
        continue
      }
    }
    quads.push(quad)
  }
  let mut labeled = 0
  for span in spans {
    match span.graph {
      Some(_) => labeled = labeled + 1
      None => ()
    }
  }
  (quads, issues, labeled)
}

///|
/// N3 全链（两档分工同 run_trig）：N3Engine → 严格档轻验诊断 + 宽松档物化 → 解码。
/// 变量 `?x` 落 Term::Variable；公式词项（GraphTerm）超出本门面词项模型，报词项错
fn run_n3(text : String, base : String) -> (Array[Quad], Array[MoonttlError]) {
  let data = @utf8.encode(text).to_array()
  let view = data[:]
  let strict = @n3.N3SliceParser::new(@n3.N3Engine::from_bytes(data), view)
  let (accepted, strict_errors) = strict.parse_all()
  let accepted_keys = accepted.map(fn(span) {
    span_key(span.s, span.p, span.o, span.g)
  })
  let slice = @n3.N3SliceParser::new(
    @n3.N3Engine::from_bytes(data),
    view,
    lenient=true,
  )
  let (spans, parse_errors) = slice.parse_all()
  let mat = @n3.N3Materializer::new(
    view,
    slice.prefixes(),
    bases=slice.bases(),
    base_fallback=base_option(base),
  )
  let quads : Array[Quad] = []
  let issues : Array[MoonttlError] = []
  let reported : Array[String] = []
  for err in strict_errors {
    issues.push(parse_issue(view, err, -1))
    reported.push("\{error_offset(err)}:\{err.message()}")
  }
  for err in parse_errors {
    let key = "\{error_offset(err)}:\{err.message()}"
    if !reported.contains(key) {
      issues.push(parse_issue(view, err, -1))
    }
  }
  for span in spans {
    if !accepted_keys.contains(span_key(span.s, span.p, span.o, span.g)) {
      continue
    }
    let at = quad_span_start(span.s, span.p, span.o, span.g)
    let mut failure : @nquads.ParseError? = None
    let rows = mat.materialize_quad(span) catch {
      e => {
        failure = Some(e)
        []
      }
    }
    match failure {
      Some(err) => {
        issues.push(parse_issue(view, err, at))
        continue
      }
      None => ()
    }
    for row in rows {
      let quad = decode_quad(row) catch {
        e => {
          issues.push(decode_issue(view, e, at))
          continue
        }
      }
      quads.push(quad)
    }
  }
  (quads, issues)
}

///|
/// 五语法分发（check 口径：全部诊断按偏移排序）
fn run(
  text : String,
  syntax : Syntax,
  base : String,
) -> (Array[Quad], Array[MoonttlError]) {
  let (quads, issues) = match syntax {
    Turtle => run_trig(text, @trig.TrigDialect::Turtle, base)
    TriG => run_trig(text, @trig.TrigDialect::TriG, base)
    N3 => run_n3(text, base)
    NQuads => {
      let (nq, nq_issues, _) = run_nquads(text)
      (nq, nq_issues)
    }
    NTriples => {
      let (nq, nq_issues, labeled) = run_nquads(text)
      if labeled > 0 {
        nq_issues.push(
          MoonttlError::Parse(
            message="graph label is not allowed in N-Triples (use parse_nquads)",
            line=0,
            column=0,
            offset=-1,
          ),
        )
      }
      (nq, nq_issues)
    }
  }
  (quads, sorted_issues(issues))
}

///|
/// 全部诊断清空则放行四元组，否则抛首个（偏移最小）错
fn finish(
  result : (Array[Quad], Array[MoonttlError]),
) -> Array[Quad] raise MoonttlError {
  let (quads, issues) = result
  if issues.length() > 0 {
    raise issues[0]
  }
  quads
}

///|
/// 解析 Turtle 文本 → 四元组（图名位恒为默认图）。
///
/// `base` = 解析相对 IRI 的基准（文档内 `@base` / `BASE` 优先；两者皆无而出现
/// 相对 IRI 即报错）。前缀名已展开为绝对 IRI，字面量转义已解码，数值 / 布尔
/// 已展为带数据类型的字面量，空白节点标签原样保留（`[ … ]` / 集合的匿名节点
/// 由物化层合成标签）。语法 / 语义任一环出错即抛**首个**错（带 1 基行列）；
/// 要一次收齐全部诊断用 `check`。
///
/// # Example
/// ```mbt check
/// test {
///   let quads = @moonttl.parse_turtle(
///     "@prefix ex: <http://e/> .\nex:s ex:p \"v\"@en .",
///   )
///   inspect(quads.length(), content="1")
///   assert_eq(quads[0].subject, @moonttl.Term::Iri("http://e/s"))
///   assert_eq(
///     quads[0].object,
///     @moonttl.Term::Literal(@moonttl.Literal::lang(value="v", language="en")),
///   )
///   assert_eq(quads[0].graph, None)
/// }
/// ```
pub fn parse_turtle(
  text : String,
  base~ : String = "",
) -> Array[Quad] raise MoonttlError {
  finish(run(text, Turtle, base))
}

///|
/// 解析 TriG 文本 → 四元组（图名位 = IRI / 空白节点，默认图 = `None`）。
/// `base` 语义同 `parse_turtle`。
///
/// # Example
/// ```mbt check
/// test {
///   let quads = @moonttl.parse_trig(
///     "<http://e/g> { <http://e/s> <http://e/p> <http://e/o> . }",
///   )
///   inspect(quads.length(), content="1")
///   assert_eq(quads[0].graph, Some(@moonttl.Term::Iri("http://e/g")))
/// }
/// ```
pub fn parse_trig(
  text : String,
  base~ : String = "",
) -> Array[Quad] raise MoonttlError {
  finish(run(text, TriG, base))
}

///|
/// 解析 N-Triples 文本 → 四元组（图名位恒为默认图；出现图名即报错）。
///
/// # Example
/// ```mbt check
/// test {
///   let quads = @moonttl.parse_ntriples(
///     "<http://e/s> <http://e/p> \"1\"^^<http://www.w3.org/2001/XMLSchema#integer> .",
///   )
///   inspect(quads.length(), content="1")
///   assert_eq(
///     quads[0].object,
///     @moonttl.Term::Literal(
///       @moonttl.Literal::typed(
///         value="1",
///         datatype="http://www.w3.org/2001/XMLSchema#integer",
///       ),
///     ),
///   )
/// }
/// ```
pub fn parse_ntriples(text : String) -> Array[Quad] raise MoonttlError {
  finish(run(text, NTriples, ""))
}

///|
/// 解析 N-Quads 文本 → 四元组（图名位 = IRI / 空白节点，默认图 = `None`）。
///
/// # Example
/// ```mbt check
/// test {
///   let quads = @moonttl.parse_nquads("_:s <http://e/p> \"x\" <http://e/g> .")
///   inspect(quads.length(), content="1")
///   assert_eq(quads[0].subject, @moonttl.Term::BlankNode("s"))
///   assert_eq(quads[0].graph, Some(@moonttl.Term::Iri("http://e/g")))
/// }
/// ```
pub fn parse_nquads(text : String) -> Array[Quad] raise MoonttlError {
  finish(run(text, NQuads, ""))
}

///|
/// 解析 N3 文本 → 四元组（RDF 兼容子集 + 变量：`?x` 落 `Term::Variable`；
/// 公式词项 `{ … }` 超出本门面词项模型，报解析错——需要公式语义走 `gen_n3v2` 原生面）。
/// `base` 语义同 `parse_turtle`。
///
/// # Example
/// ```mbt check
/// test {
///   let quads = @moonttl.parse_n3("@prefix : <http://e/> .\n?s :p :o .")
///   inspect(quads.length(), content="1")
///   assert_eq(quads[0].subject, @moonttl.Term::Variable("s"))
/// }
/// ```
pub fn parse_n3(
  text : String,
  base~ : String = "",
) -> Array[Quad] raise MoonttlError {
  finish(run(text, N3, base))
}

///|
/// 体检：返回文本在给定语法下的**全部**诊断（按偏移升序；定位不明者殿后）。
/// 空数组 = 合法文档。编辑器 / CI `--check` 场景用；`parse_*` 只抛首个错
///
/// # Example
/// ```mbt check
/// test {
///   let issues = @moonttl.check(
///     "@prefix : <http://e/> .\n:s :p \"a\nb\" .\n:s :q ex:missing .",
///     syntax=@moonttl.Syntax::Turtle,
///   )
///   inspect(issues.length(), content="2")
///   inspect(
///     issues[0].to_string(),
///     content="line 2, column 9: Raw line break in short string literal",
///   )
///   inspect(issues[1].to_string(), content="line 4, column 7: Undeclared prefix")
/// }
/// ```
pub fn check(
  text : String,
  syntax~ : Syntax = Turtle,
  base~ : String = "",
) -> Array[MoonttlError] {
  let (_, issues) = run(text, syntax, base)
  issues
}
