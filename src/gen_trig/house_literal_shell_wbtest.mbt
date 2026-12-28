// ===== house 字面量壳负罐（拍 2026-12-28）=====
// 缺口面（探针坐实后补刀，同 gen_nquads / gen_n3v2 同名件）：
// W3C bad-string 族只覆盖"有尾换行的未闭合短串 / 长串"（引擎 EOF 判脏兜住），
// 不覆盖 ① 短串裸换行（STRING_LITERAL_QUOTE / STRING_LITERAL_SINGLE_QUOTE
// 字符域排除 #xA #xD，多行只能走三引号长串）② 文件恰止于句点的未闭合——
// 句点被词法吞进字面量、又被引擎尾标点剥离回合成 Dot ⇒ 语句"完整"发射，
// 此前只能由物化层揭出且 ValidationErr 无位置（to_span = (0,0)）。
// 判据：负罐 = 严格档**组装层**（validate_term → check_literal_shell）报错且带
// 文档绝对 span；宽松档（跳过轻验）由物化层 gate_literal 同件揭出、**同一 span**。
// 正例对照钉不误伤（长串裸换行 / 转义换行 / langtag / typed literal）。
// 罐体全内联：裸换行 / 无尾换行形走语料文件会撞 git EOL 归一，故不入 .rdf-tests。

///|
/// 全链读数串：`<层>[<消息>@(<off>,<len>); …] emits=<n>`；返回 (严格档, 宽松档)。
/// 严格档 = 组装层轻验（TrigSliceParser::new 缺省）；宽松档 = 跳过轻验、只靠
/// 物化层深验门（套件 runner 口径）——两档同错同 span 是本罐族的判据
fn literal_shell_readout(
  src : String,
  dialect~ : TrigDialect = Turtle,
) -> (String, String) {
  let data = @utf8.encode(src).to_array()
  let sec = data[:]
  let readouts : Array[String] = []
  for lenient in [false, true] {
    let engine = TrigEngine::from_bytes(data, dialect~)
    let slice = TrigSliceParser::new(engine, sec, lenient~)
    let (spans, perrs) = slice.parse_all()
    let mat = TrigMaterializer::new(
      sec,
      slice.engine.ctx.prefixes,
      bases=slice.engine.ctx.bases,
      base_fallback=Some("https://example.org/house/literal-shell.ttl"),
    )
    let (emits, merrs) = mat.materialize_all(spans)
    let buf = StringBuilder()
    for layer in [("parse", perrs), ("mat", merrs)] {
      let (name, errs) = layer
      for e in errs {
        let (off, len) = e.to_span()
        buf.write_string("\{name}[\{e.message()}@(\{off},\{len})]; ")
      }
    }
    buf.write_string("emits=\{emits.length()}")
    readouts.push(buf.to_string())
  }
  (readouts[0], readouts[1])
}

///|
/// 短串裸换行负罐：LF / CR / CRLF / 单引号 / 集合元素位 / 三元组词项壳内——
/// 违例字节本身定位（CRLF 钉首个违例字节 CR）
test "house 字面量壳: 短串裸换行拒收（严格档组装层 / 宽松档物化层同 span）" {
  let pre = "@prefix : <http://e/> .\n"
  let want = "Raw line break in short string literal@(32,1)"
  for
    pair in [
      ("LF", pre + ":s :p \"a\nb\" .\n"),
      ("CR", pre + ":s :p \"a\rb\" .\n"),
      ("CRLF", pre + ":s :p \"a\r\nb\" .\n"),
      ("单引号", pre + ":s :p 'y\nz' .\n"),
    ] {
    let (name, src) = pair
    let (strict, lenient) = literal_shell_readout(src)
    assert_eq(strict, "parse[\{want}]; emits=0", msg=name)
    assert_eq(lenient, "mat[\{want}]; emits=0", msg=name)
  }
  // 集合元素位：同语句的合法元素照常发射，违例元素被剔
  let (strict, lenient) = literal_shell_readout(
    pre + ":s :p \"a\nb\" , \"ok\" .\n",
  )
  assert_eq(strict, "parse[\{want}]; emits=1")
  assert_eq(lenient, "mat[\{want}]; emits=1")
  // 三元组词项壳内（RDF 1.2）：组装层递归 / 物化层壳成分臂同揭
  let (strict, lenient) = literal_shell_readout(
    pre + ":s :p << :s :q \"a\nb\" >> .\n",
  )
  assert_eq(
    strict, "parse[Raw line break in short string literal@(41,1)]; emits=0",
  )
  assert_eq(
    lenient, "mat[Raw line break in short string literal@(41,1)]; emits=0",
  )
}

///|
/// `\` 紧贴裸换行 = 短串在此断行（`\`+LF 非 ECHAR）——壳校验先揭，定位到反斜杠
test "house 字面量壳: 反斜杠贴裸换行拒收" {
  let (strict, lenient) = literal_shell_readout(
    "@prefix : <http://e/> .\n:s :p \"a\\\nb\" .\n",
  )
  assert_eq(
    strict, "parse[Raw line break in short string literal@(32,1)]; emits=0",
  )
  assert_eq(
    lenient, "mat[Raw line break in short string literal@(32,1)]; emits=0",
  )
}

///|
/// 文件恰止于句点的未闭合短串 / 长串 / 第二句：组装层揭、定位到开引号
test "house 字面量壳: EOF 未闭合（无尾换行，句点被吞又剥回）定位到开引号" {
  let pre = "@prefix : <http://e/> .\n"
  for
    pair in [
      (
        "双引号短串",
        pre + ":s :p \"abc .",
        "Unterminated string literal@(30,5)",
      ),
      (
        "单引号短串",
        pre + ":s :p 'abc .",
        "Unterminated string literal@(30,5)",
      ),
      (
        "三引号长串",
        pre + ":s :p \"\"\"abc .",
        "Unterminated long string literal@(30,6)",
      ),
    ] {
    let (name, src, want) = pair
    let (strict, lenient) = literal_shell_readout(src)
    assert_eq(strict, "parse[\{want}]; emits=0", msg=name)
    assert_eq(lenient, "mat[\{want}]; emits=0", msg=name)
  }
  // 对照：长串无句点——词法长串扫到 l-2 止，残 `bc` 出 PrefName ⇒ 引擎无转移
  // 恢复，两档同落引擎层"结构错"（既有口径，非壳校验落点）
  let (strict, lenient) = literal_shell_readout(pre + ":s :p \"\"\"abc")
  for got in [strict, lenient] {
    assert_eq(got, "parse[Structure error@(34,2)]; emits=0")
  }
  // 第二句未闭合：首句照常发射，次句被剔
  let (strict, lenient) = literal_shell_readout(
    pre + ":s :p \"abc\" .\n:t :q \"def .",
  )
  assert_eq(strict, "parse[Unterminated string literal@(44,5)]; emits=1")
  assert_eq(lenient, "mat[Unterminated string literal@(44,5)]; emits=1")
}

///|
/// 数据类型 IRIREF 未闭合（`^^<` 吞到数据尾、句点被剥回）：壳校验第三项
test "house 字面量壳: 数据类型 IRI 未闭合拒收" {
  let (strict, lenient) = literal_shell_readout(
    "@prefix : <http://e/> .\n:s :p \"abc\"^^<http://e/x .",
  )
  // span 含被吞的尾空格（句点已由引擎尾标点剥离）
  assert_eq(strict, "parse[Unterminated datatype IRI@(37,12)]; emits=0")
  assert_eq(lenient, "mat[Unterminated datatype IRI@(37,12)]; emits=0")
}

///|
/// 对照钉：有尾换行的未闭合（W3C bad-string-01/05 形）由引擎 EOF 判脏兜住——
/// 既有口径不动；列表内同形的 EOF span 非负（旧式负长度 `(30,-30)` 已修）
test "house 字面量壳: 有尾换行未闭合走引擎 EOF 判脏（既有口径）+ 列表 span 非负" {
  let pre = "@prefix : <http://e/> .\n"
  let (strict, lenient) = literal_shell_readout(pre + ":s :p \"abc .\n")
  for got in [strict, lenient] {
    assert_eq(got, "parse[Incomplete triple at end of input@(24,13)]; emits=0")
  }
  let (strict, lenient) = literal_shell_readout(pre + ":s :p (\"a\" \"b .")
  assert_eq(
    strict, "parse[Unterminated string literal@(35,3)]; parse[Incomplete triple at end of input@(30,2)]; emits=2",
  )
  assert_eq(
    lenient, "parse[Incomplete triple at end of input@(30,2)]; mat[Unterminated string literal@(35,3)]; emits=2",
  )
}

///|
/// 正例对照：长串裸换行 / 转义换行 / 空串 / langtag / typed literal 零错发射
test "house 字面量壳: 正例对照不误伤" {
  let pre = "@prefix : <http://e/> .\n"
  for
    pair in [
      ("三引号长串裸换行", pre + ":s :p \"\"\"a\nb\"\"\" .\n"),
      ("转义换行", pre + ":s :p \"a\\nb\" .\n"),
      ("转义回车", pre + ":s :p \"a\\rb\" .\n"),
      ("空短串", pre + ":s :p \"\" .\n"),
      ("空长串", pre + ":s :p \"\"\"\"\"\" .\n"),
      ("langtag", pre + ":s :p \"abc\"@en .\n"),
      ("typed literal", pre + ":s :p \"abc\"^^<http://e/x> .\n"),
      ("长串内单引号", pre + ":s :p \"\"\"a\"b\"\"\" .\n"),
    ] {
    let (name, src) = pair
    let (strict, lenient) = literal_shell_readout(src)
    assert_eq(strict, "emits=1", msg=name)
    assert_eq(lenient, "emits=1", msg=name)
  }
  // 三元组词项壳内合法字面量（转义换行）：主行 + reifies 行两条（U3a 官方律）
  let (strict, lenient) = literal_shell_readout(
    pre + ":s :p << :s :q \"a\\nb\" >> .\n",
  )
  assert_eq(strict, "emits=2")
  assert_eq(lenient, "emits=2")
}
