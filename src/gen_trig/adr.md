# gen_trig 决策录（ADR）

版本：v1.0.0（2026-09-12 立卷；自 `todo.md` §4「变更收集」与 §5 定案拆出）

**卷面分工**：本卷只讲**为什么这么决定**（背景 / 决策 / 被否方案 / 后果）；结构事实在 `spec.md`，
红线在 `const.md`，路线在 `todo.md`，工作上下文在 `ctx.md`。
**编号**：`ADR-TRIG-nnn`（世界卷 `bangto/world/naming.adr.md` 的前缀制）；
本卷前身是 `todo.md` 的"变更收集"流水，2026-09-12 整理为条目——**历史结论不重写，只补来源**。

---

## ADR-TRIG-001：生成契约三条线（与 gen_nquads 同宪法；gen_trig 为第二样板）——✅ 2026-09-03

**背景**：trig 的 FSM 生成链（T-1…T-9）从 gen_nquads 第一样板推广而来，需要一条能跨方言复用的
契约骨架，避免每个方言各自发明主循环与效果语义。

**决策**：三条线冻结——① **决策在表**（`step` 只产出 Effect 意图，收拾粒度写转移行）；
② **机械在模板**（主循环 `next` 全 FSM 同形，四节点零领域逻辑）；③ **领域知识在契约成员**
（`TrigActions` / `TrigEffectHandler` / `TrigSupervisor`）。Effect 只加变体，不改签名。

**被否方案**：把图块/注解语义写进 loop 分支（会让主循环不再是模板，方言差异无法靠数据表达）。

**后果**：trig 的所有方言差异都落在表与适配层；代价是引入 `EnterGraph` / `ExitGraph` /
`Sequence` / `PopBnp` / `ListStep` / `OpenSlot` 六个 Effect 变体（见 ADR-TRIG-004/007）。
**落点**：`const.md` §1（红线）、`spec.md` §5.3。

## ADR-TRIG-002：双词法器同 Token 字母表；C 版为标准对齐源——✅ 2026-09-03

**背景**：MoonBit 词法器（`lexer_mbt.mbt`）与 C FFI（`lexerc_ffi.c`）是两条实现，历史上出现过
扫描口径分叉（如尾点、后缀门）。

**决策**：两器同 Token 字母表、同 span 口径（全词含定界符）；`token_to_event` 映射共用、零补偿透传；
**词法语义以 C 版为对齐源**；`trig_bench_wbtest.mbt` 逐 token pin `(分类, 偏移, 长度)`。

**证据**：简单语料 4006 token、复杂语料 9046 token 全一致；C 侧 434/907 µs vs MoonBit 1117/2056 µs。

**已记录分歧**：`"text".` 形态（C 版把尾点吞进词项）——C 侧维持旧行为，**该形态移出共享电池**，
分歧入账而非静默对齐（见 ADR-TRIG-009）。

**后果**：MoonBit 侧的性能差距成为长期债（R-T12 [立案]）。

## ADR-TRIG-003：`[]` 属性列表（★3 阶段 1+2）——✅ 2026-09-03

**决策**：

1. **帧设计**：`SlotType = BnodeProp | List | Formula`；`Slot = { typ, open_span, subject,
   predicate, graph, ret_state, as_subject, prev_node, mut node_seq }`；**帧只存外层快照 + 身份 + 返回**，
   区域内三元组照常走 `EmitQuad` 发射（不缓存元素数组）。
2. **返回态由开括号转移行写入帧，pop 时兑现**——这是"state 由表管理"的**唯一例外**，
   也是表外入口必须登记的根源（T10 门要覆盖它）。
3. **压栈/弹栈是 action**（`open_bnode_prop` / `pop_bnode_prop`），`PopBnp` 是新 Effect 变体；
   loop 顶层与 `Sequence` 内各一臂直调 action（对齐 ExitGraph 意图兑现口径）。
4. **区域状态按"待收什么"分裂**（`BnpExpectPredicate/Object/AfterObject`），主/宾位不分裂区域——
   位置语义进帧（`as_subject`），避免 `GraphExpect*` 区域倍增。
5. **空 fresh 独立成句静默跳过**（`[] .`）：零三元组，不进缺槽报错。

**被否方案**：为每个语境窗各开一套区域态（状态数乘性增长；n3v2 后来用组合求积才收掉同类问题）。

**后果**：`reset` 不碰栈；`begin_record`/`recover` 清栈；`finish_at_end` 栈非空 = dirty。
**落点**：`spec.md` §5.3/§5.4；`types.mbt`。

## ADR-TRIG-004：`()` 集合链 + 合成谓词（★3 阶段 3）——✅ 2026-09-04

**决策**：

1. **合成谓词 `PredKind`**：链节点 `rdf:first`/`rdf:rest` 在数据中无字节；表在合成行写 `ctx.pred_kind`，
   `TrigContext::snapshot` **读出即归 `Normal`**（快照即消费）；`pk` 随 `TrigPendingQuad`/`QuadSpan` 带出，
   物化层按 `pk` 合成词表 IRI（永不读 `p` 字节）。合成 quad 的 `p` 槽用 `(0,0)` 占位过缺槽检测。
2. **链节点身份** = `Span(open.0, k+1)`（长度承载序号）；`node0` = `(` token 自身 span；
   空集合 pop 特判写 `Span(open.0, 0)` = `rdf:nil` 标记（长度 0 = 无字节词项）。
3. **`emit_queue`**：`list_next` 一步多 quad（`rest` + `first` 双发射），队列 FIFO、`next()` 顶部优先排空
   （旧"单 pending 覆盖"会丢 quad）。
4. **嵌套元素**（`[`/`(` 作元素）：`first`/`rest` 链必须在开帧前发射（快照要拍到链节点，开帧会覆写 `s`）
   ⇒ `OpenSlot` 在 `EmitQuad` 后兑现。
5. **入口行六路**：顶层/指令后主位 ret = `TrigExpectVerbRequired`（新态，仅谓语出边）；图块主位 ret =
   `GraphExpectPredicate`；宾位 ret = `ExpectDotOrGraph` / `GraphExpectDotOrGraph` / `BnpAfterObject`。

**后果**：`bad-list-01/02`、`collection-graph-bad`、`bad-list-03/04` 由表直接裁决（test 即规格）。
**落点**：`spec.md` §5.3/§6.2；`materialize_trig.mbt` 的 `pk` 分派。

## ADR-TRIG-005：`@base` per-quad 快照（★1）——✅ 2026-09-04

**背景**：`ctx.base` 是单槽 ⇒ 文档中途改 `@base` 后，**历史 quad 的相对 IRI 会被最终 base 改写**
（subm-27 等现象）。

**决策**：`ctx.base` 单槽 → **append-only `ctx.bases` 链**；`EmitQuad` 快照带出 `base_version`
（链长）；物化层 `base_at(base_version)` 折叠链前缀（绝对 `@base` 重置累计值，相对 `@base` 按
RFC 3986 §5.2 与累计值合并）；前缀账本同理加 `prefix_version` 上界钳（前缀重声明不污染历史 quad）；
键为 `base_version` 的 memo **错误不 memo**（逐 quad 重报）。

**被否方案**：在组装层就把相对 IRI 解析成绝对（需要物化层文法，破坏"组装后轻验 / 物化才深验"分层）。

**后果**：subm-27 ×2 出槽（rdf-trig 355/355、rdf-turtle 316/316）；`bver=0` 时零开销。
**落点**：`spec.md` §5.5；`materialize_trig.mbt:351`（`base_at`）。

## ADR-TRIG-006：手改面回灌生成管线（★8）——✅ 2026-09-04

**背景**：`trig.mbt` 早期是**人工定稿**，生成器只能部分复现，靠"逐行对齐"注释维持；用户层改动
（★3 系列）落在手写文件里，生成面落后。

**决策**：把手改面**全部回灌生成管线**——`domain/trig_domain.toml`（36 态 / 33 事件 / 10 效果 / 184 行 +
`[[context.snapshot_extras]]` + 18 动作词表）→ `domain_to_ir.mbt` 推导 → `fsm_out/trig_fsm.toml` →
`fsm` CLI 再生 `trig.mbt`。配套机械（外仓 `fsm`）：`[[context.snapshot_extras]]` 解析、
根 `[[actions]]` 声明面、多参签名按位统一、binding 词表（`state:` / `::`）、trait 方法 `fn` 前缀补正。

**验收**：再生 vs 手稿 diff 仅余**化妆差**（枚举/注释不发射、单行 vs 折行、canonical 绑定名、
自环行死写 `ctx.state`、dispatch 钩子臂序），四套件 + 单元全绿证行为等价。

**后果**：**"生成器回灌前禁再生"解除**——`trig.mbt` 自此生成器所有（唯一修改路径 = 改生成面 + 再生）；
旧 `src/gen_trig/trig.toml`（20 事件声明、无管线引用）退役删除。
**遗留**：产物侧仍无黄金门（C-T2），故 `const.md` §5 明写"无对拍不得改生成面"，T10 补门。

## ADR-TRIG-007：役 9 注解精化 port——体主语 = TT 壳——✅ 2026-09-06

**背景**：RDF 1.2 注解 `:s :p :o {| :q :z |}` 需要"体 quad 的主语是什么"的定案；gen_n3 役 8 已定，
trig 需同构移植（trig 多一个图块注解区）。

**决策**：主 quad 锚 `(s,p,o)` 照发 + **体 quad 主语 = TT 壳** `<<:s :p :o>>`；壳 span = 锚主语起点→
锚宾语终点的原文连续区间（含原空白）；物化层逐字节保真推 arena → `Subject::TripleTerm`
（**prefname 不展开**，原文保真口径）。

**实现账**：表役双区 20 行转换、**零新行**（195 行不变）；toml 侧 +4 字段（`annot_s`/`annot_o`/
`subj_shell`/`annot_close`）+1 extra +4 动作。机械差异（vs 役 8）：trig 无 `take_pending_quad`
（两发射点各自过 `settle_shell`，`settle_annotation` 只在直臂）、无 `pk=KwA/KeywordX`、
`begin_record` 仅构造期一次（壳账清点落 `recover` + `finish_at_end`）。

**验收**：+9 钉（顶层正典 / 图块区壳+图名保持 / 续锚 / 嵌套 bnp 错键旗落假 / 静默收口 /
TT 独立主语回归 / `~` 驻留位 + 物化 2 钉）；`gen_trig` 80/80、套件 316/75/36 不变。

**补记（2026-09-13）**：本 ADR 声称的"toml 侧 +4 字段 +1 extra +4 动作"当时只落到了
v1 层之外的产物/文档面——**2.0 数据面（`domain2/trig_*`）实际停在役9 之前**，导致
"从盘上 `fsm_out` 再生会抹注解"的预存分歧（ADR-TRIG-006 遗留）。该分歧已由外层仓
`rdf/adr.md` **ADR-4** 收口：四字段（含 derived `subj_shell`）/四 `action_hooks`/
20 行行型回灌 `domain2/trig_*`，盘上 IR 与产物注解面追平；残差只剩 fmt 形与墙钟 ts。
同轮 `rdf/adr.md` **ADR-5** 退役了 v1 数组对拍腿（v1 TOML 只服务 nquads）；
⚠ Turtle 路径仍走数组函数、口径停在役9 前，翻 2.0 另立役。

## ADR-TRIG-008：Enter/ExitGraph 双路由维持现状（不引入 `action_args`）——✅ 2026-09-03

**背景**：`}` 有两条到达路径——动作路径（`exit_graph` action → dispatch → `handle_exit_graph`）
与序列路径（`[EmitQuad(SPO), ExitGraph]` → `interpret` → `on_exit_graph`），曾考虑用 `action_args`
统一成一条。

**决策**：**维持双路由**，理由写进 `engine.mbt` 头注（差异点 5）：统一会引入参数化动作面，
把"图块退出"的两种时序（有无挂起发射）压成一个签名，反而要在 loop 里分支——违反三条线。

**后果**：`TrigEffectHandler` 同时保留 `handle_exit_graph` 与 `on_exit_graph`；
这也正是 C-T1（效果面孤儿）与 T11 收形时**不得动图块语义**的原因。

## ADR-TRIG-009：回收出槽三桩 + 指令名零空格拆分——✅ 2026-09-04

**决策（四桩，均为"表外真堵"的修口）**：

1. **词法后缀门**：`scan_literal_suffix` 要求紧邻字节为 `^`/`@` 才进后缀扫描——旧"只认空白收束"
   会把 `"a")` 的闭括号吞进词项（lists-05 集合元素位失配）；`"text".` 尾点形态 C 版冻结保留旧行为，
   移出共享电池（ADR-TRIG-002）。
2. **PrefName 相对展开按 base 解析**：`@prefix : <#>` 展开后仍是相对 IRI（subm-01 口径）；
   无 base 报错与 `<rel>` 词项同径。
3. **`fn_remove_dot_segments` 尾斜杠保留**（RFC 3986 §5.2.4 尾空段不可弃；旧口径 base `/a/` 上解析 `#x`
   误得 `/a#x`）。
4. **`] }` 图块无点收口行 + 集合主位 ret 改 `ExpectPredicate`/`GraphExpectPredicate`**，
   新增 `TrigExpectVerbRequired`（顶层集合主位，无 `Lbrace`/`Dot` 出边）——`(1 2) {` 拒绝、`<g> {` 不受扰；
   指令后 TT 主位行（`turtle12-bnode-03`；括号壳 `<<(` 只许宾位）。
5. **`@prefix:<iri>` 零空格拆分**：词法整词扫出 `prefix:`（冒号是名字字符），关键词臂只认 6 字节整词
   ⇒ 适配层单槽 pending 拆分（`@` 邻接位精确 `prefix:`/`base:`/`version:` 才拆；`kw:foo` 带本地部不拆）。

**被否方案**：把这五类判断留在表外"顺手兜住"（每例都表现为套件红点，且红点分布零散）。

**后果**：deferred 桶六轮回收——rdf-trig 354/354 → 355/355、rdf-turtle 316/316、
最终**四套件 deferred 全零**（357/316/36/75）；撤桶九文件（trig-turtle 族 + minimal-whitespace-01）。

## ADR-TRIG-010：命名回灌（采纳世界卷 `ADR-NAMING-001`）——✅ 决策已定，执行归 T13

**决策**：`LoopPolicy → Supervisor`（控制流 Hook 面的正名）、`Hooks → <方言>ActionsImpl`；
`Biz`/`User`/`Impl` 等旧词不再使用（`bangto/world/vocabulary.spec.md` v2.0 废弃别名表）。

**本包落点**：`TrigLoopPolicy → TrigSupervisor`（`trig.mbt:223` + `gen_trig/engine.mbt:227/240/314/344/353`）；
`Hooks → TrigActionsImpl`（`gen_trig/actions.mbt:9` + `engine.mbt` 字段）。**执行**归 T13（跨仓原子变更，
与 T10 门同笔最省）。

**为什么收进本卷**：世界卷的命名 ADR 是跨模块决策；本卷只记录"本包如何落地、何时执行"。

## ADR-TRIG-011：卷面补全——五卷制（本卷即产物）——✅ 2026-09-12（T16）

**背景**：本目录原只有 `todo.md`（472 行）**同时承载**宪法（§1）、规格（§2）、伪代码（§3）、
变更收集（§4）、未完成清单（§5）与战役路线（§6），另有 `ctx.md`（206 行）。
违反 `bangto/world/const.md` §5.2（`ctx`/`todo` 不承载红线与结构事实）与 §5.4（扁平式五卷）。

**决策**：拆为——`const.md`（红线，冻结）← 原 §1；`spec.md`（结构事实 + 不变量 + 已定口径 + C/R 台账 +
验收口径）← 原 §2/§3；`adr.md`（本卷）← 原 §4/§5 定案；`todo.md` 只留资产/债务索引、战役路线、
P 步与执行记录；`ctx.md` 对齐 `bangto/world/ctx-template.meta.md`；新增 `ARCHITECTURE.md` 一页导读。

**被否方案**：保持单文件 `todo.md`（历史包袱最省事，但违反世界卷硬约束，且与本项目已收敛的
n3v2 五卷制分叉）；只拆 `spec.md` 不拆 `adr.md`（决策会继续以"变更收集"流水形式埋在 todo 里）。

**后果**：`todo.md` 472 → 约 200 行；红线与结构事实各归其位；后续 T10–T17 的决策有了固定落点。

## ADR-TRIG-013：效果面接活（T11 / R-T1）——✅ 2026-09-13

**背景**：`TrigEffectHandler` 是"孤儿挂点"（C-T1）——`interpret` 零调用、`engine.next`
自带一份效果解释序；观测/容灾切面（每 quad 埋点、丢弃/改写）**挂不上**。

**决策**（与 n3v2 役22 同构，题T1 = A 全控）：

1. **`interpret` 成唯一解释器**：`engine.next` 只做 loop 控制流
   （取事件 → step → `TrigEffectHandler::interpret` → 上抛），效果语义全数移驻 handler。
2. **`emit_queue` 下沉 ctx**（`domain2/trig_base.toml` 新增 `Array[TrigPendingQuad]` 累积字段）：
   Sequence 多发逐条入队、队首即返、余者 loop 顶部排空——集合链 `rest+first` 双发射不再被
   单 pending 覆盖。
3. **生成器数据驱动开关**（ADR-7 @`rdf`）：ctx 声明 `emit_queue` 即发射"队列模式
   interpret"（顶层意图臂走 `handle_*`/`on_*` 兑现）；无该字段的方言（nquads 等）**字节零波及**。
4. **用户层接活**：`engine.mbt` 实现 handler 的真实挂点——`snapshot`（壳旗结算 + 收口旗消费）、
   `on_exit_graph` / `on_pop_bnp` / `on_list_step` / `on_open_slot`（意图兑现调 action）；
   `settle_shell` / `settle_annotation` 由引擎方法改为 **ctx 方法**。

**被否方案**：让用户的 `snapshot` 私藏队列绕过模板（会丢首发/乱序，`rest+first` 顺序不可保）。

**验证**：`moon test src/gen_trig` **80/80**（四套件 357/316/36/75 不变）；
`moon test rdf` **21/21**（产物黄金门对新产物仍逐字节绿）；模块 **329/329**；
验收锚点：`gen_trig/engine.mbt:416`（调用点）+ `:599/600/607/615/624`（impl）。

**风险/遗留**：图块语义（ADR-TRIG-008 双路由）未被收形改动；Turtle 路径仍走数组旧口径（ADR-5）。

## ADR-TRIG-014：RDF 1.2 单一模式开关（`rdf12`）——✅ 2026-09-13

**背景**：trig 的 1.2 特征原本只有**半套开关**——字面量转义有 `scalar_only_escapes`
（构造参数 `scalar_only? = false`），而**方向性语言标签 `--ltr/--rtl` 无条件放行**
（`langtag.mbt` 共享文法本身认方向后缀）。后果：RDF 1.1 模式下 `"x"@ar--rtl` 也被接受，
与 WG 语法不一致；两处特征各自为政，口径不对称（rdf11 语料暂无该形态，故 316/75 全绿掩盖了它）。

**裁决（题：B 统一模式开关）**：

1. `TrigMaterializer` 的 `scalar_only_escapes : Bool` → **`rdf12 : Bool`**（构造参数
   `rdf12? : Bool = false`），**一个开关同时管两件事**：
   - **转义**：`rdf12 = true` ⇒ 代理一律拒（成对也不收）；`false` ⇒ 1.1 宽容（成对合法）；
   - **方向后缀**：`rdf12 = true` ⇒ 拆 `--ltr/--rtl` 后验基础标签（放行）；
     `false` ⇒ **显式拒**（`Language direction suffix (--ltr/--rtl) requires RDF 1.2`）。
2. `deep_check_literal` 第二参同步改名 `rdf12`（内部传
   `@nquads.validate_escapes_unicode(..., scalar_only=rdf12)`——nquads 侧参数名保持不动，冻结口径）。
3. 套件 runner `scalar_only?` → **`rdf12?`**；`rdf12-trig` / `rdf12-turtle` 两套件传 `rdf12=true`。

**被否方案**：A（另加 `lang_dir` 开关）——两个布尔表达同一件事，调用方要成对维护；
本仓已收敛"模式开关"口径，1.1/1.2 是**一个模式**而非两个正交特征。

**验证**：`moon test src/gen_trig` **80/80**（rdf11-turtle 316、rdf12-turtle 75、rdf12-trig 36 不变）；
新增钉子：`@ar--rtl` 在 `rdf12=true` 放行（1 emit/0 merr）、在缺省 1.1 模式**拒**（0 emit/1 merr）；
转义钉子随开关改名（1.2 成对代理拒 / 1.1 成对合法）。`.mbti` diff = 预期改名（3 行）。

**遗留（另役）**：n3v2 侧仍是 `scalar_only_escapes` 单命名（无 langdir 面），
若要与本口径对齐，属独立原子改名（`moonttl/src/gen_n3v2`）。

**补记（2026-09-13 当日收口，n3v2 同批）**：

1. **默认值对齐 nquads**：`rdf12? : Bool = false` → **`true`**（语法版本默认 RDF 1.2，
   与 nquads `SliceParser` 的 `rdf12? = true` 一致）；**1.1 侧改为显式传 `false`**——
   套件 runner `rdf12? = true`，`rdf-trig`(357) / `rdf-turtle`(316) 两套件显式 `rdf12=false`，
   `rdf12-trig`(36) / `rdf12-turtle`(75) 显式 `true`；测试辅助 `mat_chain_deep` 默认同步为 `true`，
   1.1 用例（成对代理合法 / 方向后缀拒）显式 `rdf12=false`。
2. **n3v2 同步落地**（`moonttl/src/gen_n3v2`，其 `adr.md` **ADR-32**）：同一改名 + 同门控 +
   同默认；新增双向钉子后 `gen_n3v2` **117/117**，模块 **330/330**。
3. **落点差异（写实）**：nquads 的 `rdf12` 落**校验层**（`SliceParser`，langtag/literal 文法在
   `validate_helper`）；trig/n3v2 的全量字面量文法在**物化层**（`deep_check_literal`），
   故开关落物化层——三方言语义一致、层位按各自管线分层，不强行拉平。

## ADR-TRIG-015：命名回灌（T13：`TrigSupervisor` + `TrigActionsImpl`）——✅ 2026-09-13

**决策**（world 词表 `ADR-NAMING-001`：`LoopPolicy` 为废弃别名、正名 `Supervisor`）：

1. 生成物：`trig.mbt` 的控制流 Hook trait **`TrigLoopPolicy → TrigSupervisor`**——
   由**数据**给出（`domain2/trig_base.toml` 的 `[meta] policy_trait_name = "TrigSupervisor"`；
   生成器侧数据键见 `rdf/adr.md` **ADR-10**），产物由新管线再生
   （`fsm CLI --ts 1788654011855` + `moon fmt`）。
2. 用户层：`actions.mbt` 的 `Hooks → TrigActionsImpl`（44 处）+ `engine.mbt` 引用改
   （类型 2 处、字段 `hooks → actions` 7 处）；`impl TrigSupervisor for TrigEngine[L]` 四钩子与
   `extend` 同步。
3. **注释文案不改**：生成注释里的 "第三条业务面：LoopPolicy" 保持原文——改它会连带改动
   **nquads 冻结产物**（首轮实测撞红产物黄金门，遂回退）。措辞迁移留给 world 卷的下一轮统一。

   > **W10 翻案（2026-09-20）**：上面的"下一轮统一"即本轮落地——表源注释名改随
   > `policy_trait_name` 数据键（trig ⇒ `TrigSupervisor`；nquads ⇒ 派生名 `NQuadsLoopPolicy`
   > 各随码名自洽，定位 B 不破），trig/nquads **同笔再生**、两道产物黄金门同绿——
   > T13 时"连带撞红"的约束因同笔再生而解除。

**验证**：`gen_trig` **80/80**（四套件 357/316/36/75 不变）；`rdf` **23/23**（trig/nquads 两道
产物门 + G9 同绿）；模块 **330/330**；`.mbti` diff = 预期改名（6 行）；`rg TrigLoopPolicy|Hooks\b`
在包内零残留。

## ADR-TRIG-016：公共面收窄（T12 / R-T3，题T2=B）——✅ 2026-09-13

**决策**（数据驱动，生成器侧见 `rdf/adr.md` **ADR-11**）：

1. `domain2/trig_base.toml` 置 `[meta] internals_priv = true` ⇒ 生成件内部声明发 `priv`
   （**例外** `TrigEvent`/`TrigPendingQuad` 保 `pub(all)`：出现在用户层 `pub` 签名里）。
2. **收面即去死面**：`handle_*`/`dispatch`/`TrigEffectError`/`ResetScope::derive(Debug)` 不再发射
   （T11 后 `interpret` 是唯一解释器），`interpret` 臂同步去掉 `handle_*` 调用——否则 priv 化把
   "公开死面"变成"私有死码"，`moon check` 直接报 unused。
3. 用户层：`TrigEngine` 字段级 `priv`（照 n3v2 役28）；`TrigActionsImpl`/`Slot`/`SlotType` 降 `priv`；
   `Slot.ret_state` 去冗余 `priv`、`SlotType` 去无消费者的 `derive(Eq)`。
4. **收面留入口**：新增 `TrigSliceParser::prefixes()` / `::bases()` 窄访问器，外部示例
   （`src/examples/trig`）由 `slice.engine.ctx.*` 改走访问器——不把整个 `ctx` 暴露出去。

**验收**：`.mbti` **349 → 172 行**（−51%）/ **54 → 37 pub 行**（−31%，n3v2 参照 166/29）；
`moon check src/gen_trig` **0 warning**；`gen_trig` **80/80**；`rdf` **23/23**（nquads 产物门
证明冻结方言字节零波及）；模块 **330/330**（`examples/trig` 等外部包照常编译）；`moon fmt --check` 通过。

**保留的公共面（有意）**：`trig_parser`、`TrigEngine`、`TrigSliceParser`、`TrigMaterializer`、
`TrigSerializer` 及其方法（外部入口）+ 数据面 `QuadSpan`/`PredKind`/`TrigDialect`/`TrigFormat`/`GraphPolicy`
（`TrigFormat` 原名 `SerializeFormat`——与 @nquads 同名异义枚举重名，2026-12-28 门面役改方言限定名；`GraphPolicy` 单源于 @nquads，本包 `pub using` 再导出）。

---

## ADR-TRIG-017：双包重复治理（T17 / R-T8，题T3 = **混合制**）——✅ 2026-09-20

**背景**：`gen_trig` 与 `gen_n3v2` 是同一模板的两个实例，装配层（Assembly）出现并行副本
（旧册记"同名 helper 交集 20 个"）。题T3 原为二选一（**A** 抽共享件 / **B** 有意分叉登记）。

**决策（混合制：按项二选一，逐项理由见 `spec.md` §7.1 裁定表）**：

- **A：抽共享件** —— 新建 `src/gen_shared/`，收**零方言语义纯函数** 14 项（≈445 行/包）：
  `deep_check_literal` / `deep_check_tt` / `literal_body_end` / `is_pn_local_esc` / `check_iri_view` /
  `check_bnode_view` / `tt_bool_word` / `is_scheme_byte` / `view_has_scheme` / `eq_ignore_case` /
  `eq_lower` / `at_style_kw` / `triple_term_inner_terms` / `slice_span`。
  引入方式 = 每包**一条包级** `using @gs { … }` ⇒ **本地调用点零改写**
  （纪律：MoonBit 的 `using` 属**包级**作用域，函数名**不加 `fn`**）。
- **A + 取严者（一处真分歧）**：`deep_check_literal` 的方向后缀门控——trig 侧 `has_dir && rdf12`、
  n3v2 侧仅 `has_dir` ⇒ 判 n3v2 侧**落后**（ADR-TRIG-014 单开关未落到该副本）⇒ 抽件取**严者**（trig 版）；
  同笔验证：`moon test` **473/473**，四套件自报行**逐字节不变**（`suite-review.txt` diff 空）。
- **B：有意分叉**（逐条理由在 §7.1）：`classify_structural` / `validate_term`（方言语义显著）·
  `prefix_declared`（隐式空前缀 = N3/cwm 语义）· `classify_prefname` / `span_of_event`（签名含方言事件类型）·
  `ctx_span` / `list_top`（签名含方言 ctx/Slot）· `message`（`ErrOut` impl 属方言错误外观；**2026-12-28 撤回分叉**——单源 @nquads，见 §7.1）·
  `begin_record` / `set_subject`（**生成件**内，同模板产出 ⇒ 已同源）· `bytes_of`（测试助手）。

**后果**：两包装配层各减 ≈445 行；重复面从"两份并行"降为"一份 + 语义分叉"；
`gen_shared` 成为**共享词表（`@nquads`）之后的第二层共享**（纯函数面）；
行覆盖基线 905 → **906‰**（去重复分母；分子 10030→9887、分母 11074→10906，同笔推高）。

**重评估条件**：① 分叉项方言差异**收敛**（如 `validate_term` 判定表统一）⇒ 重估抽件；
② `gen_shared` 出现"只为某一方言所用"的件 ⇒ 退回该方言。

**风险/纪律**：本包**只收"两包逐字同源"的函数**（新增件必须先做去注释比对 + 同笔门绿）；
**方言语义件不进本包**（否则共享件退化为方言开关垃圾场）。

---

## ADR-TRIG-018：役35 35-B1 **三处裁定**（口径选择 / 有意分叉 / 不译语义）——✅ 2026-09-22

**背景**：`@keywords` 表源化（`KeywordX` 事件 + `ExpectKeywordsList` 态 + 11 行 + 台账/合成）落地时，
实现撞上三处"照 n3v2 直译"与"trig 自有口径"的张力点；用户 2026-09-22 裁定**三处判断都不推翻**，
但要求**写清定性、分叉层、边界与重评估条件**（本 ADR 即该要求的落点；结构事实见 `spec.md` §7.2）。

**决策（三条）**

1. **`a` 在台账在册即"复活" = 口径选择，不是规范强制**。`@keywords a` 声明后 `a` 仍是 turtle
   `rdf:type` 简写（照 n3v2 `kw_a_live` 支）。判据载体 = 产物 `pk`（`KwA` vs `Normal`）。
   **重评估条件/改法**：若要"恒失效"（不论是否在册），删去 `engine.mbt normalize_term_span`
   的 `TrigKeywordA` 支末一条件 `!self.kw_ledger_hits(s2)`，同笔改钉 4 第 ③ 支的 `pk` 期望。
2. **组装层放行无冒号裸名 = 有意分叉**（分叉层 = **组装/轻验层** `parser_slice.mbt` 的 `prefix_declared`）。
   原因：listed 词到该层是**裸名 span**，旧口径报 `Undeclared prefix`（实测钉 8/9 红）⇒ 采
   "**合法性归表，组装层不二次裁决**"（§AS.8 ⑤"照 `PrefName` 径"）。
   **边界**：只有**引擎收下的词**才到得了本层（TriG/Turtle 裸词被适配层降 `Unknown`、N3 未列裸词被
   表外拒）⇒ **不放宽被接受的语言**。**"组装层放行 + 物化层严格"是有意分层，不是口径漂移**：
   物化层裸名按空前缀展开，默认前缀未声明 ⇒ `Ok(None)` ⇒ 槽位错误面。
   重评估条件：n3v2 组装层同步放行 ⇒ 本项降为同源项。
3. **两行"不译"（`ExpectKeywordsList + Comma`、`ExpectIsProp + KeywordX`）= 表源无此行 ⇒ `UnexpectedEvent`**。
   与"**显式拒绝**"的区别：前者是**没有行**、由兜底臂拒（`ExpectIsProp` 态在 trig 根本不存在）；
   后者指"表上有行且该行拒"——本处**无拒绝行可指**。
   **补法**：加 `ExpectKeywordsList + Comma`（无 action）一行 ⇒ IR 钉 **205→206→207** + 黄金门交付 +
   quicktest valid/臂成对补行；`ExpectIsProp` 行**不建议补**（trig 无 `Is` 族词行）。

**被否方案**：① 让组装层"识别 listed 词"再放行（需把台账/pk 透到轻验层——把表决策复制到组装层，
违"单一裁决者"）；② 把裸名展开逻辑上移组装层（让轻验承担物化职责）；③ 为 `Comma` 行顺手补行
（会与"列表不用逗号"的 trig 口径冲突，且属**扩张**而非本役范围）。

**后果**：`@keywords` 族在 trig 侧**表源可判、层间各守其职**：词性/合法性 = 表；裸名解释 = 组装层
放行 + 物化层展开/报错；三处张力点各有成文定性，后续改动有据（改哪一处、动哪些钉、IR 计数怎么变）。

**余项（明确划界，不顺手扩张）**：**"更宽裸词语义"未开**——当前只放行 **listed 词到组装层的裸名**，
**不是所有裸词**（无声明裸词 N3 档仍表外拒、TriG/Turtle 档仍适配层降 `Unknown` 后拒）。
要一般化裸词语义须**另立案**（动 `validate_term` / 物化默认前缀 / W3C 负例面）。

---

## ADR-TRIG-019：literal 役——datatype 评估成文 + **对拍口径两分**（源词形保真 / 裸词合成）——✅ 2026-09-27

**背景**：用户令「同样抽取字面量的测试 完善测试 评估 datatype 的实现是否支持」。trig 套件判据 =
「零错 + 存活数」（`run_trig_suite`，目录枚举 + pin），**不比 .nq 字节** ⇒ 转义解码/裸词合成的
正确性从未被实测。本役从 `.rdf-tests/trig/rdf-trig/`（SHA256SUMS 锁版）字面量族抽取
28 行 eval（.trig 全文 → 物化宾语 vs .nq 期望对象逐字节）+ 18 行 syntax-only verdict ⇒
`literal_conformance_wbtest.mbt`（生成器 `/tmp/extract_literal_trig.py`）。

**决策（四条）**

1. **对拍口径两分（架构定案：emit 不做词形归一、也不丢合成语义）**：
   - **带引号字面量**：emit = arena view 零拷贝**源词形保真**（`LITERAL1` 源 `'x'` 原样出单引号；
     LONG 族 `"""x"y"""` 原样出含内嵌引号）——W3C `.nq` 期望是规范双引形（`"x"` / `"x\"y"`），
     两者不同的行**钉源词形**并注记规范形；相同的行（转义族 `literal_with_escaped_*` 等）**逐字节对拍 .nq**。
   - **裸词**（integer/decimal/double/boolean）：emit = **合成 typed literal**（`"1.0"^^xsd:decimal`），
     恰 = `.nq` 规范形 ⇒ **钉 .nq** 并注记源词形。
   - **被否**：改物化器归一引号风格（违零拷贝架构）；MoonBit 驱动里做值级 unescape 比较
     （重造引擎逻辑，循环论证）。
2. **base_fallback 口径镜像官方 harness**：manifest `BASE = http://www.w3.org/2013/TriGTests/ + 文件名`，
   相对 IRI（`trig-syntax-datatypes-01` 的 `<s>`/`<p>`）由 fallback 落地 ⇒ conformance 驱动传
   `base_fallback=Some(...)`，与 `run_trig_suite`（`base_fallback=Some("\{suite_base}\{file}")`）同口径；
   `mat_chain` 加可选参数 `base_fallback? : String? = None`（向后兼容，其余调用点零改动）。
   **门不弱化**：引擎的相对 IRI 无 base 报错路径原样保留。
3. **datatype 实现评估结论（六点，全支持）**：① 裸词合成：`is_numeric_span` 全词形裁决 +
   `expand_number` 可信构造，**lexical 保真**（`1E0`/`1e0` 大小写 e 不归一）；② 布尔：`is_boolean_word`
   小写精确 + `expand_boolean`；③ 显式 datatype（IRIREF/前缀名）：展开 + `gate_literal` 深验；
   未知型透传合法（`xsd:byte` 套件绿），**类型域校验（byte≤127 等）不做——归应用层**；
   ④ `xsd:string` 塌缩 simple literal；显式 `rdf:langString`/`rdf:dirLangString` 禁用（`is_banned_langstring_iri`），
   langtag 形由 `@lang` 合成；⑤ RDF 1.2 方向构造齐（BaseDirection + 契约门，rdf12 套件绿）；
   ⑥ 本役补上 .nq 字节对拍覆盖（原套件口径缺口）。
4. **抽取器工程事实（防复踩）**：语料字面量内容可含**裸 `\r` `\n`（LONG 跨行）`\v` `\f` 控制字节**、
   `#`（IRIREF 内合法，非注释）、行尾 `\r\n` ⇒ 抽取须：引号感知扫描（字面量内逐字保真+转义跳扫）、
   字面量内 `\n` 换多字节哨兵（避开 all_controls 的 `\x00`–`\x1f`）、`open(newline='')` 禁
   universal-newlines 翻译、花括号转行后逐行「主 谓 宾.」切分；**计数门**（trig 语句数 == .nq 行数）
   配 `sys.exit` 响亮失败，配对错误不可静默。

**后果**：gen_trig **109/109**（28 eval + 18 verdict 全绿；四套件 357+316+36+75 不变）；
datatype 支持面首次成文；.nq 字节对拍覆盖缺口闭合。改 datatype 语义时本电池即回归面
（引号风格/转义/合成三族各有钉）。**再生纪律**：生成器直写不格式化 ⇒ 再生后须同笔
`moon fmt`（首轮预检 ✗ 即此；`release-check` 面 2 的 `fmt --warn` 门咬住）。

---

## ADR-TRIG-020：**N3 方言档域界 = 族内子集面**（选面律；完整 N3 归 gen_n3v2）——✅ 2026-12-03（差分实证回灌）

**背景**：差分役 N3 边界案：三件真世界件（timbl-card / issue156 / example-lots_of_graphs）
经本包 `TrigDialect::N3` 全拒，初判疑引擎缺面。定谳：**两件选面错位，一件真缺口**。

**实证**（corpus_probe 双引擎档，2026-12-03）：

1. timbl-card.n3（`is…of` 逆谓语，:234 拒）：族内档拒；**gen_n3v2 面 87 quads 全绿**——
   `is_of` 面在 gen_n3v2（actions.mbt:1146 + 词法 is/of 键 + probe 交换键）。
2. formula-subject.n3 / example-lots_of_graphs.n3（公式项）：族内档拒于 `{`；gen_n3v2 物化过、
   **序列化器原则性拒**（N-Quads 无公式项形，TermKind 门报错非透传）——对照 rdflib 反而发明
   `{_:Formula}` 壳直进 N-Quads 线（见 `src/bench/rdflib_account.md`），moon 的拒是对向。
3. issue156.n3：**BOM（U+FEFF 文件头）双引擎同拒于 0 位**——真缺口，与选面无关；且套件语料
   无 BOM 正例（W3C nt-syntax-bom 族缺位）= 同源盲区。
4. 单引号/三引号立场：cwm N3Tests `neg-single-quote` 在本仓套件索引**蓄意翻案为 pos**
   （parser_index.tsv:176，与 neg-formula-predicate / neg-literal-predicate 同批）——gen_n3v2
   收 `'…'` / `'''…'''` 是馆方立场，非过收。

**裁定（三条）**：

1. `TrigDialect::N3` = **Turtle 词法域 ∪ 少量 N3 面**的族内方言档，**不是 N3 完整引擎**；
   is-of / 公式项 / 量化词（@forAll/@forSome）等深水区归 gen_n3v2（N3Tests 消费者，套件
   neg_ok=23 / pos_ok=205 钉）。**选面律：N3 文件走 gen_n3v2。**
2. 本域界此前**无文档**（const.md 零 N3 域界行）——本条补位，防再误选面。
3. 挂账两件（2026-12-04 拍2/拍3 双收）：① **CLI 选面缺口**——ttl 命令面 .n3 路由族内档
   （bitbang3/ttl main.mbt:100/:167），is-of 文件死于产品面；**已修**（拍2：.n3 / --from n3
   路由 gen_n3v2 专职引擎 + base_fallback=file:// 缺省基，timbl-card.n3 CODE 3→87 quads 双腿，
   ttl 0.1.1）；② **BOM 容忍缺**（三引擎同拒）+ 套件 BOM 正例缺位——**已修**（拍3：
   ADR-NQ-014 位置 0 律，Lexermoon::new 单咽喉一处修；.rdf-tests/house/bom/ 九罐补正例；
   rdflib issue156.n3 实证 CODE 0）。

**被否方案**：① 把 is-of/公式面搬进族内档——双引擎重复实现，违 gen_n3v2 存在意义；
② 族内档收窄拒掉 `'` 形以对齐 cwm 旧立场——套件索引已翻案 pos，回头路。

**回灌声明**：本条由 2026-12-03 差分实证回灌裁定；域界事实（两引擎分工）先于本条存在，
此前无成文。

## ADR-TRIG-021：reifier 物化侧无声丢收口——括号壳 `~` 解析拒（官方 WD 文法 [32]）——✅ 2026-12-04

**背景**（拍a 相邻账，勘定役）：`<<( s p o ~ r )>>` 括号壳+reifier 形穿 trig/n3v2
引擎解析层（CODE 0），物化侧四处 `let (c1,c2,c3,_) = scan_shell_parts(...)` 弃掉
扫描器第 4 返回值（主语臂/宾语臂/嵌套括号/嵌套裸壳引语臂，gen_trig 与 gen_n3v2
各四处）——reifier 无声丢，输出无 `~` 痕。

**定谳依据**（官方 W3C Working Draft https://www.w3.org/TR/rdf12-turtle/ 文法）：
- [28] `reifier ::= '~' (iri | BlankNode)?`
- [29] `reifiedTriple ::= '<<' rtSubject verb rtObject reifier? '>>'`（裸壳，reifier 合法）
- [32] `tripleTerm ::= '<<(' ttSubject verb ttObject ')>>'`——**无 reifier 位**
- [35] `annotation ::= (reifier | annotationBlock)*`（语句级）
即：`~` 只属裸壳 reifiedTriple（rt-05/06/07 官罐律：词项值取 R + `R rdf:reifies
<<( s p o )>>` 行，本仓已绿）与语句级注解（annotation-09/-12 官罐律，已绿）；
括号壳 tripleTerm 带任何 `~`（含空 `~`）= 非法域。rdflib 7.6.0 对 reifier 全域
无支持（裸壳基线也拒）；nq 引擎本拒此形（N-Quads 文法无 reifier 产生式）=对向。

**裁定**：**解析拒，非合法化**。合法化（补发 reifies 行）= 发明文法禁的语义；
拒形不丢单词（无声丢收口律）。落法：`scan_shell_parts` 增 `reifier_ok~ : Bool =
true` 参，`~` 臂遇 `reifier_ok=false` 抛 `shell: reifier not allowed in triple
term`；括号壳/引语语境八调用点传 false，裸壳断言流（`shell_reifier_flow`，官方
R+reifies 律）保缺省不动。

**位别实证**：宾位形穿解析层直抵物化门（真 silent-drop 向量，ttl turtle 档/
n3v2 复现 CODE 0→今 CODE 3）；主位形解析层先拒（Structure error）。测试层无关
主律：五形（宾位/主位/空~/嵌套括号/嵌套裸壳引语）两档全拒 emits 恒 0 + 宾位
精确门文 + 裸壳官律控制臂（rt-06 三行对拍）+ 无 `~` 括号壳照常控制臂。

**零涟漪**：W3C 全套件 + rdflib 语料 + 仓内测试零依赖此形（grep 三面实证）；
套件钉 115/115（gen_trig）+128/128（gen_n3v2）+ 全仓 567/567·native 582/582
全绿。消费面（ttl 命令/registry 0.4.0 冻结件）随 0.4.1 升钉收此面。
