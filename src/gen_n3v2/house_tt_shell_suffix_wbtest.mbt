// ===== house 引用三元组壳后缀正罐（拍 2026-12-28）=====
// 缺口面（同 gen_trig 同名件）：共享拆项 `triple_term_inner_terms` 把字面量后缀当成第 4 项
// ⇒ 严格档组装层误拒合法壳；N3 侧另一消费点 = 壳作主语的拆壳（`tt_shell_terms`，
// 两档共用）——带后缀宾语的壳主语此前拆不出三项。判据：**两档同放行、同产物**；
// 项数负罐两档同拒（修后不松动）。

///|
/// 全链读数串（两档各一段）：`L=<0|1> err=<n>[<消息>@(<off>,<len>)…] emits=<n>[<主语|谓语|宾语>…]`
fn tt_suffix_readout(src : String) -> String {
  let data = @utf8.encode(src).to_array()
  let sec = data[:]
  let buf = StringBuilder()
  for lenient in [false, true] {
    let engine = N3Engine::from_bytes(data)
    let slice = N3SliceParser::new(engine, sec, lenient~)
    let (spans, perrs) = slice.parse_all()
    let mat = N3Materializer::new(
      sec,
      slice.engine.ctx.prefixes,
      bases=slice.engine.ctx.bases,
      base_fallback=None,
    )
    let (emits, merrs) = mat.materialize_all(spans)
    buf.write_string(
      "L=\{if lenient { 1 } else { 0 }} err=\{perrs.length() + merrs.length()}",
    )
    for e in perrs {
      let (off, len) = e.to_span()
      buf.write_string("[\{e.message()}@(\{off},\{len})]")
    }
    for e in merrs {
      buf.write_string("[\{e.message()}]")
    }
    buf.write_string(" emits=\{emits.length()}")
    for em in emits {
      buf.write_string(
        "<\{tt_view_text(em.s_view)}|\{tt_view_text(em.predicate)}|\{tt_view_text(em.o_view)}>",
      )
    }
    buf.write_string("; ")
  }
  buf.to_string()
}

///|
/// 视图词形文本（ASCII 读数用）
fn tt_view_text(view : ArrayView[Byte]) -> String {
  let buf = StringBuilder()
  for b in view {
    buf.write_char(b.to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
/// 壳内字面量带 langtag / 带类型：宾位壳与主语位壳两档同放行同产物
test "house 壳后缀: 带后缀字面量成分两档同放行同产物" {
  let pre = "@prefix : <http://e/> .\n"
  let shell = "<<( <http://e/a> <http://e/b> \"o\"@en )>>"
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :a :b \"o\"@en )>> .\n"),
    "L=0 err=0 emits=1<<http://e/t>|<http://e/p>|\{shell}>; L=1 err=0 emits=1<<http://e/t>|<http://e/p>|\{shell}>; ",
  )
  // 壳内前缀名数据类型：展开为 `^^<IRI>`，壳形完整（此前 `^^` 扫描一律吞到 `>`，
  // 把壳尾 ` )>` 并进字面量出坏壳 `"o"^^:T  )>>`，数据类型也永无展开机会）
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :a :b \"o\"^^:T )>> .\n"),
    "L=0 err=0 emits=1<<http://e/t>|<http://e/p>|<<( <http://e/a> <http://e/b> \"o\"^^<http://e/T> )>>>; " +
    "L=1 err=0 emits=1<<http://e/t>|<http://e/p>|<<( <http://e/a> <http://e/b> \"o\"^^<http://e/T> )>>>; ",
  )
  // 壳作主语（reifier 语法，宾判同 trig）：裸壳 → R + reifies 行，reifies 宾语 = 展开形壳；
  // 带后缀宾语的壳照常拆出三项（`tt_shell_terms` 径）
  assert_eq(
    tt_suffix_readout(pre + "<<:a :b \"o\"@en>> :q :z .\n"),
    "L=0 err=0 emits=2<_:genid24|<http://e/q>|<http://e/z>><_:genid24|<http://www.w3.org/1999/02/22-rdf-syntax-ns#reifies>|<<( <http://e/a> <http://e/b> \"o\"@en )>>>; " +
    "L=1 err=0 emits=2<_:genid24|<http://e/q>|<http://e/z>><_:genid24|<http://www.w3.org/1999/02/22-rdf-syntax-ns#reifies>|<<( <http://e/a> <http://e/b> \"o\"@en )>>>; ",
  )
}

///|
/// 项数负罐两档同拒（修后不松动）
test "house 壳后缀: 负罐两档同拒" {
  let pre = "@prefix : <http://e/> .\n"
  let four = tt_suffix_readout(pre + ":t :p <<( :a :b :c :d )>> .\n")
  assert_eq(
    four,
    "L=0 err=1[Triple term must have exactly 3 terms@(30,19)] emits=0; " +
    "L=1 err=1[shell: trailing content] emits=0; ",
  )
}
