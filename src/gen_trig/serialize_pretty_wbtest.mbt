// ===== TurtlePrettySerializer 金罐(J1–J6 + J8;ONT-1b,役七十五)=====
// 红先形:逐字节期望串先钉版式契约;确定性/幂等/去重/对抗全谱。
// helper 复用同包 wbtest 面(mat_chain/mat_bytes/mat_vs);本件 helper
// 加 ont1_ 前缀防撞名。

///|
///QuadEmit 集 → 行四元组(graph 槽:缺省 = "")
fn ont1_rows(
  emits : Array[@nquads.QuadEmit],
) -> Array[(String, String, String, String)] {
  let rows : Array[(String, String, String, String)] = []
  for e in emits {
    let g = match e.g_kind {
      @nquads.TermKind::DefaultGraph => ""
      _ => mat_vs(e.g_view)
    }
    rows.push((g, mat_vs(e.s_view), mat_vs(e.predicate), mat_vs(e.o_view)))
  }
  rows
}

///|
///子串出现计数(J2 深度帽断言用)
fn ont1_count(hay : String, needle : String) -> Int32 {
  let mut n = 0
  let mut i = 0
  let hn = hay.length()
  let nn = needle.length()
  while i + nn <= hn {
    if hay[i:i + nn] == needle {
      n = n + 1
      i = i + nn
    } else {
      i = i + 1
    }
  }
  n
}

///|
test "ONT-1 J1: 前缀缩写+主语分组+谓词行+a(逐字节)" {
  let ser = TurtlePrettySerializer::new(prefixes=[("ex", "http://e/")])
  // J1a 无类型:谓词按码点序
  let (e1, er1) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:p ex:o .\nex:s ex:q ex:o2 .\n",
  )
  assert_eq(er1.length(), 0)
  let out1 = ser.serialize(e1) catch { _ => fail("J1a serialize failed") }
  assert_eq(
    out1, "@prefix ex: <http://e/> .\n\nex:s ex:p ex:o ;\n    ex:q ex:o2 .\n",
  )
  // J1b rdf:type 优先(写 a)
  let (e2, er2) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:q ex:o2 .\nex:s a ex:C .\n",
  )
  assert_eq(er2.length(), 0)
  let out2 = ser.serialize(e2) catch { _ => fail("J1b serialize failed") }
  assert_eq(
    out2, "@prefix ex: <http://e/> .\n\nex:s a ex:C ;\n    ex:q ex:o2 .\n",
  )
  // J1c All 档全发(名字序:空前缀最先);IRI 宾语排序
  let ser3 = TurtlePrettySerializer::new(prefixes=[
    ("b", "http://b/"),
    ("a", "http://a/"),
    ("", "http://d/"),
  ])
  let (e3, er3) = mat_chain(
    "<http://a/x> <http://a/p> <http://a/y> .\n<http://d/y> <http://b/p> <http://a/x> .\n",
  )
  assert_eq(er3.length(), 0)
  let out3 = ser3.serialize(e3) catch { _ => fail("J1c serialize failed") }
  assert_eq(
    out3, "@prefix : <http://d/> .\n@prefix a: <http://a/> .\n@prefix b: <http://b/> .\n\na:x a:p a:y .\n\n:y b:p a:x .\n",
  )
  // J1d Used 档只发用到的
  let ser4 = TurtlePrettySerializer::new(
    prefixes=[("a", "http://a/"), ("zz", "http://zz/")],
    emit_prefixes=Used,
  )
  let out4 = ser4.serialize(e3) catch { _ => fail("J1d serialize failed") }
  assert_eq(
    out4, "@prefix a: <http://a/> .\n\na:x a:p a:y .\n\n<http://d/y> <http://b/p> a:x .\n",
  )
}

///|
test "ONT-1 J2: bnode 内联四形+集合糖+深度帽+a-方括例外" {
  let ser = TurtlePrettySerializer::new(prefixes=[("ex", "http://e/")])
  // 单层内联
  let (e1, er1) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:p [ ex:q ex:o ] .\n",
  )
  assert_eq(er1.length(), 0)
  let out1 = ser.serialize(e1) catch { _ => fail("J2a serialize failed") }
  assert_eq(
    out1, "@prefix ex: <http://e/> .\n\nex:s ex:p [\n    ex:q ex:o\n] .\n",
  )
  // 嵌套内联(每层 +4;闭括回开括行缩进)
  let (e2, er2) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:p [ ex:q [ ex:r ex:o ] ] .\n",
  )
  assert_eq(er2.length(), 0)
  let out2 = ser.serialize(e2) catch { _ => fail("J2b serialize failed") }
  assert_eq(
    out2, "@prefix ex: <http://e/> .\n\nex:s ex:p [\n    ex:q [\n        ex:r ex:o\n    ]\n] .\n",
  )
  // 环回退:环上 bnode 全部顶层标签块
  let (e3, er3) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:t _:a .\n_:a ex:p _:b .\n_:b ex:q _:a .\n",
  )
  assert_eq(er3.length(), 0)
  let out3 = ser.serialize(e3) catch { _ => fail("J2c serialize failed") }
  assert_eq(
    out3, "@prefix ex: <http://e/> .\n\nex:s ex:t _:a .\n\n_:a ex:p _:b .\n\n_:b ex:q _:a .\n",
  )
  // 空 bnode []
  let (e4, er4) = mat_chain("@prefix ex: <http://e/> .\nex:s ex:p [] .\n")
  assert_eq(er4.length(), 0)
  let out4 = ser.serialize(e4) catch { _ => fail("J2d serialize failed") }
  assert_eq(out4, "@prefix ex: <http://e/> .\n\nex:s ex:p [] .\n")
  // 多引用不可内联
  let (e5, er5) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s1 ex:t _:b .\nex:s2 ex:t _:b .\n_:b ex:p ex:o .\n",
  )
  assert_eq(er5.length(), 0)
  let out5 = ser.serialize(e5) catch { _ => fail("J2e serialize failed") }
  assert_eq(
    out5, "@prefix ex: <http://e/> .\n\nex:s1 ex:t _:b .\n\nex:s2 ex:t _:b .\n\n_:b ex:p ex:o .\n",
  )
  // 集合糖(项 = 缩写 IRI)
  let (e6, er6) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:p ( ex:a ex:b ) .\n",
  )
  assert_eq(er6.length(), 0)
  let out6 = ser.serialize(e6) catch { _ => fail("J2f serialize failed") }
  assert_eq(out6, "@prefix ex: <http://e/> .\n\nex:s ex:p ( ex:a ex:b ) .\n")
  // 集合糖(项 = 物化后的带类型字面量,verbatim 不回缩)
  let (e7, er7) = mat_chain("@prefix ex: <http://e/> .\nex:s ex:p ( 1 2 ) .\n")
  assert_eq(er7.length(), 0)
  let out7 = ser.serialize(e7) catch { _ => fail("J2g serialize failed") }
  assert_eq(
    out7, "@prefix ex: <http://e/> .\n\nex:s ex:p ( \"1\"^^<http://www.w3.org/2001/XMLSchema#integer> \"2\"^^<http://www.w3.org/2001/XMLSchema#integer> ) .\n",
  )
  // a-方括例外(ONT-0② 勘定:0.4.1 裸 a + [ 宾位被 span 面误分类 ⇒
  // 宾位含 bnode 时写前缀形/全 IRI)
  // 源谓词用显式 IRI(0.4.1 裸 a + [ 连解析都拒 = 角案实证;产出侧
  // 例外条款防的是写出形,源侧取真 rdf:type 三元组)
  let (e8, er8) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> [ ex:q ex:o ] .\n",
  )
  if er8.length() > 0 {
    fail("J2h parse: \{er8[0]}")
  }
  assert_eq(er8.length(), 0)
  let out8 = ser.serialize(e8) catch { _ => fail("J2h serialize failed") }
  assert_eq(
    out8, "@prefix ex: <http://e/> .\n\nex:s <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> [\n    ex:q ex:o\n] .\n",
  )
  // 同例外 + rdf 前缀在表 ⇒ rdf:type 缩写形
  let ser9 = TurtlePrettySerializer::new(prefixes=[
    ("ex", "http://e/"),
    ("rdf", "http://www.w3.org/1999/02/22-rdf-syntax-ns#"),
  ])
  let out9 = ser9.serialize(e8) catch { _ => fail("J2i serialize failed") }
  assert_eq(
    out9, "@prefix ex: <http://e/> .\n@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .\n\nex:s rdf:type [\n    ex:q ex:o\n] .\n",
  )
  // 内联含 type 谓词:括号体内恒前缀/全 IRI 形(J7 污染变体回归罐;
  // verify=true = 产出重解析 + 同构自检,旧码写 a 必红)
  let serk = TurtlePrettySerializer::new(
    prefixes=[("ex", "http://e/")],
    verify=true,
  )
  let (ek, erk) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:p [ <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> ex:C ; ex:q ex:o ] .\n",
  )
  assert_eq(erk.length(), 0)
  let outk = serk.serialize(ek) catch {
    e => {
      debug("J2k err: \{e}")
      fail("J2k serialize/verify failed")
    }
  }
  assert_eq(
    outk, "@prefix ex: <http://e/> .\n\nex:s ex:p [\n    <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> ex:C ;\n    ex:q ex:o\n] .\n",
  )
  // 深度帽:链深 10,内联恰 8 层(n2..n9),n0/n1 顶层标签块
  let mut src = "@prefix ex: <http://e/> .\nex:s ex:t _:n0 .\n"
  for i in 0..<9 {
    src = src + "_:n\{i} ex:p _:n\{i + 1} .\n"
  }
  src = src + "_:n9 ex:p ex:leaf .\n"
  let (e10, er10) = mat_chain(src)
  if er10.length() > 0 {
    fail("J2j parse: \{er10[0]}")
  }
  let out10 = ser.serialize(e10) catch { _ => fail("J2j serialize failed") }
  assert_eq(ont1_count(out10, "["), 8)
  assert_true(ont1_count(out10, "_:n2") == 0)
  // n0/n1 = 顶层标签块:对象位 + 自块主语位各 1
  assert_true(ont1_count(out10, "_:n0") == 2)
  assert_true(ont1_count(out10, "_:n1") == 2)
}

///|
test "ONT-1 J3: 确定性 50 乱序+幂等+重复去重" {
  let ser = TurtlePrettySerializer::new(prefixes=[("ex", "http://e/")])
  let (e1, er1) = mat_chain(
    "@prefix ex: <http://e/> .\nex:b ex:p ex:o1 .\nex:a ex:p ex:o2 .\nex:a ex:q ex:o3 .\n",
  )
  assert_eq(er1.length(), 0)
  let out0 = ser.serialize(e1) catch { _ => fail("J3 serialize failed") }
  assert_eq(
    out0, "@prefix ex: <http://e/> .\n\nex:a ex:p ex:o2 ;\n    ex:q ex:o3 .\n\nex:b ex:p ex:o1 .\n",
  )
  // 50 轮乱序同字节(LCG 定种子,免增 import)
  let mut seed : Int64 = 20261222L
  for _round in 0..<50 {
    seed = seed * 1103515245L + 12345L
    let r = if seed < 0L { -seed } else { seed }
    let arr = ont1_shuffle(e1, (r % 1000003L).to_int())
    let out = ser.serialize(arr) catch {
      _ => fail("J3 shuffle serialize failed")
    }
    assert_eq(out, out0)
  }
  // 幂等:render∘parse∘render 不动点
  let (e2, er2) = mat_chain(out0)
  assert_eq(er2.length(), 0)
  let out2 = ser.serialize(e2) catch {
    _ => fail("J3 idempotent serialize failed")
  }
  assert_eq(out2, out0)
  // 重复 quad 去重(图是集)
  let (e3, er3) = mat_chain(
    "@prefix ex: <http://e/> .\nex:a ex:p ex:o2 .\nex:a ex:p ex:o2 .\n",
  )
  assert_eq(er3.length(), 0)
  let out3 = ser.serialize(e3) catch { _ => fail("J3 dedup serialize failed") }
  assert_eq(out3, "@prefix ex: <http://e/> .\n\nex:a ex:p ex:o2 .\n")
}

///|
///Fisher-Yates 乱序(LCG 种子)
fn ont1_shuffle(
  emits : Array[@nquads.QuadEmit],
  s0 : Int32,
) -> Array[@nquads.QuadEmit] {
  let arr = []
  for e in emits {
    arr.push(e)
  }
  let mut seed : Int64 = s0.to_int64() + 7919L
  let mut i = arr.length() - 1
  while i > 0 {
    seed = seed * 1103515245L + 12345L
    let r = if seed < 0L { -seed } else { seed }
    let j = (r % (i + 1).to_int64()).to_int()
    let tmp = arr[i]
    arr[i] = arr[j]
    arr[j] = tmp
    i = i - 1
  }
  arr
}

///|
test "ONT-1 J4: 保守回退五形全 IRI" {
  // local 含 '/' 与非 ASCII ⇒ 全 IRI
  let ser = TurtlePrettySerializer::new(prefixes=[("e", "http://e/")])
  let (e1, er1) = mat_chain(
    "<http://e/a/b> <http://e/p> <http://e/x%C3%A9> .\n",
  )
  assert_eq(er1.length(), 0)
  let out1 = ser.serialize(e1) catch { _ => fail("J4a serialize failed") }
  assert_eq(
    out1, "@prefix e: <http://e/> .\n\n<http://e/a/b> e:p <http://e/x%C3%A9> .\n",
  )
  // local 以点结尾 ⇒ 全 IRI
  let (e2, er2) = mat_chain("<http://e/x.> <http://e/p> <http://e/y> .\n")
  assert_eq(er2.length(), 0)
  let out2 = ser.serialize(e2) catch { _ => fail("J4b serialize failed") }
  assert_true(ont1_count(out2, "<http://e/x.>") == 1)
  // 前缀名非法(首字数字)⇒ 该前缀跳过
  let ser3 = TurtlePrettySerializer::new(prefixes=[("1x", "http://1x/")])
  let (e3, er3) = mat_chain("<http://1x/y> <http://1x/p> <http://1x/z> .\n")
  assert_eq(er3.length(), 0)
  let out3 = ser3.serialize(e3) catch { _ => fail("J4c serialize failed") }
  assert_eq(out3, "<http://1x/y> <http://1x/p> <http://1x/z> .\n")
  // IRI == 前缀 IRI(local 空)⇒ 全 IRI
  let (e4, er4) = mat_chain("<http://e/> <http://e/p> <http://e/y> .\n")
  assert_eq(er4.length(), 0)
  let out4 = ser.serialize(e4) catch { _ => fail("J4d serialize failed") }
  // 计 2 = 前缀行 1 + 主语全 IRI 1(local 空 = 不可缩写)
  assert_true(ont1_count(out4, "<http://e/>") == 2)
  // None 档:不缩写也不发前缀块
  let ser5 = TurtlePrettySerializer::new(
    prefixes=[("e", "http://e/")],
    emit_prefixes=PrefixEmit::None,
  )
  let (e5, er5) = mat_chain("<http://e/a> <http://e/p> <http://e/b> .\n")
  assert_eq(er5.length(), 0)
  let out5 = ser5.serialize(e5) catch { _ => fail("J4e serialize failed") }
  assert_eq(out5, "<http://e/a> <http://e/p> <http://e/b> .\n")
}

///|
test "ONT-1 J5: 字面量 verbatim 全谱+一物一行" {
  let ser = TurtlePrettySerializer::new(prefixes=[("ex", "http://e/")])
  let (e1, er1) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:lit \"a\\\"b\" , \"l\\ni\" , \"café\"@fr , \"5\"^^<http://www.w3.org/2001/XMLSchema#int> .\n",
  )
  assert_eq(er1.length(), 0)
  let out1 = ser.serialize(e1) catch { _ => fail("J5a serialize failed") }
  assert_eq(
    out1, "@prefix ex: <http://e/> .\n\nex:s ex:lit \"5\"^^<http://www.w3.org/2001/XMLSchema#int> ,\n    \"a\\\"b\" ,\n    \"café\"@fr ,\n    \"l\\ni\" .\n",
  )
  // 长串三引号 verbatim(物化层原样保真)
  let (e2, er2) = mat_chain(
    "@prefix ex: <http://e/> .\nex:t ex:big \"\"\"multi\nline\"\"\" .\n",
  )
  assert_eq(er2.length(), 0)
  let out2 = ser.serialize(e2) catch { _ => fail("J5b serialize failed") }
  assert_eq(
    out2, "@prefix ex: <http://e/> .\n\nex:t ex:big \"\"\"multi\nline\"\"\" .\n",
  )
}

///|
test "ONT-1 J6: TriG 图块区+Strict 拒+Input 保序档" {
  let ser = TurtlePrettySerializer::new(format=TriG, prefixes=[
    ("ex", "http://e/"),
  ])
  let (e1, er1) = mat_chain(
    "@prefix ex: <http://e/> .\nex:g { ex:s2 ex:p ex:o2 . ex:s1 ex:p ex:o1 . }\nex:h { ex:s ex:p ex:o . }\n",
  )
  assert_eq(er1.length(), 0)
  let out1 = ser.serialize(e1) catch { _ => fail("J6a serialize failed") }
  assert_eq(
    out1, "@prefix ex: <http://e/> .\n\nex:g {\n    ex:s1 ex:p ex:o1 .\n\n    ex:s2 ex:p ex:o2 .\n}\n\nex:h {\n    ex:s ex:p ex:o .\n}\n",
  )
  // Turtle + Strict + 命名图 ⇒ 拒
  let ser_s = TurtlePrettySerializer::new(prefixes=[("ex", "http://e/")])
  let out_s = ser_s.serialize(e1) catch { _ => "RAISED" }
  assert_eq(out_s, "RAISED")
  // Input 档:块序 = 输入首现序
  let ser_i = TurtlePrettySerializer::new(
    prefixes=[("ex", "http://e/")],
    order=Input,
  )
  let (e2, er2) = mat_chain(
    "@prefix ex: <http://e/> .\nex:t ex:p ex:o .\nex:s ex:p ex:o .\n",
  )
  assert_eq(er2.length(), 0)
  let out_i = ser_i.serialize(e2) catch { _ => fail("J6c serialize failed") }
  assert_eq(
    out_i, "@prefix ex: <http://e/> .\n\nex:t ex:p ex:o .\n\nex:s ex:p ex:o .\n",
  )
}

///|
test "ONT-1 J8: 对抗字面量 100 例(LCG 定种子)" {
  let alphabet = "abcXYZ_- é中\"\\～"
  let chars : Array[String] = []
  for c in alphabet {
    chars.push(c.to_string())
  }
  let cell : Array[Int64] = [88L]
  for iter in 0..<100 {
    // 随机串(1..12 字符)
    let n = 1 + ont1_next(cell) % 12
    let mut raw = ""
    for _k in 0..<n {
      let ci = ont1_next(cell) % chars.length()
      raw = raw + chars[ci]
    }
    // 罐侧转义写源(引号/反斜杠/控制符)
    let lit = ont1_turtle_escape(raw)
    let src = "@prefix ex: <http://e/> .\nex:s ex:lit \"" + lit + "\" .\n"
    let (e1, er1) = mat_chain(src)
    assert_eq(er1.length(), 0)
    let ser = TurtlePrettySerializer::new(
      prefixes=[("ex", "http://e/")],
      verify=true,
    )
    let out = ser.serialize(e1) catch {
      e => {
        debug("J8 iter=\{iter} raw=\{raw} err=\{e}")
        fail("J8 serialize/verify failed at iter \{iter}")
      }
    }
    let (e2, er2) = mat_chain(out)
    assert_eq(er2.length(), 0)
    assert_true(@nquads.rows_isomorphic(ont1_rows(e1), ont1_rows(e2)))
  }
}

///|
///LCG 下一步(Int64 态经数组单元推进;引用型单元格家法)
fn ont1_next(seed : Array[Int64]) -> Int32 {
  let mut s = seed[0]
  s = s * 1103515245L + 12345L
  let r = if s < 0L { -s } else { s }
  seed[0] = s
  (r % 1000003L).to_int()
}

///|
///罐侧 Turtle 转义(引号/反斜杠/换行/回车/制表)
fn ont1_turtle_escape(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    let n = c.to_int()
    if c.to_int() == 34 {
      buf.write_string("\\\"")
    } else if n == 92 {
      buf.write_string("\\\\")
    } else if n == 10 {
      buf.write_string("\\n")
    } else if n == 13 {
      buf.write_string("\\r")
    } else if n == 9 {
      buf.write_string("\\t")
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
///手工 QuadEmit 构造(J9 防御面;词项视图 = 词法形字节)
fn ont1_term_bytes(s : String) -> Array[Byte] {
  let out : Array[Byte] = []
  for b in @utf8.encode(s).to_array() {
    out.push(b)
  }
  out
}

///|
///手工 quad 装配(J9)
fn ont1_mk_quad(
  s_kind : @nquads.TermKind,
  s_text : String,
  p_text : String,
  o_kind : @nquads.TermKind,
  o_text : String,
) -> @nquads.QuadEmit {
  let sb = ont1_term_bytes(s_text)
  let pb = ont1_term_bytes(p_text)
  let ob = ont1_term_bytes(o_text)
  {
    s_kind,
    s_view: sb[:],
    predicate: pb[:],
    o_kind,
    o_view: ob[:],
    g_kind: @nquads.TermKind::DefaultGraph,
    g_view: pb[0:0],
  }
}

///|
test "ONT-1 J9: 防御拒臂全谱+壳 verbatim+Input 归组" {
  let ser = TurtlePrettySerializer::new()
  // 主语位六拒(Literal/PrefName/Variable/Formula/DefaultGraph)
  let lit_subj = ont1_mk_quad(
    @nquads.TermKind::Literal,
    "\"x\"",
    "<http://e/p>",
    @nquads.TermKind::Iri,
    "<http://e/o>",
  )
  let rejected = try {
    let _ = ser.serialize([lit_subj])
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
  let pn_subj = ont1_mk_quad(
    @nquads.TermKind::PrefName,
    "ex:s",
    "<http://e/p>",
    @nquads.TermKind::Iri,
    "<http://e/o>",
  )
  assert_true(
    try {
      let _ = ser.serialize([pn_subj])
      false
    } catch {
      _ => true
    },
  )
  let var_subj = ont1_mk_quad(
    @nquads.TermKind::Variable,
    "?x",
    "<http://e/p>",
    @nquads.TermKind::Iri,
    "<http://e/o>",
  )
  assert_true(
    try {
      let _ = ser.serialize([var_subj])
      false
    } catch {
      _ => true
    },
  )
  let form_subj = ont1_mk_quad(
    @nquads.TermKind::Formula,
    "{ }",
    "<http://e/p>",
    @nquads.TermKind::Iri,
    "<http://e/o>",
  )
  assert_true(
    try {
      let _ = ser.serialize([form_subj])
      false
    } catch {
      _ => true
    },
  )
  let dg_subj = ont1_mk_quad(
    @nquads.TermKind::DefaultGraph,
    "",
    "<http://e/p>",
    @nquads.TermKind::Iri,
    "<http://e/o>",
  )
  assert_true(
    try {
      let _ = ser.serialize([dg_subj])
      false
    } catch {
      _ => true
    },
  )
  // 宾位拒(PrefName/Variable/Formula/DefaultGraph)
  let pn_obj = ont1_mk_quad(
    @nquads.TermKind::Iri,
    "<http://e/s>",
    "<http://e/p>",
    @nquads.TermKind::PrefName,
    "ex:o",
  )
  assert_true(
    try {
      let _ = ser.serialize([pn_obj])
      false
    } catch {
      _ => true
    },
  )
  let var_obj = ont1_mk_quad(
    @nquads.TermKind::Iri,
    "<http://e/s>",
    "<http://e/p>",
    @nquads.TermKind::Variable,
    "?y",
  )
  assert_true(
    try {
      let _ = ser.serialize([var_obj])
      false
    } catch {
      _ => true
    },
  )
  let form_obj = ont1_mk_quad(
    @nquads.TermKind::Iri,
    "<http://e/s>",
    "<http://e/p>",
    @nquads.TermKind::Formula,
    "{ }",
  )
  assert_true(
    try {
      let _ = ser.serialize([form_obj])
      false
    } catch {
      _ => true
    },
  )
  let dg_obj = ont1_mk_quad(
    @nquads.TermKind::Iri,
    "<http://e/s>",
    "<http://e/p>",
    @nquads.TermKind::DefaultGraph,
    "",
  )
  assert_true(
    try {
      let _ = ser.serialize([dg_obj])
      false
    } catch {
      _ => true
    },
  )
  // 图位拒(Literal 图名)
  let bad_g = ont1_mk_quad(
    @nquads.TermKind::Iri,
    "<http://e/s>",
    "<http://e/p>",
    @nquads.TermKind::Iri,
    "<http://e/o>",
  )
  let gb = ont1_term_bytes("\"g\"")
  let bad_g2 : @nquads.QuadEmit = {
    s_kind: @nquads.TermKind::Iri,
    s_view: ont1_term_bytes("<http://e/s>")[:],
    predicate: ont1_term_bytes("<http://e/p>")[:],
    o_kind: @nquads.TermKind::Iri,
    o_view: ont1_term_bytes("<http://e/o>")[:],
    g_kind: @nquads.TermKind::Literal,
    g_view: gb[:],
  }
  assert_true(
    try {
      let _ = ser.serialize([bad_g, bad_g2])
      false
    } catch {
      _ => true
    },
  )
  // 谓词非尖括形(PrefName 残留拒臂,pred_of else 支)
  let bad_pred : @nquads.QuadEmit = {
    s_kind: @nquads.TermKind::Iri,
    s_view: ont1_term_bytes("<http://e/s>")[:],
    predicate: ont1_term_bytes("ex:p")[:],
    o_kind: @nquads.TermKind::Iri,
    o_view: ont1_term_bytes("<http://e/o>")[:],
    g_kind: @nquads.TermKind::DefaultGraph,
    g_view: ont1_term_bytes("<http://e/p>")[0:0],
  }
  assert_true(
    try {
      let _ = ser.serialize([bad_pred])
      false
    } catch {
      _ => true
    },
  )
  // 壳 verbatim(主语壳 + 宾语壳;has_tt ⇒ 关糖口径)+ TTT 类别秩
  let tt = ont1_term_bytes("<< <http://a> <http://b> <http://c> >>")
  let tt_subj : @nquads.QuadEmit = {
    s_kind: @nquads.TermKind::TripleTerm,
    s_view: tt[:],
    predicate: ont1_term_bytes("<http://e/p>")[:],
    o_kind: @nquads.TermKind::Iri,
    o_view: ont1_term_bytes("<http://e/o>")[:],
    g_kind: @nquads.TermKind::DefaultGraph,
    g_view: ont1_term_bytes("<http://e/p>")[0:0],
  }
  let tt_obj : @nquads.QuadEmit = {
    s_kind: @nquads.TermKind::Iri,
    s_view: ont1_term_bytes("<http://e/s>")[:],
    predicate: ont1_term_bytes("<http://e/p>")[:],
    o_kind: @nquads.TermKind::TripleTerm,
    o_view: tt[:],
    g_kind: @nquads.TermKind::DefaultGraph,
    g_view: ont1_term_bytes("<http://e/p>")[0:0],
  }
  let out_tt = ser.serialize([tt_obj, tt_subj]) catch {
    _ => fail("J9 tt serialize failed")
  }
  assert_eq(
    out_tt, "<http://e/s> <http://e/p> << <http://a> <http://b> <http://c> >> .\n\n<< <http://a> <http://b> <http://c> >> <http://e/p> <http://e/o> .\n",
  )
  // 壳图禁糖:壳在场时 bnode 不内联(J2 环回退的壳版)
  let bn = ont1_term_bytes("_:b1")
  let bn_quad : @nquads.QuadEmit = {
    s_kind: @nquads.TermKind::Iri,
    s_view: ont1_term_bytes("<http://e/s>")[:],
    predicate: ont1_term_bytes("<http://e/p>")[:],
    o_kind: @nquads.TermKind::BNode,
    o_view: bn[:],
    g_kind: @nquads.TermKind::DefaultGraph,
    g_view: ont1_term_bytes("<http://e/p>")[0:0],
  }
  // 壳在场 ⇒ 关糖(R7):bnode 退标签形;同主语合块,宾序 = 类别秩(bnode 先于壳)
  let out_ttb = ser.serialize([tt_obj, bn_quad]) catch {
    _ => fail("J9 tt-bnode serialize failed")
  }
  assert_true(
    ont1_count(
      out_ttb, "<http://e/s> <http://e/p> _:b1, << <http://a> <http://b> <http://c> >> .",
    ) ==
    1,
  )
  assert_true(ont1_count(out_ttb, "[") == 0)
  // Input 档归组(同主语多谓词 + 同谓词多宾语;blocks_input 合并支)
  let ser_i = TurtlePrettySerializer::new(order=Input)
  let (e2, er2) = mat_chain(
    "<http://e/s> <http://e/q> <http://e/o1> .\n<http://e/s> <http://e/q> <http://e/o2> .\n<http://e/s> <http://e/p> <http://e/o3> .\n",
  )
  assert_eq(er2.length(), 0)
  let out_i = ser_i.serialize(e2) catch {
    _ => fail("J9 input serialize failed")
  }
  assert_eq(
    out_i, "<http://e/s> <http://e/q> <http://e/o1>, <http://e/o2> ;\n    <http://e/p> <http://e/o3> .\n",
  )
  // key_starts 前缀长于 IRI(退全 IRI 支)
  let ser_k = TurtlePrettySerializer::new(prefixes=[
    ("e", "http://example/verylongprefix/"),
  ])
  let (e3, er3) = mat_chain("<http://e/x> <http://e/p> <http://e/y> .\n")
  assert_eq(er3.length(), 0)
  let out_k = ser_k.serialize(e3) catch {
    _ => fail("J9 long-prefix serialize failed")
  }
  // All 档全发前缀行;IRI 缩写被 key_starts 前缀长判拒 ⇒ 全 IRI
  assert_eq(
    out_k, "@prefix e: <http://example/verylongprefix/> .\n\n<http://e/x> <http://e/p> <http://e/y> .\n",
  )
}

///|
test "ONT-1 J10: 括号表/Drop/TriG 自检/bnode 图名/续宾/链走查败臂" {
  // 括号形调用方前缀(build_pfxs 剥括支 + 发射非 bare 支)
  let ser_b = TurtlePrettySerializer::new(prefixes=[("e", "<http://e/>")])
  let (eb, erb) = mat_chain("<http://e/x> <http://e/p> <http://e/y> .\n")
  assert_eq(erb.length(), 0)
  let out_b = ser_b.serialize(eb) catch { _ => fail("J10a serialize failed") }
  // 括号形入表 = 剥括归一(build_pfxs),缩写照常
  assert_eq(out_b, "@prefix e: <http://e/> .\n\ne:x e:p e:y .\n")
  // Turtle + Drop:图名丢弃数据行不丢(与现役 nquads Drop 同规)
  let ser_d = TurtlePrettySerializer::new(format=Turtle, graph_policy=Drop, prefixes=[
    ("ex", "http://e/"),
  ])
  let (ed, erd) = mat_chain(
    "@prefix ex: <http://e/> .\nex:g { ex:b ex:p 1 . }\nex:a { ex:c ex:p 2 . }\n",
  )
  assert_eq(erd.length(), 0)
  let out_d = ser_d.serialize(ed) catch { _ => fail("J10b serialize failed") }
  assert_eq(
    out_d, "@prefix ex: <http://e/> .\n\nex:b ex:p \"1\"^^<http://www.w3.org/2001/XMLSchema#integer> .\n\nex:c ex:p \"2\"^^<http://www.w3.org/2001/XMLSchema#integer> .\n",
  )
  // TriG + verify 自检绿臂
  let ser_v = TurtlePrettySerializer::new(
    format=TriG,
    prefixes=[("ex", "http://e/")],
    verify=true,
  )
  let (ev, erv) = mat_chain(
    "@prefix ex: <http://e/> .\nex:g { ex:s ex:p ex:o . }\n",
  )
  assert_eq(erv.length(), 0)
  let out_v = ser_v.serialize(ev) catch {
    e => {
      debug("J10c err: \{e}")
      fail("J10c serialize/verify failed")
    }
  }
  assert_eq(
    out_v, "@prefix ex: <http://e/> .\n\nex:g {\n    ex:s ex:p ex:o .\n}\n",
  )
  // bnode 图名(TriG)
  let ser_g = TurtlePrettySerializer::new(format=TriG, prefixes=[
    ("ex", "http://e/"),
  ])
  let (eg, erg) = mat_chain(
    "@prefix ex: <http://e/> .\n_:g { ex:s ex:p ex:o . }\n",
  )
  assert_eq(erg.length(), 0)
  let out_g = ser_g.serialize(eg) catch { _ => fail("J10d serialize failed") }
  assert_true(ont1_count(out_g, "_:g {") == 1)
  // 结构宾语后随余宾(R6b 折行支)
  let ser_s = TurtlePrettySerializer::new(
    prefixes=[("ex", "http://e/")],
    verify=true,
  )
  let (es, ers) = mat_chain(
    "@prefix ex: <http://e/> .\nex:s ex:p \"lit\" , [ ex:q ex:o ] .\n",
  )
  assert_eq(ers.length(), 0)
  let out_s = ser_s.serialize(es) catch {
    e => {
      debug("J10e err: \{e}")
      fail("J10e serialize/verify failed")
    }
  }
  // 宾序 = 类别秩(bnode 1 < 字面量 2)⇒ 结构宾先、字面量后随 = R6b 折行支
  assert_eq(
    out_s, "@prefix ex: <http://e/> .\n\nex:s ex:p [\n    ex:q ex:o\n],\n    \"lit\" .\n",
  )
  // 链走查败臂三形:无块成员 / rest 字面量 / rest 非 cons
  let ser_c = TurtlePrettySerializer::new(
    prefixes=[("ex", "http://e/")],
    verify=true,
  )
  let (ec, erc) = mat_chain(
    "@prefix ex: <http://e/> .\n@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .\nex:s ex:p _:c1 .\n_:c1 rdf:first 1 ; rdf:rest _:x .\nex:t ex:q _:c2 .\n_:c2 rdf:first 2 ; rdf:rest \"lit\" .\nex:u ex:r _:c3 .\n_:c3 rdf:first 3 ; rdf:rest _:y .\n_:y ex:q ex:z .\n",
  )
  if erc.length() > 0 {
    let m0 = "\{erc[0]}"
    fail("J10f parse0: \{m0} / n=\{erc.length()}")
  }
  let out_c = ser_c.serialize(ec) catch { _ => fail("J10f serialize failed") }
  let nc = ont1_count(out_c, "( ")
  if nc != 0 {
    fail("J10f leaked n=\{nc} text=\{out_c}")
  }
  // 非 < > 词形 IRI 视图(防御直取支)
  let ser_x = TurtlePrettySerializer::new()
  let odd : @nquads.QuadEmit = {
    s_kind: @nquads.TermKind::Iri,
    s_view: ont1_term_bytes("http://e/bare")[:],
    predicate: ont1_term_bytes("<http://e/p>")[:],
    o_kind: @nquads.TermKind::Iri,
    o_view: ont1_term_bytes("<http://e/o>")[:],
    g_kind: @nquads.TermKind::DefaultGraph,
    g_view: ont1_term_bytes("<http://e/p>")[0:0],
  }
  let out_odd = ser_x.serialize([odd]) catch {
    _ => fail("J10g serialize failed")
  }
  assert_true(ont1_count(out_odd, "http://e/bare") == 1)
}
