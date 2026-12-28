// ===== house 引用三元组壳拆项负罐（拍 2026-12-28）=====
// 缺口面（门面往返罐揭出）：`triple_term_inner_terms` 在字面量闭引号后立即断项，
// `@lang` / `^^datatype` 后缀被当成第 4 项 ⇒ 严格档组装层把合法壳
// `<<( :a :b "o"@en )>>` 误判 "Triple term must have exactly 3 terms"（宽松档不经此层，
// 套件 runner 走宽松档故未现形）。判据：带后缀的字面量成分整体是一项；嵌套壳整体
// 是一项；reifier 尾 `~` 仍不计项；真四项 / 真两项照旧计出。

///|
/// 拆项读数：每项的词形文本，`|` 相连
fn tt_terms_readout(shell : String) -> String {
  let data = @utf8.encode(shell).to_array()
  let terms = triple_term_inner_terms(data[:], (0, data.length()))
  let parts : Array[String] = []
  for span in terms {
    parts.push(span_text(data, span))
  }
  parts.join("|")
}

///|
/// span 词形文本（ASCII 语料专用读数）
fn span_text(data : Array[Byte], span : (Int32, Int32)) -> String {
  let buf = StringBuilder()
  let start = span.0
  let stop = span.0 + span.1
  for i in start..<stop {
    buf.write_char(data[i].to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
/// 字面量后缀并入本项（langtag / 带类型 / 方向性标签 / 全 IRI 数据类型）
test "house 壳拆项: 字面量后缀不独立成项" {
  assert_eq(tt_terms_readout("<<( :a :b \"o\"@en )>>"), ":a|:b|\"o\"@en")
  assert_eq(tt_terms_readout("<<( :a :b \"o\"^^:T )>>"), ":a|:b|\"o\"^^:T")
  assert_eq(
    tt_terms_readout("<<( <http://e/a> <http://e/b> \"o\"^^<http://e/T> )>>"),
    "<http://e/a>|<http://e/b>|\"o\"^^<http://e/T>",
  )
  assert_eq(
    tt_terms_readout("<<( :a :b \"o\"@en--rtl )>>"),
    ":a|:b|\"o\"@en--rtl",
  )
  // 裸壳同律；主语位字面量照旧出一项（种类裁决归物化层）
  assert_eq(tt_terms_readout("<<:s :p \"o\"@en>>"), ":s|:p|\"o\"@en")
  assert_eq(tt_terms_readout("<<( \"s\" :p \"o\"@en )>>"), "\"s\"|:p|\"o\"@en")
}

///|
/// 嵌套壳整体一项（壳内带后缀字面量不漏计）；后缀后的空白不吞
test "house 壳拆项: 嵌套壳与后缀边界" {
  assert_eq(
    tt_terms_readout("<<( <<( :x :y \"v\"@en )>> :q :z )>>"),
    "<<( :x :y \"v\"@en )>>|:q|:z",
  )
  assert_eq(tt_terms_readout("<<( :a :b \"o\"@en   )>>"), ":a|:b|\"o\"@en")
  // 后缀里的 `>` 是 IRI 定界不是壳尾
  assert_eq(
    tt_terms_readout("<<( :a :b \"o\"^^<http://e/T> )>>"),
    ":a|:b|\"o\"^^<http://e/T>",
  )
}

///|
/// reifier 尾 `~` 不计项；真四项 / 真两项照旧计出（负罐不松动）
test "house 壳拆项: reifier 尾与项数判据不变" {
  assert_eq(tt_terms_readout("<<:s :p :o ~_:r >>"), ":s|:p|:o")
  assert_eq(tt_terms_readout("<<:s :p \"o\"@en ~_:r >>"), ":s|:p|\"o\"@en")
  assert_eq(tt_terms_readout("<<( :a :b :c :d )>>"), ":a|:b|:c|:d")
  assert_eq(tt_terms_readout("<<( :a :b )>>"), ":a|:b")
}
