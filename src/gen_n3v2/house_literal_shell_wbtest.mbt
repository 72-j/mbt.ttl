// ===== house 字面量壳负罐（拍 2026-12-28）=====
// 同 gen_trig/house_literal_shell_wbtest.mbt 头注（缺口面 / 判据 / 内联罐体理由）。
// n3v2 侧落点：组装层 validate_term（严格档）与物化层 N3Materializer::gate_literal
// （宽松档）共用 @nquads.check_literal_shell；N3 主语位字面量合法（役10）同受壳校验。
// 罐体全内联：裸换行 / 无尾换行形走语料文件会撞 git EOL 归一，故不入 .rdf-tests。

///|
/// 全链读数串：`<层>[<消息>@(<off>,<len>); …] emits=<n>`；返回 (严格档, 宽松档)。
/// 严格档 = 组装层轻验（N3SliceParser::new 缺省）；宽松档 = 跳过轻验、只靠
/// 物化层深验门——两档同错同 span 是本罐族的判据
fn literal_shell_readout(src : String) -> (String, String) {
  let data = @utf8.encode(src).to_array()
  let sec = data[:]
  let readouts : Array[String] = []
  for lenient in [false, true] {
    let engine = N3Engine::from_bytes(data)
    let slice = N3SliceParser::new(engine, sec, lenient~)
    let (spans, perrs) = slice.parse_all()
    let mat = N3Materializer::new(
      sec,
      slice.engine.ctx.prefixes,
      bases=slice.engine.ctx.bases,
      base_fallback=Some("https://example.org/house/literal-shell.n3"),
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
/// 短串裸换行负罐：宾位 / 单引号 / 主语位（N3 特有：主语位字面量合法）
test "house 字面量壳: 短串裸换行拒收（严格档组装层 / 宽松档物化层同 span）" {
  let pre = "@prefix : <http://e/> .\n"
  let want = "Raw line break in short string literal@(32,1)"
  for
    pair in [
      ("宾位 LF", pre + ":s :p \"a\nb\" .\n", "parse[\{want}]; emits=0"),
      ("宾位 CR", pre + ":s :p \"a\rb\" .\n", "parse[\{want}]; emits=0"),
      ("宾位 CRLF", pre + ":s :p \"a\r\nb\" .\n", "parse[\{want}]; emits=0"),
      ("单引号", pre + ":s :p 'y\nz' .\n", "parse[\{want}]; emits=0"),
    ] {
    let (name, src, strict_want) = pair
    let (strict, lenient) = literal_shell_readout(src)
    assert_eq(strict, strict_want, msg=name)
    assert_eq(lenient, "mat[\{want}]; emits=0", msg=name)
  }
  // 主语位字面量裸换行（字面量即句首：违例字节在 26）
  let (strict, lenient) = literal_shell_readout(pre + "\"a\nb\" :p :o .\n")
  assert_eq(
    strict, "parse[Raw line break in short string literal@(26,1)]; emits=0",
  )
  assert_eq(
    lenient, "mat[Raw line break in short string literal@(26,1)]; emits=0",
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
/// 对照钉：有尾换行的未闭合由引擎 EOF 判脏兜住——既有口径不动
test "house 字面量壳: 有尾换行未闭合走引擎 EOF 判脏（既有口径）" {
  let pre = "@prefix : <http://e/> .\n"
  let (strict, lenient) = literal_shell_readout(pre + ":s :p \"abc .\n")
  for got in [strict, lenient] {
    assert_eq(got, "parse[Incomplete triple at end of input@(24,13)]; emits=0")
  }
}

///|
/// 正例对照：长串裸换行 / 转义换行 / 空串 / langtag / typed literal / 主语位字面量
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
      ("主语位字面量", pre + "\"lit\" :p :o .\n"),
    ] {
    let (name, src) = pair
    let (strict, lenient) = literal_shell_readout(src)
    assert_eq(strict, "emits=1", msg=name)
    assert_eq(lenient, "emits=1", msg=name)
  }
}
