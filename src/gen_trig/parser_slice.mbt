// ===== 装配层补充（Assembly）：TrigSliceParser 切片解析器（与 nquads 分层同构） =====
// 组装机械唯一地点：TrigPendingQuad 快照 → QuadSpan；验证在组装之后（view 直查）。
// 本轮验证面（骨架口径，回灌后对齐 nquads validate_helper 深度）：
//   - 缺槽检测（s/p/o 必须齐）
//   - IRI 轻校验（<> 包裹非空）
//   - BNode 前缀校验（_: 起头）
//   - PrefName 存在性检查：前缀必须在 ctx.prefixes 声明账本中（后声明覆盖先声明，
//     逐 quad 发射时检查 = 先用后声明自然拒绝）；谓词位 "a" 缩写豁免

///|
pub struct TrigSliceParser[L] {
  engine : TrigEngine[L]
  data : ArrayView[Byte]
  lenient : Bool // lenient 模式下跳过验证
  errors : Array[ParseError] // 收集的结构错误
}

///|
/// 前缀账本视图（T12 公共面收窄：`ctx` 降 `priv` 后的窄入口；物化层装配用）
pub fn[L] TrigSliceParser::prefixes(
  self : TrigSliceParser[L],
) -> Array[(Span, Span)] {
  self.engine.ctx.prefixes
}

///|
/// base 链视图（同上；`bases` 与 ctx 同账本）
pub fn[L] TrigSliceParser::bases(self : TrigSliceParser[L]) -> Array[Span] {
  self.engine.ctx.bases
}

///|
pub fn[L] TrigSliceParser::new(
  engine : TrigEngine[L],
  data : ArrayView[Byte],
  lenient~ : Bool = false,
  mode~ : @nquads.ValidateMode = @nquads.ValidateMode::Deep,
) -> TrigSliceParser[L] {
  { engine, data, lenient: lenient || mode.is_light(), errors: [], }
}

///|
/// 统计 offset 之前的换行数（0 基行号；词法器不吐换行 token，统一按数据统计）
fn[L] TrigSliceParser::line_before(
  self : TrigSliceParser[L],
  offset : Int32,
) -> Int32 {
  let limit = if offset < self.data.length() {
    offset
  } else {
    self.data.length()
  }
  let mut n = 0
  for i in 0..<limit {
    if self.data[i] == b'\n' {
      n = n + 1
    }
  }
  n
}

///|
/// PrefName 存在性检查：prefix 必须在声明账本中（从尾向前扫 = 后声明覆盖）。
/// "no colon" 的裸词**不在本层拒绝**（役35 35-B1 改口径，见下方注释）。
fn prefix_declared(
  data : ArrayView[Byte],
  prefixes : Array[(Span, Span)],
  span : Span,
) -> Bool {
  let (off, len) = span
  // 找词内第一个 ':'；没有 = 裸词，拒绝
  let mut colon = -1
  for i in 0..<len {
    if data[off + i] == b':' {
      colon = i
      break
    }
  }
  if colon < 0 {
    // 役35 **35-B1**（R-T13/C-T13）：**无冒号裸词在组装层不再二次裁决**。
    // 词性/合法性已由转移表裁定（listed ⇒ `KeywordX` 词位行；未列 ⇒ 表上无行 ⇒
    // 引擎先拒 ⇒ 到不了这里）；本层只认"裸名 = **空前缀本地名**"（§AS.8 ⑤"照
    // `PrefName` 径"的兜底）。默认（空）前缀**未声明**时，物化层按"未声明前缀"
    // 错误面报（`expand_prefname` 的 `Ok(None)` 径——§AS.4 钉 2 注同口径）。
    return true
  }
  let mut j = prefixes.length() - 1
  while j >= 0 {
    let (name, _) = prefixes[j]
    // 声明 token 自带尾冒号（"ex:" / 空前缀声明 ":"），归一化剥掉再比；
    // 空前缀声明的 IRI 术语 = DefaultPrefixIRI
    let dn_len = if name.1 > 0 && data[name.0 + name.1 - 1] == b':' {
      name.1 - 1
    } else {
      name.1
    }
    if dn_len == colon {
      let mut same = true
      for k in 0..<colon {
        if data[off + k] != data[name.0 + k] {
          same = false
          break
        }
      }
      if same {
        return true
      }
    }
    j = j - 1
  }
  false
}

///|
fn validate_term(
  data : ArrayView[Byte],
  prefixes : Array[(Span, Span)],
  span : Span,
  is_predicate : Bool,
) -> ParseError? {
  let view = slice_span(data, span)
  let n = view.length()
  if n == 0 {
    // ★3 集合 rdf:nil 标记（Span(open.0, 0)，长度 0 = 无字节词项）：放行；
    // 真实词项长度恒 >= 1（词法整词出），长度 0 只能来自集合收口标记
    return None
  }
  let c0 = view[0]
  if c0 == b'<' && n > 1 && view[1] == b'<' {
    // RDF 1.2 引用三元组壳（span 口径，轻量验证）：剥壳后逐项递归验证
    //（项数 != 3 在此拒绝；壳内项的种类核验归物化层深验）
    let terms = triple_term_inner_terms(data, span)
    if terms.length() != 3 {
      return Some(
        ParseError::SyntaxErr("Triple term must have exactly 3 terms", span),
      )
    }
    for t in terms {
      match validate_term(data, prefixes, t, false) {
        Some(e) => return Some(e)
        None => ()
      }
    }
    return None
  }
  if c0 == b'<' {
    if n < 2 || view[n - 1] != b'>' {
      return Some(ParseError::SyntaxErr("IRI must be wrapped in <>", span))
    }
    return None
  }
  if c0 == b'_' {
    if n < 3 || view[1] != b':' {
      return Some(ParseError::SyntaxErr("Blank node must start with _:", span))
    }
    return None
  }
  if c0 == b'[' || c0 == b'(' {
    // ★3 fresh 结构词：`[`/`(` 开括号 token 自身 span 作 fresh bnode 身份。
    // 语法闭合由引擎表保证（栈判脏在 EOF 收尾），此处只认形态
    return None
  }
  if c0 == b'"' || c0 == b'\'' {
    // 字面量壳：词法对未闭合宽容出词（吞到数据尾），闭定界在位 + 短串禁裸换行
    // 在此轻验（check_literal_shell，绝对 span）；转义/langtag/数据类型深验在物化层
    @nquads.check_literal_shell(data, span) catch {
      e => return Some(e)
    }
    return None
  }
  // 数值/布尔字面量（span 口径，轻量验证）：物化层展开 typed literal，无前缀依赖。
  // 数值族（含前导点 `.1`/符号 `-.2e3`）统一交 is_numeric_span 复核（词法同口径）；
  // 布尔词同源（役29 R-15：识别件独此一份，gen_nquads/numeric.mbt）
  if c0 == b'.' || c0 == b'+' || c0 == b'-' || (c0 >= b'0' && c0 <= b'9') {
    if @nquads.is_numeric_span(data, span.0, span.1) {
      return None
    }
  }
  if @nquads.is_boolean_word(data, span.0, span.1) {
    return None
  }
  // PrefName / 'a' 缩写
  if is_predicate && n == 1 && c0 == b'a' {
    return None // 'a' → rdf:type：物化层加宽批次：词法已整段出词，验证层收紧
  }
  // PN_PREFIX/PN_LOCAL 语法面（词法加宽后的收紧点，bad-pname-03 /
  // bad-missing-ns-dot-end / bad-ln-dash-start 桶口径）
  match validate_prefname(data, span) {
    Some(e) => return Some(e)
    None => ()
  }
  if !prefix_declared(data, prefixes, span) {
    return Some(ParseError::SyntaxErr("Undeclared prefix", span))
  }
  None
}

///|
/// PrefName 语法面收紧（词法加宽批次的验证层职责）：
///   前缀部：不得以裸 '.' 结尾（PN_PREFIX 无尾点；bad-missing-ns-dot-end）
///   本地部：首字符不许 '.'/'-'（PN_LOCAL 首字符集；bad-ln-dash-start）
///           \X 转义只许 PN_LOCAL_ESC 字符集（bad-pname-03：\u 非法）
/// 百分号 %HH 两 hex 位已由词法整段保证；无冒号形态交 prefix_declared 报错
fn validate_prefname(data : ArrayView[Byte], span : Span) -> ParseError? {
  let (off, len) = span
  let mut colon = -1
  for i in 0..<len {
    if data[off + i] == b':' {
      colon = i
      break
    }
  }
  if colon < 0 {
    return None // 无冒号：非前缀名形态，交 prefix_declared 口径
  }
  // 前缀部尾点
  if colon > 0 && data[off + colon - 1] == b'.' {
    return Some(ParseError::SyntaxErr("Prefix must not end with '.'", span))
  }
  // 本地部首字符
  if colon + 1 < len {
    let f = data[off + colon + 1]
    if f == b'.' || f == b'-' {
      return Some(
        ParseError::SyntaxErr("Local name must not start with '.' or '-'", span),
      )
    }
  }
  // 本地部 \X 转义字符集
  let mut i = colon + 1
  while i < len {
    let c = data[off + i]
    if c == b'\\' {
      if i + 1 >= len {
        return Some(ParseError::SyntaxErr("Dangling escape", span))
      }
      let e = data[off + i + 1]
      let ok = e == b'_' ||
        e == b'~' ||
        e == b'.' ||
        e == b'-' ||
        e == b'!' ||
        e == b'$' ||
        e == b'&' ||
        e == b'\'' ||
        e == b'(' ||
        e == b')' ||
        e == b'*' ||
        e == b'+' ||
        e == b',' ||
        e == b';' ||
        e == b'=' ||
        e == b'/' ||
        e == b'?' ||
        e == b'#' ||
        e == b'@' ||
        e == b'%'
      if !ok {
        return Some(ParseError::SyntaxErr("Invalid PN_LOCAL_ESC escape", span))
      }
      i = i + 2
    } else {
      i = i + 1
    }
  }
  None
}

///|
/// 组装机械唯一地点：TrigPendingQuad 快照 → QuadSpan（缺槽/校验失败统一回 ParseError）
fn[L] TrigSliceParser::assemble(
  self : TrigSliceParser[L],
  pending : TrigPendingQuad,
) -> QuadSpan raise ParseError {
  // ★3 合成谓词归一：**只有"合成谓词族"**（`RDFFirst`/`RDFRest`——集合链 quad 谓词无字节，
  // p 槽 None + pk 标记）才以 (0,0) 占位过缺槽检测，物化层据 pk 合成词表 IRI、永不读 p 字节。
  // 役35 A1（R-T13/C-T13）**顺链修正**：新族 `KwA`（谓词位 `a` = turtle `rdf:type` 简写）
  // **有真实字节**（p 槽就是 `a` 的 span）⇒ 不得入此归一（否则 p 被置 (0,0)、字节丢失）。
  // 口径：**按族显式分派**，不用 `非 Normal 即合成` 的隐式判据（pk 加族时由本处与门共同把关）。
  let pending = if pending.pk is PredKind::RDFFirst ||
    pending.pk is PredKind::RDFRest {
    { ..pending, pred: Some((0, 0)), }
  } else {
    pending
  }
  match (pending.subj, pending.pred, pending.obj) {
    (Some(s), Some(p), Some(o)) => {
      if !self.lenient {
        let prefixes = self.engine.ctx.prefixes
        // U3b：壳行主语 = 锚行主语 span（真词项，三 span 直传后无合并锚文）——
        // 验证口径与普通主语同权
        match validate_term(self.data, prefixes, s, false) {
          Some(e) => raise e
          None => ()
        }
        match validate_term(self.data, prefixes, p, true) {
          Some(e) => raise e
          None => ()
        }
        match validate_term(self.data, prefixes, o, false) {
          Some(e) => raise e
          None => ()
        }
        match pending.graph {
          Some(g) =>
            match validate_term(self.data, prefixes, g, false) {
              Some(e) => raise e
              None => ()
            }
          None => ()
        }
      }
      {
        s,
        p,
        o,
        g: pending.graph,
        pk: pending.pk,
        prefix_version: pending.prefix_version,
        base_version: pending.base_version,
        subj_shell: pending.subj_shell,
        anchor_p: pending.anchor_p,
        anchor_o: pending.anchor_o,
        annot_seq: pending.annot_seq,
        s_shell_seq: pending.s_shell_seq,
        bound_reifier: pending.bound_reifier,
        reifiers: pending.reifiers,
        chain_only: false,
      }
    }
    // RDF 1.2 引用三元组壳独立成句：`<< s p o >> .`——壳落主语槽后无谓词/宾语，
    // 语句即断言壳内三元组（组装层拆壳，三项交 validate_term 递归验证）。
    // U3b 链载体行：subj-only + ~ 链非空（块后 ~ 链的句界残行）——主行不发射，
    // 只发链 reifies 行（annotation-11 判）；p/o 以 (0,0) 占位（合成谓词族同款，
    // 物化层 chain_only 臂专用，永不读 p/o 字节）
    (Some(s), None, None) =>
      match self.tt_shell_terms(s) {
        Some((ts, tp, to)) =>
          if self.lenient {
            {
              s: ts,
              p: tp,
              o: to,
              g: pending.graph,
              pk: pending.pk,
              prefix_version: pending.prefix_version,
              base_version: pending.base_version,
              subj_shell: false,
              anchor_p: None,
              anchor_o: None,
              annot_seq: 0,
              s_shell_seq: None,
              bound_reifier: None,
              reifiers: pending.reifiers,
              chain_only: false,
            }
          } else {
            let prefixes = self.engine.ctx.prefixes
            match validate_term(self.data, prefixes, ts, false) {
              Some(e) => raise e
              None => ()
            }
            match validate_term(self.data, prefixes, tp, true) {
              Some(e) => raise e
              None => ()
            }
            match validate_term(self.data, prefixes, to, false) {
              Some(e) => raise e
              None => ()
            }
            match pending.graph {
              Some(g) =>
                match validate_term(self.data, prefixes, g, false) {
                  Some(e) => raise e
                  None => ()
                }
              None => ()
            }
            {
              s: ts,
              p: tp,
              o: to,
              g: pending.graph,
              pk: pending.pk,
              prefix_version: pending.prefix_version,
              base_version: pending.base_version,
              subj_shell: false,
              anchor_p: None,
              anchor_o: None,
              annot_seq: 0,
              s_shell_seq: None,
              bound_reifier: None,
              reifiers: pending.reifiers,
              chain_only: false,
            }
          }
        None =>
          if pending.reifiers.length() > 0 {
            {
              s,
              p: (0, 0),
              o: (0, 0),
              g: pending.graph,
              pk: pending.pk,
              prefix_version: pending.prefix_version,
              base_version: pending.base_version,
              subj_shell: false,
              anchor_p: pending.anchor_p,
              anchor_o: pending.anchor_o,
              annot_seq: pending.annot_seq,
              s_shell_seq: pending.s_shell_seq,
              bound_reifier: pending.bound_reifier,
              reifiers: pending.reifiers,
              chain_only: true,
            }
          } else {
            raise ParseError::SyntaxErr("Incomplete quad at emission", s)
          }
      }
    _ =>
      raise ParseError::SyntaxErr(
        "Incomplete quad at emission",
        pending.subj.unwrap_or((0, 0)),
      )
  }
}

///|
/// 壳作主语的拆壳：span 为 `<< … >>` 形态且内部恰三项时返回 (s, p, o) 内部 span
fn[L] TrigSliceParser::tt_shell_terms(
  self : TrigSliceParser[L],
  span : Span,
) -> (Span, Span, Span)? {
  let view = slice_span(self.data, span)
  if view.length() > 1 && view[0] == b'<' && view[1] == b'<' {
    let terms = triple_term_inner_terms(self.data, span)
    if terms.length() == 3 {
      return Some((terms[0], terms[1], terms[2]))
    }
  }
  None
}

///|
/// 实现 Iter trait
pub fn[L : TrigLexerSource] TrigSliceParser::parse_next(
  self : TrigSliceParser[L],
) -> Result[QuadSpan, ParseError]? {
  match self.engine.next() {
    None => {
      // 检查最后是否有未处理的错误
      match self.engine.last_error {
        Some(span) => {
          let line = self.line_before(span.0)
          self.errors.push(
            ParseError::StructSyntaxErr("Structure error", line, span),
          )
        }
        None => ()
      }
      None
    }
    Some(Err(e)) => Some(Err(e))
    Some(Ok(pending)) => {
      // U3b 句界残行分流：subj-only + ~ 链空 + 非 tt 壳 + 非 `(` 领头 = 静默跳过
      //（`[] .` 空属性列表 / 块后 `.` 载体 / 嵌套闭 `;` 噪声——均无行可断言）。
      // 链载体行（链非空）与 tt 壳进组装成形；`(` 领头进组装报错
      //（bad-list-01 口径，集合独立成句非法）。
      if pending.pred is None &&
        pending.obj is None &&
        pending.reifiers.length() == 0 {
        let skip = match pending.subj {
          Some(s) => {
            let v = slice_span(self.data, s)
            let tt_lead = v.length() > 1 && v[0] == b'<' && v[1] == b'<'
            let paren_lead = v.length() > 0 && v[0] == b'('
            !(tt_lead || paren_lead)
          }
          None => false
        }
        if skip {
          return self.parse_next()
        }
      }
      // ★3 空 fresh 结构独立成句（`[] .`）：主槽 fresh + 谓/宾全空 = 空属性列表
      // 断言零三元组，静默跳过（不进组装——组装层会当缺槽误报 Incomplete quad）。
      // 只认 `[`：`(...)` 集合独立成句是非法文法（bad-list-01 口径），必须进组装报错
      match pending.subj {
        Some(s) => {
          let v = slice_span(self.data, s)
          if pending.pred is None &&
            pending.obj is None &&
            v.length() > 0 &&
            v[0] == b'[' {
            return self.parse_next()
          }
        }
        None => ()
      }
      Some(
        Ok(
          self.assemble(pending) catch {
            e => {
              self.errors.push(e)
              return self.parse_next() // 组装/校验失败：记错误继续下一条
            }
          },
        ),
      )
    }
  }
}

///|
/// 解析全部
pub fn[L : TrigLexerSource] TrigSliceParser::parse_all(
  self : TrigSliceParser[L],
) -> (Array[QuadSpan], Array[ParseError]) {
  let quads : Array[QuadSpan] = []
  let errors = self.errors
  for ;; {
    match self.parse_next() {
      Some(Ok(q)) => quads.push(q)
      Some(Err(e)) => {
        // 引擎级错误（EOF 不完整/业务失败）一并收集，不能静默吞掉
        self.errors.push(e)
        continue
      }
      None => break
    }
  }
  (quads, errors)
}
