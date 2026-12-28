// ===== 门面格式化入口：结构化四元组 → 五语法文本 =====
// 结构化词项先按 N-Triples 词形重编（IRIREF / BLANK_NODE_LABEL / STRING_LITERAL_QUOTE
// + 后缀 / 引用三元组壳），落一块 arena 缓冲后取视图装 QuadEmit，再交内部序列化器：
// 展开形 Turtle / TriG（TrigSerializer）、人读形（TurtlePrettySerializer）、
// N-Triples / N-Quads（@nquads.Serializer）、N3（N3Serializer）。
// 词法合法性复用 gen_nquads 的验证原语（IRI 体 / 空白节点标签 / langtag）——
// 非法词项抛词项错，不静默降级。

///|
/// 重编产物的槽位账：种类 + arena 内 span（视图在 arena 写完后统一物化）
priv struct EncodedQuad {
  s_kind : @nquads.TermKind
  s : @nquads.Span
  p : @nquads.Span
  o_kind : @nquads.TermKind
  o : @nquads.Span
  g_kind : @nquads.TermKind
  g : @nquads.Span
}

///|
/// 内部 ParseError 的消息文本
fn internal_message(err : @nquads.ParseError) -> String {
  match err {
    @nquads.ParseError::StructSyntaxErr(message, _, _) => message
    @nquads.ParseError::SyntaxErr(message, _) => message
    @nquads.ParseError::ValidationErr(message) => message
    @nquads.ParseError::IriErr(message) => message
  }
}

///|
/// 字节缓冲追加：String 按 UTF-8 逐字节落盘
fn push_text(arena : Array[Byte], text : String) -> Unit {
  let bytes = @utf8.encode(text)
  for i in 0..<bytes.length() {
    arena.push(bytes[i])
  }
}

///|
/// IRIREF 词形校验：arena[start:] 须为 `<…>` 且体部无禁字符 / 裸 UCHAR
/// （@nquads.validate_iri_body 同口径）
fn validate_iriref(
  arena : Array[Byte],
  start : Int32,
) -> Unit raise MoonttlError {
  let len = arena.length() - start
  if len < 3 {
    raise MoonttlError::Term(message="IRI must not be empty")
  }
  // IRIREF 字符域另排除裸 `<` `>`（管线内由词法定界天然排除，重编路径须显式拒）
  let body_start = start + 1
  let body_end = arena.length() - 1
  for i in body_start..<body_end {
    if arena[i] == b'<' || arena[i] == b'>' {
      raise MoonttlError::Term(
        message="invalid IRI: raw '<' or '>' in IRI body",
      )
    }
  }
  @nquads.validate_iri_body(arena[start:], 0, 1, len) catch {
    e => raise MoonttlError::Term(message="invalid IRI: \{internal_message(e)}")
  }
}

///|
/// 字符串的码点序列（UTF-16 单元 → 标量值；孤立代理原样出账，由调用方裁决）
fn code_points(text : String) -> Array[Int32] {
  let points : Array[Int32] = []
  let n = text.length()
  let mut i = 0
  while i < n {
    let unit = text[i].to_int()
    if unit >= 0xD800 && unit <= 0xDBFF && i + 1 < n {
      let low = text[i + 1].to_int()
      if low >= 0xDC00 && low <= 0xDFFF {
        points.push(0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00))
        i = i + 2
        continue
      }
    }
    points.push(unit)
    i = i + 1
  }
  points
}

///|
/// PN_CHARS_BASE（Turtle / N-Triples 共用码点域）
fn is_pn_chars_base(cp : Int32) -> Bool {
  (cp >= 0x41 && cp <= 0x5A) ||
  (cp >= 0x61 && cp <= 0x7A) ||
  (cp >= 0xC0 && cp <= 0xD6) ||
  (cp >= 0xD8 && cp <= 0xF6) ||
  (cp >= 0xF8 && cp <= 0x2FF) ||
  (cp >= 0x370 && cp <= 0x37D) ||
  (cp >= 0x37F && cp <= 0x1FFF) ||
  (cp >= 0x200C && cp <= 0x200D) ||
  (cp >= 0x2070 && cp <= 0x218F) ||
  (cp >= 0x2C00 && cp <= 0x2FEF) ||
  (cp >= 0x3001 && cp <= 0xD7FF) ||
  (cp >= 0xF900 && cp <= 0xFDCF) ||
  (cp >= 0xFDF0 && cp <= 0xFFFD) ||
  (cp >= 0x10000 && cp <= 0xEFFFF)
}

///|
/// PN_CHARS_U（RDF 1.2 起含 `:`）
fn is_pn_chars_u(cp : Int32) -> Bool {
  is_pn_chars_base(cp) || cp == 0x5F || cp == 0x3A
}

///|
fn is_digit(cp : Int32) -> Bool {
  cp >= 0x30 && cp <= 0x39
}

///|
/// PN_CHARS（不含 `.`）
fn is_pn_chars(cp : Int32) -> Bool {
  is_pn_chars_u(cp) ||
  cp == 0x2D ||
  is_digit(cp) ||
  cp == 0xB7 ||
  (cp >= 0x300 && cp <= 0x36F) ||
  (cp >= 0x203F && cp <= 0x2040)
}

///|
/// BLANK_NODE_LABEL 全量校验：`_:` 之外的首字符 = PN_CHARS_U | 数字；体 = PN_CHARS | `.`；
/// 尾字符不为 `.`。（管线的 validate_bnode 只查前缀 / 首字符 / 尾点——词法定界兜住
/// 体部；门面收任意字符串，体部在此补全）
fn validate_bnode_label_text(label : String) -> Unit raise MoonttlError {
  let points = code_points(label)
  if points.length() == 0 {
    raise MoonttlError::Term(message="blank node label must not be empty")
  }
  let first = points[0]
  if !(is_pn_chars_u(first) || is_digit(first)) {
    raise MoonttlError::Term(
      message="blank node label must start with a letter, digit, '_' or ':'",
    )
  }
  if points[points.length() - 1] == 0x2E {
    raise MoonttlError::Term(message="blank node label must not end with '.'")
  }
  for cp in points {
    if !(is_pn_chars(cp) || cp == 0x2E) {
      raise MoonttlError::Term(
        message="blank node label contains a character outside PN_CHARS",
      )
    }
  }
}

///|
/// N3 VARNAME 校验：首字符 PN_CHARS_U | 数字；其余 = VARNAME 码点域（无 `.` 无 `-`）
fn validate_variable_name(name : String) -> Unit raise MoonttlError {
  let points = code_points(name)
  if points.length() == 0 {
    raise MoonttlError::Term(message="variable name must not be empty")
  }
  let first = points[0]
  if !(is_pn_chars_u(first) || is_digit(first)) {
    raise MoonttlError::Term(
      message="variable name must start with a letter, digit, '_' or ':'",
    )
  }
  for cp in points {
    let ok = is_pn_chars_u(cp) ||
      is_digit(cp) ||
      cp == 0xB7 ||
      (cp >= 0x300 && cp <= 0x36F) ||
      (cp >= 0x203F && cp <= 0x2040)
    if !ok {
      raise MoonttlError::Term(
        message="variable name contains a character outside VARNAME",
      )
    }
  }
}

///|
/// 绝对 IRI 判定（scheme = ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ) ":"）；
/// 结构化词项里的 IRI 已是解析产物，相对引用只可能来自调用方笔误
fn has_scheme(iri : String) -> Bool {
  let bytes = @utf8.encode(iri)
  let n = bytes.length()
  let first = if n > 0 { bytes[0].to_int() } else { 0 }
  let alpha = (first >= 0x41 && first <= 0x5A) ||
    (first >= 0x61 && first <= 0x7A)
  if !alpha {
    return false
  }
  let mut i = 1
  while i < n {
    let c = bytes[i]
    if c == b':' {
      return true
    }
    let alnum = (c >= b'a' && c <= b'z') ||
      (c >= b'A' && c <= b'Z') ||
      (c >= b'0' && c <= b'9')
    if !(alnum || c == b'+' || c == b'-' || c == b'.') {
      return false
    }
    i = i + 1
  }
  false
}

///|
/// 字面量重编：`"词形"` + 后缀（`@lang[--ltr|--rtl]` / `^^<datatype>`；xsd:string 无后缀）。
/// 词形转义：ECHAR 五控制符 + `"` + `\`（其余原样，UTF-8 直出）
fn encode_literal(
  lit : Literal,
  arena : Array[Byte],
) -> Unit raise MoonttlError {
  match (lit.language, lit.direction) {
    (None, Some(_)) =>
      raise MoonttlError::Term(
        message="literal direction requires a language tag",
      )
    _ => ()
  }
  match lit.language {
    Some(tag) => {
      let _ = @nquads.LanguageTag::parse(tag) catch {
        _ => raise MoonttlError::Term(message="invalid language tag: \{tag}")
      }
    }
    None => ()
  }
  let buf = StringBuilder()
  buf.write_char('"')
  for cp in code_points(lit.value) {
    if cp >= 0xD800 && cp <= 0xDFFF {
      raise MoonttlError::Term(
        message="literal value contains an unpaired surrogate",
      )
    }
    if cp == 0x09 {
      buf.write_string("\\t")
    } else if cp == 0x0A {
      buf.write_string("\\n")
    } else if cp == 0x0D {
      buf.write_string("\\r")
    } else if cp == 0x08 {
      buf.write_string("\\b")
    } else if cp == 0x0C {
      buf.write_string("\\f")
    } else if cp == 0x22 {
      buf.write_string("\\\"")
    } else if cp == 0x5C {
      buf.write_string("\\\\")
    } else {
      buf.write_char(cp.unsafe_to_char())
    }
  }
  buf.write_char('"')
  match lit.language {
    Some(tag) => {
      buf.write_char('@')
      buf.write_string(tag)
      match lit.direction {
        Some(BaseDirection::Ltr) => buf.write_string("--ltr")
        Some(BaseDirection::Rtl) => buf.write_string("--rtl")
        None => ()
      }
    }
    None =>
      if lit.datatype != xsd_string {
        if !has_scheme(lit.datatype) {
          raise MoonttlError::Term(
            message="literal datatype must be an absolute IRI: \{lit.datatype}",
          )
        }
        buf.write_string("^^<")
        buf.write_string(lit.datatype)
        buf.write_char('>')
      }
  }
  push_text(arena, buf.to_string())
}

///|
/// 词项重编 → (物化种类, arena 内 span)
fn encode_term(
  term : Term,
  arena : Array[Byte],
) -> (@nquads.TermKind, @nquads.Span) raise MoonttlError {
  let start = arena.length()
  let kind : @nquads.TermKind = match term {
    Term::Iri(iri) => {
      if !has_scheme(iri) {
        raise MoonttlError::Term(
          message="IRI must be absolute (scheme required): \{iri}",
        )
      }
      push_text(arena, "<")
      push_text(arena, iri)
      push_text(arena, ">")
      validate_iriref(arena, start)
      @nquads.TermKind::Iri
    }
    Term::BlankNode(label) => {
      validate_bnode_label_text(label)
      push_text(arena, "_:")
      push_text(arena, label)
      @nquads.TermKind::BNode
    }
    Term::Literal(lit) => {
      encode_literal(lit, arena)
      @nquads.TermKind::Literal
    }
    Term::TripleTerm(triple) => {
      push_text(arena, "<<( ")
      let _ = encode_term(triple.subject, arena)
      push_text(arena, " ")
      let _ = encode_term(triple.predicate, arena)
      push_text(arena, " ")
      let _ = encode_term(triple.object, arena)
      push_text(arena, " )>>")
      @nquads.TermKind::TripleTerm
    }
    Term::Variable(name) => {
      validate_variable_name(name)
      push_text(arena, "?")
      push_text(arena, name)
      @nquads.TermKind::Variable
    }
  }
  (kind, (start, arena.length() - start))
}

///|
/// 四元组重编：谓语位须 IRI；图名位须 IRI / 空白节点（缺省 = 默认图标记 + 空 span）
fn encode_quad(
  quad : Quad,
  arena : Array[Byte],
) -> EncodedQuad raise MoonttlError {
  let (s_kind, s) = encode_term(quad.subject, arena)
  let (p_kind, p) = encode_term(quad.predicate, arena)
  if !(p_kind is @nquads.TermKind::Iri) {
    raise MoonttlError::Term(message="predicate must be an IRI")
  }
  let (o_kind, o) = encode_term(quad.object, arena)
  let (g_kind, g) = match quad.graph {
    None => (@nquads.TermKind::DefaultGraph, (0, 0))
    Some(term) => {
      let (kind, span) = encode_term(term, arena)
      let name_ok = kind is @nquads.TermKind::Iri ||
        kind is @nquads.TermKind::BNode
      if !name_ok {
        raise MoonttlError::Term(
          message="graph name must be an IRI or a blank node",
        )
      }
      (kind, span)
    }
  }
  { s_kind, s, p, o_kind, o, g_kind, g, }
}

///|
/// 内部序列化器分派（错误域 = 内部 ParseError，由调用方翻译）
fn internal_format(
  syntax : Syntax,
  pretty : Bool,
  prefixes : Array[(String, String)],
  emits : Array[@nquads.QuadEmit],
) -> String raise @nquads.ParseError {
  match syntax {
    Turtle =>
      if pretty {
        @trig.TurtlePrettySerializer::new(
          format=@trig.TrigFormat::Turtle,
          prefixes~,
        ).serialize(emits)
      } else {
        @trig.TrigSerializer::new(format=@trig.TrigFormat::Turtle).serialize(
          emits,
        )
      }
    TriG =>
      if pretty {
        @trig.TurtlePrettySerializer::new(
          format=@trig.TrigFormat::TriG,
          prefixes~,
        ).serialize(emits)
      } else {
        @trig.TrigSerializer::new(format=@trig.TrigFormat::TriG).serialize(
          emits,
        )
      }
    NTriples =>
      @nquads.Serializer::new(format=@nquads.SerializeFormat::Triple).serialize_all(
        emits,
      )
    NQuads =>
      @nquads.Serializer::new(format=@nquads.SerializeFormat::Quad).serialize_all(
        emits,
      )
    N3 => @n3.N3Serializer::new().serialize(emits)
  }
}

///|
/// 结构化四元组 → 给定语法的文本。
///
/// - **展开形**（缺省；`pretty=false`）：全 IRI、N-Triples 词形、规范交换形——Turtle / TriG
///   走 `TrigSerializer`，N-Triples / N-Quads 走 `@nquads.Serializer`，N3 走 `N3Serializer`。
///   数值 / 布尔写成带数据类型的字面量（`1` → `"1"^^xsd:integer`）。
/// - **人读形**（`pretty=true`，仅 Turtle / TriG）：前缀缩写 + 主语分组 + 谓词行 +
///   `a` 缩写 + 集合糖 + bnode 内联（`TurtlePrettySerializer`；糖只落主语块的末谓词位，
///   其余结构宾语降级为标签块——合成标签形如 `_:genid<偏移>`）。`prefixes` = 前缀表
///   `(名, IRI)`，名不带冒号、IRI 不带尖括号。
/// - **适用面**（无损保证，越界即抛 `MoonttlError::Term`，不静默丢图名 / 变量）：
///   带图名只能走 TriG / N-Quads；含变量（`Term::Variable`）只能走 N3。
/// - **词法校验**：IRI 须绝对且体部无 IRIREF 禁字符；空白节点标签按 BLANK_NODE_LABEL
///   全量校验；变量名按 VARNAME；语言标签按 BCP 47（`@nquads.LanguageTag`）；方向
///   须配语言标签；数据类型须绝对 IRI。词形重编：控制符 / 引号 / 反斜杠转义，其余
///   UTF-8 直出。
///
/// # Example
/// ```mbt check
/// test {
///   let quads = @moonttl.parse_turtle(
///     "@prefix ex: <http://e/> .\nex:s ex:p ex:o .",
///   )
///   inspect(
///     @moonttl.format(quads, syntax=@moonttl.Syntax::NTriples),
///     content="<http://e/s> <http://e/p> <http://e/o> .\n",
///   )
/// }
/// ```
pub fn format(
  quads : Array[Quad],
  syntax~ : Syntax = Turtle,
  prefixes~ : Array[(String, String)] = [],
  pretty~ : Bool = false,
) -> String raise MoonttlError {
  if pretty && !(syntax is Turtle) && !(syntax is TriG) {
    raise MoonttlError::Term(
      message="pretty output is only available for Turtle and TriG",
    )
  }
  let arena : Array[Byte] = []
  let encoded : Array[EncodedQuad] = []
  for quad in quads {
    encoded.push(encode_quad(quad, arena))
  }
  // 视图在 arena 写完后统一物化（先取视图再追加 = 越界被钳成空视图）
  let view = arena[:]
  let emits : Array[@nquads.QuadEmit] = encoded.map(fn(e) {
    {
      s_kind: e.s_kind,
      s_view: view[e.s.0:e.s.0 + e.s.1],
      predicate: view[e.p.0:e.p.0 + e.p.1],
      o_kind: e.o_kind,
      o_view: view[e.o.0:e.o.0 + e.o.1],
      g_kind: e.g_kind,
      g_view: if e.g.1 == 0 {
        view[0:0]
      } else {
        view[e.g.0:e.g.0 + e.g.1]
      },
    }
  })
  internal_format(syntax, pretty, prefixes, emits) catch {
    e =>
      raise MoonttlError::Term(message="cannot format: \{internal_message(e)}")
  }
}
