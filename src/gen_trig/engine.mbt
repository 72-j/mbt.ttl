// ===== 装配层补充（Assembly）：解析引擎主循环（薄机械层，与 nquads 同模板） =====
// 职责切分（与 nquads engine.mbt 同宪法）：
//   - 本文件只做状态机机械：驱动 step、按 Effect 意图执行（发射 snapshot+按
//     scope 重置、Enter/ExitGraph 通知）、错误恢复、EOF 判脏收尾。
//   - 切片组装/验证/物化全部上移 SliceParser；层间只传 span 快照（TrigPendingQuad）。
//   - trig 与 nquads 模板的差异点（均有据可查）：
//     1) 无 per-next begin_record：TriG 状态连续（图块/前缀账本跨 quad 存续），
//        begin_record 仅在引擎构造时调用一次（Supervisor 契约不变，实现换语义）。
//     2) Sequence 意图串列：loop 顺序解释，EmitQuad 组装上抛后继续执行余下意图
//        （`}` 前省点 = [EmitQuad(SPO), ExitGraph]）。
//     3) 恢复停在 Dot 或 Rbrace：图块内保 graph 槽位回 GraphExpectSubject；
//        顶层回 TrigExpectSubject。停在不消费的 Rbrace 前界，下一轮表格闭合图块。
//     4) EOF 判脏自排水：finish_at_end 报错后自清 ctx，防 parse_all 无限重报
//        （nquads 靠 begin_record 复位，trig 无 per-next 反向复位点，自清）。
//     5) Enter/ExitGraph 双语义收口（2026-09-02 定案：维持现状，文档收口，不引入
//        action_args 机制保持 TOML 表简洁）：ExitGraph 有两条路由——
//        a) 动作路径：TrigActions::exit_graph 直接返回该 effect → dispatch →
//           handle_exit_graph（`}` 前省点无待发射时）；
//        b) 串列路径：`}` 前省点有待发射 = Sequence([EmitQuad(SPO), ExitGraph])
//           → interpret 顺序解释，emit 组装上抛后经 on_exit_graph 钩子退图。
//        两条路由语义同源（退图通知），只是"有无 pending 发射"的机械差异；
//        EnterGraph 无 Sequence 嵌入形态，恒走动作路径。

///|
/// 词法源 trait：仅约束"逐 token 推进"的运行时接口
/// 实现：TrigLexerAdapter（lexer_adapter.mbt，包 @nquads.Lexermoon）
pub trait TrigLexerSource {
  fn next(Self) -> TrigEvent? // 换行/注释已过滤；数据尾以 TrigEOF 合法送达一次，其后 None=枯竭兜底
  fn pos(Self) -> Int32 // 当前词法位置（兜底错误定位用）
  fn byte_at(Self, Int32) -> Byte // 数据直查（词内尾点裁决用）
}

///|
/// 事件载荷 span 提取：无 payload 事件给 (0,0)（UnexpectedEvent 兜底定位，
/// loop 会再用 lexer.pos() 补全真实位置）
fn span_of_event(event : TrigEvent) -> Span {
  match event {
    TrigIri(span) => span
    TrigBlankNode(span) => span
    TrigLiteral(span) => span
    TrigPrefName(span) => span
    TrigTripleTerm(span) => span
    TrigBracketTripleTerm(span) => span
    TrigKeywordA(span) => span
    TrigLbracket(span) => span
    TrigAnon(span) => span
    TrigLparen(span) => span
    TrigKeywordX(span) => span
    TrigUnknown(span) => span
    TrigAt
    | TrigPrefixKw
    | TrigBaseKw
    | TrigGraphKw
    | TrigVersionKw
    | TrigTilde
    | TrigAnnotStart
    | TrigAnnotEnd
    | TrigComma
    | TrigSemicolon
    | TrigDot
    | TrigLbrace
    | TrigRbrace
    | TrigRbracket
    | TrigRparen
    | TrigBang
    | TrigCaret
    | TrigImplies
    | TrigImpliedBy
    | TrigForAllKw
    | TrigForSomeKw
    | TrigKeywordsKw
    | TrigEOF => (0, 0)
  }
}

///|
/// 词内尾标点裁决：无脑扫把语句结构符吞进词尾（<s>. / _:o. /
/// "v"^^<dt>; / "v"@en,）时剥离尾标点，由 loop 合成对应事件回灌
/// 转移表（决策仍在表，机械在此）。T22(ADR-NQ-011 续)：`;` `,`
/// 与 `.` 同族——typed-literal 后缀无脑扫把三形全吞，原补偿只认
/// `.` 致 `^^dt;` 结构误（complex-data-2/sort-numbers/
/// temporalProximity01 实证）。
fn[L : TrigLexerSource] trim_trailing_punct(
  lexer : L,
  span : Span,
) -> (Span, TrigEvent?) {
  let (off, len) = span
  if len > 0 {
    let last = lexer.byte_at(off + len - 1)
    if last == b'.' {
      return ((off, len - 1), Some(TrigEvent::TrigDot))
    }
    if last == b';' {
      return ((off, len - 1), Some(TrigEvent::TrigSemicolon))
    }
    if last == b',' {
      return ((off, len - 1), Some(TrigEvent::TrigComma))
    }
  }
  (span, None)
}

///|
fn[L : TrigLexerSource] TrigEngine::normalize_term_span(
  self : TrigEngine[L],
  event : TrigEvent,
) -> (TrigEvent, TrigEvent?) {
  match event {
    TrigIri(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      (TrigIri(s2), synth)
    }
    TrigBlankNode(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      (TrigBlankNode(s2), synth)
    }
    TrigLiteral(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      (TrigLiteral(s2), synth)
    }
    TrigPrefName(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      (TrigPrefName(s2), synth)
    }
    TrigTripleTerm(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      (TrigTripleTerm(s2), synth)
    }
    TrigKeywordA(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      // 役35 **35-B1**（R-T13/C-T13，照 n3v2 `kw_a_live` 支逐字同源）：**N3 档**下，
      // `@keywords` **已受理**后 `a` **失效** —— 改写为 `TrigPrefName`（物化层按默认
      // 前缀展开），不再走 turtle 的 `a` = `rdf:type` 简写。三处边界：
      //   ① 未声明档位/未受理 ⇒ 恒为 `rdf:type` 简写（负例钉钉这个）；
      //   ② **声明列表区内不重裁定**（那一位的 `a` 是**申报词**本身，须保 `KeywordA`
      //      交给列表申报行）；
      //   ③ **台账含 `a` ⇒ `a` 复活**（n3v2 同款：@keywords a 声明后仍走 rdf:type）。
      if self.dialect is N3 &&
        self.ctx.kw_directive_seen &&
        !(self.ctx.state is TrigState::TrigExpectKeywordsList) &&
        !self.kw_ledger_hits(s2) {
        (TrigPrefName(s2), synth)
      } else {
        (TrigKeywordA(s2), synth)
      }
    }
    TrigUnknown(span) => {
      let (s2, synth) = trim_trailing_punct(self.lexer, span)
      // 役35 **35-B1**：**listed 裸词再分类**（照 n3v2 `N3Unknown` 支）——台账命中即
      // `TrigKeywordX`（词性 = 词；**决策仍在表行**，本处只做归位点形态改写）。
      // 未列入台账 ⇒ 保 `TrigUnknown` 兜底：表上无词位行 ⇒ `UnexpectedEvent` 同径
      //（"未列表裸词仍拒"口径不变）。TriG/Turtle 档台账恒空 ⇒ 天然不触发。
      if self.dialect is N3 && self.kw_ledger_hits(s2) {
        (TrigKeywordX(s2), synth)
      } else {
        (TrigUnknown(s2), synth)
      }
    }
    other => (other, None)
  }
}

///|
/// 役35 **35-B1**：`@keywords` 台账命中判定（n3v2 `N3Engine::kw_ledger_hits` 逐字同源）。
/// 纯机械字节比对——**词性决策仍在表行**（`KeywordX` 词位行 / 兜底 `UnexpectedEvent` 同径）。
fn[L : TrigLexerSource] TrigEngine::kw_ledger_hits(
  self : TrigEngine[L],
  word : Span,
) -> Bool {
  let (off, len) = word
  if len == 0 {
    return false
  }
  let mut k = 0
  while k < self.ctx.kw_ledger.length() {
    let (loff, llen) = self.ctx.kw_ledger[k]
    if llen == len {
      let mut same = true
      let mut i = 0
      while i < len {
        if self.lexer.byte_at(off + i) != self.lexer.byte_at(loff + i) {
          same = false
          break
        }
        i = i + 1
      }
      if same {
        return true
      }
    }
    k = k + 1
  }
  false
}

///|
/// 指令位字节守卫（trim_trailing_dot 同族：词内字节裁决，决策仍归表/恢复）。
/// 状态相关、无状态适配器不可判的项落此处；不过 → UnexpectedEvent 同径恢复：
///   - 版本字面量只收短字符串：引号定界且非三连引号开壳（数值/布尔/长串拒——
///     version-bad-01..06 口径；同款 token 在宾语位合法，守卫须按状态裁）
fn[L : TrigLexerSource] TrigEngine::directive_ok(
  self : TrigEngine[L],
  ctx : TrigContext,
  event : TrigEvent,
) -> Bool {
  match (ctx.state, event) {
    (TrigState::TrigExpectVersionLiteral, TrigEvent::TrigLiteral((off, len))) => {
      if len < 2 {
        return false
      }
      let q = self.lexer.byte_at(off)
      if q != b'"' && q != b'\'' {
        return false // 数值/布尔形态（词法整词出，首字节裁决）
      }
      // `""`/`''` 空短串 vs 长串开壳：长串整词 >= 6 且第三字节仍引号
      if self.lexer.byte_at(off + 1) == q &&
        len >= 6 &&
        self.lexer.byte_at(off + 2) == q {
        return false
      }
      true
    }
    _ => true
  }
}

///|
/// 统一取数：先取恢复推回的单 token，再问词法器
///（TrigEOF 合法送达一次由适配器保证；推回槽只存结构 token，永不存 TrigEOF）
fn[L : TrigLexerSource] TrigEngine::pull(self : TrigEngine[L]) -> TrigEvent? {
  match self.pending {
    Some(ev) => {
      self.pending = None
      Some(ev)
    }
    None => self.lexer.next()
  }
}

///|
/// **谓词候选态**（役35 A1）：表上 `KeywordA` 有行的那 12 个状态——即"这一位可以出现谓词"。
/// 引擎用**表管的 state** 判定"本事件是否落在谓词位"，据此归属 `pk`（`a` ⇒ `KwA`，其余 ⇒ `Normal`）。
/// 名单**与表源逐名对照**（表源增删 `KeywordA` 行时本名单须同笔跟）。
fn predicate_state(state : TrigState) -> Bool {
  match state {
    TrigExpectPredicate
    | TrigExpectVerbOrEnd
    | TrigExpectVerbRequired
    | TrigExpectVerbOrDot
    | TrigBnpExpectPredicate
    | TrigGraphExpectPredicate
    | TrigGraphExpectVerbOrDot
    | TrigGraphExpectVerbOrEnd
    | TrigAnnotExpectVerb
    | TrigAnnotExpectVerbTail
    | TrigGraphAnnotExpectVerb
    | TrigGraphAnnotExpectVerbTail => true
    _ => false
  }
}

///|
/// TrigEngine[L] - 驱动生成的 step 状态机（薄机械层，不持有 data）
/// 词法器可插拔：L = TrigLexerAdapter（当前唯一实现）
pub struct TrigEngine[L] {
  lexer : L
  priv actions : TrigActionsImpl
  priv ctx : TrigContext // mutable 契约：ctx 原地推进（reset/step 原地写）
  dialect : TrigDialect // 方言开关（默认 TriG 超集；Turtle 禁图块区）
  priv mut last_error : Span? // 最近一次错误位置（行号由上层按 data 统计）
  priv mut pending : TrigEvent? // 恢复推回的单 token（"停 Rbrace 前界"的兑现机制）
  // T22 谓词形态载体：逗号续行的 `a` 形态沿用（回放点 = snapshot 覆盖体）
  priv mut pk_carry : PredKind
  // 役35 **35-B1**：`@keywords` 的**受理旗与台账**已**收编入 ctx**（表源 `kw_ledger` /
  // `kw_directive_seen` + 表行 `kw_begin` / `declare_keyword`）——A1/A2 的引擎私有旗
  //（`kw_directive_seen` 引擎位 + `kw_list_mode`）**已退役**，同一语义不再两处判。
}

///|
/// 创建引擎（词法器由调用方注入；begin_record 仅此一次——TriG 状态连续）
pub fn[L : TrigLexerSource] TrigEngine::new(
  lexer : L,
  dialect~ : TrigDialect = TriG,
) -> TrigEngine[L] {
  let engine = TrigEngine::{
    lexer,
    actions: TrigActionsImpl::new(),
    ctx: TrigContext::new(),
    dialect,
    last_error: None,
    pending: None,
    pk_carry: PredKind::Normal,
  }
  engine.begin_record()
  engine
}

///|
/// 纯 MoonBit 词法（TrigLexerAdapter 包 @nquads.Lexermoon）版
pub fn TrigEngine::from_bytes(
  data : Array[Byte],
  dialect~ : TrigDialect = TriG,
) -> TrigEngine[TrigLexerAdapter] {
  TrigEngine::new(TrigLexerAdapter::new(data[:]), dialect~)
}

///|
/// 上下文当前覆盖范围（错误报告定位）：起点 = 主语槽（空则 0），终点 = 各已落槽
/// 词项的最大终点。旧式"宾槽终点"在宾槽空时回落 0 ⇒ 负长度 span（未闭合集合
/// 的 EOF 判脏实测 `(30,-30)`）；终点不早于起点
fn ctx_span(ctx : TrigContext) -> Span {
  let subj = ctx.subject.unwrap_or((0, 0))
  let obj = ctx.object.unwrap_or((0, 0))
  let start = subj.0
  let mut end = obj.0 + obj.1
  match ctx.predicate {
    Some((off, len)) => if off + len > end { end = off + len }
    None => ()
  }
  if subj.0 + subj.1 > end {
    end = subj.0 + subj.1
  }
  if end < start {
    end = start
  }
  (start, end - start)
}

///|
/// 记录错误位置（行号不在此统计：engine 不持有 data，由 SliceParser 计）
fn[L] TrigEngine::record_error(self : TrigEngine[L], span : Span) -> Unit {
  self.last_error = Some(span)
}

///|
/// TrigSupervisor 实现（Engine 持有 lexer/ctx/last_error，钩子落在此处）

///|
/// 入口重置策略：仅构造时一次（空 ctx 已是初始态；保留位——流式重建时用）
impl[L : TrigLexerSource] TrigSupervisor for TrigEngine[L] with fn begin_record(
  self : TrigEngine[L],
) -> Unit {
  self.ctx.reset(ResetScope::All)
  self.ctx.prefix_name = None
  self.ctx.slot_stack.clear()
  self.ctx.pred_kind = Normal
  self.ctx.state = TrigState::TrigExpectSubject
}

///|
/// 错误恢复策略：登记 → 消费到 Dot 或 Rbrace → 按"出错时是否在图块内"归位。
/// state 归位是恢复语义的一部分；不经转移表（错误不在表中表达）。
impl[L : TrigLexerSource] TrigSupervisor for TrigEngine[L] with fn recover(
  self : TrigEngine[L],
  span : Span,
) -> Unit {
  self.record_error(span)
  self.ctx.slot_stack.clear()
  self.ctx.pred_kind = Normal
  // 役9/U3b：注解壳账随错回收（带病续跑不出幽灵壳——镜面/栈/链全清）
  self.ctx.subj_shell = false
  self.ctx.annot_s = None
  self.ctx.annot_p = None
  self.ctx.annot_o = None
  self.ctx.s_shell_seq = None
  self.ctx.bound_reifier = None
  self.ctx.reifiers.clear()
  self.ctx.annot_stack.clear()
  self.consume_to_recover_point()
}

///|
/// 恢复消费机械：图块内停在不消费的 Rbrace 前界（下一轮表格闭合图块）或 Dot
/// （回 GraphExpectSubject，graph 槽位保留）；顶层只停 Dot（回 TrigExpectSubject），
/// 顶层散落的 Rbrace 一并吞掉。EOF 兜底归 finish_at_end。
fn[L : TrigLexerSource] TrigEngine::consume_to_recover_point(
  self : TrigEngine[L],
) -> Unit {
  let was_graph = self.ctx.state is TrigState::TrigGraphExpectSubject ||
    self.ctx.state is TrigState::TrigGraphExpectPredicate ||
    self.ctx.state is TrigState::TrigGraphExpectObject ||
    self.ctx.state is TrigState::TrigGraphExpectDotOrGraph
  let mut synth : TrigEvent? = None
  for ;; {
    let event = match synth {
      Some(ev) => {
        synth = None
        ev
      }
      None =>
        match self.pull() {
          None | Some(TrigEvent::TrigEOF) => {
            // EOF：归位交 finish_at_end 判脏；此处只收拾槽位
            if was_graph {
              self.ctx.state = TrigState::TrigGraphExpectSubject
            } else {
              self.ctx.state = TrigState::TrigExpectSubject
            }
            self.ctx.reset(ResetScope::SPO)
            return
          }
          Some(ev) => {
            let (ev2, s) = self.normalize_term_span(ev)
            synth = s
            ev2
          }
        }
    }
    if event is TrigEvent::TrigDot {
      if was_graph {
        self.ctx.state = TrigState::TrigGraphExpectSubject
        self.ctx.reset(ResetScope::SPO)
      } else {
        self.ctx.state = TrigState::TrigExpectSubject
        self.ctx.reset(ResetScope::All)
      }
      return
    }
    if event is TrigEvent::TrigRbrace && was_graph {
      // 停在 Rbrace 前界：推回单 token 槽（词法器已推进，推回才是真"不消费"），
      // 下一轮 next() 从槽里取到它，交给转移表走 exit_graph 闭合
      self.pending = Some(event)
      self.ctx.state = TrigState::TrigGraphExpectSubject
      self.ctx.reset(ResetScope::SPO)
      return
    }
  }
}

///|
/// EOF 判脏策略：state 未归位或槽位脏 → 报错并自清（防 parse_all 无限重报：
/// nquads 靠 begin_record 复位，trig 无 per-next 复位点，finish 自排水）
impl[L : TrigLexerSource] TrigSupervisor for TrigEngine[L] with fn finish_at_end(
  self : TrigEngine[L],
) -> Result[TrigPendingQuad, ParseError]? {
  // DirectiveEnd 算干净终态：SPARQL 风格指令可无点直接收文件
  let state_ok = self.ctx.state is TrigState::TrigExpectSubject ||
    self.ctx.state is TrigState::TrigExpectDirectiveEnd
  if !state_ok || self.ctx.has_pending() || self.ctx.slot_stack.length() > 0 {
    let err : ParseError = ParseError::SyntaxErr(
      "Incomplete triple at end of input",
      ctx_span(self.ctx),
    )
    // 自排水：报告一次即归零，下一次 next() 返回 None 终止 parse_all
    //（栈必须同清：否则栈脏判定把排水重新点燃 = 错误无限循环）
    self.ctx.reset(ResetScope::All)
    self.ctx.prefix_name = None
    self.ctx.slot_stack.clear()
    self.ctx.pred_kind = Normal
    self.ctx.subj_shell = false
    self.ctx.annot_s = None
    self.ctx.annot_p = None
    self.ctx.annot_o = None
    self.ctx.s_shell_seq = None
    self.ctx.bound_reifier = None
    self.ctx.reifiers.clear()
    self.ctx.annot_stack.clear()
    self.ctx.state = TrigState::TrigExpectSubject
    Some(Err(err))
  } else {
    None
  }
}

///|
/// 错误装配策略：BusinessFailed 消息 → ParseError
impl[L : TrigLexerSource] TrigSupervisor for TrigEngine[L] with fn on_business_failed(
  self : TrigEngine[L],
  message : String,
) -> ParseError {
  ParseError::SyntaxErr(message, ctx_span(self.ctx))
}

///|
/// 模板内方法可见性：把 Supervisor 四钩子提升为 TrigEngine 的扩展方法
extend TrigEngine with TrigSupervisor::{
  recover,
  begin_record,
  finish_at_end,
  on_business_failed,
}

///|
/// 主循环（生成器固定模板 = 纯控制流分发器）：
/// 入口/终止 → step 步进 → Effect 分发 → 错误降级，四节点零领域逻辑。
/// 与 nquads 模板的唯一差异：Sequence 意图串列的顺序解释（先组装后退图）。
pub fn[L : TrigLexerSource] TrigEngine::next(
  self : TrigEngine[L],
) -> Result[TrigPendingQuad, ParseError]? {
  // 发射队列优先排空：Sequence 内多条 EmitQuad 逐条回吐（parse_next 再进 next()
  // 时从队列续取，事件流不丢不重）
  // 役11（T11）：队列下沉 ctx（与 n3v2 役22 同构）
  if self.ctx.emit_queue.length() > 0 {
    return Some(Ok(self.ctx.emit_queue.remove(0)))
  }
  let mut synth : TrigEvent? = None
  for ;; {
    let event = match synth {
      Some(ev) => {
        synth = None
        ev
      }
      None =>
        match self.pull() {
          None | Some(TrigEvent::TrigEOF) => return self.finish_at_end()
          Some(ev) => {
            let (ev2, s) = self.normalize_term_span(ev)
            synth = s
            ev2
          }
        }
    }
    // 指令位字节守卫：不过按 UnexpectedEvent 同径恢复（整段消费，待发 Dot 作废）
    if !self.directive_ok(self.ctx, event) {
      synth = None
      self.recover(span_of_event(event))
      continue
    }
    // 方言守卫：Turtle 禁图块区——裸 `{ … }` 与 `<g> { … }` 皆 TriG 特有
    //（bad-struct-01 口径）；`{|` 注解壳是双字节 token 不中。字面量内 `{`
    // 已被词法整词吞并，不产 TrigLbrace 事件
    if self.dialect is Turtle && event is TrigEvent::TrigLbrace {
      synth = None
      self.recover(span_of_event(event))
      continue
    }
    // 役35 **35-B1**（R-T13/C-T13，甲案门控）：`@keywords` 的**受理**是 **N3 档专有**。
    //   表行对三档同源（`ExpectDirectiveKind + KeywordsKw → kw_begin`），故非 N3 档在此
    //   **门槛挡住**：事件不进表 ⇒ 同径恢复 ⇒ W3C `bad-n3-extras-07/13` 负例口径不变
    //（照 Turtle 禁图块区同款"引擎档守卫"先例）。
    //   **沿革**：A1/A2 的"吞事件 + 列表区"守卫**已退役**——同一语义收编入表
    //（受理行 / 列表申报 3 行 / 收区行），本处只剩这一道档位门（禁双判）。
    if !(self.dialect is N3) && event is TrigEvent::TrigKeywordsKw {
      synth = None
      let span = span_of_event(event)
      self.recover(if span == (0, 0) { (self.lexer.pos(), 0) } else { span })
      continue
    }
    // 役35 A1（R-T13/C-T13）：**谓词位 `pk` 归属**（与语义决策同层；零表源改动）。
    // 判据：**位置由表管状态给**（`predicate_state`），本事件若落在谓词候选态，
    // 则按事件种类记 `pk`——`TrigKeywordA` ⇒ `KwA`（`a` 保留 = turtle `rdf:type` 简写），
    // 其余 ⇒ `Normal`（含"N3 档已受理后 `a` 被改写为 PrefName"的失效支）。
    // 口径：`pred_kind` 由 `snapshot` 读出即归 `Normal`（spec **I-8**），跨语句不残留；
    // 35-B1 后 listed 裸词由台账改写走 `KeywordX` 词位行 ⇒ `Normal`（与"`a` 失效"同口径）；
    // n3v2 把归属放在手写 action（读 `kw_a_live` 旗）——trig 走"**表管状态 ⇒ 引擎按
    // 状态定归属**"的等价形（pk 面逐字同形；消费即归 I-8 不变）。
    if predicate_state(self.ctx.state) {
      let pk : PredKind = match event {
        TrigEvent::TrigKeywordA(_) => PredKind::KwA
        _ => PredKind::Normal
      }
      self.ctx.pred_kind = pk
      self.pk_carry = pk
    }
    match step(self.ctx, event, self.actions) {
      Ok(effect) =>
        // 役11（T11，与 n3v2 役22 同构）：解释在 interpret（套装默认体），
        // 此处只兑现 loop 控制流；效果语义全数移驻 handler
        match TrigEffectHandler::interpret(self, self.ctx, effect) {
          KeepGoing => continue
          YieldQuad(quad) => return Some(Ok(quad))
          Stop => return None
        }
      Err(TrigActionError::UnexpectedEvent(_, event)) => {
        // 无转移兜底：取事件载荷位置（缺失则词法位置）；恢复策略在 Supervisor
        synth = None // 恢复消费整段，待发合成一并作废
        let span = span_of_event(event)
        let span = if span == (0, 0) { (self.lexer.pos(), 0) } else { span }
        self.recover(span)
        continue
      }
      Err(TrigActionError::BusinessFailed(message)) =>
        return Some(Err(self.on_business_failed(message)))
    }
  }
}

///|
/// 便捷入口：解析全部 trig
pub fn trig_parser(
  input : Array[Byte],
  lenient~ : Bool = false,
  dialect~ : TrigDialect = TriG,
) -> (Array[QuadSpan], Array[ParseError]) {
  let engine = TrigEngine::from_bytes(input, dialect~)
  let slice = TrigSliceParser::new(engine, input[:], lenient~)
  slice.parse_all()
}

///|
/// snapshot 覆盖：壳键守卫 + 收官 pk 回放（役9/U3b 口径），产出待上抛的 pending quad。
/// 壳键守卫（役8 教训迁驻）：体区旗真但主语 ≠ 镜面锚主语（bnp/集合内层 fresh 主语
/// 天然错键）→ 旗落假，免内层行误包壳。U3b 后无合并锚文（三 span 直传）——
/// 锚三槽以镜面 extras 随 pending 直达物化层，settle_shell 合并机械退役。
impl[L] TrigEffectHandler for TrigEngine[L] with fn snapshot(
  self : TrigEngine[L],
  ctx : TrigContext,
) -> TrigPendingQuad {
  // 壳键守卫（役8 教训）：只改 pending 副本，**不动 ctx 旗**——bnp/集合内层
  // fresh 主语的行落旗后，块级旗必须对后续体行存续（U3b 旧形误写 ctx 曾致
  // annotation-02 块内 bnp 后体行全裸）
  let pending = ctx.snapshot()
  let pending = if pending.subj_shell && pending.subj != ctx.annot_s {
    { ..pending, subj_shell: false, }
  } else {
    pending
  }
  // T22 逗号续行谓词形态沿用：ctx.snapshot 把 `pred_kind` 归 `Normal`（spec I-8）后，
  // 由引擎侧载体回放——`:s a :o1, :o2 .` 的续 quad 谓词仍按 `a` 物化。载体随写随平：
  // `;` / `.` 后的下个谓词到位即被归属块覆盖，无跨语句残留。
  if self.pk_carry != PredKind::Normal {
    ctx.pred_kind = self.pk_carry
  }
  pending
}

///|
/// U3b AnnotPop 兑现：注解帧出栈还镜（Sequence 内嵌钩子——末体行快照之后弹）
impl[L] TrigEffectHandler for TrigEngine[L] with fn on_annot_pop(
  self : TrigEngine[L],
  ctx : TrigContext,
) -> Unit {
  let _ = self
  ctx.annot_pop_frame()
}

///|
/// ExitGraph 意图兑现：退图机械在 action（直连行的 exit_graph 已在 step 内执行，
/// 序列内嵌意图由 loop 经本钩子补调）
impl[L] TrigEffectHandler for TrigEngine[L] with fn on_exit_graph(
  self : TrigEngine[L],
) -> Unit {
  let _ = TrigActions::exit_graph(self.actions, self.ctx)
}

///|
impl[L] TrigEffectHandler for TrigEngine[L] with fn on_pop_bnp(
  self : TrigEngine[L],
  ctx : TrigContext,
) -> Unit {
  let _ = TrigActions::pop_bnode_prop(self.actions, ctx)
}

///|
impl[L] TrigEffectHandler for TrigEngine[L] with fn on_list_step(
  self : TrigEngine[L],
  ctx : TrigContext,
  elem : Span,
) -> Unit {
  let _ = TrigActions::list_step(self.actions, ctx, elem)
}

///|
impl[L] TrigEffectHandler for TrigEngine[L] with fn on_open_slot(
  self : TrigEngine[L],
  ctx : TrigContext,
  span : Span,
  typ : SlotType,
  ret_state : TrigState,
) -> Unit {
  let _ = TrigActions::open_slot(self.actions, ctx, span, typ, ret_state)
}
