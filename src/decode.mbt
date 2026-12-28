// ===== 门面解码：物化产物 QuadEmit（序列化文本视图）→ 结构化词项 =====
// 前提：流到这里的 emit 已过深验门（转义合法 / langtag 合法 / IRI 绝对且包裹），
// 本件只做"文本 → 数据"的逆向搬运；遇到不变量破坏（残留前缀名 / 公式词项 /
// 壳成分数不对）抛词项错，由调用方配上 quad 位置。

///|
/// 字节视图 → String（UTF-8 整体解码；严禁逐字节 to_char——多字节会被双重编码）
fn view_text(view : ArrayView[Byte]) -> String {
  @utf8.decode_lossy(Bytes::from_array(view))
}

///|
/// 空白字节（WS ::= #x20 | #x9 | #xD | #xA）
fn is_blank_byte(b : Byte) -> Bool {
  b == b' ' || b == b'\t' || b == b'\r' || b == b'\n'
}

///|
/// 十六进制码元数值（0-9 / a-f / A-F；非十六进制 = -1）。
/// ASCII 数值比较（Char 范围模式不可靠）
fn hex_value(c : Char) -> Int32 {
  let n = c.to_int()
  if n >= 48 && n <= 57 {
    n - 48
  } else if n >= 97 && n <= 102 {
    n - 87
  } else if n >= 65 && n <= 70 {
    n - 55
  } else {
    -1
  }
}

///|
/// 字面量词形解码：ECHAR（\t \b \n \r \f \" \' \\）与 UCHAR（\uXXXX / \UXXXXXXXX）
/// → 码点；无转义直通。非法形态（深验门已拦）原样保留，不中断
fn unescape_literal(body : ArrayView[Byte]) -> String {
  let raw = view_text(body)
  if !raw.contains("\\") {
    return raw
  }
  let units = raw.to_array()
  let n = units.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let c = units[i]
    if c != '\\' || i + 1 >= n {
      buf.write_char(c)
      i = i + 1
      continue
    }
    let e = units[i + 1]
    if e == 't' {
      buf.write_char('\t')
      i = i + 2
    } else if e == 'b' {
      buf.write_char('\u{08}')
      i = i + 2
    } else if e == 'n' {
      buf.write_char('\n')
      i = i + 2
    } else if e == 'r' {
      buf.write_char('\r')
      i = i + 2
    } else if e == 'f' {
      buf.write_char('\u{0C}')
      i = i + 2
    } else if e == '"' || e == '\'' || e == '\\' {
      buf.write_char(e)
      i = i + 2
    } else if e == 'u' || e == 'U' {
      let width = if e == 'u' { 4 } else { 8 }
      let mut cp = 0
      let mut ok = i + 2 + width <= n
      let mut k = 0
      while ok && k < width {
        let h = hex_value(units[i + 2 + k])
        if h < 0 {
          ok = false
        } else {
          cp = cp * 16 + h
        }
        k = k + 1
      }
      let scalar = cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF)
      if ok && scalar {
        buf.write_char(cp.unsafe_to_char())
        i = i + 2 + width
      } else {
        buf.write_char(c)
        i = i + 1
      }
    } else {
      buf.write_char(c)
      i = i + 1
    }
  }
  buf.to_string()
}

///|
/// 引号体终点扫描：i 指向开引号，返回 (闭定界之后的下标, 是否闭合)。闭壳连跑
/// 向右扩到尽头（`"""a""""` = 词形 `a"`）；转义对整对消费；不越 end
fn skip_quoted(view : ArrayView[Byte], i : Int32, end : Int32) -> (Int32, Bool) {
  let q = view[i]
  let long = i + 2 < end && view[i + 1] == q && view[i + 2] == q
  let run = if long { 3 } else { 1 }
  let mut p = i + run
  let mut closed = false
  while p < end {
    let c = view[p]
    if c == b'\\' {
      p = p + 2
      continue
    }
    if c == q {
      if long {
        if p + 2 < end && view[p + 1] == q && view[p + 2] == q {
          p = p + 3
          while p < end && view[p] == q {
            p = p + 1
          }
          closed = true
          break
        }
      } else {
        p = p + 1
        closed = true
        break
      }
    }
    p = p + 1
  }
  (if p > end { end } else { p }, closed)
}

///|
/// 字面量词位解码：引号体（转义解码）+ 后缀（`@lang` / `@lang--ltr|--rtl` / `^^<datatype>`）
fn decode_literal(view : ArrayView[Byte]) -> Literal raise MoonttlError {
  let n = view.length()
  let q = if n > 0 { view[0] } else { b' ' }
  if n < 2 || (q != b'"' && q != b'\'') {
    raise MoonttlError::Term(message="malformed literal: not quote-delimited")
  }
  let long = n >= 3 && view[1] == q && view[2] == q
  let run = if long { 3 } else { 1 }
  let (after, closed) = skip_quoted(view, 0, n)
  if !closed {
    raise MoonttlError::Term(message="malformed literal: unterminated")
  }
  // 闭定界起点：after 回退 run（长串连跑已并入词形）
  let close = after - run
  let value = unescape_literal(view[run:close])
  if after >= n {
    return Literal::new(value)
  }
  if view[after] == b'@' {
    let suffix = view_text(view[after + 1:n])
    if suffix.has_suffix("--ltr") {
      return Literal::lang(
        value~,
        language=suffix[:suffix.length() - 5].to_owned(),
        direction=Some(BaseDirection::Ltr),
      )
    }
    if suffix.has_suffix("--rtl") {
      return Literal::lang(
        value~,
        language=suffix[:suffix.length() - 5].to_owned(),
        direction=Some(BaseDirection::Rtl),
      )
    }
    return Literal::lang(value~, language=suffix)
  }
  let dt_at = after + 2
  if view[after] == b'^' &&
    view[after + 1] == b'^' &&
    dt_at + 1 < n - 1 &&
    view[dt_at] == b'<' &&
    view[n - 1] == b'>' {
    return Literal::typed(value~, datatype=view_text(view[dt_at + 1:n - 1]))
  }
  raise MoonttlError::Term(message="malformed literal suffix")
}

///|
/// 引用三元组词项壳剥壳：`<<( s p o )>>` / `<< s p o >>`（可嵌套；紧邻连写形同收）
/// → 三个成分视图（字面量成分含后缀）
fn split_tt_components(
  view : ArrayView[Byte],
) -> Array[ArrayView[Byte]] raise MoonttlError {
  let n = view.length()
  if n < 4 || view[0] != b'<' || view[1] != b'<' {
    raise MoonttlError::Term(message="malformed triple term shell")
  }
  let mut i = 2
  if view[i] == b'(' {
    i = i + 1
  }
  let mut end = n
  if view[end - 1] == b'>' && view[end - 2] == b'>' {
    end = end - 2
    if end > i && view[end - 1] == b')' {
      end = end - 1
    }
  } else {
    raise MoonttlError::Term(
      message="malformed triple term shell: unterminated",
    )
  }
  let components : Array[ArrayView[Byte]] = []
  while i < end && components.length() < 3 {
    while i < end && is_blank_byte(view[i]) {
      i = i + 1
    }
    if i >= end {
      break
    }
    let start = i
    let c = view[i]
    if c == b'<' && i + 1 < end && view[i + 1] == b'<' {
      // 嵌套壳：深度计数到配对 `>>`（引号体是物理单元）
      let mut depth = 0
      while i < end {
        if view[i] == b'<' && i + 1 < end && view[i + 1] == b'<' {
          depth = depth + 1
          i = i + 2
        } else if view[i] == b'>' && i + 1 < end && view[i + 1] == b'>' {
          depth = depth - 1
          i = i + 2
          if depth == 0 {
            break
          }
        } else if view[i] == b'"' || view[i] == b'\'' {
          let (next, _) = skip_quoted(view, i, end)
          i = next
        } else {
          i = i + 1
        }
      }
      components.push(view[start:i])
      continue
    }
    if c == b'<' {
      while i < end && view[i] != b'>' {
        i = i + 1
      }
      if i < end {
        i = i + 1
      }
      components.push(view[start:i])
      continue
    }
    if c == b'"' || c == b'\'' {
      let (next, _) = skip_quoted(view, i, end)
      i = next
      // 后缀：可隔同行空白；`@lang` 吞到空白/壳尾，`^^<iri>` 吞到 `>`，`^^tok` 吞到空白/壳尾
      let mut j = i
      while j < end && (view[j] == b' ' || view[j] == b'\t') {
        j = j + 1
      }
      if j < end && view[j] == b'@' {
        j = j + 1
        while j < end &&
              !is_blank_byte(view[j]) &&
              view[j] != b'>' &&
              view[j] != b')' {
          j = j + 1
        }
        i = j
      } else if j + 1 < end && view[j] == b'^' && view[j + 1] == b'^' {
        if j + 2 < end && view[j + 2] == b'<' {
          j = j + 3
          while j < end && view[j] != b'>' {
            j = j + 1
          }
          if j < end {
            j = j + 1
          }
        } else {
          j = j + 2
          while j < end &&
                !is_blank_byte(view[j]) &&
                view[j] != b'>' &&
                view[j] != b')' {
            j = j + 1
          }
        }
        i = j
      }
      components.push(view[start:i])
      continue
    }
    // 其余词项（_:b / ?x / 词表 token）：到空白 / `>` / `)` 止
    while i < end &&
          !is_blank_byte(view[i]) &&
          view[i] != b'>' &&
          view[i] != b')' {
      i = i + 1
    }
    components.push(view[start:i])
  }
  if components.length() != 3 {
    raise MoonttlError::Term(
      message="triple term must have exactly 3 components",
    )
  }
  components
}

///|
/// 成分首字节定种类（物化产物里数值/布尔已展为带类型字面量，前缀名已展开）
fn decode_tt_component(view : ArrayView[Byte]) -> Term raise MoonttlError {
  if view.length() == 0 {
    raise MoonttlError::Term(message="empty triple term component")
  }
  let c = view[0]
  if c == b'<' && view.length() > 1 && view[1] == b'<' {
    decode_term(@nquads.TermKind::TripleTerm, view)
  } else if c == b'<' {
    decode_term(@nquads.TermKind::Iri, view)
  } else if c == b'_' {
    decode_term(@nquads.TermKind::BNode, view)
  } else if c == b'"' || c == b'\'' {
    decode_term(@nquads.TermKind::Literal, view)
  } else if c == b'?' {
    decode_term(@nquads.TermKind::Variable, view)
  } else {
    raise MoonttlError::Term(
      message="unsupported triple term component: \{view_text(view)}",
    )
  }
}

///|
/// 词项解码：物化种类 + 序列化文本视图 → 结构化词项
fn decode_term(
  kind : @nquads.TermKind,
  view : ArrayView[Byte],
) -> Term raise MoonttlError {
  match kind {
    @nquads.TermKind::Iri => {
      let text = view_text(view)
      let n = text.length()
      if n < 3 || text[0] != '<' || text[n - 1] != '>' {
        raise MoonttlError::Term(message="IRI must be wrapped in <>")
      }
      Term::Iri(text[1:n - 1].to_owned())
    }
    @nquads.TermKind::BNode => {
      let text = view_text(view)
      if text.length() < 3 || !text.has_prefix("_:") {
        raise MoonttlError::Term(message="blank node must start with _:")
      }
      Term::BlankNode(text[2:].to_owned())
    }
    @nquads.TermKind::Literal => Term::Literal(decode_literal(view))
    @nquads.TermKind::TripleTerm => {
      let components = split_tt_components(view)
      Term::TripleTerm(
        Triple::new(
          decode_tt_component(components[0]),
          decode_tt_component(components[1]),
          decode_tt_component(components[2]),
        ),
      )
    }
    @nquads.TermKind::Variable => {
      let text = view_text(view)
      if text.length() < 2 || !text.has_prefix("?") {
        raise MoonttlError::Term(message="variable must start with ?")
      }
      Term::Variable(text[1:].to_owned())
    }
    // N3 公式词项（GraphTerm）超出本门面的 RDF 词项模型——走 gen_n3v2 原生面
    @nquads.TermKind::Formula =>
      raise MoonttlError::Term(
        message="N3 formula is outside the facade term model (use gen_n3v2 directly)",
      )
    // 以下两臂 = 物化不变量破坏（深验门后不应出现）
    @nquads.TermKind::PrefName =>
      raise MoonttlError::Term(message="prefixed name survived materialization")
    @nquads.TermKind::DefaultGraph =>
      raise MoonttlError::Term(message="default-graph marker in term position")
  }
}

///|
/// 四元组解码：主语 / 谓语 / 宾语 + 图名（空视图 = 默认图）
fn decode_quad(row : @nquads.QuadEmit) -> Quad raise MoonttlError {
  let graph = if row.g_view.length() == 0 {
    None
  } else {
    Some(decode_term(row.g_kind, row.g_view))
  }
  // 谓语位恒 IRI（物化层已展开；`a` / 谓词位前缀名 / N3 操作符均已出账为 IRI）
  Quad::new(
    subject=decode_term(row.s_kind, row.s_view),
    predicate=decode_term(@nquads.TermKind::Iri, row.predicate),
    object=decode_term(row.o_kind, row.o_view),
    graph~,
  )
}
