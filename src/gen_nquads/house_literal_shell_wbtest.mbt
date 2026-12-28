// ===== house 字面量壳负罐（拍 2026-12-28）=====
// 同 gen_trig/house_literal_shell_wbtest.mbt 头注（缺口面 / 内联罐体理由）。
// nquads 侧落点：组装后验证 SliceParser::validate → validate_literal →
// scan_string_body（短串禁裸换行在原语内；未闭合原本即在此层揭、带绝对 span）。
// 档位口径：仅钉**严格档**——nquads 的 lenient = 整段验证跳过（IRI 绝对性等一并
// 不验），不属本罐判据面。
// 罐体全内联：裸换行 / 无尾换行形走语料文件会撞 git EOL 归一，故不入 .rdf-tests。

///|
/// 严格档全链读数串：`<层>[<消息>@(<off>,<len>); …] emits=<n>`
fn literal_shell_readout(src : String) -> String {
  let data = @utf8.encode(src).to_array()
  let sec = data[:]
  let engine = NQuadsEngine::from_bytes(data)
  let slice = SliceParser::new(engine, sec, lenient=false)
  let (spans, perrs) = slice.parse_all()
  let (emits, merrs) = materialize_all(spans)
  let buf = StringBuilder()
  for layer in [("parse", perrs), ("mat", merrs)] {
    let (name, errs) = layer
    for e in errs {
      let (off, len) = e.to_span()
      buf.write_string("\{name}[\{e.message()}@(\{off},\{len})]; ")
    }
  }
  buf.write_string("emits=\{emits.length()}")
  buf.to_string()
}

///|
/// 短串裸换行负罐：宾位 LF / CR / CRLF / 三元组词项壳内——违例字节本身定位
test "house 字面量壳: 短串裸换行拒收（scan_string_body，定位到违例字节）" {
  let want = "Raw line break in short string literal@(28,1)"
  for
    pair in [
      ("LF", "<http://e/s> <http://e/p> \"a\nb\" .\n"),
      ("CR", "<http://e/s> <http://e/p> \"a\rb\" .\n"),
      ("CRLF", "<http://e/s> <http://e/p> \"a\r\nb\" .\n"),
    ] {
    let (name, src) = pair
    assert_eq(literal_shell_readout(src), "parse[\{want}]; emits=0", msg=name)
  }
  // 三元组词项壳内（RDF 1.2 括号壳，reifies 宾位）：validate_triple_term 递归
  // validate_literal——词法把壳整词吞下，壳内短串的裸换行仍由原语揭
  let reifies = "<http://www.w3.org/1999/02/22-rdf-syntax-ns#reifies>"
  let got = literal_shell_readout(
    "<http://e/r> \{reifies} <<( <http://e/s> <http://e/p> \"a\nb\" )>> .\n",
  )
  assert_eq(
    got, "parse[Raw line break in short string literal@(98,1)]; emits=0",
  )
}

///|
/// `\` 紧贴裸换行：`\`+LF 非 ECHAR——转义深验拒（定位到反斜杠对）
test "house 字面量壳: 反斜杠贴裸换行拒收" {
  assert_eq(
    literal_shell_readout("<http://e/s> <http://e/p> \"a\\\nb\" .\n"),
    "parse[Bad string escape@(28,2)]; emits=0",
  )
}

///|
/// 文件恰止于句点的未闭合短串：组装层揭、定位到开引号（既有落点，钉住不动）
test "house 字面量壳: EOF 未闭合（无尾换行，句点被吞又剥回）定位到开引号" {
  for
    pair in [
      (
        "有句点", "<http://e/s> <http://e/p> \"abc .", "Unterminated literal@(26,5)",
      ),
      (
        "含 lang 形残尾", "<http://e/s> <http://e/p> \"abc@en .", "Unterminated literal@(26,8)",
      ),
    ] {
    let (name, src, want) = pair
    assert_eq(literal_shell_readout(src), "parse[\{want}]; emits=0", msg=name)
  }
  // 对照：无句点 ⇒ 语句不完整，引擎 EOF 判脏先揭（既有口径）
  assert_eq(
    literal_shell_readout("<http://e/s> <http://e/p> \"abc "),
    "parse[Incomplete triple at end of input@(0,31)]; emits=0",
  )
}

///|
/// 对照钉：有尾换行的未闭合由引擎 EOF 判脏兜住——既有口径不动
test "house 字面量壳: 有尾换行未闭合走引擎 EOF 判脏（既有口径）" {
  assert_eq(
    literal_shell_readout("<http://e/s> <http://e/p> \"abc .\n"),
    "parse[Incomplete triple at end of input@(0,33)]; emits=0",
  )
}

///|
/// 正例对照：转义换行 / 转义回车 / 空串 / langtag / typed literal / 三元组词项壳内字面量
test "house 字面量壳: 正例对照不误伤" {
  for
    pair in [
      ("转义换行", "<http://e/s> <http://e/p> \"a\\nb\" .\n"),
      ("转义回车", "<http://e/s> <http://e/p> \"a\\rb\" .\n"),
      ("空短串", "<http://e/s> <http://e/p> \"\" .\n"),
      ("langtag", "<http://e/s> <http://e/p> \"abc\"@en .\n"),
      ("typed literal", "<http://e/s> <http://e/p> \"abc\"^^<http://e/x> .\n"),
    ] {
    let (name, src) = pair
    assert_eq(literal_shell_readout(src), "emits=1", msg=name)
  }
  let reifies = "<http://www.w3.org/1999/02/22-rdf-syntax-ns#reifies>"
  assert_eq(
    literal_shell_readout(
      "<http://e/r> \{reifies} <<( <http://e/s> <http://e/p> \"a\\nb\" )>> .\n",
    ),
    "emits=1",
  )
}
