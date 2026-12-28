// ===== house 引用三元组壳后缀正罐（拍 2026-12-28）=====
// 缺口面（门面往返罐揭出）：壳内字面量成分带 `@lang` / `^^datatype` 后缀时，共享拆项
// `triple_term_inner_terms` 把后缀当成第 4 项 ⇒ 严格档组装层误拒合法文档
// （"Triple term must have exactly 3 terms"）。宽松档不经组装层轻验、套件 runner 走
// 宽松档，故 W3C 语料未现形。判据：**两档同放行、同产物**（括号壳 = 词项本尊，
// 展开形 `<<( s p o )>>`）；项数 / 槽位类负罐两档同拒（修后不松动）。

///|
/// 全链读数串（两档各一段）：`L=<0|1> err=<n>[<消息>@(<off>,<len>)…] emits=<n>[<宾语词形>…]`
fn tt_suffix_readout(src : String) -> String {
  let data = @utf8.encode(src).to_array()
  let sec = data[:]
  let buf = StringBuilder()
  for lenient in [false, true] {
    let engine = TrigEngine::from_bytes(data, dialect=Turtle)
    let slice = TrigSliceParser::new(engine, sec, lenient~)
    let (spans, perrs) = slice.parse_all()
    let mat = TrigMaterializer::new(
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
      buf.write_string("<\{tt_view_text(em.o_view)}>")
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
/// 壳内字面量带 langtag / 带类型 / 方向性标签：两档同放行，宾语 = 展开形括号壳
test "house 壳后缀: 带后缀字面量成分两档同放行同产物" {
  let pre = "@prefix : <http://e/> .\n"
  let both = fn(object : String) -> String {
    "L=0 err=0 emits=1<\{object}>; L=1 err=0 emits=1<\{object}>; "
  }
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :a :b \"o\"@en )>> .\n"),
    both("<<( <http://e/a> <http://e/b> \"o\"@en )>>"),
  )
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :a :b \"o\"@en--rtl )>> .\n"),
    both("<<( <http://e/a> <http://e/b> \"o\"@en--rtl )>>"),
  )
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :a :b \"o\"^^<http://e/T> )>> .\n"),
    both("<<( <http://e/a> <http://e/b> \"o\"^^<http://e/T> )>>"),
  )
  // 壳内前缀名数据类型：展开为 `^^<IRI>`，壳形完整（此前 `^^` 扫描一律吞到 `>`，
  // 把壳尾 ` )>` 并进字面量出坏壳 `"o"^^:T  )>>`，数据类型也永无展开机会）
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :a :b \"o\"^^:T )>> .\n"),
    both("<<( <http://e/a> <http://e/b> \"o\"^^<http://e/T> )>>"),
  )
  // 嵌套壳（宾语位）带后缀成分：内层壳整体一项
  assert_eq(
    tt_suffix_readout(pre + ":t :p <<( :q :z <<( :x :y \"v\"@en )>> )>> .\n"),
    both(
      "<<( <http://e/q> <http://e/z> <<( <http://e/x> <http://e/y> \"v\"@en )>> )>>",
    ),
  )
  // 裸壳（reifier 语法，rt-08 官判）：宾位 R + reifies 行，两档同两行；reifies 宾语 = 展开形壳
  let bare = tt_suffix_readout(pre + ":t :p <<:a :b \"o\"@en>> .\n")
  assert_eq(
    bare,
    "L=0 err=0 emits=2<_:genid30><<<( <http://e/a> <http://e/b> \"o\"@en )>>>; " +
    "L=1 err=0 emits=2<_:genid30><<<( <http://e/a> <http://e/b> \"o\"@en )>>>; ",
  )
}

///|
/// 项数 / 槽位类负罐两档同拒（修后不松动）：真四项、主语位字面量
test "house 壳后缀: 负罐两档同拒" {
  let pre = "@prefix : <http://e/> .\n"
  // 真四项：严格档组装层报项数（壳 span）；宽松档到物化层报尾内容
  let four = tt_suffix_readout(pre + ":t :p <<( :a :b :c :d )>> .\n")
  assert_eq(
    four,
    "L=0 err=1[Triple term must have exactly 3 terms@(30,19)] emits=0; " +
    "L=1 err=1[shell: trailing content] emits=0; ",
  )
  // 后缀不是"第四项"的借口：四项且末项带后缀照拒
  let five = tt_suffix_readout(pre + ":t :p <<( :a :b :c \"o\"@en )>> .\n")
  assert_eq(
    five,
    "L=0 err=1[Triple term must have exactly 3 terms@(30,23)] emits=0; " +
    "L=1 err=1[shell: trailing content] emits=0; ",
  )
  // 主语位字面量（带后缀）拒：两档同归物化层槽位裁决
  let subject = tt_suffix_readout(pre + ":t :p <<( \"s\"@en :b :c )>> .\n")
  assert_eq(
    subject,
    "L=0 err=1[shell: literal/numeric component only allowed in object slot] emits=0; " +
    "L=1 err=1[shell: literal/numeric component only allowed in object slot] emits=0; ",
  )
}
