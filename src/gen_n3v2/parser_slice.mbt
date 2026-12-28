// ===== 装配层（Assembly）：N3SliceParser 切片解析器（trig parser_slice.mbt 同构） =====
// 组装机械唯一地点：N3PendingQuad 快照 → QuadSpan；验证在组装之后（view 直查）。
// 与 trig 的差异（均有据可查）：
//   - TT 壳独立成句臂已补（rdf12 syntax-basic-04/05/06 驱动，trig 同款拆壳递归
//     验证；iri_version 快照槽随行）；`[] .` 空属性列表静默跳过臂保留（parse_next）。
//   - QuadSpan 载 iri_version：ADR-003b 显式链账本版本槽（快照四槽对齐 N3PendingQuad）。
// 验证面（骨架口径，@nquads validate_helper 深度对齐归 4E-6）：
//   - 缺槽检测（s/p/o 必须齐）
//   - IRI 轻校验（<> 包裹非空）
//   - BNode 前缀校验（_: 起头）
//   - PrefName 存在性检查：前缀必须在 ctx.prefixes 声明账本中（后声明覆盖先声明；
//     谓词位 "a" 缩写豁免）

///|
pub struct N3SliceParser[L] {
  engine : N3Engine[L]
  data : ArrayView[Byte]
  lenient : Bool // lenient 模式下跳过验证
  errors : Array[ParseError] // 收集的结构错误
}

///|
/// 前缀账本视图（公共面收窄后的窄入口；物化层装配用。与 gen_trig 同规）
pub fn[L] N3SliceParser::prefixes(
  self : N3SliceParser[L],
) -> Array[(Span, Span)] {
  self.engine.ctx.prefixes
}

///|
/// base 链视图（同上；`bases` 与 ctx 同账本）
pub fn[L] N3SliceParser::bases(self : N3SliceParser[L]) -> Array[Span] {
  self.engine.ctx.bases
}

///|
pub fn[L] N3SliceParser::new(
  engine : N3Engine[L],
  data : ArrayView[Byte],
  lenient~ : Bool = false,
  mode~ : @nquads.ValidateMode = @nquads.ValidateMode::Deep,
) -> N3SliceParser[L] {
  { engine, data, lenient: lenient || mode.is_light(), errors: [], }
}

///|
/// 统计 offset 之前的换行数（0 基行号；词法器不吐换行 token，统一按数据统计）
fn[L] N3SliceParser::line_before(
  self : N3SliceParser[L],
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
/// 引擎结构错排空（役23 R-05：error_spans 累积 → 行号化 ParseError 转入
/// errors 数组后清空——drain 点 = 每次 parse_next 入口 + 终态清尾，多坏
/// 语句逐条落账不再只报最后一条）
fn[L] N3SliceParser::drain_engine_errors(self : N3SliceParser[L]) -> Unit {
  for span in self.engine.error_spans {
    let line = self.line_before(span.0)
    self.errors.push(ParseError::StructSyntaxErr("Structure error", line, span))
  }
  self.engine.error_spans.clear()
}

///|
/// PrefName 存在性检查：prefix 必须在声明账本中（从尾向前扫 = 后声明覆盖）。
/// "no colon" 的裸词在此拒绝（裸词不是合法词项）。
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
    return false
  }
  if colon == 0 {
    // 隐式空前缀（R-16 / C-16）：N3/cwm 语料大量使用 `:local` 而不声明 `@prefix :`，
    // 按默认前缀语义放行（物化层 DefaultPrefixIRI 同径）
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
    // 集合 rdf:nil 标记（Span(open.0, 0)，长度 0 = 无字节词项）：放行；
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
  if is_predicate {
    // R-16 / C-17：N3 操作符谓词是谓词身份（ADR-005），不是 IRI/prefname——
    // `=`（1 字节）/ `<=` / `=>`（2 字节）三形态都要放行
    if n == 1 && c0 == b'=' {
      return None
    }
    if n == 2 &&
      ((c0 == b'<' && view[1] == b'=') || (c0 == b'=' && view[1] == b'>')) {
      return None
    }
  }
  // R-16 / C-16 第二族：结构性词项的身份 = **开括号 token span**
  //（公式 `{` / 属性列表 `[` / 集合 `(`），由引擎栈机与物化层合成，
  // 不参与前缀校验——严格路径此前把它们当 prefname 报"未声明前缀"
  if c0 == b'{' || c0 == b'[' || c0 == b'(' {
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
  if c0 == b'?' {
    // 变量形（ADR-004：只记身份）：`?` + 非空 varname。轻验只收词形——
    // 谓词位变量不接（表无行 + 明确报错），其余深验在物化层 gate_variable
    if is_predicate {
      return Some(
        ParseError::SyntaxErr(
          "Variable is not allowed in predicate position", span,
        ),
      )
    }
    if n < 2 {
      return Some(ParseError::SyntaxErr("Variable must have a name", span))
    }
    return None
  }
  if c0 == b'[' || c0 == b'(' || c0 == b'!' || c0 == b'^' {
    // fresh 结构词：`[`/`(` 开括号 token 自身 span 作 fresh 身份（`[]`/集合
    // 单一 BNode/nil 标记）；`!`/`^` 路径操作符 span = 中间节点身份（役3，
    // 引擎铸 identities，用户文本不可达此形）。语法闭合由引擎表保证
    //（栈判脏在 EOF 收尾），此处只认形态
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
  // 数值族（含前导点/符号/指数）统一交 is_numeric_span 复核（词法同口径）；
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
  // PN_PREFIX/PN_LOCAL 语法面（词法加宽后的收紧点）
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
///   前缀部：不得以裸 '.' 结尾（PN_PREFIX 无尾点）
///   本地部：首字符不许 '.'/'-'（PN_LOCAL 首字符集）
///           \X 转义只许 PN_LOCAL_ESC 字符集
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
/// 组装机械唯一地点：N3PendingQuad 快照 → QuadSpan（缺槽/校验失败统一回 ParseError）
fn[L] N3SliceParser::assemble(
  self : N3SliceParser[L],
  pending : N3PendingQuad,
) -> QuadSpan raise ParseError {
  // 合成谓词归一（同构保留位）：链 quad 谓词无字节时以 (0,0) 占位过缺槽检测
  //（N3 引擎 pk 恒 Normal，ADR-003b 显式链接表后启用）
  let pending = if pending.pk is PredKind::Normal {
    pending
  } else {
    { ..pending, pred: Some((0, 0)), }
  }
  match (pending.subj, pending.pred, pending.obj) {
    (Some(s), Some(p), Some(o)) => {
      if !self.lenient {
        let prefixes = self.engine.ctx.prefixes
        // U5：壳行主语 = 锚行主语 span（真词项，三 span 直传后无合并锚文）——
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
        iri_version: pending.iri_version,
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
    // U5 链载体行：subj-only + ~ 链非空（块后 ~ 链的句界残行）——主行不发射，
    // 只发链 reifies 行（trig annotation-11 判）；p/o 以 (0,0) 占位（合成谓词族
    // 同款，物化层 chain_only 臂专用，永不读 p/o 字节）
    (Some(s), None, None) =>
      match self.tt_shell_terms(s) {
        Some((ts, tp, to)) => {
          if !self.lenient {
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
          }
          {
            s: ts,
            p: tp,
            o: to,
            g: pending.graph,
            pk: pending.pk,
            prefix_version: pending.prefix_version,
            base_version: pending.base_version,
            iri_version: pending.iri_version,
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
              iri_version: pending.iri_version,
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
      // N3 无壳独立成句形态（表无主语位壳行；`[] .` 空属性列表已在
      // parse_next 静默跳过）；缺谓/宾 = 缺槽
      raise ParseError::SyntaxErr(
        "Incomplete quad at emission",
        pending.subj.unwrap_or((0, 0)),
      )
  }
}

///|
/// 壳作主语的拆壳：span 为 `<< … >>` 形态且内部恰三项时返回 (s, p, o) 内部 span
fn[L] N3SliceParser::tt_shell_terms(
  self : N3SliceParser[L],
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
/// 实现 Iter trait：逐条解析（引擎级错误也收集——EOF 不完整/业务失败不能静默吞）
pub fn[L : N3LexerSource] N3SliceParser::parse_next(
  self : N3SliceParser[L],
) -> Result[QuadSpan, ParseError]? {
  // 役23 R-05：上一轮积累的引擎结构错先转报（错误序 = 语句序，drain 后清）
  self.drain_engine_errors()
  match self.engine.next() {
    None => {
      // 终态清尾：finish_at_end 的不完整语句错误走 return 通道不入数组
      self.drain_engine_errors()
      None
    }
    Some(Err(e)) => {
      // 役23 R-05：业务错上报前先转报其前积累的结构错（跨型错误也保文件序）
      self.drain_engine_errors()
      Some(Err(e))
    }
    Some(Ok(pending)) => {
      // U5 句界残行分流：subj-only + ~ 链空 + 非 tt 壳 + 非 `(` 领头 = 静默跳过
      //（块后 `.` 载体 / 嵌套闭 `;` 噪声——均无行可断言）。链载体行（链非空）
      // 与 tt 壳进组装成形；`(` 领头进组装报错（bad-list-01 口径）。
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
      // 空 fresh 结构独立成句（`[] .`）：主槽 fresh + 谓/宾全空 = 空属性列表
      // 断言零三元组，静默跳过。只认 `[`：`(...)` 集合独立成句非法，必须进组装报错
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
pub fn[L : N3LexerSource] N3SliceParser::parse_all(
  self : N3SliceParser[L],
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
