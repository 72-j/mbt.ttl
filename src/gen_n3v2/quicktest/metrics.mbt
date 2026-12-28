// ===== Metrics — 枚举件 + 全臂冒烟门（手维护层；对齐 trig quicktest 的 metrics.mbt）=====
// 纪律：枚举是手工维护的数据面——IR（n3_fsm.toml）变了这里必须同笔改，数字门会替你把关。

///|
/// 全部状态（源 [[states]]，55 个）
fn all_states() -> Array[ModelState] {
  [
    ExpectSubject,
    ExpectPredicate,
    ExpectObject,
    ExpectDotOrGraph,
    ExpectDirectiveKind,
    ExpectPrefixName,
    ExpectPrefixIri,
    ExpectBaseIri,
    ExpectVersionLiteral,
    ExpectDirectiveEnd,
    ExpectKeywordsList,
    ExpectVerbOrEnd,
    ExpectVerbOrDot,
    ExpectVerbRequired,
    ExpectTildeEnd,
    AnnotExpectVerb,
    AnnotExpectVerbTail,
    AnnotExpectObject,
    AnnotExpectEnd,
    BnpExpectPredicate,
    BnpExpectIdNode,
    BnpExpectObject,
    BnpAfterObject,
    BnpIdAfterClose,
    ListExpectElemOrEnd,
    ListAfterElem,
    FormulaExpectSubject,
    FormulaExpectPredicate,
    FormulaExpectObject,
    FormulaAfterObject,
    PathExpectVerb,
    PathAfterStep,
    FormulaPathExpectVerb,
    FormulaPathAfterStep,
    ExpectIsProp,
    ExpectIsOf,
    BnpExpectIsProp,
    BnpExpectIsOf,
    FormulaExpectIsProp,
    FormulaExpectIsOf,
    QuantExpectVar,
    QuantExpectVarOrDot,
    FormulaDirectiveKind,
    FormulaQuantExpectVar,
    FormulaQuantExpectVarOrDot,
    SubjTrailExpectVerb,
    SubjTrailAfterStep,
    SubjTrailVerbDone,
    SubjTrailExpectVerbFormula,
    SubjTrailAfterStepFormula,
    SubjTrailVerbDoneFormula,
    ListPathExpectVerb,
    ListPathAfterStep,
    ObjTrailExpectVerb,
    ObjTrailAfterStep,
  ]
}

///|
/// 全部命令（源 weights 表 41 个事件；`@qcs.Ref` 统一取 `Concrete(id = 1)`）
fn all_commands() -> Array[Command] {
  let reference : @qcs.Ref[RefId] = Concrete({ id: 1, })
  [
    Iri(reference),
    BlankNode(reference),
    Literal(reference),
    PrefName(reference),
    TripleTerm(reference),
    BracketTripleTerm(reference),
    KeywordA(reference),
    Variable(reference),
    KeywordX(reference),
    Equals(reference),
    Is,
    Of,
    Has,
    At,
    PrefixKw,
    BaseKw,
    VersionKw,
    Tilde,
    AnnotStart,
    AnnotEnd,
    ForAllKw,
    ForSomeKw,
    KeywordsKw,
    Comma,
    Semicolon,
    Dot,
    Lbrace(reference),
    Rbrace,
    Lbracket(reference),
    Rbracket,
    Lparen(reference),
    Rparen,
    Anon(reference),
    Bang(reference),
    Caret(reference),
    Implies(reference),
    ImpliedBy(reference),
    Unknown(reference),
    Id,
    Invert,
    EOF,
  ]
}

///|
/// 空槽模型（只定状态）：普查 / 冒烟的统一起点
fn blank_model(state : ModelState) -> Model {
  { ..model_empty(), state, }
}

///|
/// **全臂冒烟门**：55 状态 × 41 命令，每对都跑一次 `model_execute`。
/// 判据两条：
///   ① 对数守恒（55 × 41 = 2255）——防枚举漏项；
///   ② 合法对 = **386**（= `valid.mbt` 真行数）——结构钉子：臂表漂了这里就红。
/// 本门只证"每条臂都能执行一次"（覆盖率用途），**不**替代随机门/锚点门的语义对拍。
test "n3v2 全臂冒烟：55×41 全对 + 合法对 386（臂表结构钉）" {
  let mut pairs = 0
  let mut legal = 0
  for state in all_states() {
    for command in all_commands() {
      let model = blank_model(state)
      let _ = model_execute(model, command)
      pairs = pairs + 1
      if valid(model, command) {
        legal = legal + 1
      }
    }
  }
  assert_eq(pairs, 55 * 41)
  assert_eq(legal, 386)
}

///|
/// **权重表钉子**：41 名逐条等值 + 表外名回落 1。
/// 权重决定随机门的分布（属判据面）⇒ 改表即红，必须与
/// `pbtgen/n3trig/quick_machine_n3.toml` 的 `[business.weights]` 同笔说明。
test "n3v2 权重表逐名等值（41 名全量 + 默认档）" {
  let expected : Array[(String, Int32)] = [
    ("At", 1),
    ("Is", 1),
    ("Of", 1),
    ("Dot", 3),
    ("EOF", 0),
    ("Has", 1),
    ("Iri", 3),
    ("Anon", 1), // `[]` 合成单事件，纯槽位写
    ("Bang", 1),
    ("Caret", 1),
    ("Comma", 1),
    ("Tilde", 1),
    ("BaseKw", 1),
    ("Equals", 1),
    ("Lbrace", 1),
    ("Lparen", 1),
    ("Rbrace", 1),
    ("Rparen", 1),
    ("Implies", 1),
    ("Literal", 3),
    ("Unknown", 1),
    ("Id", 1),
    ("Invert", 1),
    ("AnnotEnd", 1),
    ("ForAllKw", 1),
    ("KeywordA", 1),
    ("KeywordX", 1),
    ("Lbracket", 1),
    ("PrefName", 2),
    ("PrefixKw", 1),
    ("Rbracket", 1),
    ("Variable", 1), // `?x` 整词单 token
    ("BlankNode", 2),
    ("ForSomeKw", 1),
    ("ImpliedBy", 1), // IR 全 5 行 = set_predicate，与 Implies 逐行同形
    ("Semicolon", 1),
    ("VersionKw", 1),
    ("AnnotStart", 1),
    ("KeywordsKw", 1),
    ("TripleTerm", 1), // `<< s p o >>` 整词单 token，无内层事件道
    ("BracketTripleTerm", 1), // `<<( )>>` 括号壳整词，同上
  ]
  // 权重表全量 = 命令枚举全量（两条清单漂了就红）
  assert_eq(expected.length(), 41)
  assert_eq(all_commands().length(), expected.length())
  for case in expected {
    let (name, weight) = case
    assert_eq(command_weight(name), weight)
  }
  // 顺带钉住"枚举名 ⊆ 权重表名"（名字拼错/漏项即红）
  let declared = expected.map(fn(pair) { pair.0 })
  for command in all_commands() {
    assert_true(declared.contains(command_name(command)))
  }
  assert_eq(command_weight("NotDeclared"), 1)
}

///|
/// 沿路径推状态（只走模型；定位用）
fn path_end_state(path : Array[Command]) -> ModelState {
  let mut state = ExpectSubject
  for command in path {
    let (next, _) = model_execute(blank_model(state), command)
    state = next.state
  }
  state
}

///|
/// 状态名（账与报告用；生成件只产了 `command_name`，状态名是手维护件）
fn state_name(state : ModelState) -> String {
  match state {
    ExpectSubject => "ExpectSubject"
    ExpectPredicate => "ExpectPredicate"
    ExpectObject => "ExpectObject"
    ExpectDotOrGraph => "ExpectDotOrGraph"
    ExpectDirectiveKind => "ExpectDirectiveKind"
    ExpectPrefixName => "ExpectPrefixName"
    ExpectPrefixIri => "ExpectPrefixIri"
    ExpectBaseIri => "ExpectBaseIri"
    ExpectVersionLiteral => "ExpectVersionLiteral"
    ExpectDirectiveEnd => "ExpectDirectiveEnd"
    ExpectKeywordsList => "ExpectKeywordsList"
    ExpectVerbOrEnd => "ExpectVerbOrEnd"
    ExpectVerbOrDot => "ExpectVerbOrDot"
    ExpectVerbRequired => "ExpectVerbRequired"
    ExpectTildeEnd => "ExpectTildeEnd"
    AnnotExpectVerb => "AnnotExpectVerb"
    AnnotExpectVerbTail => "AnnotExpectVerbTail"
    AnnotExpectObject => "AnnotExpectObject"
    AnnotExpectEnd => "AnnotExpectEnd"
    BnpExpectPredicate => "BnpExpectPredicate"
    BnpExpectIdNode => "BnpExpectIdNode"
    BnpExpectObject => "BnpExpectObject"
    BnpAfterObject => "BnpAfterObject"
    BnpIdAfterClose => "BnpIdAfterClose"
    ListExpectElemOrEnd => "ListExpectElemOrEnd"
    ListAfterElem => "ListAfterElem"
    FormulaExpectSubject => "FormulaExpectSubject"
    FormulaExpectPredicate => "FormulaExpectPredicate"
    FormulaExpectObject => "FormulaExpectObject"
    FormulaAfterObject => "FormulaAfterObject"
    PathExpectVerb => "PathExpectVerb"
    PathAfterStep => "PathAfterStep"
    FormulaPathExpectVerb => "FormulaPathExpectVerb"
    FormulaPathAfterStep => "FormulaPathAfterStep"
    ExpectIsProp => "ExpectIsProp"
    ExpectIsOf => "ExpectIsOf"
    BnpExpectIsProp => "BnpExpectIsProp"
    BnpExpectIsOf => "BnpExpectIsOf"
    FormulaExpectIsProp => "FormulaExpectIsProp"
    FormulaExpectIsOf => "FormulaExpectIsOf"
    QuantExpectVar => "QuantExpectVar"
    QuantExpectVarOrDot => "QuantExpectVarOrDot"
    FormulaDirectiveKind => "FormulaDirectiveKind"
    FormulaQuantExpectVar => "FormulaQuantExpectVar"
    FormulaQuantExpectVarOrDot => "FormulaQuantExpectVarOrDot"
    SubjTrailExpectVerb => "SubjTrailExpectVerb"
    SubjTrailAfterStep => "SubjTrailAfterStep"
    SubjTrailVerbDone => "SubjTrailVerbDone"
    SubjTrailExpectVerbFormula => "SubjTrailExpectVerbFormula"
    SubjTrailAfterStepFormula => "SubjTrailAfterStepFormula"
    SubjTrailVerbDoneFormula => "SubjTrailVerbDoneFormula"
    ListPathExpectVerb => "ListPathExpectVerb"
    ListPathAfterStep => "ListPathAfterStep"
    ObjTrailExpectVerb => "ObjTrailExpectVerb"
    ObjTrailAfterStep => "ObjTrailAfterStep"
  }
}

///|
/// 该命令名在**任意状态**上是否有出边（= "可达命令名"口径，与 `valid` 同源）
fn transition_expectation_is_anywhere(name : String) -> Bool {
  let mut hit = false
  for state in all_states() {
    for command in all_commands() {
      if command_name(command) == name && valid(blank_model(state), command) {
        hit = true
      }
    }
  }
  hit
}

///|
/// 每个可达命令名一条从初始状态可达的见证路径：起点 = `ExpectSubject`（IR 的 is_initial），
/// 边 = `valid`（= `[[transitions]]` 派生），下一态跑模型取，命令名归一 = `command_name`。
/// 只走表（纯结构），路径尚未经引擎验证 ⇒ 下一步必须逐条起跑验证；
/// 覆盖率门的名单必须由本函数派生，不许在门里手抄。
fn reachable_witness_paths() -> Array[(String, Array[Command])] {
  let found : Array[(String, Array[Command])] = []
  let queue : Array[Array[Command]] = [[]]
  let seen : Array[ModelState] = [ExpectSubject]
  while queue.length() > 0 {
    let path = queue.remove(0)
    let state = path_end_state(path)
    for command in all_commands() {
      if valid(blank_model(state), command) {
        let (next_model, _) = model_execute(blank_model(state), command)
        let next_state = next_model.state
        let new_path = path.copy()
        new_path.push(command)
        let name = command_name(command)
        if !found.any(fn(pair) { pair.0 == name }) {
          found.push((name, new_path))
        }
        if !seen.contains(next_state) {
          seen.push(next_state)
          queue.push(new_path)
        }
      }
    }
  }
  found
}

///|
/// P5.6 账·存在性（先要可达，再谈最短）：表上"有出边"的每个命令名都必须有见证路径。
test "n3v2 P5.6 账·存在性: 每个可达命令名都有见证路径" {
  let witnesses = reachable_witness_paths()
  let names = witnesses.map(fn(pair) { pair.0 })
  for command in all_commands() {
    let name = command_name(command)
    if transition_expectation_is_anywhere(name) {
      assert_true(names.contains(name))
    }
  }
  debug(
    "n3v2 P5.6 见证路径账（\{witnesses.length()} 名 / 命令名共 \{all_commands().length()}）：",
  )
  for pair in witnesses {
    debug(
      "  \{pair.0} ← \{pair.1.map(fn(c) { command_name(c) }).join(" → ")}",
    )
  }
}

///|
/// P5.6 账·逐条起跑验证（**覆盖率门的前置**）：每条见证路径独立起跑（新 probe + 新模型），
/// 逐步比对「模型预测 ⟷ 引擎响应」。任何一条分道都说明该路径还不能当门的用例。
test "n3v2 P5.6 账·逐条起跑验证: 见证路径独立复位 + 引擎⟷模型逐步一致" {
  let mut verified = 0
  let mismatched : Array[String] = []
  for pair in reachable_witness_paths() {
    let (name, path) = pair
    let system = system_init()
    let mut model = model_empty()
    let mut ok = true
    for command in path {
      let (next, expected) = model_execute(model, command)
      let actual = run_command(command, system)
      if actual != expected {
        ok = false
      }
      model = next
    }
    if ok {
      verified = verified + 1
    } else {
      mismatched.push(name)
    }
  }
  debug(
    "n3v2 P5.6 逐条起跑：通过 \{verified} 名；分道 \{mismatched.length()} 名",
  )
  for name in mismatched {
    debug("  分道：\{name}")
  }
  assert_eq(mismatched, [])
}

///|
/// 覆盖率门的**逐路径用例配置**：一条见证路径 = 一个用例，只扛**它自己那一个**命令名。
/// 依据：qcs 覆盖判据是**逐用例**的（`CoverageFailed(missing_command_names=…)`）——
/// 38 条路径塞进一个用例会互相污染状态，故必须一条一路径（天然满足"独立起跑 + 干净复位"）。
fn path_coverage_config(path : Array[Command], name : String) -> @qcs.RunConfig {
  {
    ..quick_run_config(),
    cases: 1,
    max_commands: path.length(),
    required_labels: [],
    required_command_names: [name],
  }
}

///|
/// **P5.6 可达覆盖账（分子必须来自执行记录）**：
///   分母 = `reachable_witness_paths()` 派生（起点初始态、边 = `valid`，不可达项不进分母）；
///   分子 = 各条见证路径**实际执行**后 `RunReport.command_distribution` 的并集
///          （**不是**路径声明覆盖了谁 —— 声明与执行脱钩就是假绿）；
///   缺口 = 分母 − 分子（逐名列出，清空即门绿）。
/// 逐条独立起跑（qcs 覆盖判定是逐用例的）；漂移（模型 ≠ 引擎）由 `assert_check` 直接抛。
fn reachable_coverage_account() -> (Array[String], Array[String], Array[String]) raise {
  let witnesses = reachable_witness_paths()
  let denominator = witnesses.map(fn(pair) { pair.0 })
  let covered : Array[String] = []
  for pair in witnesses {
    let (name, path) = pair
    let report = @qcs.assert_check(
      quick_state_machine(script=Some(path)),
      config=path_coverage_config(path, name),
    )
    for entry in report.command_distribution {
      let (seen, _) = entry
      if !covered.contains(seen) {
        covered.push(seen)
      }
    }
  }
  let missing = denominator.filter(fn(name) { !covered.contains(name) })
  (denominator, covered, missing)
}

///|
/// 可达覆盖账的**不可达项**（不进分母，另由结构钉子钉住）：全部命令名 − 分母。
fn unreachable_command_names() -> Array[String] {
  let denominator = reachable_witness_paths().map(fn(pair) { pair.0 })
  all_commands()
  .map(fn(command) { command_name(command) })
  .filter(fn(name) { !denominator.contains(name) })
}

///|
/// P5.6 可达覆盖门（开启）：40 条见证路径各自一个用例、独立起跑、干净复位；
/// 缺口非空即红并打印**具体缺口名**；分母守恒断言防"把可达项挪出分母"。
test "n3v2 P5.6 可达覆盖门（路径驱动·缺口清零）" {
  let (denominator, covered, missing) = reachable_coverage_account()
  let unreachable_names = unreachable_command_names()
  debug(
    "可达覆盖账 n3v2[Deep]：分母 \{denominator.length()} / 分子 \{covered.length()} / 缺口 \{missing.length()} / 不可达 \{unreachable_names.length()}",
  )
  if missing.length() > 0 {
    debug("缺口清单：\{missing.join(",")}")
  }
  debug(
    "不可达（不进分母，结构钉子钉住）：\{unreachable_names.join(",")}",
  )
  assert_true(denominator.length() > 0)
  assert_eq(missing, [])
  assert_eq(
    denominator.length() + unreachable_names.length(),
    all_commands().length(),
  )
}

///|
/// **覆盖率门·范围断言**：门只跑"表上有出边"的命令名——
/// 本断言把"**门没覆盖谁、为什么**"钉死，防两类事：
///   ① 名单悄悄少一名（见证 BFS 漏路）⇒ 这里先红（`witnessed` 与 `anywhere` 数不等）；
///   ② 差额里混进"其实可达"的名字 ⇒ 逐名在册断言失败。
/// 口径同源：两边都由 `valid`（= `[[transitions]]` 派生）算，不手抄。
test "n3v2 覆盖率门范围: 见证名单 = 表上有出边的命令名（差额逐名在册）" {
  let witnessed = reachable_witness_paths().map(fn(pair) { pair.0 })
  let anywhere : Array[String] = []
  for command in all_commands() {
    let name = command_name(command)
    if transition_expectation_is_anywhere(name) {
      anywhere.push(name)
    }
  }
  // ① 数量守恒：见证账必须把"表上有出边"的名字全找到
  assert_eq(witnessed.length(), anywhere.length())
  // ② 差额逐名在册（当前：EOF 表上无出边 ⇒ 合法不覆盖；将来变了这里先红）
  let uncovered : Array[String] = []
  for command in all_commands() {
    let name = command_name(command)
    if !witnessed.contains(name) {
      uncovered.push(name)
    }
  }
  assert_eq(uncovered, ["EOF"])
}

///|
/// 结构钉子用的可达状态集（BFS，边口径同上）
fn reachable_states() -> Array[ModelState] {
  let seen : Array[ModelState] = [ExpectSubject]
  // 去重键 = (态, 帧顶 ret_state)：只按态去重会把"代表路径塌缩"带进来——BnpIdAfterClose
  // 唯一入口 = set_id_subject 条件写帧 ret_state（表外运行时改写），而通往
  // BnpAfterObject 的首达路径从不含该绕道 ⇒ 绕道路径不入队、pop 永远探不到。
  let sigs : Array[(ModelState, ModelState?)] = [(ExpectSubject, None)]
  let queue : Array[Array[Command]] = [[]]
  while queue.length() > 0 {
    let path = queue.remove(0)
    // 探索须用真路径模型（帧栈在位）——blank_model 无帧无槽，ret_state 帧弹回类
    // 入口（ExpectVerbRequired）探不到。
    let model = path_end_model(path)
    for command in all_commands() {
      if valid(model, command) {
        let (next_model, _) = model_execute(model, command)
        let next_state = next_model.state
        let top_ret : ModelState? = match next_model.frames.last() {
          Some(fr) => Some(fr.ret_state)
          None => None
        }
        let sig = (next_state, top_ret)
        if !sigs.contains(sig) {
          sigs.push(sig)
          if !seen.contains(next_state) {
            seen.push(next_state)
          }
          let new_path = path.copy()
          new_path.push(command)
          queue.push(new_path)
        }
      }
    }
  }
  seen
}

///|
/// **结构钉子**（先记事实，不美化）：可达状态数 / 可达命令名数 / 命令枚举总数。
/// 数字变化即红 ⇒ 改模型或改表必须同笔说明（新状态进/出视野是有意义的事件）。
test "n3v2 结构钉子: 可达状态 / 可达命令名 / 死态" {
  let states = reachable_states()
  let witnesses = reachable_witness_paths()
  // 数字钉死（漂了先看上面的"不可达/无出边"两行）：改模型或改表必须同笔说明
  assert_eq(states.length(), 55)
  assert_eq(witnesses.length(), 40)
  debug(
    "n3v2 结构钉：可达状态 \{states.length()}/\{all_states().length()}；可达命令名 \{witnesses.length()}/\{all_commands().length()}",
  )
  // 记账而不美化：不可达的状态名与"表上无出边"的命令名都打出来（数字漂了先看这里）
  for state in all_states() {
    if !states.contains(state) {
      debug("  不可达状态：\{state_name(state)}")
    }
  }
  for command in all_commands() {
    if !transition_expectation_is_anywhere(command_name(command)) {
      debug("  表上无出边的命令名：\{command_name(command)}")
    }
  }
  // 无死态：每个可达状态至少有一条合法出边（否则运行期必然 Deadlock）
  for state in states {
    let mut has_edge = false
    for command in all_commands() {
      if valid(blank_model(state), command) {
        has_edge = true
      }
    }
    assert_true(has_edge)
  }
}

///|
/// **多种子随机门**（对齐 trig / nquads `run_random_check` 模板）：
/// 主门只跑 `seed = 12345`（一条轨迹上的等价）；本门补**探索面上的等价**——
/// 判据与主门同规，种子只改路径、不改判定。
test "n3v2 随机门多种子稳定（1 / 2026）" {
  for seed in [1UL, 2026UL] {
    let config : @qcs.RunConfig = { ..quick_run_config(), seed, }
    match run_random_check(config~) {
      Ok(report) => assert_eq(report.cases_run, config.cases)
      Err(failure) =>
        fail(
          "seed \{seed} random check failed: \{@qcs.format_failure(failure)}",
        )
    }
  }
}
// ===== 引擎侧独立转移普查 =====

///|
/// 穷尽桥（引擎态 → 模型态）：引擎加/删状态而桥没跟上 ⇒ 编译不过。
fn model_state_of_engine(state : @n3.N3State) -> ModelState? {
  match state {
    @n3.N3ExpectSubject => Some(ExpectSubject)
    @n3.N3ExpectPredicate => Some(ExpectPredicate)
    @n3.N3ExpectObject => Some(ExpectObject)
    @n3.N3ExpectDotOrGraph => Some(ExpectDotOrGraph)
    @n3.N3ExpectDirectiveKind => Some(ExpectDirectiveKind)
    @n3.N3ExpectPrefixName => Some(ExpectPrefixName)
    @n3.N3ExpectPrefixIri => Some(ExpectPrefixIri)
    @n3.N3ExpectBaseIri => Some(ExpectBaseIri)
    @n3.N3ExpectVersionLiteral => Some(ExpectVersionLiteral)
    @n3.N3ExpectDirectiveEnd => Some(ExpectDirectiveEnd)
    @n3.N3ExpectKeywordsList => Some(ExpectKeywordsList)
    @n3.N3ExpectVerbOrEnd => Some(ExpectVerbOrEnd)
    @n3.N3ExpectVerbOrDot => Some(ExpectVerbOrDot)
    @n3.N3ExpectVerbRequired => Some(ExpectVerbRequired)
    @n3.N3ExpectTildeEnd => Some(ExpectTildeEnd)
    @n3.N3AnnotExpectVerb => Some(AnnotExpectVerb)
    @n3.N3AnnotExpectVerbTail => Some(AnnotExpectVerbTail)
    @n3.N3AnnotExpectObject => Some(AnnotExpectObject)
    @n3.N3AnnotExpectEnd => Some(AnnotExpectEnd)
    @n3.N3BnpExpectPredicate => Some(BnpExpectPredicate)
    @n3.N3BnpExpectIdNode => Some(BnpExpectIdNode) // R-18 收编（沿革见函数头）
    @n3.N3BnpExpectObject => Some(BnpExpectObject)
    @n3.N3BnpAfterObject => Some(BnpAfterObject)
    @n3.N3BnpIdAfterClose => Some(BnpIdAfterClose) // R-18 收编（沿革见函数头）
    @n3.N3ListExpectElemOrEnd => Some(ListExpectElemOrEnd)
    @n3.N3ListAfterElem => Some(ListAfterElem)
    @n3.N3FormulaExpectSubject => Some(FormulaExpectSubject)
    @n3.N3FormulaExpectPredicate => Some(FormulaExpectPredicate)
    @n3.N3FormulaExpectObject => Some(FormulaExpectObject)
    @n3.N3FormulaAfterObject => Some(FormulaAfterObject)
    @n3.N3PathExpectVerb => Some(PathExpectVerb)
    @n3.N3PathAfterStep => Some(PathAfterStep)
    @n3.N3FormulaPathExpectVerb => Some(FormulaPathExpectVerb)
    @n3.N3FormulaPathAfterStep => Some(FormulaPathAfterStep)
    @n3.N3ExpectIsProp => Some(ExpectIsProp)
    @n3.N3ExpectIsOf => Some(ExpectIsOf)
    @n3.N3BnpExpectIsProp => Some(BnpExpectIsProp)
    @n3.N3BnpExpectIsOf => Some(BnpExpectIsOf)
    @n3.N3FormulaExpectIsProp => Some(FormulaExpectIsProp)
    @n3.N3FormulaExpectIsOf => Some(FormulaExpectIsOf)
    @n3.N3QuantExpectVar => Some(QuantExpectVar)
    @n3.N3QuantExpectVarOrDot => Some(QuantExpectVarOrDot)
    @n3.N3FormulaDirectiveKind => Some(FormulaDirectiveKind)
    @n3.N3FormulaQuantExpectVar => Some(FormulaQuantExpectVar)
    @n3.N3FormulaQuantExpectVarOrDot => Some(FormulaQuantExpectVarOrDot)
    @n3.N3SubjTrailExpectVerb => Some(SubjTrailExpectVerb)
    @n3.N3SubjTrailAfterStep => Some(SubjTrailAfterStep)
    @n3.N3SubjTrailVerbDone => Some(SubjTrailVerbDone)
    @n3.N3SubjTrailExpectVerbFormula => Some(SubjTrailExpectVerbFormula)
    @n3.N3SubjTrailAfterStepFormula => Some(SubjTrailAfterStepFormula)
    @n3.N3SubjTrailVerbDoneFormula => Some(SubjTrailVerbDoneFormula)
    @n3.N3ListPathExpectVerb => Some(ListPathExpectVerb)
    @n3.N3ListPathAfterStep => Some(ListPathAfterStep)
    @n3.N3ObjTrailExpectVerb => Some(ObjTrailExpectVerb)
    @n3.N3ObjTrailAfterStep => Some(ObjTrailAfterStep)
  }
}

///|
/// **值级槽位视图**：引擎 `N3SlotSnapshot` 与模型 `Model` 的同形投影——
/// 字段面 = 生成面 `[type_mapping]` 的 `model_slots` + `fwd_slot`（模型有的槽这里就有，
/// 一位不多一位不少）。归一化同 `Model`：`Span` → `RefId`（取 start；与 `quad_from_pending`
/// 的 `ref_id_of` 同一把尺子）。两侧同形即可整块 `==` 比对。
#derive(Eq)
priv struct SlotView {
  subject : RefId?
  predicate : RefId?
  object : RefId?
  graph : RefId?
  path_src : RefId?
  path_pend : RefId?
  path_tail : RefId?
  path_fwd : Bool
}

///|
fn slot_view_of_model(model : Model) -> SlotView {
  {
    subject: model.subject,
    predicate: model.predicate,
    object: model.object,
    graph: model.graph,
    path_src: model.path_src,
    path_pend: model.path_pend,
    path_tail: model.path_tail,
    path_fwd: model.path_fwd,
  }
}

///|
fn slot_view_of_engine(snapshot : @n3.N3SlotSnapshot) -> SlotView {
  {
    subject: snapshot.subject.map(ref_id_of),
    predicate: snapshot.predicate.map(ref_id_of),
    object: snapshot.object.map(ref_id_of),
    graph: snapshot.graph.map(ref_id_of),
    path_src: snapshot.path_src.map(ref_id_of),
    path_pend: snapshot.path_pend.map(ref_id_of),
    path_tail: snapshot.path_tail.map(ref_id_of),
    path_fwd: snapshot.path_fwd,
  }
}

///|
/// 引用值文本（判据消息用）：`None` / `Some(6)`——`RefId` 只 `derive(Debug)`
/// （仓库口径：调试面用 Debug，不给业务类型加 Show），故门消息自备一把小尺子。
fn ref_id_text(value : RefId?) -> String {
  match value {
    None => "None"
    Some(id) => "Some(\{id.id})"
  }
}

///|
/// 槽位差异（空串 = 一致）：**逐槽点名**（值级门的判据本体；负控可直接喂合成视图）。
/// 值级对拍要的正是这个粒度——"哪一槽、期望什么、实得什么"，而不是"两坨不等"。
fn slot_view_diff(expected : SlotView, actual : SlotView) -> String {
  let diffs : Array[String] = []
  if expected.subject != actual.subject {
    diffs.push(
      "subject 期望 \{ref_id_text(expected.subject)} 实得 \{ref_id_text(actual.subject)}",
    )
  }
  if expected.predicate != actual.predicate {
    diffs.push(
      "predicate 期望 \{ref_id_text(expected.predicate)} 实得 \{ref_id_text(actual.predicate)}",
    )
  }
  if expected.object != actual.object {
    diffs.push(
      "object 期望 \{ref_id_text(expected.object)} 实得 \{ref_id_text(actual.object)}",
    )
  }
  if expected.graph != actual.graph {
    diffs.push(
      "graph 期望 \{ref_id_text(expected.graph)} 实得 \{ref_id_text(actual.graph)}",
    )
  }
  if expected.path_src != actual.path_src {
    diffs.push(
      "path_src 期望 \{ref_id_text(expected.path_src)} 实得 \{ref_id_text(actual.path_src)}",
    )
  }
  if expected.path_pend != actual.path_pend {
    diffs.push(
      "path_pend 期望 \{ref_id_text(expected.path_pend)} 实得 \{ref_id_text(actual.path_pend)}",
    )
  }
  if expected.path_tail != actual.path_tail {
    diffs.push(
      "path_tail 期望 \{ref_id_text(expected.path_tail)} 实得 \{ref_id_text(actual.path_tail)}",
    )
  }
  if expected.path_fwd != actual.path_fwd {
    diffs.push(
      "path_fwd 期望 \{bool_text(expected.path_fwd)} 实得 \{bool_text(actual.path_fwd)}",
    )
  }
  diffs.join("；")
}

///|
/// 布尔文本（判据消息用；同 `ref_id_text` 的理由）。
fn bool_text(value : Bool) -> String {
  if value {
    "true"
  } else {
    "false"
  }
}

///|
/// 值级根因入账（**每探针首处**；去重后逐条在册）。
fn record_slot_root(
  origin : String,
  state : ModelState,
  command : Command,
  diff : String,
  roots : Array[String],
) -> Unit {
  let site = "\{origin} \{state_name(state)}+\{command_name(command)}：\{diff}"
  if !roots.contains(site) {
    roots.push(site)
  }
}

///|
/// 集合漂移（**不排序**：`sort_by` 在本版语义不可靠）——
/// 长度 + 双向 contains；两向都点名：新增 = 新缺口，消失 = 已清偿（请同笔收紧台账）。
fn site_set_drift(
  actual : Array[String],
  pinned : Array[String],
) -> Array[String] {
  let drift : Array[String] = []
  for site in actual {
    if !pinned.contains(site) {
      drift.push("值级新增分道（未在册）：\{site}")
    }
  }
  for site in pinned {
    if !actual.contains(site) {
      drift.push(
        "值级台账条目已消失（清偿或改判 ⇒ 同笔收紧台账）：\{site}",
      )
    }
  }
  if actual.length() != pinned.length() {
    drift.push(
      "值级台账条数 \{actual.length()} ≠ 在册 \{pinned.length()}（集合逐名比对，重复项也算漂移）",
    )
  }
  drift
}

///|
/// **值级根因台账**（棘轮，`const.md` §5.2）：修好一处不改账 ⇒ 红；新冒一处 ⇒ 红。
/// 逐条在册形见 `pinned_slot_roots()`；记账口径 = 每探针只记首处分道（根因），
/// 级联由根因清偿后自动消失。
fn pinned_slot_roots() -> Array[String] {
  // 空表 = 棘轮全量哨：任何新冒值级分道即红，按 const.md §5.2 同笔入册。
  []
}

///|
/// **值级门负控（判据本体）**：合成视图改一槽 ⇒ `slot_view_diff` 必须**点名该槽**
/// （值级门的红字要能直接指出"哪一槽、期望什么、实得什么"）；等价视图 ⇒ 空串。
/// 变异两处：一枚引用槽（`path_pend`）+ 一枚布尔槽（`path_fwd`）——两把尺都要咬。
test "值级门负控：槽位差异逐槽点名（判据本体）" {
  let base : SlotView = {
    subject: Some({ id: 1, }),
    predicate: Some({ id: 2, }),
    object: Some({ id: 3, }),
    graph: None,
    path_src: None,
    path_pend: None,
    path_tail: None,
    path_fwd: false,
  }
  // 正控：等价视图 ⇒ 无差异
  assert_eq(slot_view_diff(base, base), "")
  // ① 引用槽变异（`None` → `Some(9)`）
  let pend_changed : SlotView = { ..base, path_pend: Some({ id: 9, }), }
  let diff1 = slot_view_diff(base, pend_changed)
  assert_true(diff1.contains("path_pend"))
  assert_true(diff1.contains("Some(9)"))
  assert_false(diff1.contains("subject"))
  // ② 布尔槽变异（方向旗标反了）
  let fwd_flipped : SlotView = { ..base, path_fwd: true, }
  let diff2 = slot_view_diff(base, fwd_flipped)
  assert_true(diff2.contains("path_fwd"))
  assert_true(diff2.contains("true"))
  // ③ 多槽同时变 ⇒ 全部点名（值级门不做"首个差异就返回"的省事写法）
  let both : SlotView = { ..pend_changed, graph: Some({ id: 4, }), }
  let diff3 = slot_view_diff(base, both)
  assert_true(diff3.contains("path_pend"))
  assert_true(diff3.contains("graph"))
  // ④ 台账集合判据：新增 / 消失 / 条数漂移，三向都要红
  assert_eq(site_set_drift(["a", "b"], ["a", "b"]), [])
  assert_true(site_set_drift(["a", "b", "c"], ["a", "b"]).length() > 0)
  assert_true(site_set_drift(["a"], ["a", "b"]).length() > 0)
  assert_true(site_set_drift(["a", "a"], ["a"]).length() > 0)
}

///|
/// 沿路径推模型（`path_end_state` 只给终态，普查要整模型好续步）
fn path_end_model(path : Array[Command]) -> Model {
  let mut model = model_empty()
  for command in path {
    let (next, _) = model_execute(model, command)
    model = next
  }
  model
}

///|
/// **状态见证路径账**：每个可达状态一条从初态可达的路径——普查要"把引擎开到某状态"，
/// 需要的是**路**不是名单。与 `reachable_witness_paths()`（按命令名记账）同边口径
/// （边 = `valid`，下一态跑模型），差别只在记账键。
fn reachable_state_witness_paths() -> Array[(ModelState, Array[Command])] {
  let found : Array[(ModelState, Array[Command])] = [(ExpectSubject, [])]
  // 帧感知签名：与 `reachable_states` 同键（态, 帧顶 ret_state）——队列按签名去重
  // （可达性完备：条件帧改写的绕道路径得以入队），found 只记每态首达（普查规模 =
  // 态数，不随签名爆炸）。
  let sigs : Array[(ModelState, ModelState?)] = [(ExpectSubject, None)]
  let queue : Array[Array[Command]] = [[]]
  while queue.length() > 0 {
    let path = queue.remove(0)
    let model = path_end_model(path)
    for command in all_commands() {
      if valid(model, command) {
        let (next, _) = model_execute(model, command)
        let top_ret : ModelState? = match next.frames.last() {
          Some(fr) => Some(fr.ret_state)
          None => None
        }
        let sig = (next.state, top_ret)
        if !sigs.contains(sig) {
          sigs.push(sig)
          let new_path = path.copy()
          new_path.push(command)
          queue.push(new_path)
          if !found.any(fn(pair) { pair.0 == next.state }) {
            found.push((next.state, new_path))
          }
        }
      }
    }
  }
  found
}

///|
/// **引擎侧独立转移普查**（trig 同门形，三处 n3 化裁剪）：
/// 对每个可达状态（沿状态见证路径开过去）逐条喂命令，比对「引擎归一响应 + 引擎
/// 状态 ⟷ 模型预测」；每对**新建 probe = 干净复位**；失败输出 (状态+命令) 清单。
/// 规模 = 54 可达态 × 41 命令 = **2214 对**（可达性前提 = 槽感知：ExpectVerbRequired
/// 靠 ret_state 帧弹回可达，blank_model 槽盲扩展漏之）。
///
/// **裁剪①（分层比对，n3 独有）**：正片事件（`command_weight > 0`，同源派生自
/// 业务面权重表）比「响应+状态」全量；排除片（权重 0）**只比状态**——其响应载荷
/// 缺口 = 值级建模债（倒装/壳交换改 quad 内容、不改状态），不在此硬凑；
/// 权重抬高后本门自动收紧，无需改码。
///
/// **裁剪③（分类门）**：门形分两向——**违例**（干净领土分道 = 红线，必须空）
/// + **债点**（trail/Path 深机械 = prev_node 帧扩展位的分道点，数字钉死的可执行
/// 台账）。分道按**分道步的当前 (状态,命令)** 归类，非见证路径终点。
/// （trig 无此裁剪：34/34 全同步、无排除片、零分道。）
///
/// **值级轴**：在「响应+状态」之外，逐对比对**槽位快照**（引擎 `N3Probe::slots()`
/// ⟷ 模型 `model_slots` + `fwd_slot` 八位，见 `SlotView`）——三表 `writes` 的值级
/// 条目（`object=arg0` / `path_pend=none` / `subject=fwd:ctx.path_src|ctx.path_tail` …）
/// 只有这一层有独立读数面，且这些分道在「响应+状态」轴上全部不可见（载荷被罩压制
/// 或弹帧丢弃）⇒ 值级轴不是重复门。记账口径：**每探针只记首处分道**（根因），
/// 级联由根因清偿后自动消失，台账才稳定可维护；逐条在册见 `pinned_slot_roots()`。
test "指标·引擎侧普查: 55 可达态 × 41 命令 = 2255 对，响应+状态+槽位分层一致" {
  let witnesses = reachable_state_witness_paths()
  assert_eq(witnesses.length(), 55)
  let violations : Array[String] = [] // 干净领土分道（红线，必须空）
  let debt_sites : Array[String] = [] // 深机械领土分道点（R-17 债台账，数字钉死）
  let slot_roots : Array[String] = [] // 值级（槽位快照）根因：每探针**首处**分道（R-20 台账）
  let mut pairs = 0
  for entry in witnesses {
    let (_, path) = entry
    for command in all_commands() {
      pairs = pairs + 1
      // 每对独立复位：新 probe（=新引擎）+ 新模型
      let system = system_init()
      let mut model = model_empty()
      let mut slot_root_found = false // 本探针已记根因 ⇒ 后续分道是级联，不重复记账
      // 起跑：逐「响应+状态」步比对（正片全量/排除片只比状态）；分道按**当前步的
      // (状态,命令)** 归类——trail 族 = 债点（R-17 台账），干净领土 = 违例（红线）
      for step_command in path {
        let (next_model, expected_step) = model_execute(model, step_command)
        let actual_step = run_command(step_command, system)
        let state_ok = model_state_of_engine(system.probe.state()) ==
          Some(next_model.state)
        let step_diverged = if command_weight(command_name(step_command)) > 0 {
          actual_step != expected_step || !state_ok
        } else {
          !state_ok
        }
        if step_diverged {
          classify_divergence(model.state, step_command, violations, debt_sites)
        }
        // 值级：本次 step 之后逐槽比对引擎真槽位（N3Probe::slots()）⟷ 模型槽位；
        // 记账口径 = 每探针只记首处分道（根因）。
        if !slot_root_found {
          let expected_slots = slot_view_of_model(next_model)
          let actual_slots = slot_view_of_engine(system.probe.slots())
          if expected_slots != actual_slots {
            record_slot_root(
              "路径",
              model.state,
              step_command,
              slot_view_diff(expected_slots, actual_slots),
              slot_roots,
            )
            slot_root_found = true
          }
        }
        model = next_model
      }
      let (next_model, expected) = model_execute(model, command)
      let actual = run_command(command, system)
      let state_ok = model_state_of_engine(system.probe.state()) ==
        Some(next_model.state)
      let own_diverged = if command_weight(command_name(command)) > 0 {
        actual != expected || !state_ok
      } else {
        !state_ok
      }
      if own_diverged {
        classify_divergence(model.state, command, violations, debt_sites)
      }
      if !slot_root_found {
        let own_slots_expected = slot_view_of_model(next_model)
        let own_slots_actual = slot_view_of_engine(system.probe.slots())
        if own_slots_expected != own_slots_actual {
          record_slot_root(
            "命令",
            model.state,
            command,
            slot_view_diff(own_slots_expected, own_slots_actual),
            slot_roots,
          )
        }
      }
    }
  }
  debug(
    "引擎侧普查：\{pairs} 对（\{witnesses.length()} 可达态 × \{all_commands().length()} 命令）；债点 \{debt_sites.length()}（R-17 台账）；违例 \{violations.length()}",
  )
  for m in debt_sites {
    debug("  债点：\{m}")
  }
  for v in violations {
    debug("  违例：\{v}")
  }
  debug(
    "值级槽位根因：\{slot_roots.length()} 处（每探针首处；R-20 台账）",
  )
  for root in slot_roots {
    debug("  值级根因：\{root}")
  }
  // 值级台账：逐条在册 + 棘轮（修好一处不修账 ⇒ 红；新增一处 ⇒ 红）
  assert_eq(site_set_drift(slot_roots, pinned_slot_roots()), [])
  // 债钉（债台账规模）：分道点全在 trail/Path 深机械（prev_node 帧扩展位）——值级
  // 发射/载荷改写（倒装、壳交换、formula 入口等）不在模型值域内，只比状态时这些步
  // 仍对得上、比响应即分道。数字变化即红 ⇒ 同笔说明（当前 0 = 台账清零态）。
  assert_eq(debt_sites.length(), 0)
  // 红线：干净领土零分道（引擎⟷模型契约在深机械领土之外必须成立）
  assert_eq(violations, [])
}

///|
/// 深机械领土分类（trail 族）：`*Trail*`/`*Path*` 态 = 路径/尾随机械（prev_node
/// 帧扩展位 territory，R-17）。类取**全族**（宽于首跑实测的 6 态——同族同根，
/// 记账说明）。族内分道 = 债；族外分道 = 违例。
fn trail_state(state : ModelState) -> Bool {
  let name = state_name(state)
  name.contains("Trail") || name.contains("Path")
}

///|
/// 分道归类：债点去重入台账，违例即入红线清单
fn classify_divergence(
  state : ModelState,
  command : Command,
  violations : Array[String],
  debt_sites : Array[String],
) -> Unit {
  let site = "\{state_name(state)}+\{command_name(command)}"
  if trail_state(state) {
    if !debt_sites.contains(site) {
      debt_sites.push(site)
    }
  } else {
    violations.push(site)
  }
}
