// ============================================================
// Turtle 人读形序列化器(TurtlePrettySerializer;ONT-1,役七十五)
// ------------------------------------------------------------
// 与 TrigSerializer(展开形 = 规范交换形)并列的表现形写出器:前缀缩写
// + 主语分组 + 谓词行 + bnode 内联 + 集合糖 + rdf:type → a。两角不同、
// 一门钉死:rows_isomorphic(parse(pretty), 原行集) 恒等(J3/J7 金罐)。
// 版式契约 = R1–R12 + 不变量 L1–L5(moonowl 茗篇 ont_modeling_review
// §13.10;金罐 J1–J6 逐字节钉死,改版 = 次版本 + CHANGELOG 版式变更条):
//   R1 文件骨架(前缀块 + 恰一空行 + 主语块 + 文末恰一换行;恒 LF)
//   R2 前缀块按名字序;不自动补表;None 档不缩写;名字非法即跳过
//   R3 主语块 = 一主语全谓词;块间空一行
//   R4 谓词行尾 ` ;` / 末行 ` .`(内联 bnode 末谓词行无尾符,`]` 收口)
//   R5 缩进 4 空格,每层 +4
//   R6 宾语同行 `, ` 连排;列表含字面量 ⇒ 一物一行;结构宾语(多行
//      内联)之后余宾一物一行;首个宾语恒坐谓词行
//   R7 bnode 内联:恰一次宾位、零图名位、沿宾位引用无环、嵌套深
//      ≤ 8、图无引用三元组壳;闭括回开括所在行的缩进;空节点 `[]`
//   R8 rdf:first/rest 链(每节恰一 first 一 rest、无他谓词、头恰一次
//      宾位、链终 rdf:nil)⇒ `( … )`;项限 IRI/字面量,否则退普通渲染
//   R9 主语序:IRI 先 bnode,码点序(码点序 = UTF-8 字节序)
//   R10 谓词序:rdf:type 优先,余码点序;`a` 例外条款 = ONT-0② 勘定:
//      0.4.1 裸 `a` + 集合/内联宾位被 span 面误分类(ttlfeed 头注
//      2026-11-01),宾位含 bnode 时写前缀形/全 IRI 而非 `a`
//   R11 宾语序:类别秩(IRI/bnode/字面量/三元组壳)+ 规范词形码点序
//   R12 词项:IRI 缩写或原样;bnode 标签/字面量/壳 verbatim(物化层
//      词法形原样,数字/布尔糖不回缩);默认图先,命名图按图名词形序
// 零重编码原则:词项 token = 源词法形原样拷贝,或「前缀切分 + 保守
// local 校验」拼接;新造语法仅结构标点。local 校验 = ASCII
// [A-Za-z0-9_.-]、点不居首尾、无 "..";不过 ⇒ 退全 IRI(空 local 同)。
// 确定性:排序全手写码点序(String 内建 < 是(长度,内容)序,禁用);
// Map 只作查寻不作遍历,遍历序不外泄;同义词形(转义差/前缀差)按
// 词形判异 = T1 口径(值规范 = RDFC-1.0 候批,不在本件)。
// ============================================================

///|
///排序档:Sorted = T1 规范形(全序码点序);Input = 输入首现序(保形
///补丁模式配 emit_prefixes=None 用)
pub(all) enum SortOrder {
  Sorted
  Input
}

///|
///前缀发射档:All = 调用方表全发(名字非法者跳过);Used = 只发被
///缩写用到的;None = 不发也不缩写
pub(all) enum PrefixEmit {
  All
  Used
  None
}

///|
pub struct TurtlePrettySerializer {
  format : SerializeFormat
  graph_policy : GraphPolicy
  prefixes : Array[(String, String)]
  order : SortOrder
  inline_bnodes : Bool
  collections : Bool
  type_as_a : Bool
  literal_per_line : Bool
  emit_prefixes : PrefixEmit
  verify : Bool
}

///|
///创建人读形序列化器(缺省 = Turtle + Strict + Sorted + 全旋钮开 +
///All 前缀 + 不自检;版式契约由 J1–J6 金罐钉)
pub fn TurtlePrettySerializer::new(
  format~ : SerializeFormat = Turtle,
  graph_policy~ : GraphPolicy = Strict,
  prefixes~ : Array[(String, String)] = [],
  order~ : SortOrder = Sorted,
  inline_bnodes~ : Bool = true,
  collections~ : Bool = true,
  type_as_a~ : Bool = true,
  literal_per_line~ : Bool = true,
  emit_prefixes~ : PrefixEmit = All,
  verify~ : Bool = false,
) -> TurtlePrettySerializer {
  {
    format,
    graph_policy,
    prefixes,
    order,
    inline_bnodes,
    collections,
    type_as_a,
    literal_per_line,
    emit_prefixes,
    verify,
  }
}

///|
let rdf_type_raw : String = "<http://www.w3.org/1999/02/22-rdf-syntax-ns#type>"

///|
let rdf_first_raw : String = "<http://www.w3.org/1999/02/22-rdf-syntax-ns#first>"

///|
let rdf_rest_raw : String = "<http://www.w3.org/1999/02/22-rdf-syntax-ns#rest>"

///|
let rdf_nil_raw : String = "<http://www.w3.org/1999/02/22-rdf-syntax-ns#nil>"

///|
///bnode 内联深度帽(R7)
let inline_depth_cap : Int32 = 8

///|
///集合链长帽(环防御)
let coll_chain_cap : Int32 = 65536

///|
///String → 码点数组(排序键;码点序 = UTF-8 字节序)
fn cps(s : String) -> Array[Int32] {
  let out : Array[Int32] = []
  for c in s {
    out.push(c.to_int())
  }
  out
}

///|
///码点序严格先于(String 内建 < 是(长度,内容)序,排序禁用)
fn cp_lt(a : Array[Int32], b : Array[Int32]) -> Bool {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    if a[i] < b[i] {
      return true
    }
    if a[i] > b[i] {
      return false
    }
  }
  a.length() < b.length()
}

///|
///码点数组全等
fn cp_eq(a : Array[Int32], b : Array[Int32]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
///键前缀判(key 以 pre 开头)
fn key_starts(key : Array[Int32], pre : Array[Int32]) -> Bool {
  if pre.length() > key.length() {
    return false
  }
  for i in 0..<pre.length() {
    if key[i] != pre[i] {
      return false
    }
  }
  true
}

///|
///归并排序(稳定;lt(a,b) = a 严格先于 b;手写避 sort_by 方向坑)
fn[T] ms_sort(arr : Array[T], lt : (T, T) -> Bool) -> Array[T] {
  let n = arr.length()
  if n <= 1 {
    return arr
  }
  let mid = n / 2
  let left : Array[T] = []
  let right : Array[T] = []
  for i in 0..<mid {
    left.push(arr[i])
  }
  for i in mid..<n {
    right.push(arr[i])
  }
  let l = ms_sort(left, lt)
  let r = ms_sort(right, lt)
  let out : Array[T] = []
  let mut i = 0
  let mut j = 0
  while i < l.length() && j < r.length() {
    if lt(r[j], l[i]) {
      out.push(r[j])
      j = j + 1
    } else {
      out.push(l[i])
      i = i + 1
    }
  }
  while i < l.length() {
    out.push(l[i])
    i = i + 1
  }
  while j < r.length() {
    out.push(r[j])
    j = j + 1
  }
  out
}

///|
///词项种类(解码面;TK = term kind)
priv enum TK {
  TIri
  TBNode
  TLit
  TTT
}

///|
///解码词项:raw = 物化词法形整段(输出原样);key = 规范词形码点键
///(IRI = 去尖括体,余 = 词形全文;类内排序/去重键)
priv struct Tm {
  kind : TK
  raw : String
  key : Array[Int32]
}

///|
///IRI 词形 → 体键(尖括剥除;非括形原样)
fn iri_body_key(text : String) -> Array[Int32] {
  let ks = cps(text)
  let n = ks.length()
  if n >= 2 && ks[0] == 60 && ks[n - 1] == 62 {
    let out : Array[Int32] = []
    for i in 1..<(n - 1) {
      out.push(ks[i])
    }
    out
  } else {
    ks
  }
}

///|
///词项视图 → Tm(不变量拒臂与 TrigSerializer 同规:PrefName/Variable/
///Formula/缺省图在词位 = 不变量破坏)
fn tm_decode(
  kind : @nquads.TermKind,
  view : ArrayView[Byte],
) -> Tm raise ParseError {
  let text = pv(view)
  match kind {
    @nquads.TermKind::Iri => {
      let key = iri_body_key(text)
      { kind: TK::TIri, raw: text, key, }
    }
    @nquads.TermKind::BNode => { kind: TK::TBNode, raw: text, key: cps(text), }
    @nquads.TermKind::Literal => { kind: TK::TLit, raw: text, key: cps(text), }
    @nquads.TermKind::TripleTerm =>
      { kind: TK::TTT, raw: text, key: cps(text), }
    @nquads.TermKind::PrefName =>
      raise ParseError::SyntaxErr(
        "Prefixed names are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::Variable =>
      raise ParseError::SyntaxErr(
        "Variables are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::Formula =>
      raise ParseError::SyntaxErr(
        "Formulas are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::DefaultGraph =>
      raise ParseError::SyntaxErr(
        "DefaultGraph is not valid in term position",
        (0, 0),
      )
  }
}

///|
///字节视图 → String(与 trig_ser_span 同源:decode_lossy 整体解码,
///禁逐字节 to_char)
fn pv(view : ArrayView[Byte]) -> String {
  @utf8.decode_lossy(Bytes::from_array(view))
}

///|
///谓词视图 → (词形, 体键)(谓词恒 IRI 词形;非尖括形 = PrefName 残留,
///拒臂同 TrigSerializer)
fn pred_of(view : ArrayView[Byte]) -> (String, Array[Int32]) raise ParseError {
  let text = pv(view)
  let ks = cps(text)
  let n = ks.length()
  if n >= 2 && ks[0] == 60 && ks[n - 1] == 62 {
    let body : Array[Int32] = []
    for i in 1..<(n - 1) {
      body.push(ks[i])
    }
    (text, body)
  } else {
    raise ParseError::SyntaxErr(
      "Prefixed names are not valid in serialized output",
      (0, 0),
    )
  }
}

///|
///类别秩(IRI 0 / bnode 1 / 字面量 2 / 壳 3;四值互异 ⇒ 秩等即同类)
fn term_rank(t : Tm) -> Int32 {
  match t.kind {
    TK::TIri => 0
    TK::TBNode => 1
    TK::TLit => 2
    TK::TTT => 3
  }
}

///|
///词项同形判(秩等 + 键等)
fn term_eq(a : Tm, b : Tm) -> Bool {
  term_rank(a) == term_rank(b) && cp_eq(a.key, b.key)
}

///|
///解码三元组行(图位缺省 = 空串秩 0;Drop 档就地清图字段,数据行不丢)
priv struct Tq {
  mut graw : String
  mut gkey : Array[Int32]
  mut grank : Int32
  s : Tm
  piri_raw : String
  pkey : Array[Int32]
  o : Tm
  idx : Int32
}

///|
///QuadEmit → Tq(主/宾位种类门与 TrigSerializer append_terms 同规)
fn tq_decode(q : @nquads.QuadEmit, idx : Int32) -> Tq raise ParseError {
  let (graw, gkey, grank) = match q.g_kind {
    @nquads.TermKind::DefaultGraph => ("", ([] : Array[Int32]), 0)
    @nquads.TermKind::Iri => {
      let g = tm_decode(q.g_kind, q.g_view)
      (g.raw, g.key, 1)
    }
    @nquads.TermKind::BNode => {
      let g = tm_decode(q.g_kind, q.g_view)
      (g.raw, g.key, 2)
    }
    _ =>
      raise ParseError::SyntaxErr(
        "Graph term kind is not valid in graph position (only IRI/blank node/default graph)",
        (0, 0),
      )
  }
  let s = match q.s_kind {
    @nquads.TermKind::Iri => tm_decode(q.s_kind, q.s_view)
    @nquads.TermKind::BNode => tm_decode(q.s_kind, q.s_view)
    @nquads.TermKind::TripleTerm => tm_decode(q.s_kind, q.s_view)
    @nquads.TermKind::Literal =>
      raise ParseError::SyntaxErr(
        "Literal subjects are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::PrefName =>
      raise ParseError::SyntaxErr(
        "Prefixed names are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::Variable =>
      raise ParseError::SyntaxErr(
        "Variables are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::Formula =>
      raise ParseError::SyntaxErr(
        "Formulas are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::DefaultGraph =>
      raise ParseError::SyntaxErr(
        "DefaultGraph is not valid in subject position",
        (0, 0),
      )
  }
  let o = match q.o_kind {
    @nquads.TermKind::Iri => tm_decode(q.o_kind, q.o_view)
    @nquads.TermKind::BNode => tm_decode(q.o_kind, q.o_view)
    @nquads.TermKind::Literal => tm_decode(q.o_kind, q.o_view)
    @nquads.TermKind::TripleTerm => tm_decode(q.o_kind, q.o_view)
    @nquads.TermKind::PrefName =>
      raise ParseError::SyntaxErr(
        "Prefixed names are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::Variable =>
      raise ParseError::SyntaxErr(
        "Variables are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::Formula =>
      raise ParseError::SyntaxErr(
        "Formulas are not valid in serialized output",
        (0, 0),
      )
    @nquads.TermKind::DefaultGraph =>
      raise ParseError::SyntaxErr(
        "DefaultGraph is not valid in object position",
        (0, 0),
      )
  }
  let (piri, pkey) = pred_of(q.predicate)
  { graw, gkey, grank, s, piri_raw: piri, pkey, o, idx, }
}

///|
///主语序(R9:IRI 先 bnode 后壳;类内码点序)
fn subj_lt(a : Tm, b : Tm) -> Bool {
  let ra = term_rank(a)
  let rb = term_rank(b)
  if ra != rb {
    return ra < rb
  }
  if !cp_eq(a.key, b.key) {
    return cp_lt(a.key, b.key)
  }
  false
}

///|
///谓词序(R10:rdf:type 优先,余码点序)
fn pred_lt(a : Tq, b : Tq) -> Bool {
  let ta = a.piri_raw == rdf_type_raw
  let tb = b.piri_raw == rdf_type_raw
  if ta != tb {
    return ta
  }
  if !cp_eq(a.pkey, b.pkey) {
    return cp_lt(a.pkey, b.pkey)
  }
  false
}

///|
///宾语序(R11:类别秩 + 规范词形码点序)
fn obj_lt(a : Tm, b : Tm) -> Bool {
  let ra = term_rank(a)
  let rb = term_rank(b)
  if ra != rb {
    return ra < rb
  }
  if !cp_eq(a.key, b.key) {
    return cp_lt(a.key, b.key)
  }
  false
}

///|
///行全序(图 → 主 → 谓 → 宾;去重序 = 终序,Sorted 档零重排)
fn tq_lt(a : Tq, b : Tq) -> Bool {
  if a.grank != b.grank {
    return a.grank < b.grank
  }
  if !cp_eq(a.gkey, b.gkey) {
    return cp_lt(a.gkey, b.gkey)
  }
  if subj_lt(a.s, b.s) {
    return true
  }
  if subj_lt(b.s, a.s) {
    return false
  }
  if pred_lt(a, b) {
    return true
  }
  if pred_lt(b, a) {
    return false
  }
  obj_lt(a.o, b.o)
}

///|
///行全等(去重判)
fn tq_eq(a : Tq, b : Tq) -> Bool {
  a.grank == b.grank &&
  cp_eq(a.gkey, b.gkey) &&
  term_eq(a.s, b.s) &&
  a.piri_raw == b.piri_raw &&
  term_eq(a.o, b.o)
}

///|
///前缀表条目(iri_raw = 调用方给的串;bare = 未带尖括,发射时补)
priv struct Pfx {
  name : String
  nkey : Array[Int32]
  iri_raw : String
  ikey : Array[Int32]
  usable : Bool
  bare : Bool
}

///|
///前缀名合法性(PN_PREFIX 保守子集:首字字母,余 [A-Za-z0-9_.-],
///尾非点;空名 = 缺省前缀 ":")
fn pfx_name_ok(name : String) -> Bool {
  let ks = cps(name)
  let n = ks.length()
  if n == 0 {
    return true
  }
  let c0 = ks[0]
  if !((c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122)) {
    return false
  }
  if ks[n - 1] == 46 {
    return false
  }
  for i in 0..<n {
    let c = ks[i]
    let okc = (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      (c >= 48 && c <= 57) ||
      c == 95 ||
      c == 45 ||
      c == 46
    if !okc {
      return false
    }
  }
  true
}

///|
///local 部合法性(PN_LOCAL 保守子集:ASCII [A-Za-z0-9_.-],点不居
///首尾、无 "..";空 = 不可缩写)
fn local_ok(key : Array[Int32], pl : Int32) -> Bool {
  let n = key.length()
  if pl >= n {
    return false
  }
  let mut prev_dot = false
  for i in pl..<n {
    let c = key[i]
    let okc = (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      c == 95 ||
      c == 45 ||
      c == 46
    if !okc {
      return false
    }
    if c == 46 {
      if i == pl || i == n - 1 {
        return false
      }
      if prev_dot {
        return false
      }
      prev_dot = true
    } else {
      prev_dot = false
    }
  }
  true
}

///|
///前缀表整备(同名去重保首现;尖括有无自适应)
fn build_pfxs(self : TurtlePrettySerializer) -> Array[Pfx] {
  let out : Array[Pfx] = []
  for pr in self.prefixes {
    let name = pr.0
    let iri = pr.1
    let mut dup = false
    for p in out {
      if p.name == name {
        dup = true
      }
    }
    if dup {
      continue
    }
    let ks = cps(iri)
    let n = ks.length()
    let bracketed = n >= 2 && ks[0] == 60 && ks[n - 1] == 62
    let ikey = if bracketed {
      let body : Array[Int32] = []
      for i in 1..<(n - 1) {
        body.push(ks[i])
      }
      body
    } else {
      ks
    }
    out.push({
      name,
      nkey: cps(name),
      iri_raw: iri,
      ikey,
      usable: pfx_name_ok(name),
      bare: !bracketed,
    })
  }
  out
}

///|
///主语块谓词组
priv struct PredObs {
  piri_raw : String
  pkey : Array[Int32]
  obs : Array[Tm]
}

///|
///主语块(R3:一主语全谓词)
priv struct SBlock {
  subj : Tm
  preds : Array[PredObs]
}

///|
///Sorted 档块构造(去重序已按 主/谓[type 先]/宾 排好,取连续段)
fn blocks_sorted(sec : Array[Tq]) -> Array[SBlock] {
  let blocks : Array[SBlock] = []
  for t in sec {
    let mut newb = true
    if blocks.length() > 0 {
      let lb = blocks[blocks.length() - 1]
      if term_eq(lb.subj, t.s) {
        newb = false
        let lp = lb.preds[lb.preds.length() - 1]
        if lp.piri_raw == t.piri_raw {
          lp.obs.push(t.o)
        } else {
          lb.preds.push({ piri_raw: t.piri_raw, pkey: t.pkey, obs: [t.o], })
        }
      }
    }
    if newb {
      blocks.push({
        subj: t.s,
        preds: [{ piri_raw: t.piri_raw, pkey: t.pkey, obs: [t.o], }],
      })
    }
  }
  blocks
}

///|
///Input 档块构造(首现序:块/谓词/宾语皆按输入序归组)
fn blocks_input(sec : Array[Tq]) -> Array[SBlock] {
  let byidx = ms_sort(sec, fn(a, b) { a.idx < b.idx })
  let blocks : Array[SBlock] = []
  for t in byidx {
    let mut bi = -1
    for k in 0..<blocks.length() {
      if term_eq(blocks[k].subj, t.s) {
        bi = k
      }
    }
    if bi >= 0 {
      let b = blocks[bi]
      let mut pi = -1
      for k in 0..<b.preds.length() {
        if b.preds[k].piri_raw == t.piri_raw {
          pi = k
        }
      }
      if pi >= 0 {
        b.preds[pi].obs.push(t.o)
      } else {
        b.preds.push({ piri_raw: t.piri_raw, pkey: t.pkey, obs: [t.o], })
      }
    } else {
      blocks.push({
        subj: t.s,
        preds: [{ piri_raw: t.piri_raw, pkey: t.pkey, obs: [t.o], }],
      })
    }
  }
  blocks
}

///|
///图内 bnode 分析账(G = per-graph context)
priv struct GCtx {
  blocks : Array[SBlock]
  lbl_map : Map[String, Int32]
  inlineable : Array[Bool]
  block_of : Array[Int32]
  coll_items : Array[Array[Tm]]
  consumed : Array[Bool]
}

///|
///空分析账(serialize 起始占位)
fn empty_g() -> GCtx {
  {
    blocks: [],
    lbl_map: Map([]),
    inlineable: [],
    block_of: [],
    coll_items: [],
    consumed: [],
  }
}

///|
///bnode 标签登记(查寻面 Map,遍历序不外泄)
fn lbl_add(
  labels : Array[String],
  lbl_map : Map[String, Int32],
  raw : String,
) -> Unit {
  if lbl_map.get(raw) is None {
    lbl_map.set(raw, labels.length())
    labels.push(raw)
  }
}

///|
///图内 bnode 分析(R7/R8:occ/环/深/内联/集合)
fn analyze(
  ser : TurtlePrettySerializer,
  blocks : Array[SBlock],
  gnames : Array[Tm],
) -> GCtx {
  let labels : Array[String] = []
  let lbl_map : Map[String, Int32] = Map([])
  for b in blocks {
    if b.subj.kind is TK::TBNode {
      lbl_add(labels, lbl_map, b.subj.raw)
    }
    for po in b.preds {
      for o in po.obs {
        if o.kind is TK::TBNode {
          lbl_add(labels, lbl_map, o.raw)
        }
      }
    }
  }
  for g in gnames {
    if g.kind is TK::TBNode {
      lbl_add(labels, lbl_map, g.raw)
    }
  }
  let n = labels.length()
  let occ_obj : Array[Int32] = Array::make(n, 0)
  let occ_graph : Array[Int32] = Array::make(n, 0)
  let block_of : Array[Int32] = Array::make(n, -1)
  let edges : Array[Array[Int32]] = []
  let mut z = 0
  while z < n {
    edges.push([])
    z = z + 1
  }
  for bi in 0..<blocks.length() {
    let b = blocks[bi]
    if b.subj.kind is TK::TBNode {
      match lbl_map.get(b.subj.raw) {
        Some(si) => {
          block_of[si] = bi
          for po in b.preds {
            for o in po.obs {
              if o.kind is TK::TBNode {
                match lbl_map.get(o.raw) {
                  Some(oi) => edges[si].push(oi)
                  None => ()
                }
              }
            }
          }
        }
        None => ()
      }
    }
    for po in b.preds {
      for o in po.obs {
        if o.kind is TK::TBNode {
          match lbl_map.get(o.raw) {
            Some(oi) => occ_obj[oi] = occ_obj[oi] + 1
            None => ()
          }
        }
      }
    }
  }
  for g in gnames {
    if g.kind is TK::TBNode {
      match lbl_map.get(g.raw) {
        Some(gi) => occ_graph[gi] = occ_graph[gi] + 1
        None => ()
      }
    }
  }
  // forcelabel 预扫(J7 trig-turtle-06 铁证:集合/内联糖宾语后随 `;`
  // 续谓词 = 物化污染变体)——糖只许块内末谓词位;非末谓词的结构宾语
  // (有块者)一律降级标签块,该标签全文档不再吃糖。空 bnode 无块,
  // `[]` 无展开面,不受此限。
  let forcelabel : Array[Bool] = Array::make(n, false)
  for b in blocks {
    let m = b.preds.length()
    let mut pi = 0
    while pi < m - 1 {
      for o in b.preds[pi].obs {
        if o.kind is TK::TBNode {
          match lbl_map.get(o.raw) {
            Some(oi) => if block_of[oi] >= 0 { forcelabel[oi] = true }
            None => ()
          }
        }
      }
      pi = pi + 1
    }
  }
  // 壳检测(R7/R8 关糖条件)
  let mut has_tt = false
  for b in blocks {
    if b.subj.kind is TK::TTT {
      has_tt = true
    }
    for po in b.preds {
      for o in po.obs {
        if o.kind is TK::TTT {
          has_tt = true
        }
      }
    }
  }
  // 环检测(宾位引用图;迭代 DFS 三色)
  let color : Array[Int32] = Array::make(n, 0)
  let on_cycle : Array[Bool] = Array::make(n, false)
  for s in 0..<n {
    if color[s] != 0 {
      continue
    }
    let stk : Array[Int32] = [s]
    let ptr : Array[Int32] = [0]
    color[s] = 1
    while stk.length() > 0 {
      let top = stk[stk.length() - 1]
      let e = edges[top]
      let p = ptr[ptr.length() - 1]
      if p < e.length() {
        ptr[ptr.length() - 1] = p + 1
        let c2 = e[p]
        if color[c2] == 0 {
          color[c2] = 1
          stk.push(c2)
          ptr.push(0)
        } else if color[c2] == 1 {
          let mut k = stk.length() - 1
          while k >= 0 {
            on_cycle[stk[k]] = true
            if stk[k] == c2 {
              break
            }
            k = k - 1
          }
        }
      } else {
        color[top] = 2
        let _ = stk.pop()
        let _ = ptr.pop()
      }
    }
  }
  // 内联候选 + 嵌套深(候选子图 = 去环后 DAG;后序迭代)
  let cand : Array[Bool] = Array::make(n, false)
  for i in 0..<n {
    cand[i] = occ_obj[i] == 1 &&
      occ_graph[i] == 0 &&
      !on_cycle[i] &&
      !forcelabel[i] &&
      !has_tt
  }
  let depth : Array[Int32] = Array::make(n, 0)
  let seen : Array[Int32] = Array::make(n, 0)
  for s in 0..<n {
    if !cand[s] || seen[s] != 0 {
      continue
    }
    let stk : Array[Int32] = [s]
    let ptr : Array[Int32] = [0]
    seen[s] = 1
    while stk.length() > 0 {
      let top = stk[stk.length() - 1]
      let e = edges[top]
      let p = ptr[ptr.length() - 1]
      if p < e.length() {
        ptr[ptr.length() - 1] = p + 1
        let c2 = e[p]
        if cand[c2] && seen[c2] == 0 {
          seen[c2] = 1
          stk.push(c2)
          ptr.push(0)
        }
      } else {
        let mut mx = 0
        for c3 in edges[top] {
          if cand[c3] && depth[c3] > mx {
            mx = depth[c3]
          }
        }
        depth[top] = 1 + mx
        seen[top] = 2
        let _ = stk.pop()
        let _ = ptr.pop()
      }
    }
  }
  let inlineable : Array[Bool] = Array::make(n, false)
  for i in 0..<n {
    inlineable[i] = ser.inline_bnodes && cand[i] && depth[i] <= inline_depth_cap
  }
  // 集合检测(R8;cons = 恰 first+rest 无他谓词 + 恰一次宾位)
  let coll_items : Array[Array[Tm]] = Array::make(n, [])
  let consumed : Array[Bool] = Array::make(n, false)
  if ser.collections && !has_tt {
    let fc : Array[Int32] = Array::make(n, 0)
    let rc : Array[Int32] = Array::make(n, 0)
    let oc : Array[Int32] = Array::make(n, 0)
    for b in blocks {
      if b.subj.kind is TK::TBNode {
        match lbl_map.get(b.subj.raw) {
          Some(si) =>
            for po in b.preds {
              if po.piri_raw == rdf_first_raw {
                fc[si] = fc[si] + 1
              } else if po.piri_raw == rdf_rest_raw {
                rc[si] = rc[si] + 1
              } else {
                oc[si] = oc[si] + 1
              }
            }
          None => ()
        }
      }
    }
    for c in 0..<n {
      if !(occ_obj[c] == 1 &&
        occ_graph[c] == 0 &&
        !on_cycle[c] &&
        !forcelabel[c]) {
        continue
      }
      if !(fc[c] == 1 && rc[c] == 1 && oc[c] == 0) {
        continue
      }
      if block_of[c] < 0 {
        continue
      }
      // 唯一引用面:被候选 cons 的 rest 引 = 内节,由链头消费
      let mut ref_rest_from_cand = false
      for b2 in blocks {
        if b2.subj.kind is TK::TBNode {
          match lbl_map.get(b2.subj.raw) {
            Some(si2) =>
              for po in b2.preds {
                if po.piri_raw == rdf_rest_raw {
                  for o in po.obs {
                    if o.kind is TK::TBNode && o.raw == labels[c] {
                      if cand[si2] &&
                        fc[si2] == 1 &&
                        rc[si2] == 1 &&
                        oc[si2] == 0 {
                        ref_rest_from_cand = true
                      }
                    }
                  }
                }
              }
            None => ()
          }
        }
      }
      if ref_rest_from_cand {
        continue
      }
      // 链走查(头 → rest → … → nil;项限 IRI/字面量)
      let items : Array[Tm] = []
      let visited : Array[Int32] = []
      let mut cur = c
      let mut ok = true
      while ok {
        let mut rep = false
        for v in visited {
          if v == cur {
            rep = true
          }
        }
        if rep || visited.length() > coll_chain_cap {
          ok = false
          break
        }
        visited.push(cur)
        if block_of[cur] < 0 || !(fc[cur] == 1 && rc[cur] == 1 && oc[cur] == 0) {
          ok = false
          break
        }
        let b3 = blocks[block_of[cur]]
        let mut fitem : Tm? = None
        let mut robj : Tm? = None
        for po in b3.preds {
          if po.piri_raw == rdf_first_raw && po.obs.length() == 1 {
            fitem = Some(po.obs[0])
          }
          if po.piri_raw == rdf_rest_raw && po.obs.length() == 1 {
            robj = Some(po.obs[0])
          }
        }
        let mut fin = false
        let mut step = -1
        match fitem {
          Some(it) =>
            if it.kind is TK::TIri || it.kind is TK::TLit {
              items.push(it)
            } else {
              ok = false
            }
          None => ok = false
        }
        if ok {
          match robj {
            Some(r) =>
              if r.kind is TK::TIri && r.raw == rdf_nil_raw {
                fin = true
              } else if r.kind is TK::TBNode {
                match lbl_map.get(r.raw) {
                  Some(ri) =>
                    if cand[ri] &&
                      fc[ri] == 1 &&
                      rc[ri] == 1 &&
                      oc[ri] == 0 &&
                      block_of[ri] >= 0 {
                      step = ri
                    } else {
                      ok = false
                    }
                  None => ok = false
                }
              } else {
                ok = false
              }
            None => ok = false
          }
        }
        if !ok {
          break
        }
        if fin {
          for v in visited {
            consumed[v] = true
          }
          coll_items[c] = items
          break
        }
        cur = step
      }
    }
  }
  { blocks, lbl_map, inlineable, block_of, coll_items, consumed, }
}

///|
///渲染上下文(ser/buf/pfxs/used 跨图共享;g 逐图换装)
priv struct WCtx {
  ser : TurtlePrettySerializer
  buf : StringBuilder
  pfxs : Array[Pfx]
  used : Array[String]
  mut g : GCtx
}

///|
fn wr_indent(buf : StringBuilder, n : Int32) -> Unit {
  let mut i = 0
  while i < n {
    buf.write_char(' ')
    i = i + 1
  }
}

///|
///IRI 发射(R12:最长前缀匹配 + local 校验;同长取名字码点序小者;
///local 从词形原字符写出 = 零重编码;退路 = 全 IRI 原样)
fn wr_iri(w : WCtx, key : Array[Int32], raw : String) -> Unit {
  let mut done = false
  match w.ser.emit_prefixes {
    PrefixEmit::None => ()
    _ => {
      let mut bpl = -1
      let mut bname = ""
      for pi in 0..<w.pfxs.length() {
        let p = w.pfxs[pi]
        if !p.usable {
          continue
        }
        let pl = p.ikey.length()
        if pl == 0 || pl >= key.length() {
          continue
        }
        if !key_starts(key, p.ikey) {
          continue
        }
        if !local_ok(key, pl) {
          continue
        }
        if pl > bpl || (pl == bpl && cp_lt(p.nkey, cps(bname))) {
          bpl = pl
          bname = p.name
        }
      }
      if bpl >= 0 {
        w.buf.write_string(bname)
        w.buf.write_char(':')
        let mut bi = 0
        let mut first = true
        for ch in raw {
          if first {
            first = false
            continue
          }
          if bi >= bpl && bi < key.length() {
            w.buf.write_char(ch)
          }
          if bi >= key.length() {
            break
          }
          bi = bi + 1
        }
        let mut hit = false
        for u in w.used {
          if u == bname {
            hit = true
          }
        }
        if !hit {
          w.used.push(bname)
        }
        done = true
      }
    }
  }
  if !done {
    w.buf.write_string(raw)
  }
}

///|
///简单词项发射(集合项用:IRI 缩写,余 verbatim)
fn wr_term_simple(w : WCtx, t : Tm) -> Unit {
  if t.kind is TK::TIri {
    wr_iri(w, t.key, t.raw)
  } else {
    w.buf.write_string(t.raw)
  }
}

///|
///谓词发射(R10:顶层非 bnode 宾位且旋钮开 ⇒ `a`;括号体内恒 IRI 形
///——ONT-1 J7 勘定:裸 a 在括号体内会污染外层语句谓词的物化(上游
///2026-11-01 角案的污染变体,subm-10/lists-06 双铁证),产出侧自保)
fn wr_pred(w : WCtx, po : PredObs, in_inline : Bool) -> Unit {
  let mut used_a = false
  if po.piri_raw == rdf_type_raw && w.ser.type_as_a && !in_inline {
    let mut bnode_obj = false
    for o in po.obs {
      if o.kind is TK::TBNode {
        bnode_obj = true
      }
    }
    if !bnode_obj {
      w.buf.write_char('a')
      used_a = true
    }
  }
  if !used_a {
    wr_iri(w, po.pkey, po.piri_raw)
  }
}

///|
///结构宾语判(多行渲染 = 非空内联 bnode;`[]` 与集合单行不算)
fn obj_struct_p(w : WCtx, t : Tm) -> Bool {
  if !(t.kind is TK::TBNode) {
    return false
  }
  match w.g.lbl_map.get(t.raw) {
    Some(ii) =>
      w.g.coll_items[ii].length() == 0 &&
      w.g.inlineable[ii] &&
      w.g.block_of[ii] >= 0
    None => false
  }
}

///|
///宾语发射(R7/R8/R12:集合糖 → 内联 → verbatim)
fn wr_obj(w : WCtx, t : Tm, open_indent : Int32) -> Unit {
  if t.kind is TK::TBNode {
    match w.g.lbl_map.get(t.raw) {
      Some(ii) => {
        if w.g.coll_items[ii].length() > 0 {
          w.buf.write_string("( ")
          let items = w.g.coll_items[ii]
          for k in 0..<items.length() {
            if k > 0 {
              w.buf.write_string(" ")
            }
            wr_term_simple(w, items[k])
          }
          w.buf.write_string(" )")
          return
        }
        if w.g.inlineable[ii] {
          let bidx = w.g.block_of[ii]
          if bidx < 0 {
            w.buf.write_string("[]")
            return
          }
          w.buf.write_char('[')
          w.buf.write_char('\n')
          wr_indent(w.buf, open_indent + 4)
          wr_preds_inline(w, w.g.blocks[bidx], open_indent + 4)
          w.buf.write_char('\n')
          wr_indent(w.buf, open_indent)
          w.buf.write_char(']')
          return
        }
        w.buf.write_string(t.raw)
        return
      }
      None => ()
    }
  }
  if t.kind is TK::TIri {
    wr_iri(w, t.key, t.raw)
  } else {
    w.buf.write_string(t.raw)
  }
}

///|
///内联 bnode 体发射(无主语;谓词行全在 base,末行无尾符由 `]` 收口)
fn wr_preds_inline(w : WCtx, b : SBlock, base : Int32) -> Unit {
  let m = b.preds.length()
  for i in 0..<m {
    if i > 0 {
      w.buf.write_char('\n')
      wr_indent(w.buf, base)
    }
    let po = b.preds[i]
    wr_pred(w, po, true)
    w.buf.write_char(' ')
    let term = if i < m - 1 { " ;" } else { "" }
    wr_objects(w, po.obs, base, term)
  }
}

///|
///宾语列表发射(R6:同行连排;含字面量一物一行;结构宾语后余宾一物
///一行;终结符随末宾)
fn wr_objects(
  w : WCtx,
  objs : Array[Tm],
  indent : Int32,
  term : String,
) -> Unit {
  let n = objs.length()
  let mut any_lit = false
  for o in objs {
    if o.kind is TK::TLit {
      any_lit = true
    }
  }
  let multi = w.ser.literal_per_line && any_lit
  let mut prev_struct = false
  for i in 0..<n {
    if i > 0 {
      if prev_struct {
        w.buf.write_char(',')
        w.buf.write_char('\n')
        wr_indent(w.buf, indent + 4)
      } else if multi {
        w.buf.write_string(" ,")
        w.buf.write_char('\n')
        wr_indent(w.buf, indent + 4)
      } else {
        w.buf.write_string(", ")
      }
    }
    wr_obj(w, objs[i], indent)
    prev_struct = obj_struct_p(w, objs[i])
  }
  w.buf.write_string(term)
}

///|
///主语块发射(R3–R5:首行主语+首谓词;谓词行缩进 base+4;终结符
///非末谓词 ` ;`,末谓词 last_term)
fn wr_block(w : WCtx, b : SBlock, base : Int32, last_term : String) -> Unit {
  wr_indent(w.buf, base)
  if b.subj.kind is TK::TIri {
    wr_iri(w, b.subj.key, b.subj.raw)
  } else {
    w.buf.write_string(b.subj.raw)
  }
  w.buf.write_char(' ')
  let m = b.preds.length()
  for i in 0..<m {
    let li = if i == 0 { base } else { base + 4 }
    if i > 0 {
      w.buf.write_char('\n')
      wr_indent(w.buf, li)
    }
    let po = b.preds[i]
    wr_pred(w, po, false)
    w.buf.write_char(' ')
    let term = if i < m - 1 { " ;" } else { last_term }
    wr_objects(w, po.obs, li, term)
  }
}

///|
///主语块可见性(内联/集合消费的 bnode 不再作顶层块)
fn block_visible(w : WCtx, b : SBlock) -> Bool {
  if !(b.subj.kind is TK::TBNode) {
    return true
  }
  match w.g.lbl_map.get(b.subj.raw) {
    Some(i) => !w.g.consumed[i] && !w.g.inlineable[i]
    None => true
  }
}

///|
///行四元组(verify 对拍面;graphless = Drop 后全按缺省图)
fn rows_of(
  quads : Array[@nquads.QuadEmit],
  graphless : Bool,
) -> Array[(String, String, String, String)] raise ParseError {
  let rows : Array[(String, String, String, String)] = []
  for q in quads {
    let g = if graphless {
      ""
    } else {
      match q.g_kind {
        @nquads.TermKind::DefaultGraph => ""
        _ => tm_decode(q.g_kind, q.g_view).raw
      }
    }
    let s = tm_decode(q.s_kind, q.s_view).raw
    let o = tm_decode(q.o_kind, q.o_view).raw
    rows.push((g, s, pv(q.predicate), o))
  }
  rows
}

///|
///前缀块文本(R1/R2;usable 过滤 + 名字序;Used 档按实际用到)
fn prefix_text(
  self : TurtlePrettySerializer,
  pfxs : Array[Pfx],
  used : Array[String],
) -> String {
  let buf = StringBuilder()
  let emit_list : Array[Pfx] = []
  match self.emit_prefixes {
    PrefixEmit::All =>
      for p in pfxs {
        if p.usable {
          emit_list.push(p)
        }
      }
    PrefixEmit::Used =>
      for p in pfxs {
        if !p.usable {
          continue
        }
        let mut hit = false
        for u in used {
          if u == p.name {
            hit = true
          }
        }
        if hit {
          emit_list.push(p)
        }
      }
    PrefixEmit::None => ()
  }
  let sorted = ms_sort(emit_list, fn(a, b) { cp_lt(a.nkey, b.nkey) })
  for p in sorted {
    buf.write_string("@prefix ")
    buf.write_string(p.name)
    buf.write_string(": ")
    if p.bare {
      buf.write_char('<')
      buf.write_string(p.iri_raw)
      buf.write_char('>')
    } else {
      buf.write_string(p.iri_raw)
    }
    buf.write_string(" .\n")
  }
  buf.to_string()
}

///|
///图段连续终点(同图键切分)
fn graph_run_end(arr : Array[Tq], i : Int32) -> Int32 {
  let mut j = i + 1
  while j < arr.length() {
    if arr[j].grank == arr[i].grank && cp_eq(arr[j].gkey, arr[i].gkey) {
      j = j + 1
    } else {
      break
    }
  }
  j
}

///|
///序列化 quad 集合为人读形 Turtle/TriG 文本(版式契约 R1–R12;verify
///开档 = 产出过自家 parser + 同构判,红即 raise)
pub fn TurtlePrettySerializer::serialize(
  self : TurtlePrettySerializer,
  quads : Array[@nquads.QuadEmit],
) -> String raise ParseError {
  // ① 解码
  let all : Array[Tq] = []
  for i in 0..<quads.length() {
    all.push(tq_decode(quads[i], i))
  }
  // ② Turtle 图名策略(与 TrigSerializer 同规:Strict 阻断 / Drop 丢弃)
  let mut has_named = false
  for t in all {
    if t.grank != 0 {
      has_named = true
    }
  }
  if self.format is SerializeFormat::Turtle && has_named {
    match self.graph_policy {
      GraphPolicy::Strict =>
        raise ParseError::SyntaxErr(
          "Graph term is not representable in Turtle (use TriG format or Drop policy)",
          (0, 0),
        )
      GraphPolicy::Drop =>
        for t in all {
          t.graw = ""
          t.gkey = []
          t.grank = 0
        }
    }
  }
  // ③ 去重(键序 = 图/主/谓/宾全序;排序相邻去重;此序即 Sorted 终序)
  let sorted_all = ms_sort(all, fn(a, b) { tq_lt(a, b) })
  let dedup : Array[Tq] = []
  for i in 0..<sorted_all.length() {
    if i == 0 || !tq_eq(sorted_all[i], sorted_all[i - 1]) {
      dedup.push(sorted_all[i])
    }
  }
  // ④ 图分组渲染(默认图先;命名图按图名词形序)
  let pfxs = build_pfxs(self)
  let buf = StringBuilder()
  let w : WCtx = { ser: self, buf, pfxs, used: [], g: empty_g(), }
  // 段收集 + 文档级分析(TriG bnode 标签 = 文档级作用域:同一标签跨
  // 缺省图与命名图 = 同一节点,occ/环/深/集合必须全文档计,逐图计会把
  // 跨图单引用误判内联 = J7 labeled_blank_node_object 族铁证)
  let sections : Array[(Tm?, Array[SBlock])] = []
  let doc_blocks : Array[SBlock] = []
  let gnames : Array[Tm] = []
  let mut i = 0
  while i < dedup.length() {
    let j = graph_run_end(dedup, i)
    let sec : Array[Tq] = []
    for k in i..<j {
      sec.push(dedup[k])
    }
    let gterm : Tm? = if sec[0].grank == 0 {
      None
    } else {
      Some({
        kind: if sec[0].grank == 1 {
          TK::TIri
        } else {
          TK::TBNode
        },
        raw: sec[0].graw,
        key: sec[0].gkey,
      })
    }
    let blocks = match self.order {
      SortOrder::Sorted => blocks_sorted(sec)
      SortOrder::Input => blocks_input(sec)
    }
    sections.push((gterm, blocks))
    match gterm {
      Some(g) => if g.kind is TK::TBNode { gnames.push(g) }
      None => ()
    }
    for b in blocks {
      doc_blocks.push(b)
    }
    i = j
  }
  w.g = analyze(self, doc_blocks, gnames)
  let mut wrote = false
  for sec_pair in sections {
    let gterm = sec_pair.0
    let blocks = sec_pair.1
    if wrote {
      w.buf.write_char('\n')
    }
    match gterm {
      None => {
        let mut firstb = true
        for b in blocks {
          if !block_visible(w, b) {
            continue
          }
          if !firstb {
            w.buf.write_char('\n')
          }
          firstb = false
          wr_block(w, b, 0, " .")
          w.buf.write_char('\n')
        }
      }
      Some(g) => {
        if g.kind is TK::TIri {
          wr_iri(w, g.key, g.raw)
        } else {
          w.buf.write_string(g.raw)
        }
        w.buf.write_string(" {\n")
        let mut firstb = true
        for b in blocks {
          if !block_visible(w, b) {
            continue
          }
          if !firstb {
            w.buf.write_char('\n')
          }
          firstb = false
          wr_block(w, b, 4, " .")
          w.buf.write_char('\n')
        }
        w.buf.write_string("}\n")
      }
    }
    wrote = true
  }
  let body = w.buf.to_string()
  let head = prefix_text(self, pfxs, w.used)
  let out = if !wrote {
    head
  } else if head != "" {
    head + "\n" + body
  } else {
    body
  }
  // ⑤ 自检(verify 开档:重解析 + 同构)
  if self.verify {
    let bytes = @utf8.encode(out).to_array()
    let sec2 = bytes[:]
    let dial = if self.format is SerializeFormat::Turtle {
      TrigDialect::Turtle
    } else {
      TrigDialect::TriG
    }
    let slice2 = TrigSliceParser::new(
      TrigEngine::from_bytes(bytes, dialect=dial),
      sec2,
      lenient=false,
    )
    let (spans2, errs2) = slice2.parse_all()
    if errs2.length() > 0 {
      raise ParseError::SyntaxErr("verify: reparse failed: \{errs2[0]}", (0, 0))
    }
    let mat2 = TrigMaterializer::new(
      sec2,
      slice2.engine.ctx.prefixes,
      bases=slice2.engine.ctx.bases,
    )
    let (emits2, merrs2) = mat2.materialize_all(spans2)
    if merrs2.length() > 0 {
      raise ParseError::SyntaxErr(
        "verify: rematerialize failed: \{merrs2[0]}",
        (0, 0),
      )
    }
    let graphless = self.format is SerializeFormat::Turtle
    let iso = @nquads.rows_isomorphic(
      rows_of(quads, graphless),
      rows_of(emits2, graphless),
    ) catch {
      _ => false
    }
    if !iso {
      raise ParseError::SyntaxErr("verify: roundtrip not isomorphic", (0, 0))
    }
  }
  out
}
