# gen_nquads 决策录（adr）

版本：v1.0.0（2026-09-13 由 `todo.adr.md` 更名并收敛为**决策录**；对齐 gen_trig 五卷口径）

**卷面分工**：本卷只讲**为什么这么决定**；红线在 `const.md`、结构事实与已验证口径在 `spec.md`、
路线与账本在 `todo.md`、整改上下文在 `ctx.md`。
**本包定位 = B 冻结样本**（用户定 2026-09-13）——决策录此后只增不改，演进类决策不再产生。

**编号**：`ADR-NQ-nnn`（方言前缀制，与 `ADR-TRIG-nnn` 同规）。

**历史卷内容去向（更名时整理，防静默丢失）**：
§1 宪法 → `const.md`（已在，含勘误回灌）；§2 规格 / §3 伪代码 → `spec.md` §4（**已搬**，2026-09-13）；
§4 变更收集 → 本卷 `ADR-NQ-001…007`；§5 未完成事项 → `todo.md` §2/§3 与 `ctx.md` §4。

---

## ADR-NQ-001：FSM 生成链路打通（第一样板）——✅ 2026-09-03

**决策**：`fsm` 生成器（`ir.toml` + `codegen*`）以 `test_nquads.toml` 为输入产出 `nquads.mbt`
（DO NOT EDIT）；三条线（决策在表 / 机械在模板 / 领域知识在契约成员）、`ResetScope` 四档、
Effect 三件套（`Continue`/`EmitQuad`/`Done`）、`LoopPolicy` 四钩子由此定案，并**推广至 gen_trig**
（第二样板）。

**后果**：trig 的全部方言差异此后都落在"数据 + 适配层"，生成器本身零方言知识。

## ADR-NQ-002：单泛型轴（Hooks 单载体双 trait）——✅ 2026-09-03

**决策**：`Hooks` 同时实现 `NQuadsActions` + `NQuadsEffectHandler`，引擎只持一个实例；
泛型只落在词法器 `L`（`LexerSource`）上；C 侧 `engine_c.mbt` 薄适配复用同一 loop 与 `token_to_event`。

**被否**：第二泛型轴（actions 也泛型化）——调用面复杂度翻倍且无当前需求。

**后果**：`step[A : NQuadsActions]` 保持泛型，使 **quicktest 包**能以自有实现跨包接入
（后来成为 `pub(open)` 的载荷面，见 `rdf/adr.md` ADR-9）。

## ADR-NQ-003：双词法器同字母表；C 版为标准对齐源——✅ 2026-09-03

**决策**：`Lexermoon`（Moon）与 `Lexerc`（C FFI）同 Token 型、同宽、同 span 口径（全词含定界符）；
`token_to_event` 映射共用、零补偿透传；**词法语义以 C 版为标准对齐源**；EOF 协议统一
（结尾 `Some(EOF(pos))`，`None` 仅异常分支）。

**验收**：`lexerc_parity_wbtest` 逐 token pin（72 段 mismatch 0）。

## ADR-NQ-004：套件 pin 策略（合并语料 + 段标记切段）——✅ 2026-09-03

**决策**：rdf-n-quads 用 `all_combined.nq` 单文件 + `# >>> 段标记`切段，**运行时零目录遍历**；
ntriples 走"循环读文件 + 整合文件对比"双口径；`read_context` 提供错误上下文诊断。

**理由**：单文件切段对 W3C 合并语料天然稳定，且避免目录遍历在不同 FS 上的行为差异。

## ADR-NQ-005：bench 双件（分层开销 + 三阶段）——✅ 2026-09-03

**决策**：`fsm_bench_wbtest`（Token→Event / step 重放 / 完整引擎三段）+ `nquads_bench_wbtest`
（三阶段 + C Lexerc/引擎/SliceParser 对比六段计时）并存；前者供跨方言对照，后者供词法器对比。

## ADR-NQ-006：`const.md` 勘误回灌——✅ 2026-09-03

**决策**（按实际代码修正宪法表述）：① "Complete/done 死码一并移除"的准确说法 = **表中无转移产出
`Done`，但变体保留**（三件套之一），loop 保留 `Done → return None` 分支；② "loop 按 SkipError 口径记录"
= 手写版遗留称呼，现为 `LoopPolicy::recover`；③ 分层清单补全 `actions.mbt` 与 materialize/serialize
两层；④ "`EmitQuad` 携带 `ResetScope`"的含糊表述改为 **`EmitQuad(ResetScope)` 变体携参**。

## ADR-NQ-007：词法事件槽位**不拆**（与 n3 的分叉口径）——✅ 2026-09-05

**背景**：三 term 事件（`NQuadsBlankNode` / `NQuadsLiteral` / `NQuadsPrefName`）是否拆 `(span, span)`。

**决策**：**不拆**——词法无脑扫出的词项内部分界（如引号体 / `@lang` / `^^dt`）由
`validate_literal` 单点裁决并即弃，**不进事件与槽位形状**。

**理由**：① nquads 物化层字节保真直写，无"需要精确 lang/dt span"的需求；② 拆事件会穿透
`span_of_event → normalize → 表 payload → QuadSpan → QuadEmit` 五道签名，违"结构判断不提前回词法/归位层"。
**对照**（为何 n3 拆了）：n3 物化要发 `langString`，`N3Literal(span, lang)` 双载荷是其物化口径逼出来的。

**演进位**：将来若需两段内容，把门卫升级为 splitter（`validate_literal -> Result[LiteralSplit, …]`），
词法事件形状与三层边界不动。

**关联**：细则与证据见 `spec.md` §1–§3；2.0 数据面与门见 `rdf/adr.md`（ADR-1…ADR-9）。

## ADR-NQ-008：目录瘦身（遗留计划件 / 空件 / v1 输入件）——✅ 2026-09-13

**决策**（定位 B 冻结样本下的"只清障、不改语义"）：
1. `plan-retire-owned-terms.md`（94 行，owned term 退役方案，**早已执行完**）——**删除**，git 历史留档；
2. `quicktest/todo.md`（0 行空件）——**删除**；
3. `test_nquads.toml`（326 行 v1 遗留输入件；生产链早已走 `domain2/nquads_*`）——**归档**到
   `bak/gen_nquads/`（与 trig 的 `bak/gen_trig/` 同规；`src/md/*` 两处引用已在 R-N1 标为"旧输入件"）。

**依据/验收**：`gen_nquads` **124/124**、模块 330/330、`moon check` 干净；包目录只留实现 + 测试 + 五卷 + `spec/const/adr/todo/ctx`。

## ADR-NQ-009：性能口径定版——正式数字 = native + `--release` + `Lexermoon`——✅ 2026-09-14

**背景**：词法性能役 P1 实测出两条与既有假设相反的事实：

1. 既有对外数字**全部取自 debug 档**；同一份代码 release 快 **4.6×**（10k 总计 34.07 → 7.41 ms）；
2. release 下**纯 MoonBit `Lexermoon` 反超 C FFI `Lexerc` ~2×**（10k：1505 µs / 33.2M tok/s vs
   3039 µs / 16.5M tok/s）——每 token 一次跨界调用（外加 12 字节清零 + 3×`read_int32` 回读）
   比 C 侧扫描省下的时间更贵。

**决策**：

1. 性能结论一律以 **`--target native --release`** 为正式口径；debug 数字只作代码形状回归；
2. 基准默认词法器 = `Lexermoon`（各目标都有）；`Lexerc` 降为**对照**（native-only，parity 门与
   `lexer_bench_wbtest.mbt` 保留），不再是 `src/bench` 的计时路径；
3. `src/bench/nquads-benchmark` 的"词法探针按目标二选一"退役——它是为"FFI 更快"假设搭的桥，
   假设已证伪（ADR-NQ-003 的"C 版为标准对齐源"仍成立：那是**语义**对齐，不是性能排序）。

**后果**：nquads 与 Rust Oxigraph 的关系由"慢 1.6×"改为"**快 ~2.7×**"（同口径 release：10k
7.41 ms vs 21 ms，且我们多做轻验 + 深验四门 + 物化、不建图）。

**关联**：数字与复现命令见 `todo.md` §5、`ctx.md` §7；对外口径见 `src/bench/README.md`；
测量仪 `lexer_bench_wbtest.mbt`。

## ADR-NQ-010：P1 三项词法微改造判定——实测负收益，全部回退——✅ 2026-09-14

**背景**：P1 立项时按"扫描层可优化"假设列了三项改造，逐项在 release 下做三轮交错 A/B。

| 改造 | 假设 | 实测（release，10k 纯词法，三轮交错中位） | 判定 |
|---|---|---|---|
| `pos` 局部化（每字节不碰字段） | 字段访存是热循环瓶颈 | 1505 → 1694 µs（**−15%**） | 回退 |
| `<` 分派提前 + `v[pos+1]` 一次读 | N-Quads 里 `<` 占多数，可省判别 | 1505 → 1620 µs（**−7.6%**，三轮一致） | 回退 |
| 终止字节查表（256 项） | 5 次比较换 1 次查表 | 扫描段 552 → 530 µs（−4%，噪声级） | 不采纳 |

**决策**：`lexer_mbt.mbt` **零改动**入库；三项负结果留档，防后续重复尝试。

**理由**：release 后端已把字段访问与边界检查处理好；现有扫描 ≈ 0.55 ns/byte（约 1.5 cycle/byte）
已近上限，改形状只会破坏代码布局。

**下一步杠杆**（另立役，跨方言）：词法成本 **63% 是"造 Token"**；微基准显示每 token 表示税
≈ **8.1 ns**（tuple `(Int,Int)` 4.8 + enum 变体 3.2；`Option` 0.1 = 免费），占 Lexermoon 单 token
成本 ~27%。释放它要把 `pub type Span` 与 `Token` 载荷从 tuple 换成紧凑表示（packed Int 或双 Int
字段）——**跨 `gen_nquads / gen_trig / gen_n3v2` 的原子改动**（含 parity 门），不在定位 B 内单做。

## ADR-NQ-011：**词法四决策回灌**（加宽口径 / 单 `^` 门 / 右括族停扫 / 数值与布尔判定件）——✅ 2026-09-24（回灌）

**背景**：`lexer_mbt.mbt`（`Lexermoon`）的注释里长期挂着四类**词法决策**，但它们的出处只在
**活账**（`todo.md` 等，不入库）；入库卷（本文件 / `spec.md` / `const.md`）**查不到**
（2026-09-24 实测：`trim_trailing_punct` · `is_numeric_span` · `is_boolean_word` 在入库卷命中 **0**）。
⇒ 注释一旦"压行"就会**删证据链**。本 ADR 先把决策**回灌入库**，作为注释分层（层 2 压一行）的前置。

**决策（四条，回灌自 `lexer_mbt.mbt` 注释原文与可核事实；不发明历史）**

1. **词法加宽口径**（`spec.md` 的"加宽"落点同源）：token **全词含定界符**；未闭合 IRI/字面量**宽容出词**；
   `PrefName` 无脑扫（`:` / 内部 `.` / `\X` 转义对 / `%HH` / 多字节并入，**尾部裸 `.` 回退**）；
   **语法对错归验证层**。对齐源 = **C 版 `lexerc_ffi.c`**（承 **ADR-NQ-003**）。
2. **单 `^` 门**：字面量后缀只认 **`^^`**（datatype）与 **`@lang`**；**单个 `^` 不是后缀**，立即收束成独立 token，
   由引擎路径机 desugar（路径族口径见 `const.md`）。根因（注释原文）：旧门把 `"lit"^:prop` 的 `^` 误当 `^^`，
   连 `:prop` 胶进词尾 ⇒ **引擎收不到 Caret 事件**（N3Tests `path2` / `caret_pos` 双残差根因）。
3. **右括族停扫**：后缀合法域 = IRIREF / PrefName / langtag ⇒ 遇 **`)` `]` `}` 停止扫描**；
   而 **`.` `,` `;` 仍并入词尾**，由**引擎侧尾标点补偿 + 合成 Dot**承接（同族实现见 `src/gen_n3v2/engine.mbt`
   的 `trim_trailing_punct`）。根因（注释原文）：旧扫描把 `"a"^^xsd:int)` 的闭括号吞进词项 ⇒ 集合元素位失配。
4. **数值 / 布尔判定件共享**：`@nquads.is_numeric_span`（数值族，含 `±` 符号与前导点；**整词形**裁决）与
   `is_boolean_word`（小写精确 `true`/`false`）是**独此一份的识别件**，词法层与验证层**同源复用**
   （数值/布尔在词法层降 `Unknown`，**物化层**展开 typed literal / `xsd:boolean`）。

**被否方案**：① 只把四类决策"翻译成大白话"继续留在注释里（**复制而非分层**：同一事实两处，必然漂移）；
② 直接压注释、不回灌（= 删证据链，活账不入库 ⇒ 外部读者永久丢失"为什么"）。

**后果**：`lexer_mbt.mbt` 的层 2（施工账）可安全压成**一行 + 指向本 ADR**；层 1（领域语义）保留并补强；
层 3 只留**稳定符号**（ADR 号，不留役号/行号）；层 4（役号沿革）删除。

**回灌声明**：本条目由代码注释 + 可核事实**回灌**（2026-09-24 发版准备役 · 注释分层 B 案前置），
**不是**当时的原始裁定记录；若日后找到原始账页，以账页为准并同笔修订本条目。

---

## ADR-NQ-012：**解码责任两面裁定**（表面直通 Serializer / 值语义 canonical_document）——✅ 2026-12-03（差分实证回灌）

**背景**：语料先行差分役（moonttl 主干 vs rdflib 7.6.0，~90 真世界+W3C 语料）咬出：
同一输入字面量 `"\U00000041"`，moon 侧 `Serializer`（Quad 线）回写转义**原样**，
rdflib 侧（nquads 序列器）出 `"A"`。初判疑为**解析漏解码**；本条裁定解码责任归属（头号刀）。

**实证**（corpus_probe 双档，N-Quads 探针罐，2026-12-03 跑数）：

1. 表面面（`Serializer::serialize_all`）：`"\U00000041"` → `"\U00000041"`，`"\u0042"` → `"\u0042"`（span 原样拷贝）。
2. 值面（`canonical_document`）：同罐 → `"A"` / `"B"`；且与裸字符对照罐**收敛同线**
   （转义形与裸形两种拼写 → 同一规范行，c14n 定义性行为）。
3. 值面重编律全验：ECHAR 集 `\t` 保两字符形；必转义集 `\u0007` 重编 `\u0007`；
   非 ASCII 可印 `\u4e2d\u6587` 解出原生 UTF-8「中文」。解码体 = `canonical_serialize.mbt:206`（`canonical_body`）
   全量解码 ECHAR + `\u`4hex + `\U`8hex（`hex_span`）再按律重编；IRI 面 `canonical_iri_text`（:80）同律。

**裁定（三条）**：

1. **解码责任在规范形面，且已履责**。RDF 1.1 N-Triples/N-Quads 文法里 ECHAR/UCHAR 是**词法产生式**，
   字面量/IRI 的**值 = 解码后字符串**（定义性）；转义形与裸形是同一值的两拼写。值语义消费走
   `canonical_document` 即得解码值——引擎**没有**漏解码，span 层本就不承担解码。
2. **表面直通是设计而非缺陷**。`serialize.mbt` 头部明言「序列化是字节保真回写……
   round-trip 不变量：serialize ∘ parse = 恒等」；转义原样回写在 N-Quads 线形**文法合法**（重读回解同值），
   数据无损。
3. 两面合同此前只存在于两文件头部注释的**对偶**（canonical_serialize.mbt 头两行明言相对关系），
   决策录无条目——本条回灌补位（防注释压行删证据链，动机同 ADR-NQ-011）。

**对拍方法论沉淀**：差分比对若比**表面形**，转义拼写差全落伪差桶；值语义对拍 moon 侧必须走
`canonical_document`（或先过归一化器）。W3C 套件全绿不咬此案的原因：期望件同含转义文本、
比对走同构表面——**自洽盲区**（均匀语料无判别力，js13 同型教训的又一实例）。

**被否方案**：① 判 `Serializer` 漏解码、改其输出前解码——破坏 round-trip 恒等不变量（保真面的存在意义），
   且 N-Quads 线形转义合法本无需解；② 两面合一（只留 canonical）——丢逐字保真能力（原文回写场景无面可用）。

**后果**：**选面律**——值比较/c14n/跨拼写等价判定 → `canonical_document`；原文回写/round-trip → `Serializer`。
差分审计中逃逸拼写差族改判**伪差（非缺陷）**；真缺陷族（序列化器线形越狱：Turtle-only 形 `'''` / `'` / 跨行
长串直进 N-Quads 线，文法不合法）**另案挂账**，不在本条范围。

**回灌声明**：两面设计先于本条存在（两文件头部注释为可核事实源）；本条由代码事实 +
2026-12-03 差分实证回灌裁定，非原始设计时点记录。

---

## ADR-NQ-013：**序列化器线形越狱定性**（Turtle-only 词法形直进 N-Quads 线）——✅ 2026-12-03（差分实证回灌）

**背景**：ADR-NQ-012 裁定逃逸直通合法时留账的真缺陷族定谳。差分役咬出：Turtle/TriG/N3
输入物化的 literal span 携 Turtle 词法形，`Serializer`（Quad 线）原样直通后产出**文法非法的
N-Quads 线**。

**实证**（corpus_probe，2026-12-03，四罐四形）：

1. `LITERAL_LONG2.ttl` → 出 `"""x"""`：N-Quads 字面量只许 `"` 单壳（STRING_LITERAL_QUOTE）。
2. `LITERAL_LONG1_with_1_squote.ttl` → 出 `'''x'y'''`：`'` 壳同罪。
3. `variants/xml_literal.ttl` → `"""` 壳内含**裸换行**：一条逻辑"线"物理上断成三行，行结构毁灭。
4. `LITERAL1_ascii_boundaries.trig` → `'` 壳内含**裸 C0 控符**（NUL/VT/SO/DEL 等）：N-Quads
   要求控符必须转义形（ECHAR/UCHAR），裸字节违法。

**裁定（三条）**：

1. **缺陷确认**。与 ADR-NQ-012 相对的界线：逃逸直通合法（转义重读回解同值）；**壳与裸字节
   直通不合法**（N-Quads 文法无此产生式，重读必拒）。
2. **前提律**：表面直通的文法安全前提 = **span 词法域 ⊆ N-Quads 词法域**。gen_nquads 自家
   管线（N-Quads 解析→物化→序列化）天然满足；跨方言管线（gen_trig / gen_n3v2 物化 → 本包
   序列化）的 span 落在 Turtle 词法域，前提破坏 → 越狱。**责任面 = 跨包合同缺口**（组合面
   无门可拦），非任何单包独错。
3. 消费面暴露：ttl 命令面（thy1016/ttl 0.3.0 已发）canonical 子命令即本面——含长串/单引号
   字面量的 Turtle 输入会产出非法 N-Quads。

**修向（2026-12-04 已落①，余案销）**：① Serializer 增**合法化通道**——**已实施**
（serialize.mbt：`literal_needs_legalize` 触发探测 + `legalize_literal` 最小重编码 +
`append_literal` 发射位；触发律=壳首字节非 `"` / LONG2 三连 / 含 Turtle-only `\'` 对 / 含裸
LF/CR；重编码律=壳统一 `"`、raw `"`→`\"`、裸 LF/CR→转义、`\'`→`'`，其余字节与转义对原样、
后缀原样；合法 N-Quads span 零重编，字节保真不变）；② 物化器出口归一（否决——跨包改面大）；
③ 纯文档约束（否决——治标）。测试电池=serialize_legalize_wbtest.mbt（14 案表 + 往返幂等），
gen_nquads 185/185、gen_trig 111/111、gen_n3v2 125/125 全绿；越狱族五罐（xml_literal 及
variant-control/LONG2×2/LONG1）差分对 rdflib **全 MATCH**（xml_literal 逐字节收敛）。
域外收口（拍a，2026-12-04）：rdf12 三元组词项 `<<( )>>` 内嵌字面量同律合法化——主/宾双臂改走 `append_triple_term`：拆分后逐内嵌词项过 `literal_needs_legalize`（触发律单一事实源；嵌套壳递归；残尾报错不丢料），全合法整段原样直通（原始空白保留，保真不变），任一越域拆解重编码 `<<( ` 归一形。实测双活向量（勘定役咬出，较原账「罕见复合位」更宽）：`"` 壳内 `\'` 转义对、`'` 单壳字面量——三引号壳族仍死于引擎侧壳拆分闸（gen_nquads/materialize.mbt:1063/parser_slice.mbt:151）不达。同笔 `tt_scan_term` 补 `'` 单壳臂（canonical 面同位可用性缺口一并收口）。相邻不并案：括号壳 `~` reifier 物化侧无声丢（gen_nquads/materialize.mbt:498 既有设计位，nq 引擎本拒此形，控制形重读干净）——已决：ADR-TRIG-021（2026-12-04，官方 WD [32] tripleTerm 无 reifier 位，括号壳 `~` 解析拒收口）。

**后果**：差分审计 SET_DIFF 中 `'''`/`"""`/`'` 壳族改判**真缺陷**→**已修**；raw C0 控符经
W3C 正例（literal_ascii_boundaries.nt 裸 NUL/VT/SO/DEL 在册）勘定为**文法合法**（N-Quads
文法字符类仅拒 `"`、`\`、LF、CR 裸形），直通不触发合法化——rdflib 弱点账 §一.1 同笔勘误。

**回灌声明**：本条由 2026-12-03 差分实证回灌裁定；缺陷先于本条存在（表面直通设计自始），
非新引入回归。

## ADR-NQ-014：**文档头 BOM 容忍**（位置 0 律，三引擎同咽喉）——✅ 2026-12-04（拍3）

**背景**：ADR-TRIG-020 差分实证咬出 issue156.n3（rdflib 自家回归语料的 BOM 头罐，GitHub
issue #156 修役正例）三引擎同拒于 0 位——`Structure error at line :0 at position (0, 3)`，
`(0,3)` 即 BOM 三字节本体被词法器当结构字节咬。

**规范真源**（三面均取到原文）：N-Triples 1.1 REC §7（`ntriplesDoc ::= triple? (EOL triple)*
EOL?`，白空间仅 tab/space）、N3 spec（Turtle 文法起点改造）、Turtle 族——**文法均无 BOM
产生式 = 沉默**。⇒ BOM 容忍**非合规义务**，属**宽 intake 面**；裁决基础 = 生态事实（rdflib
收 BOM 头罐进自家回归语料 = oracle 接受；Windows 编辑器普遍前置）+ W3C 官方套件零 BOM 罐
（`find .rdf-tests -iname "*bom*"` 空 = 同源盲区，自家罐补位）。

**裁定与修点（三条）**：

1. **位置 0 律**：`Lexermoon::new`（lexer_mbt.mbt）首三字节恰 `EF BB BF` → `pos` 起于 3；
   仅文档头。中部 U+FEFF 照旧走原字节路径（注意 U+FEFF ∈ PN_CHARS_BASE 区间 FDF0-FFFD，
   在 IRI/名字内部本就文法合法——负罐须放词法边界位才有效）。view 不切：**span 绝对坐标系
   不变**，物化器切原数组，首 token span 起于 3 内容正确；非 BOM 输入零变化（字节保真）。
2. **单一咽喉**：三引擎全汇 `@nquads.Lexermoon`（NQuadsEngine::from_bytes 直用；
   TrigLexerAdapter/N3LexerAdapter 均 `inner: Lexermoon::new(view)` 包装）——一处修三引擎
   全通，最少分派。
3. **套件正例补位**：`.rdf-tests/house/bom/` 九罐（5 正 ttl/trig/n3/nq/nt + 1 空档 BOM-only
   + 3 负[位置 0 律：中部 BOM 于非 WS 位照旧拒]），随仓不进发布包；W3C 镜像与
   parser_index.tsv 冻结名单零触碰。三包各挂 house_bom_wbtest（全链零错 + 线形逐字节钉 +
   负罐）。

**实证**：gen_nquads 187/187、gen_trig 114/114、gen_n3v2 127/127 全绿；rdflib 回归罐
issue156.n3 经 corpus_probe n3v2 档 **CODE 0**（QUADS 1，BOM 后 prefix 展开正确）。

**被否方案**：各引擎 from_bytes 层各自剥 BOM——三处重复且适配层包装形不同，违最少分派；
文档级文档化不修（治标）。
