// ===== 装配层（Assembly）：N3 物化器（表下游：span 四元组 → 可序列化 QuadEmit） =====
// 复用 @nquads 的 QuadEmit/Subject/Object/GraphName 模型与 Serializer 输出口；
// view 保真路线（trig materialize_trig.mbt 同构：物化只搬运 + 标注）。
// 深验单遍口径同 trig：校验经 gate_iri/gate_bnode/gate_tt/gate_literal 四门在
// materialize_quad 词项构造点就地执行，不做第二遍扫描。
// N3 特有（与 trig 的差异，均有据可查）：
//   - 集合 = 单一 BNode（ADR-003a）：`( ... )` 的身份 = `(` 自身 span →
//     fresh_bnode `_:genid{off}`；无链节点（trig 的长度编码序号 genid{n}k 分支
//     退役）。空集合 `( )` = pop 层 nil 标记 Span(open.0, 0) → 物化层合成
//     rdf:nil 词表 IRI（长度 0 臂，s/o 两槽同）。
//   - pk 臂（RDFFirst/RDFRest 合成谓词）保留为 ADR-003b 显式链预留位：N3 引擎
//     pk 恒 Normal，当前死臂；QuadSpan.pk 文档钉死的 003b 落点。
//   - iri_version 槽不参与物化（ADR-003b 显式链账本版本，接表后作回扫上界）。
//   - 图名臂保留为防御位：N3 无图块语法，quad.g 恒 None（表无图事件）。
// 不变量（trig 同宪法）：
//   - QuadEmit 的 view 或指原 data（未改写项，零拷贝）或指 arena（展开项）
//   - arena append-only：旧段内容永不改写，早先取出的 view 内容始终有效
//   - emits 生命周期 = 物化器生命周期

///|
/// 共享件再导出（T17 / C-T8）：纯函数面自 `gen_shared` 引入，本地调用点零改写。

///|
/// N3 物化器：持数据视图 + 前缀账本 + @base 声明链 + 展开缓冲
///
/// prefixes 账本生命周期约定（trig 同款）：调用方在 parse_all 返回后传入
/// ctx.prefixes；物化期间保持只读，物化器借用不持有、不复制账本。
pub struct N3Materializer {
  data : ArrayView[Byte]
  prefixes : Array[(Span, Span)] // (name, iri) 声明账本（与 ctx.prefixes 同账本）
  bases : Array[Span] // @base 声明链（与 ctx.bases 同账本，append-only）
  base_fallback : String? // 外部 base（套件 runner 注入 test-URI 口径；doc @base 优先）
  rdf12 : Bool // **语法版本开关**（对齐 nquads 口径）：true = RDF 1.2（方向后缀 `--ltr/--rtl` 放行；转义代理全禁），false = 1.1 严格契约（方向后缀拒；转义成对合法）
  mut fallback_parsed : @nquads.Iri? // 外部 fallback base 解析 memo（成功才记）
  base_memo : Map[Int32, @nquads.Iri] // base_version → 折叠后的生效 base（链前缀稳定，append-only）
  mut deep_validate : Bool // 深验融合开关（materialize_all 参数落位，materialize_quad 单入口读）
  fresh_ids : Map[Span, Span] // fresh 节点 memo：开括号全 span → arena 内 `_:genid<N>` span
  arena : Array[Byte] // 展开字节缓冲（PrefName/'a'/数值/布尔/^^PrefName/相对 IRI 落这里）
  shell_rows : Array[(@nquads.TermKind, ArrayView[Byte], ArrayView[Byte])] // U5 reifies 行挂账池（每 quad 起点清池，出口统一冲洗）
}

///|
/// 构造：prefixes 传引擎 ctx.prefixes 的引用（同一账本，后声明覆盖先声明）。
/// bases 传 ctx.bases。每条 quad 的生效 base 由其 base_version 折叠链得出（中途换 base
/// 不污染历史 quad）；base_fallback 供无 @base 覆盖段
pub fn N3Materializer::new(
  data : ArrayView[Byte],
  prefixes : Array[(Span, Span)],
  bases~ : Array[Span] = [],
  base_fallback~ : String? = None,
  rdf12~ : Bool = true,
) -> N3Materializer {
  {
    data,
    prefixes,
    bases,
    base_fallback,
    rdf12,
    fallback_parsed: None,
    base_memo: Map([]),
    deep_validate: true,
    fresh_ids: Map([]),
    arena: [],
    shell_rows: [],
  }
}

///|
/// arena 写入辅助：字节 / 视图 / ASCII 串
fn N3Materializer::push_byte(self : N3Materializer, b : Byte) -> Unit {
  self.arena.push(b)
}

///|
fn N3Materializer::push_view(
  self : N3Materializer,
  view : ArrayView[Byte],
) -> Unit {
  // blit 批量拷贝（自动扩容目标数组）：替代逐字节 push 的容量/越界逐次检查
  view.blit_to(self.arena, dst_offset=self.arena.length())
}

///|
fn N3Materializer::push_str(self : N3Materializer, s : String) -> Unit {
  for i in 0..<s.length() {
    self.arena.push(s[i].to_byte())
  }
}

///|
/// 词表 IRI 写入："<" + vocab iri + ">"（复用 @nquads vocab 的 NamedNodeRef）
fn N3Materializer::push_vocab(
  self : N3Materializer,
  nn : @nquads.NamedNodeRef,
) -> Unit {
  self.push_byte(b'<')
  for i in 0..<nn.iri.length() {
    self.arena.push(nn.iri[i].to_byte())
  }
  self.push_byte(b'>')
}

///|
/// 前缀名一次解析（trig 同款 API）：语法面校验折叠在此——条件性跳过轻验后由
/// 本层兜住 bad-pname 族。返回 Some((声明 IRI span, 冒号位))；
/// Ok(None) = 未声明（保真兜底口径）；Err = 语法面非法。
/// arena append-only 不可回滚：校验必须先于写 arena。
fn N3Materializer::resolve_prefname(
  self : N3Materializer,
  span : Span,
  prefix_version : Int32,
) -> (Span, Int32)? raise ParseError {
  let (off, len) = span
  let mut colon = -1
  for i in 0..<len {
    if self.data[off + i] == b':' {
      colon = i
      break
    }
  }
  if colon < 0 {
    // 役5 裸词（@keywords listed / `a` 失格降名）：无冒号名按空前缀展开
    //（DefaultPrefixIRI = `:word` 同径）；默认前缀未声明仍走 Ok(None) 拒
    colon = 0
  }
  // 前缀部尾点（PN_PREFIX 无尾点；bad-missing-ns-dot-end 口径）
  if colon > 0 && self.data[off + colon - 1] == b'.' {
    raise ParseError::ValidationErr("Prefix must not end with '.'")
  }
  // 本地部首字符（PN_LOCAL 首字符集；bad-ln-dash-start 口径）
  if colon + 1 < len {
    let f = self.data[off + colon + 1]
    if f == b'.' || f == b'-' {
      raise ParseError::ValidationErr(
        "Local name must not start with '.' or '-'",
      )
    }
  }
  // 本地部 \X 转义字符集（bad-pname-03 口径：\u 非法）
  let mut i = colon + 1
  while i < len {
    let c = self.data[off + i]
    if c == b'\\' {
      if i + 1 >= len {
        raise ParseError::ValidationErr("Dangling escape")
      }
      if !is_pn_local_esc(self.data[off + i + 1]) {
        raise ParseError::ValidationErr("Invalid PN_LOCAL_ESC escape")
      }
      i = i + 2
    } else {
      i = i + 1
    }
  }
  // 账本查找（单次；从尾向前扫 = 后声明覆盖先声明；上界 prefix_version = 发射时点账本长
  //——per-quad 快照：重声明前的 quad 只见老声明，中途改写不污染历史）。
  // 声明 token 自带尾冒号（"ex:" / 空前缀 ":"），归一化剥掉再比；空前缀展开
  // IRI = DefaultPrefixIRI
  let plen = self.prefixes.length()
  let mut j = (if prefix_version < plen { prefix_version } else { plen }) - 1
  while j >= 0 {
    let (name, iri) = self.prefixes[j]
    let dn_len = if name.1 > 0 && self.data[name.0 + name.1 - 1] == b':' {
      name.1 - 1
    } else {
      name.1
    }
    if dn_len == colon {
      let mut same = true
      for k in 0..<colon {
        if self.data[off + k] != self.data[name.0 + k] {
          same = false
          break
        }
      }
      if same {
        return Some((iri, colon))
      }
    }
    j = j - 1
  }
  None
}

///|
/// 展开写入：`<` + 声明 IRI body + local（PN_LOCAL_ESC 解码，%HH 保真）+ `>`
/// 写进 arena，返回 arena 段 span。仅承接 resolve_prefname 的命中结果。
fn N3Materializer::write_prefname_iri(
  self : N3Materializer,
  span : Span,
  colon : Int32,
  iri : Span,
) -> Span {
  let (off, len) = span
  let start = self.arena.length()
  self.push_byte(b'<')
  // 声明 IRI body：剥 <>（词法保证 <...> 形态，防御性再剥一次越界安全）
  if iri.1 >= 2 {
    self.push_view(self.data[iri.0 + 1:iri.0 + iri.1 - 1])
  }
  // local 部分：PN_LOCAL_ESC 解码（\X → X；百分号 %HH 保真——百分号序列按
  // 原样三字符进 IRI，不展开）。colon 位有冒号字符则本地部从 colon+1 起，
  // 否则 = 役5 无冒号裸词（colon 归零哨兵），整词即本地部
  let mut i = if off + colon < off + len && self.data[off + colon] == b':' {
    off + colon + 1
  } else {
    off + colon
  }
  let stop = off + len
  while i < stop {
    let c = self.data[i]
    if c == b'\\' && i + 1 < stop {
      self.arena.push(self.data[i + 1])
      i = i + 2
    } else {
      self.arena.push(c)
      i = i + 1
    }
  }
  self.push_byte(b'>')
  (start, self.arena.length() - start)
}

///|
/// PrefName 展开唯一入口（槽位口径）：语法校验+查找+解码一次完成。
/// Ok(None) = 未声明前缀（槽位按错误报）；Err = 语法面非法。
/// 相对展开收口（subm-01 口径）：相对前缀声明 IRI 展开后仍是相对 IRI，与
/// 词项位相对 IRI 同径——按 base 解析改写；绝对展开零改写直通
fn N3Materializer::expand_prefname(
  self : N3Materializer,
  span : Span,
  prefix_version : Int32,
  base_version : Int32,
) -> Span? raise ParseError {
  let hit = self.resolve_prefname(span, prefix_version)
  match hit {
    None => {
      // 役17 隐式空前缀绑定（原始 N3 Team Submission §Namespaces 口径）：
      // "The empty prefix "" is by default, bound to "#" -- the local
      // namespace of the file. The parser behaves as though there were a
      // @prefix : <#> just before the file." 账本 miss 且词位首字符即 `:`
      // （空前缀:本地部；役5 无冒号裸词的 colon==0 哨兵不在此列）→ `#` +
      // 本地部按相对 IRI 走 base 解析（iri_term 相对路同构）。显式 `@prefix
      // :` 命中账本先行返回，天然覆盖隐式——次序即 "just before the file"。
      // （现行 N3 CG 规范已删此预绑定；本引擎随套件/cwm 传统，分歧记 spec）
      let (off, len) = span
      if len > 0 && self.data[off] == b':' {
        let base_iri = self.quad_base(base_version)
        if base_iri.scheme.length() == 0 {
          raise ParseError::ValidationErr("@base must be absolute")
        }
        // 相对 IRI `#` + 本地部（PN_LOCAL_ESC 解码同 write_prefname_iri；
        // 字节拼装不过 char——多字节 UTF-8 本地名免双重编码）
        let tmp : Array[Byte] = []
        tmp.push(b'#')
        let mut i = off + 1
        let stop = off + len
        while i < stop {
          let c = self.data[i]
          if c == b'\\' && i + 1 < stop {
            tmp.push(self.data[i + 1])
            i = i + 2
          } else {
            tmp.push(c)
            i = i + 1
          }
        }
        let resolved = base_iri.resolve(Bytes::from_array(tmp)[:])
        let start = self.arena.length()
        self.push_byte(b'<')
        self.push_str(resolved.into_string())
        self.push_byte(b'>')
        Some((start, self.arena.length() - start))
      } else {
        None
      }
    }
    Some((iri, colon)) => {
      let raw = self.write_prefname_iri(span, colon, iri)
      let view = slice_span(self.arena[:], raw)
      if view_has_scheme(view[1:view.length() - 1]) {
        Some(raw)
      } else {
        // 相对展开：按该 quad 的生效 base（base_version 折叠链 → fallback）解析
        let base_iri = self.quad_base(base_version)
        let resolved = base_iri.resolve(
          Bytes::from_array(view[1:view.length() - 1])[:],
        )
        let start = self.arena.length()
        self.push_byte(b'<')
        self.push_str(resolved.into_string())
        self.push_byte(b'>')
        Some((start, self.arena.length() - start))
      }
    }
  }
}

///|
/// IRI 词项取值（"相对 IRI 解析在物化层"定案的落点）：
///   绝对 IRI → 原 data 零拷贝保真
///   相对 IRI + 有 base → resolve 展开（含 dot-segment 移除）进 arena
///   相对 IRI + 无 base → 报错（base-bad 桶口径；改写不受 deep_validate 门控）
/// base 自身必须绝对（有 scheme），否则按无 base 论
fn N3Materializer::iri_term(
  self : N3Materializer,
  span : Span,
  base_version : Int32,
) -> ArrayView[Byte] raise ParseError {
  let view = slice_span(self.data, span)
  let len = view.length()
  // <> 包裹守卫（轻验职责的落物化层收口）：包裹残缺不得落相对路径剥壳，
  // 否则 `<s>.` 的尾点残段会被 base 修复成合法 IRI。`<>` 放行剥壳走相对路径
  if len < 2 || view[0] != b'<' || view[len - 1] != b'>' {
    raise ParseError::ValidationErr("IRI must be wrapped in <>")
  }
  // 绝对性路由：scheme 嗅探替代整段 @nquads.parse（深验在槽位由 check_iri_view 融合执行）
  if view_has_scheme(view[1:len - 1]) {
    return view // 绝对：零拷贝保真
  }
  // 相对：按该 quad 的生效 base（base_version 折叠链 → fallback）解析
  let base_iri = self.quad_base(base_version)
  if base_iri.scheme.length() == 0 {
    raise ParseError::ValidationErr("@base must be absolute")
  }
  let resolved = base_iri.resolve(Bytes::from_array(view[1:len - 1])[:])
  let start = self.arena.length()
  self.push_byte(b'<')
  self.push_str(resolved.into_string())
  self.push_byte(b'>')
  slice_span(self.arena[:], (start, self.arena.length() - start))
}

///|
/// 外部 fallback base 解析（lazy 单次 memo，成功才记——坏 fallback 逐词项重报）
fn N3Materializer::fallback_base(self : N3Materializer) -> @nquads.Iri? {
  match self.fallback_parsed {
    Some(b) => return Some(b)
    None => ()
  }
  match self.base_fallback {
    Some(s) => {
      let bi = @nquads.parse(@utf8.encode(s)[:])
      self.fallback_parsed = Some(bi)
      Some(bi)
    }
    None => None
  }
}

///|
/// per-quad base：按 base_version 折叠 base 链（bases[0..base_version]）——绝对 @base 重置
/// 累计值，相对 @base 对累计值（链空落 fallback）按 RFC 3986 5.2 合并。链
/// append-only → 前缀稳定，base_version 为键 memo。Err = 链上有坏声明（不 memo）；
/// Ok(None) = 该 quad 无生效 @base（调用方落 fallback_base 口径）
fn N3Materializer::base_at(
  self : N3Materializer,
  base_version : Int32,
) -> @nquads.Iri? raise ParseError {
  if base_version == 0 {
    return None
  }
  match self.base_memo.get(base_version) {
    Some(b) => return Some(b)
    None => ()
  }
  let mut acc : @nquads.Iri? = None
  for i in 0..<base_version {
    let sp = self.bases[i]
    let view = slice_span(self.data, sp)
    let blen = view.length()
    if blen < 3 || view[0] != b'<' || view[blen - 1] != b'>' {
      raise ParseError::ValidationErr("Bad @base IRI")
    }
    let body = view[1:blen - 1]
    if view_has_scheme(body) {
      let bi = @nquads.parse(Bytes::from_array(body)[:])
      acc = Some(bi)
    } else {
      let prev = match acc {
        Some(a) => Some(a)
        None => self.fallback_base()
      }
      match prev {
        Some(a) => {
          let r = a.resolve(Bytes::from_array(body)[:])
          acc = Some(r)
        }
        None =>
          raise ParseError::ValidationErr(
            "Relative @base with no in-scope base",
          )
      }
    }
  }
  match acc {
    Some(b) => {
      self.base_memo[base_version] = b
      Some(b)
    }
    None => None
  }
}

///|
/// 该 quad 的生效 base（base_version 链折叠 → fallback）；两者皆无则 Err——相对词项
/// 无处解析。结果恒绝对
fn N3Materializer::quad_base(
  self : N3Materializer,
  base_version : Int32,
) -> @nquads.Iri raise ParseError {
  let b = self.base_at(base_version)
  let fb = match b {
    Some(b) => Some(b)
    None => self.fallback_base()
  }
  match fb {
    Some(b) => b
    None =>
      raise ParseError::ValidationErr("Relative IRI with no in-scope @base")
  }
}

///|
/// 数值 span 的 datatype 裁决（原文保真，归一化在 eval 阶段）：
/// 含 e/E → double；含 . → decimal；否则 integer
fn N3Materializer::expand_number(self : N3Materializer, span : Span) -> Span {
  let view = slice_span(self.data, span)
  let mut has_dot = false
  let mut has_exp = false
  for b in view {
    if b == b'.' {
      has_dot = true
    } else if b == b'e' || b == b'E' {
      has_exp = true
    }
  }
  let dt = if has_exp {
    @nquads.rdf_double
  } else if has_dot {
    @nquads.rdf_decimal
  } else {
    @nquads.rdf_integer
  }
  // "数值原文"^^<datatype>
  let start = self.arena.length()
  self.push_byte(b'"')
  self.push_view(view)
  self.push_byte(b'"')
  self.push_str("^^")
  self.push_vocab(dt)
  (start, self.arena.length() - start)
}

///|
/// true/false → "true"^^<xsd:boolean>
fn N3Materializer::expand_boolean(self : N3Materializer, span : Span) -> Span {
  let view = slice_span(self.data, span)
  let start = self.arena.length()
  self.push_byte(b'"')
  self.push_view(view)
  self.push_byte(b'"')
  self.push_str("^^")
  self.push_vocab(@nquads.rdf_boolean)
  (start, self.arena.length() - start)
}

///|
/// 公式体闭括号位置：`{` 偏移 → 配对 `}` 之后一字节的绝对偏移。
/// 括号配对跳过字面量（含转义/三引号，借 literal_body_end）/ IRI `<…>` /
/// 注释 `#…\n` / 规则算子 `<=`（防被 IRI 臂误吞越过闭括号）——公式体内可含
/// 完整 N3 语句面。失配返回 Err（引擎只出 `{` token span，配对由物化层全权
/// 裁决；ADR-002 公式不透明，整段原文持有不做内部深验）
fn formula_body_end(
  data : ArrayView[Byte],
  open : Int32,
) -> Int32 raise ParseError {
  let mut depth = 0
  let mut i = open
  while i < data.length() {
    let b = data[i]
    if b == b'"' || b == b'\'' {
      i = literal_body_end(data, (i, data.length() - i))
      continue
    }
    if b == b'<' {
      // `<=` / `<-` 皆 2 字节操作符先行裁决，否则被下方 IRI 扫描误吞——
      // `{ :x <-:y :z }` 公式体实测（inverted_properties.n3）
      if i + 1 < data.length() && (data[i + 1] == b'=' || data[i + 1] == b'-') {
        i = i + 2
        continue
      }
      i = i + 1
      while i < data.length() && data[i] != b'>' {
        i = i + 1
      }
      i = i + 1
      continue
    }
    if b == b'#' {
      while i < data.length() && data[i] != b'\n' {
        i = i + 1
      }
      continue
    }
    if b == b'{' {
      depth = depth + 1
      i = i + 1
      continue
    }
    if b == b'}' {
      depth = depth - 1
      i = i + 1
      if depth == 0 {
        return i
      }
      continue
    }
    i = i + 1
  }
  raise ParseError::ValidationErr("Unbalanced formula braces")
}

///|
/// 字面量物化：引号体 + 后缀（@lang / ^^dt）。
///   - 无后缀 / @lang / ^^<IRI> → span 原样零拷贝（字节保真）
///   - ^^PrefName → 引号体原样 + ^^<展开 IRI>（arena 改写）
///   - 三引号长串 → 原样回写（规范化转正在深验阶段）
/// Result 化：^^PrefName 语法面非法在此拒绝；未声明前缀零拷贝保真兜底——
/// 槽位深验对最终 view 拒（dt 非 <IRI> 形即拒）
fn N3Materializer::materialize_literal(
  self : N3Materializer,
  span : Span,
  prefix_version : Int32,
) -> ArrayView[Byte] raise ParseError {
  let (off, len) = span
  let body_end = literal_body_end(self.data, span)
  if body_end + 2 < off + len &&
    self.data[body_end] == b'^' &&
    self.data[body_end + 1] == b'^' &&
    self.data[body_end + 2] != b'<' {
    let dt_span : Span = (body_end + 2, off + len - (body_end + 2))
    match self.resolve_prefname(dt_span, prefix_version) {
      None => slice_span(self.data, span) // 未声明：保真兜底，槽位深验拒
      Some((iri, colon)) => {
        let start = self.arena.length()
        self.push_view(self.data[off:body_end])
        self.push_byte(b'^')
        self.push_byte(b'^')
        let _ = self.write_prefname_iri(dt_span, colon, iri) // 展开追加 arena 尾
        slice_span(self.arena[:], (start, self.arena.length() - start))
      }
    }
  } else {
    slice_span(self.data, span) // 保真路径：原 data 零拷贝
  }
}

///|
/// 物化单个 quad：span 四元组 → QuadEmit 行数组（主行 + reifies 行族，U5 官方律
/// ——PrefName 展开等改写项落 arena）
pub fn N3Materializer::materialize_quad(
  self : N3Materializer,
  quad : QuadSpan,
) -> Array[@nquads.QuadEmit] raise ParseError {
  // U5 reifies 行挂账池：每 quad 起点清池（递归深处 push、出口统一冲洗）
  self.shell_rows.clear()
  let shell_rows = self.shell_rows
  // U5 链载体行（块后 ~ 链）：主行已随块发射，只发链行
  if quad.chain_only {
    let anchor_p = match quad.anchor_p {
      Some(v) => v
      None => raise ParseError::ValidationErr("chain: missing anchor predicate")
    }
    let anchor_o = match quad.anchor_o {
      Some(v) => v
      None => raise ParseError::ValidationErr("chain: missing anchor object")
    }
    let tt_view = self.compose_anchor_tt(
      quad.s,
      anchor_p,
      anchor_o,
      quad.s_shell_seq,
      quad.prefix_version,
      quad.base_version,
    )
    let rows : Array[@nquads.QuadEmit] = []
    for r in quad.reifiers {
      let (r_kind, r_view) = self.expand_reifier_node(
        Some(r),
        quad.annot_seq,
        quad.prefix_version,
        quad.base_version,
      )
      let reifies_pred = self.push_reifies_pred()
      rows.push({
        s_kind: r_kind,
        s_view: r_view,
        predicate: reifies_pred,
        o_kind: @nquads.TermKind::TripleTerm,
        o_view: tt_view,
        g_kind: @nquads.TermKind::DefaultGraph,
        g_view: self.data[0:0],
      })
    }
    return rows
  }
  // 役23 R-06：nil 标记验形门（零长 span = 空集合 rdf:nil in-band 标记，
  // 唯一构造点 pop_bnode_prop——offset 恒指 `(` 开括号原文位；offset 处
  // 非 `(` 的事故零长 span 报错，不再静默变 rdf:nil。边缘：data[0]=='('
  // 且事故 span=(0,0) 会误认——真根除需 out-of-band 载体，API 改不取）
  if quad.s.1 == 0 && self.data[quad.s.0] != b'(' {
    raise ParseError::ValidationErr(
      "Zero-length subject span is not a valid nil marker",
    )
  }
  if quad.o.1 == 0 && self.data[quad.o.0] != b'(' {
    raise ParseError::ValidationErr(
      "Zero-length object span is not a valid nil marker",
    )
  }
  // 役34 谓位空集合：p 槽同门三分（pop 层唯一构造点 pop_bnode_prop，offset
  // 恒指 `(` 原文位；事故零长 span 报错口径与 s/o 一致）
  // pk≠Normal 的合成谓词（KwA/RDFFirst/RDFRest/SameAs）p span 恒零长占位，
  // 语义由 pk 臂出账——不适用 nil 门（役34 手术首版误拦全量 `a` 谓词，实证收窄）
  if quad.pk is PredKind::Normal && quad.p.1 == 0 && self.data[quad.p.0] != b'(' {
    raise ParseError::ValidationErr(
      "Zero-length predicate span is not a valid nil marker",
    )
  }
  // 主语位：Iri / BNode / fresh 结构 / PrefName / TT（U5 官方律臂）。融合深验
  // 在词项构造点就地执行
  let mut s_kind : @nquads.TermKind = @nquads.TermKind::Iri
  let mut s_view : ArrayView[Byte] = self.data[0:0]
  if quad.subj_shell {
    // U5 官方律 + 三 span 直传：注解壳行 = R + reifies 行（锚行由锚 quad
    // 自身断言）。R = 显式 reifier 展开 / fresh(块身份键 Span(-seq,0))；
    // TT = 锚行三 span 直过槽位展开臂（嵌套锚主语壳旗同步解析）
    let anchor_p = match quad.anchor_p {
      Some(v) => v
      None =>
        raise ParseError::ValidationErr("annotation: missing anchor predicate")
    }
    let anchor_o = match quad.anchor_o {
      Some(v) => v
      None =>
        raise ParseError::ValidationErr("annotation: missing anchor object")
    }
    let (r_kind, r_view) = self.expand_reifier_node(
      quad.bound_reifier,
      quad.annot_seq,
      quad.prefix_version,
      quad.base_version,
    )
    let tt_view = self.compose_anchor_tt(
      quad.s,
      anchor_p,
      anchor_o,
      quad.s_shell_seq,
      quad.prefix_version,
      quad.base_version,
    )
    shell_rows.push((r_kind, r_view, tt_view))
    s_kind = r_kind
    s_view = r_view
  } else if self.is_shell_span(quad.s) {
    // U5 官方律：裸壳/括号壳做主语——裸壳 = R(显式-or-fresh) + reifies 行；
    // 括号壳 = 剥壳展开重编（词项本尊，引语透明；`~` 拒——WD [32] tripleTerm
    // 无 reifier 位，物化侧无声丢收口）
    let paren = self.data[quad.s.0 + 2] == b'('
    if paren {
      let (c1, c2, c3, _) = self.scan_shell_parts(
        quad.s.0 + 3,
        quad.s.0 + quad.s.1 - 3,
        reifier_ok=false,
      )
      s_kind = @nquads.TermKind::TripleTerm
      s_view = self.compose_shell_tt(
        c1,
        c2,
        c3,
        quad.prefix_version,
        quad.base_version,
      )
    } else {
      let (r_kind, r_view, tt_view) = self.shell_reifier_flow(
        quad.s,
        quad.prefix_version,
        quad.base_version,
      )
      shell_rows.push((r_kind, r_view, tt_view))
      s_kind = r_kind
      s_view = r_view
    }
  } else if quad.s.1 == 0 {
    // rdf:nil 标记（Span(open.0, 0)，长度 0 = 无字节词项）：合成词表 IRI，
    // 可信免深验（ADR-003a 空集合主位）
    let start = self.arena.length()
    self.push_vocab(@nquads.rdf_nil)
    s_kind = @nquads.TermKind::Iri
    s_view = slice_span(self.arena[:], (start, self.arena.length() - start))
  } else {
    let c0 = self.data[quad.s.0]
    if c0 == b'<' {
      if quad.s.1 >= 4 && self.data[quad.s.0 + 1] == b'<' {
        // 防御位：N3 表无主语位壳行；Step 5 接表后承接
        let v = slice_span(self.data, quad.s)
        let v = self.gate_tt(v)
        s_kind = @nquads.TermKind::TripleTerm
        s_view = v
      } else {
        let v = self.iri_term(quad.s, quad.base_version)
        let v = self.gate_iri(v)
        s_kind = @nquads.TermKind::Iri
        s_view = v
      }
    } else if c0 == b'_' {
      let v = slice_span(self.data, quad.s)
      let v = self.gate_bnode(v)
      s_kind = @nquads.TermKind::BNode
      s_view = v
    } else if c0 == b'?' {
      // 变量 `?x`（ADR-004：只记身份）：语法面收紧后整段原文持有——
      // 不展开、不前缀解析、不绑定，名与位置即全部语义
      let v = slice_span(self.data, quad.s)
      let v = self.gate_variable(v)
      s_kind = @nquads.TermKind::Variable
      s_view = v
    } else if c0 == b'[' || c0 == b'(' || c0 == b'!' || c0 == b'^' {
      // fresh 结构节点：`[]` fresh / 集合单一 BNode（ADR-003a：`(` 自身
      // span 即身份）；`!`/`^` 路径中间节点（役3：操作符 span 即身份）。
      // 开括号 offset memo `_:genid<N>`，可信构造免深验
      s_kind = @nquads.TermKind::BNode
      s_view = self.fresh_bnode(quad.s)
    } else if c0 == b'"' || c0 == b'\'' {
      // N3 役10：verb ::= expression，主语位字面量合法——同宾语位口径
      //（物化 + 深验就地执行）
      let v = self.materialize_literal(quad.s, quad.prefix_version)
      let v = self.gate_literal(v, span=quad.s)
      s_kind = @nquads.TermKind::Literal
      s_view = v
    } else if c0 == b'{' {
      // N3 ADR-002：GraphTerm 公式主语——不透明不断言为真，整段原文持有
      //（引擎只出 `{` token span，物化层扫描配对 `}` 补全整段；免深验）
      let end = formula_body_end(self.data, quad.s.0)
      s_kind = @nquads.TermKind::Formula
      s_view = self.data[quad.s.0:end]
    } else if (
        c0 == b'+' || c0 == b'-' || c0 == b'.' || (c0 >= b'0' && c0 <= b'9')
      ) &&
      @nquads.is_numeric_span(self.data, quad.s.0, quad.s.1) {
      // 数值主语：词形全验后展开为可信构造，免深验（同宾语位口径）
      let nspan = self.expand_number(quad.s)
      s_kind = @nquads.TermKind::Literal
      s_view = slice_span(self.arena[:], nspan)
    } else if @nquads.is_boolean_word(self.data, quad.s.0, quad.s.1) {
      let bspan = self.expand_boolean(quad.s)
      s_kind = @nquads.TermKind::Literal
      s_view = slice_span(self.arena[:], bspan) // 静态词可信，免深验
    } else {
      let hit = self.expand_prefname(
        quad.s,
        quad.prefix_version,
        quad.base_version,
      )
      match hit {
        Some(expanded) => {
          let v = self.gate_iri(slice_span(self.arena[:], expanded))
          s_kind = @nquads.TermKind::Iri
          s_view = v
        }
        None => raise ParseError::ValidationErr("Subject has undeclared prefix")
      }
    }
  }
  // 谓词位：pk 出账判定（'a' 缩写 KwA → rdf:type；役5 起活性裁定在引擎——
  // 失效的 a 是 PrefName 裸名，字节嗅探已退役）；全 IRI 零拷贝；其余 PrefName 展开。
  // RDFFirst/RDFRest 合成谓词臂 = ADR-003b 显式链预留位（N3 当前死臂）
  let predicate : ArrayView[Byte] = if quad.pk is PredKind::RDFFirst {
    // 集合链合成谓词 rdf:first（词表构造可信，免深验）
    let start = self.arena.length()
    self.push_vocab(@nquads.rdf_first)
    slice_span(self.arena[:], (start, self.arena.length() - start))
  } else if quad.pk is PredKind::RDFRest {
    // 集合链合成谓词 rdf:rest
    let start = self.arena.length()
    self.push_vocab(@nquads.rdf_rest)
    slice_span(self.arena[:], (start, self.arena.length() - start))
  } else if quad.pk is PredKind::KwA {
    let start = self.arena.length()
    self.push_vocab(@nquads.rdf_type)
    let pspan = (start, self.arena.length() - start)
    slice_span(self.arena[:], pspan) // 词表构造可信，免深验
  } else if quad.pk is PredKind::SameAs {
    // `=` 等同谓词（役7）：owl:sameAs（词表构造可信，免深验）
    let start = self.arena.length()
    self.push_vocab(@nquads.owl_sameas)
    let pspan = (start, self.arena.length() - start)
    slice_span(self.arena[:], pspan)
  } else if quad.p.1 == 0 {
    // rdf:nil 标记（空集合谓位，役34）：合成词表 IRI，可信免深验（s/o 同械；
    // 必须先于 raw 臂——零长 span 的 data[p.0] 恰是 `(`，会误入白名单臂）
    let start = self.arena.length()
    self.push_vocab(@nquads.rdf_nil)
    slice_span(self.arena[:], (start, self.arena.length() - start))
  } else if self.data[quad.p.0] == b'"' ||
    self.data[quad.p.0] == b'?' ||
    self.data[quad.p.0] == b'[' ||
    self.data[quad.p.0] == b'{' ||
    self.data[quad.p.0] == b'=' ||
    self.data[quad.p.0] == b'(' {
    // 役10 词位扩展：非词项谓词原文保真直出——字面量/变量谓词按原文重发
    // （cwm 口径）；`[`/`{`/`(` 谓词只持开括号 token span，保真以 token 为界
    // （役34 集合谓位：身份 = 开括号，ADR-003a，与 s/o 位同口径）。
    // 役17 增 `=`：规则蕴含 `=>`（N3Implies，全 token span）原文保真直出；
    // 裸 `=` 走上方 SameAs 臂（owl:sameAs 展开），不落此臂
    slice_span(self.data, quad.p)
  } else if quad.p.1 == 2 &&
    self.data[quad.p.0] == b'<' &&
    self.data[quad.p.0 + 1] == b'=' {
    // 役17：规则反向蕴含 `<=`（log:impliedBy）原文保真直出——必须先于
    // `<` IRI 臂裁决，否则被 iri_term 误吞
    slice_span(self.data, quad.p)
  } else if self.data[quad.p.0] == b'<' {
    let v = self.iri_term(quad.p, quad.base_version)
    self.gate_iri(v)
  } else {
    let hit = self.expand_prefname(
      quad.p,
      quad.prefix_version,
      quad.base_version,
    )
    match hit {
      Some(expanded) => self.gate_iri(slice_span(self.arena[:], expanded))
      None => raise ParseError::ValidationErr("Predicate has undeclared prefix")
    }
  }
  // 宾语位：Iri / BNode / Literal（保真或 ^^ 展开）/ 数值 / 布尔 / PrefName / TT。
  // 数值分支用 is_numeric_span 全词形裁决：lenient 放行的"数字开头非数值串"
  // 不得被 expand_number 静默吞成 typed literal，落 PrefName 臂报错
  // 宾语位：Iri / BNode / Literal（保真或 ^^ 展开）/ 数值 / 布尔 / PrefName / TT。
  // 数值分支用 is_numeric_span 全词形裁决：lenient 放行的"数字开头非数值串"
  // 不得被 expand_number 静默吞成 typed literal，落 PrefName 臂报错。
  // P3 平化：kind+view 直挂，链臂就地赋值（mut + 虚初值，避免元组装箱）
  let mut o_kind : @nquads.TermKind = @nquads.TermKind::Iri
  let mut o_view : ArrayView[Byte] = self.data[0:0]
  if quad.o.1 == 0 {
    // rdf:nil 标记（空集合宾位，ADR-003a）：合成词表 IRI，可信免深验
    let start = self.arena.length()
    self.push_vocab(@nquads.rdf_nil)
    o_kind = @nquads.TermKind::Iri
    o_view = slice_span(self.arena[:], (start, self.arena.length() - start))
  } else {
    let c0 = self.data[quad.o.0]
    let is_num = (
        c0 == b'+' || c0 == b'-' || c0 == b'.' || (c0 >= b'0' && c0 <= b'9')
      ) &&
      @nquads.is_numeric_span(self.data, quad.o.0, quad.o.1)
    if self.is_shell_span(quad.o) {
      // U5 官方律：壳做宾语——裸壳 = R(显式-or-fresh) + reifies 行；
      // 括号壳 = 剥壳展开重编（词项本尊，tt-01 判；`~` 拒——WD [32] 无
      // reifier 位，无声丢收口）
      if self.data[quad.o.0 + 2] == b'(' {
        let (c1, c2, c3, _) = self.scan_shell_parts(
          quad.o.0 + 3,
          quad.o.0 + quad.o.1 - 3,
          reifier_ok=false,
        )
        o_kind = @nquads.TermKind::TripleTerm
        o_view = self.compose_shell_tt(
          c1,
          c2,
          c3,
          quad.prefix_version,
          quad.base_version,
        )
      } else {
        let (r_kind, r_view, tt_view) = self.shell_reifier_flow(
          quad.o,
          quad.prefix_version,
          quad.base_version,
        )
        shell_rows.push((r_kind, r_view, tt_view))
        o_kind = r_kind
        o_view = r_view
      }
    } else if c0 == b'<' {
      let v = self.iri_term(quad.o, quad.base_version)
      let v = self.gate_iri(v)
      o_kind = @nquads.TermKind::Iri
      o_view = v
    } else if c0 == b'_' {
      let v = slice_span(self.data, quad.o)
      let v = self.gate_bnode(v)
      o_kind = @nquads.TermKind::BNode
      o_view = v
    } else if c0 == b'?' {
      // 变量 `?x`（ADR-004：只记身份）：语法面收紧后整段原文持有——
      // 不展开、不前缀解析、不绑定，名与位置即全部语义
      let v = slice_span(self.data, quad.o)
      let v = self.gate_variable(v)
      o_kind = @nquads.TermKind::Variable
      o_view = v
    } else if c0 == b'[' || c0 == b'(' || c0 == b'!' || c0 == b'^' {
      // fresh 结构节点：`[]` fresh / 集合单一 BNode / 路径中间节点（役3 同身份）
      o_kind = @nquads.TermKind::BNode
      o_view = self.fresh_bnode(quad.o)
    } else if c0 == b'"' || c0 == b'\'' {
      let v = self.materialize_literal(quad.o, quad.prefix_version)
      let v = self.gate_literal(v, span=quad.o)
      o_kind = @nquads.TermKind::Literal
      o_view = v
    } else if is_num {
      // 数值族：词形已由 is_numeric_span 全验，展开为可信构造，免深验
      // 注意：先展开、后取 arena 视图——内联写会因实参求值序先建旧视图，
      // 展开追加后越界被 slice_span 钳成空视图
      let nspan = self.expand_number(quad.o)
      o_kind = @nquads.TermKind::Literal
      o_view = slice_span(self.arena[:], nspan)
    } else if @nquads.is_boolean_word(self.data, quad.o.0, quad.o.1) {
      let bspan = self.expand_boolean(quad.o)
      o_kind = @nquads.TermKind::Literal
      o_view = slice_span(self.arena[:], bspan) // 静态词可信，免深验
    } else if c0 == b'{' {
      // N3 ADR-002：公式宾语——不透明 GraphTerm，整段原文持有（引擎只出
      // `{` token span，物化层扫描配对 `}` 补全；免深验）
      let end = formula_body_end(self.data, quad.o.0)
      o_kind = @nquads.TermKind::Formula
      o_view = self.data[quad.o.0:end]
    } else {
      let hit = self.expand_prefname(
        quad.o,
        quad.prefix_version,
        quad.base_version,
      )
      match hit {
        Some(expanded) => {
          let v = self.gate_iri(slice_span(self.arena[:], expanded))
          o_kind = @nquads.TermKind::Iri
          o_view = v
        }
        None => raise ParseError::ValidationErr("Object has undeclared prefix")
      }
    }
  }
  // 图名位：防御位（N3 无图块语法，quad.g 恒 None；表无图事件）
  let mut g_kind : @nquads.TermKind = @nquads.TermKind::DefaultGraph
  let mut g_view : ArrayView[Byte] = self.data[0:0]
  if quad.g is Some(g) {
    let c0 = self.data[g.0]
    if c0 == b'<' {
      let v = self.iri_term(g, quad.base_version)
      let v = self.gate_iri(v)
      g_kind = @nquads.TermKind::Iri
      g_view = v
    } else if c0 == b'_' {
      let v = slice_span(self.data, g)
      let v = self.gate_bnode(v)
      g_kind = @nquads.TermKind::BNode
      g_view = v
    } else if c0 == b'[' || c0 == b'(' {
      // 防御位照接（trig 同款：表保证图名位不产 fresh）
      g_kind = @nquads.TermKind::BNode
      g_view = self.fresh_bnode(g)
    } else {
      let hit = self.expand_prefname(g, quad.prefix_version, quad.base_version)
      match hit {
        Some(expanded) => {
          let v = self.gate_iri(slice_span(self.arena[:], expanded))
          g_kind = @nquads.TermKind::Iri
          g_view = v
        }
        None =>
          raise ParseError::ValidationErr("Graph name has undeclared prefix")
      }
    }
  }
  let main : @nquads.QuadEmit = {
    s_kind,
    s_view,
    predicate,
    o_kind,
    o_view,
    g_kind,
    g_view,
  }
  // U5 语句级 ~ 链：主行随附（每 ~ 一条 reifies 行；TT = 镜面锚行三 span
  // ——双 ~ 各领一条、链块交错随发射消费）。N3 无图块：链行恒默认图
  let rows : Array[@nquads.QuadEmit] = [main]
  if quad.reifiers.length() > 0 {
    let anchor_p = match quad.anchor_p {
      Some(v) => v
      None => raise ParseError::ValidationErr("chain: missing anchor predicate")
    }
    let anchor_o = match quad.anchor_o {
      Some(v) => v
      None => raise ParseError::ValidationErr("chain: missing anchor object")
    }
    let tt_view = self.compose_anchor_tt(
      quad.s,
      anchor_p,
      anchor_o,
      quad.s_shell_seq,
      quad.prefix_version,
      quad.base_version,
    )
    for r in quad.reifiers {
      let (r_kind, r_view) = self.expand_reifier_node(
        Some(r),
        quad.annot_seq,
        quad.prefix_version,
        quad.base_version,
      )
      let reifies_pred = self.push_reifies_pred()
      rows.push({
        s_kind: r_kind,
        s_view: r_view,
        predicate: reifies_pred,
        o_kind: @nquads.TermKind::TripleTerm,
        o_view: tt_view,
        g_kind: @nquads.TermKind::DefaultGraph,
        g_view: self.data[0:0],
      })
    }
  }
  for row in shell_rows {
    let (r_kind, r_view, tt_view) = row
    let reifies_pred = self.push_reifies_pred()
    rows.push({
      s_kind: r_kind,
      s_view: r_view,
      predicate: reifies_pred,
      o_kind: @nquads.TermKind::TripleTerm,
      o_view: tt_view,
      g_kind,
      g_view,
    })
  }
  rows
}

///|
/// 批量物化：逐条搬运，错误逐条收集（与 parse_all 同口径）。
/// deep_validate（默认开）：物化后逐 quad 深验，不合格项不进 results——
/// 流到序列化层的 emit 全部合法
pub fn N3Materializer::materialize_all(
  self : N3Materializer,
  quads : Array[QuadSpan],
  deep_validate~ : Bool = true,
  mode~ : @nquads.ValidateMode = @nquads.ValidateMode::Deep,
) -> (Array[@nquads.QuadEmit], Array[ParseError]) {
  self.deep_validate = deep_validate && !mode.is_light() // B2 档位：Light 关深验面
  let results : Array[@nquads.QuadEmit] = []
  let errors : Array[ParseError] = []
  // 役20 声明名验形门（组装后账本 validate，nquads validate_helper 同层）：
  // 声明名必须以 `:` 收尾——`@prefix foo:bar <>.` 的 qname 形即拒。
  // 零 quad 文件也报（qname-as-prefix-in-decl 负例口径：merrs 通道点火）。
  let mut k = 0
  while k < self.prefixes.length() {
    let (nspan, _ispan) = self.prefixes[k]
    if nspan.1 == 0 || self.data[nspan.0 + nspan.1 - 1] != b':' {
      errors.push(
        ParseError::ValidationErr("Prefix declaration name must end with ':'"),
      )
    }
    k = k + 1
  }
  for quad in quads {
    try {
      let rows = self.materialize_quad(quad)
      for q in rows {
        results.push(q)
      }
    } catch {
      e => errors.push(e)
    }
  }
  (results, errors)
}

// ============================================================
// 深度验证（物化层深验门，trig 同款单遍口径；语义深验复用 @nquads 模块不写新轮子）
//   - IRI：scheme 嗅探 + @nquads.validate_iri_body
//   - @lang：@nquads.LanguageTag::parse（全量 RFC 5646；RDF 1.2 方向后缀
//     --ltr/--rtl 小写精确拆出后验基础标签）
//   - ^^dt：banned datatype（rdf:langString / rdf:dirLangString 禁显式）
//   - BNode：@nquads.validate_bnode
//   - Literal 体：@nquads.scan_string_body / validate_escapes_unicode
// ============================================================

///|
/// 深验变量词项（ADR-004：只记身份——语法面收紧在此）：`?` + varname，
/// varname 字符集 [A-Za-z0-9_]、首字符不许数字（N3 VARNAME 口径；词法
/// PrefName 合成已保证 `?` 后零空格邻接，此处只收词形）。变量不进谓词位
///（表无行 + 验证层显式拒），不展开不绑定。
fn check_variable_view(view : ArrayView[Byte]) -> Unit raise ParseError {
  let n = view.length()
  if n < 2 {
    raise ParseError::ValidationErr("Variable must have a name")
  }
  if view[1] >= b'0' && view[1] <= b'9' {
    raise ParseError::ValidationErr("Variable name must not start with a digit")
  }
  for i in 1..<n {
    let c = view[i]
    let ok = (c >= b'a' && c <= b'z') ||
      (c >= b'A' && c <= b'Z') ||
      (c >= b'0' && c <= b'9') ||
      c == b'_'
    if !ok {
      raise ParseError::ValidationErr("Invalid variable name character")
    }
  }
  ()
}

///|
/// 深验融合门（deep_validate 开时校验，关时直通；成功原样返还 view）
fn N3Materializer::gate_iri(
  self : N3Materializer,
  view : ArrayView[Byte],
) -> ArrayView[Byte] raise ParseError {
  if self.deep_validate {
    check_iri_view(view)
    view
  } else {
    view
  }
}

///|
fn N3Materializer::gate_bnode(
  self : N3Materializer,
  view : ArrayView[Byte],
) -> ArrayView[Byte] raise ParseError {
  if self.deep_validate {
    check_bnode_view(view)
    view
  } else {
    view
  }
}

///|
/// 变量门（ADR-004：只记身份——语法面收紧在此）：`?` + varname，varname
/// 字符集 [A-Za-z0-9_]、首字符不许数字（N3 VARNAME 口径；词法 PrefName
/// 合成已保证 `?` 后零空格邻接，跨度由词法钉住，此处只收词形）。变量
/// 不进谓词位（表无行 + 验证层显式拒），不展开不绑定。
fn N3Materializer::gate_variable(
  self : N3Materializer,
  view : ArrayView[Byte],
) -> ArrayView[Byte] raise ParseError {
  if self.deep_validate {
    check_variable_view(view)
    view
  } else {
    view
  }
}

///|
fn N3Materializer::gate_tt(
  self : N3Materializer,
  view : ArrayView[Byte],
) -> ArrayView[Byte] raise ParseError {
  if self.deep_validate {
    deep_check_tt(view)
    view
  } else {
    view
  }
}

///|
/// 字面量深验门（深验开时校验，关时直通；成功原样返还 view）。
/// span = view 的源 span：壳形（闭定界 / 短串裸换行 / 数据类型 IRIREF 收口）
/// 按源字节先揭，错误带文档绝对位置——宽松档跳过组装层轻验后，未闭合字面量
/// 只能在此拦（下句深验同拒，但 ValidationErr 无位置）
fn N3Materializer::gate_literal(
  self : N3Materializer,
  view : ArrayView[Byte],
  span~ : Span,
) -> ArrayView[Byte] raise ParseError {
  if self.deep_validate {
    @nquads.check_literal_shell(self.data, span)
    deep_check_literal(view, self.rdf12)
    view
  } else {
    view
  }
}

///|
/// fresh 结构节点身份（ADR-003a 简化版）：memo 出 `_:genid{offset}`。
/// 与 trig 的差异：无集合链序号分支（单一 BNode 无链节点，`(` 与 `[` 同型——
/// span 长度恒为开括号 token 长）。W3C 套件比对是图同构——标签只需文档内一致，
/// 且与用户 `_:x` 空间天然隔离
fn N3Materializer::fresh_bnode(
  self : N3Materializer,
  span : Span,
) -> ArrayView[Byte] {
  // 键 = 全 span (offset, length)
  match self.fresh_ids.get(span) {
    Some(memo) => return slice_span(self.arena[:], memo)
    None => ()
  }
  let start = self.arena.length()
  self.push_byte(b'_')
  self.push_byte(b':')
  self.push_str("genid\{span.0}")
  let memo = (start, self.arena.length() - start)
  self.fresh_ids[span] = memo
  slice_span(self.arena[:], memo)
}

// ============================================================
// U5 官方律壳机械（trig materialize_trig 同律镜像；N3 特有变量臂 + 无图槽）：
// 壳 span 判形 / 内体三成分 + reifier 扫描 / 成分槽位展开（含 R 化语境）/
// 复合重编 `<<( … )>>` / R 节点解析 / reifies 谓词 / 裸壳 reifier 流。
// `~` 为 reifier 引导（其后可选一词项至尾；空 ~ = fresh）。
// ============================================================

///|
/// 壳 span 判形（`<<` 起始，裸/括号皆算；注解锚行走 subj_shell 旗不经此）
fn N3Materializer::is_shell_span(self : N3Materializer, sp : Span) -> Bool {
  sp.1 >= 4 && self.data[sp.0] == b'<' && self.data[sp.0 + 1] == b'<'
}

///|
fn N3Materializer::is_shell_blank(self : N3Materializer, b : Byte) -> Bool {
  let _ = self
  b == b' ' || b == b'\t' || b == b'\r' || b == b'\n'
}

///|
fn N3Materializer::shell_skip_blank(
  self : N3Materializer,
  at : Int32,
  end : Int32,
) -> Int32 {
  let mut i = at
  while i < end && self.is_shell_blank(self.data[i]) {
    i += 1
  }
  i
}

///|
/// 壳内单词项扫描：返回 (span, 下一索引)。嵌套壳深度计（引号体跳过），
/// 字面量转义感知 + 可跨白后缀，其余词项扫到空白/`~`/尾
fn N3Materializer::shell_term_span(
  self : N3Materializer,
  at : Int32,
  end : Int32,
) -> (Span, Int32) raise ParseError {
  if at >= end {
    raise ParseError::ValidationErr("shell: missing component")
  }
  let c0 = self.data[at]
  if c0 == b'<' && at + 1 < end && self.data[at + 1] == b'<' {
    let mut depth = 1
    let mut i = if at + 2 < end && self.data[at + 2] == b'(' {
      at + 3
    } else {
      at + 2
    }
    while i < end && depth > 0 {
      let u = self.data[i]
      if u == b'"' || u == b'\'' {
        let q = u
        i += 1
        while i < end {
          let w = self.data[i]
          if w == b'\\' {
            i += 2
            continue
          }
          i += 1
          if w == q {
            break
          }
        }
        continue
      }
      if u == b'<' && i + 1 < end && self.data[i + 1] == b'<' {
        depth += 1
        i += if i + 2 < end && self.data[i + 2] == b'(' { 3 } else { 2 }
        continue
      }
      if u == b')' &&
        i + 2 < end &&
        self.data[i + 1] == b'>' &&
        self.data[i + 2] == b'>' {
        depth -= 1
        i += 3
        continue
      }
      if u == b'>' && i + 1 < end && self.data[i + 1] == b'>' {
        depth -= 1
        i += 2
        continue
      }
      i += 1
    }
    if depth != 0 {
      raise ParseError::ValidationErr("shell: unbalanced nested shell")
    }
    return ((at, i - at), i)
  }
  if c0 == b'"' || c0 == b'\'' {
    let q = c0
    let mut i = at + 1
    let mut closed = false
    while i < end {
      let w = self.data[i]
      if w == b'\\' {
        i += 2
        continue
      }
      i += 1
      if w == q {
        closed = true
        break
      }
    }
    if !closed {
      raise ParseError::ValidationErr("shell: unterminated literal")
    }
    let mut k = self.shell_skip_blank(i, end)
    if k < end && self.data[k] == b'@' {
      k += 1
      while k < end &&
            !self.is_shell_blank(self.data[k]) &&
            self.data[k] != b'<' &&
            self.data[k] != b'>' {
        k += 1
      }
      i = k
    } else if k < end &&
      self.data[k] == b'^' &&
      k + 1 < end &&
      self.data[k + 1] == b'^' {
      k += 2
      if k < end && self.data[k] == b'<' {
        // IRIREF 数据类型：吞到 `>`
        while k < end && self.data[k] != b'>' {
          k += 1
        }
        if k < end {
          k += 1
        }
      } else {
        // PrefName 数据类型：吞到空白 / `~` / `<` / `>` 止——一律吞到 `>` 会把壳尾
        // ` )>` 并进字面量（壳内 `"o"^^:T` 出坏壳），且数据类型永无展开机会
        while k < end &&
              !self.is_shell_blank(self.data[k]) &&
              self.data[k] != b'~' &&
              self.data[k] != b'<' &&
              self.data[k] != b'>' {
          k += 1
        }
      }
      i = k
    }
    return ((at, i - at), i)
  }
  if c0 == b'<' {
    // IRIREF：扫到首个 `>`（紧邻形 `<a><b>` 靠 > 自界定）
    let mut i = at + 1
    while i < end && self.data[i] != b'>' {
      i += 1
    }
    if i >= end {
      raise ParseError::ValidationErr("shell: unterminated iri")
    }
    return ((at, i + 1 - at), i + 1)
  }
  let mut i = at + 1
  while i < end {
    let u = self.data[i]
    if u == b'~' || u == b'<' || u == b'>' || self.is_shell_blank(u) {
      break
    }
    i += 1
  }
  ((at, i - at), i)
}

///|
/// 壳内三成分 + 可选 reifier 扫描（start/end = 已剥壳的内体绝对区间）。
/// reifier_ok=false = 括号壳/引语语境（WD [32] tripleTerm 无 reifier 位，
/// 遇 `~` 即拒）；缺省 true = 裸壳断言流（[29] reifiedTriple reifier? 合法）
fn N3Materializer::scan_shell_parts(
  self : N3Materializer,
  start : Int32,
  end : Int32,
  reifier_ok~ : Bool = true,
) -> (Span, Span, Span, Span?) raise ParseError {
  // 尾语句点剥除（词法尾并律：`...)>>.` 的 `.` 并入词尾）
  let mut end = end
  while end > start &&
        (
          self.data[end - 1] == b'.' ||
          self.data[end - 1] == b',' ||
          self.data[end - 1] == b';'
        ) {
    end -= 1
  }
  let mut i = self.shell_skip_blank(start, end)
  let c1 = self.shell_term_span(i, end)
  i = self.shell_skip_blank(c1.1, end)
  let c2 = self.shell_term_span(i, end)
  i = self.shell_skip_blank(c2.1, end)
  let c3 = self.shell_term_span(i, end)
  i = self.shell_skip_blank(c3.1, end)
  let mut reif : Span? = None
  if i < end && self.data[i] == b'~' {
    // 语法律（官方 WD [29]/[32]）：reifier 属 reifiedTriple/annotation 位，
    // tripleTerm `<<( )>>` 无 reifier 位——括号壳/引语语境一律拒（物化侧
    // 无声丢收口：拒形不丢单词）
    if !reifier_ok {
      raise ParseError::ValidationErr(
        "shell: reifier not allowed in triple term",
      )
    }
    let k = self.shell_skip_blank(i + 1, end)
    if k < end {
      let r = self.shell_term_span(k, end)
      reif = Some(r.0)
      i = self.shell_skip_blank(r.1, end)
    } else {
      i = end
    }
  }
  if i != end {
    raise ParseError::ValidationErr("shell: trailing content")
  }
  (c1.0, c2.0, c3.0, reif)
}

///|
/// 壳成分物化视图（slot 纪律：0=主语 1=谓语 2=宾语——官方 tt 词项类律：
/// 数字主语拒、匿名节点 `[]`/`()` 恒拒、谓语位仅 IRI；N3 特有：变量 `?x`
/// 任槽合法——N3 verb ::= expression 口径）。rify=true = 断言语境裸壳组件
/// R 化（R + reifies 行挂池）；false = 引语语境剥壳展开重编（词项本尊）
fn N3Materializer::shell_term_view(
  self : N3Materializer,
  sp : Span,
  pv : Int32,
  bv : Int32,
  slot : Int32,
  rify~ : Bool = false,
) -> (@nquads.TermKind, ArrayView[Byte]) raise ParseError {
  let c0 = self.data[sp.0]
  // `(` 集合壳内恒拒；`[` 匿名谓语位拒、主/宾位合法 = fresh bnode
  if c0 == b'(' {
    raise ParseError::ValidationErr(
      "shell: collection not allowed in triple term",
    )
  }
  if c0 == b'[' {
    if slot == 1 {
      raise ParseError::ValidationErr(
        "shell: anonymous node not allowed in predicate slot",
      )
    }
    return (@nquads.TermKind::BNode, self.fresh_bnode(sp))
  }
  // 数值 / 布尔面（仅宾语槽）：展开为 Literal
  let is_num = (
      c0 == b'+' || c0 == b'-' || c0 == b'.' || (c0 >= b'0' && c0 <= b'9')
    ) &&
    @nquads.is_numeric_span(self.data, sp.0, sp.1)
  let is_bool = @nquads.is_boolean_word(self.data, sp.0, sp.1)
  if slot != 2 && (is_num || is_bool || c0 == b'"' || c0 == b'\'') {
    raise ParseError::ValidationErr(
      "shell: literal/numeric component only allowed in object slot",
    )
  }
  if c0 == b'<' &&
    sp.1 >= 4 &&
    self.data[sp.0 + 1] == b'<' &&
    self.data[sp.0 + 2] == b'(' {
    let (c1, c2, c3, _) = self.scan_shell_parts(
      sp.0 + 3,
      sp.0 + sp.1 - 3,
      reifier_ok=false,
    )
    (@nquads.TermKind::TripleTerm, self.compose_shell_tt(c1, c2, c3, pv, bv))
  } else if c0 == b'<' && sp.1 >= 4 && self.data[sp.0 + 1] == b'<' {
    // 嵌套裸壳组件：引语语境（rify=false，shell TT 内）= 剥壳展开重编（词项
    // 本尊，嵌套壳逐层引语透明）；断言语境（rify=true，注解锚 TT）= 官方律
    // R 化——R(显式-or-fresh) + reifies 行挂池
    if rify {
      let (r_kind, r_view, tt_view) = self.shell_reifier_flow(sp, pv, bv)
      self.shell_rows.push((r_kind, r_view, tt_view))
      (r_kind, r_view)
    } else {
      let (c1, c2, c3, _) = self.scan_shell_parts(
        sp.0 + 2,
        sp.0 + sp.1 - 2,
        reifier_ok=false,
      )
      (@nquads.TermKind::TripleTerm, self.compose_shell_tt(c1, c2, c3, pv, bv))
    }
  } else if c0 == b'<' {
    let v = self.iri_term(sp, bv)
    (@nquads.TermKind::Iri, self.gate_iri(v))
  } else if c0 == b'_' {
    (@nquads.TermKind::BNode, self.gate_bnode(slice_span(self.data, sp)))
  } else if c0 == b'?' {
    // N3 特有（ADR-004）：壳内变量任槽合法，只记身份
    (@nquads.TermKind::Variable, self.gate_variable(slice_span(self.data, sp)))
  } else if c0 == b'"' || c0 == b'\'' {
    // 壳内字面量与普通宾位同一物化径：`^^PrefName` 数据类型展开（materialize_literal，
    // 词形保真零拷贝）+ 深验门（转义 / langtag / 数据类型；壳形按源 span 揭）
    let v = self.materialize_literal(sp, pv)
    (@nquads.TermKind::Literal, self.gate_literal(v, span=sp))
  } else if is_num {
    let nspan = self.expand_number(sp)
    (@nquads.TermKind::Literal, slice_span(self.arena[:], nspan))
  } else if is_bool {
    let bspan = self.expand_boolean(sp)
    (@nquads.TermKind::Literal, slice_span(self.arena[:], bspan))
  } else {
    let hit = self.expand_prefname(sp, pv, bv)
    match hit {
      Some(expanded) =>
        (
          @nquads.TermKind::Iri,
          self.gate_iri(slice_span(self.arena[:], expanded)),
        )
      None =>
        raise ParseError::ValidationErr(
          "shell: component has undeclared prefix",
        )
    }
  }
}

///|
/// 复合重编：`<<( v1 v2 v3 )>>`（展开形落 arena；谓语成分须 IRI）
fn N3Materializer::compose_shell_tt(
  self : N3Materializer,
  c1 : Span,
  c2 : Span,
  c3 : Span,
  pv : Int32,
  bv : Int32,
) -> ArrayView[Byte] raise ParseError {
  let (_, v1) = self.shell_term_view(c1, pv, bv, 0)
  let (k2, v2) = self.shell_term_view(c2, pv, bv, 1)
  if !(k2 is @nquads.TermKind::Iri) {
    raise ParseError::ValidationErr("shell: predicate component must be an IRI")
  }
  let (_, v3) = self.shell_term_view(c3, pv, bv, 2)
  let start = self.arena.length()
  self.push_str("<<( ")
  self.push_view(v1)
  self.push_byte(b' ')
  self.push_view(v2)
  self.push_byte(b' ')
  self.push_view(v3)
  self.push_str(" )>>")
  slice_span(self.arena[:], (start, self.arena.length() - start))
}

///|
/// U5 R 节点解析：显式 reifier（Iri/PrefName/BlankNode）展开；缺省 = fresh
/// 块身份键 Span(-seq, 0)（负 offset 与真 token span 无撞域——同锚连续块
/// 各领独立 R）
fn N3Materializer::expand_reifier_node(
  self : N3Materializer,
  reif : Span?,
  seq : Int32,
  pv : Int32,
  bv : Int32,
) -> (@nquads.TermKind, ArrayView[Byte]) raise ParseError {
  match reif {
    Some(r) => {
      let c0 = self.data[r.0]
      if c0 == b'<' {
        let v = self.iri_term(r, bv)
        (@nquads.TermKind::Iri, self.gate_iri(v))
      } else if c0 == b'_' {
        (@nquads.TermKind::BNode, self.gate_bnode(slice_span(self.data, r)))
      } else {
        match self.expand_prefname(r, pv, bv) {
          Some(expanded) =>
            (
              @nquads.TermKind::Iri,
              self.gate_iri(slice_span(self.arena[:], expanded)),
            )
          None =>
            raise ParseError::ValidationErr("reifier has undeclared prefix")
        }
      }
    }
    None => (@nquads.TermKind::BNode, self.fresh_bnode((-seq, 0)))
  }
}

///|
/// U5 锚行 TT 组合（断言语境）：锚行三 span 直过槽位展开臂（锚文重扫全废
/// ——合并锚文 span 退役）。嵌套锚主语壳旗：TT 首成分 R = 该块身份键。
/// 断言语境裸壳组件 R 化（rify=true）。
fn N3Materializer::compose_anchor_tt(
  self : N3Materializer,
  s_span : Span,
  p_span : Span,
  o_span : Span,
  s_shell_seq : Int32?,
  pv : Int32,
  bv : Int32,
) -> ArrayView[Byte] raise ParseError {
  let (_, v1) = match s_shell_seq {
    Some(n) => (@nquads.TermKind::BNode, self.fresh_bnode((-n, 0)))
    None => self.shell_term_view(s_span, pv, bv, 0, rify=true)
  }
  let (k2, v2) = self.shell_term_view(p_span, pv, bv, 1)
  if !(k2 is @nquads.TermKind::Iri) {
    raise ParseError::ValidationErr(
      "anchor: predicate component must be an IRI",
    )
  }
  let (_, v3) = self.shell_term_view(o_span, pv, bv, 2, rify=true)
  let start = self.arena.length()
  self.push_str("<<( ")
  self.push_view(v1)
  self.push_byte(b' ')
  self.push_view(v2)
  self.push_byte(b' ')
  self.push_view(v3)
  self.push_str(" )>>")
  slice_span(self.arena[:], (start, self.arena.length() - start))
}

///|
/// reifies 谓词视图（词表 IRI 推入 arena，往返共享）
fn N3Materializer::push_reifies_pred(self : N3Materializer) -> ArrayView[Byte] {
  let start = self.arena.length()
  self.push_str("<http://www.w3.org/1999/02/22-rdf-syntax-ns#reifies>")
  slice_span(self.arena[:], (start, self.arena.length() - start))
}

///|
/// 裸壳 reifier 流：剥 `<< >>` → 三成分 + reifier（显式展开 / 空 = fresh 壳 span memo）
/// → (R kind, R view, tt view)
fn N3Materializer::shell_reifier_flow(
  self : N3Materializer,
  sp : Span,
  pv : Int32,
  bv : Int32,
) -> (@nquads.TermKind, ArrayView[Byte], ArrayView[Byte]) raise ParseError {
  let (c1, c2, c3, reif) = self.scan_shell_parts(sp.0 + 2, sp.0 + sp.1 - 2)
  let (r_kind, r_view) = match reif {
    Some(rs) => {
      // reifier 位 = 主语位纪律（Iri/BNode/变量，拒字面量/数值/布尔）
      let (k, v) = self.shell_term_view(rs, pv, bv, 0)
      if k is @nquads.TermKind::Literal {
        raise ParseError::ValidationErr("shell: reifier cannot be a literal")
      }
      (k, v)
    }
    None => (@nquads.TermKind::BNode, self.fresh_bnode(sp))
  }
  let tt_view = self.compose_shell_tt(c1, c2, c3, pv, bv)
  (r_kind, r_view, tt_view)
}
