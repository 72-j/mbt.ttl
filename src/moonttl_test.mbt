// ===== 门面黑盒罐：只走 pub 面（消费方视角）=====
// 判据口径：① 解析落结构化模型（IRI 展开 / 转义解码 / 数值布尔展 typed / 位置定位）
// ② 格式化五语法可用且**往返同构**（format → parse → 结构相等）③ 非法词项 / 非法文档
// 的错误面带定位、不静默降级。

///|
/// 单条 quad 在给定语法下的展开形文本（作排序键）
fn quad_line(
  quad : @moonttl.Quad,
  syntax : @moonttl.Syntax,
) -> String raise @moonttl.MoonttlError {
  @moonttl.format([quad], syntax~).trim().to_owned()
}

///|
/// 按单条文本排序后的 quad 集（与 quad 顺序无关的结构规范形）
fn sorted_quads(
  quads : Array[@moonttl.Quad],
  syntax : @moonttl.Syntax,
) -> Array[@moonttl.Quad] raise @moonttl.MoonttlError {
  let keyed : Array[(String, @moonttl.Quad)] = quads.map(q => {
    (quad_line(q, syntax), q)
  })
  // sort_by 比较子方向：compare(b, a) = 升序
  keyed.sort_by(fn(a, b) { compare(b.0, a.0) })
  keyed.map(fn(k) { k.1 })
}

///|
fn parse_with(
  text : String,
  syntax : @moonttl.Syntax,
) -> Array[@moonttl.Quad] raise @moonttl.MoonttlError {
  match syntax {
    @moonttl.Syntax::Turtle => @moonttl.parse_turtle(text)
    @moonttl.Syntax::TriG => @moonttl.parse_trig(text)
    @moonttl.Syntax::NTriples => @moonttl.parse_ntriples(text)
    @moonttl.Syntax::NQuads => @moonttl.parse_nquads(text)
    @moonttl.Syntax::N3 => @moonttl.parse_n3(text)
  }
}

///|
/// 词项（含引用三元组壳内）是否含变量
fn has_variable(term : @moonttl.Term) -> Bool {
  match term {
    @moonttl.Term::Variable(_) => true
    @moonttl.Term::TripleTerm(triple) =>
      has_variable(triple.subject) ||
      has_variable(triple.predicate) ||
      has_variable(triple.object)
    _ => false
  }
}

///|
/// 语法适用面：带图名 = 只走 TriG / N-Quads（Turtle / N-Triples / N3 序列化器对图名位
/// 无损拒收）；含变量 = 只走 N3（其余四语法不收变量）
fn applicable_syntaxes(quads : Array[@moonttl.Quad]) -> Array[@moonttl.Syntax] {
  let mut labeled = false
  let mut variadic = false
  for q in quads {
    if q.graph is Some(_) {
      labeled = true
    }
    let graph_var = match q.graph {
      Some(g) => has_variable(g)
      None => false
    }
    if has_variable(q.subject) ||
      has_variable(q.predicate) ||
      has_variable(q.object) ||
      graph_var {
      variadic = true
    }
  }
  let all = [
    @moonttl.Syntax::Turtle,
    @moonttl.Syntax::TriG,
    @moonttl.Syntax::NTriples,
    @moonttl.Syntax::NQuads,
    @moonttl.Syntax::N3,
  ]
  all.filter(fn(s) {
    match s {
      @moonttl.Syntax::N3 => !labeled
      @moonttl.Syntax::TriG | @moonttl.Syntax::NQuads => !variadic
      _ => !labeled && !variadic
    }
  })
}

///|
/// 往返同构判据：每个适用语法各格式化一次再解析回来，与原 quad 集结构相等
fn assert_roundtrip(
  label : String,
  quads : Array[@moonttl.Quad],
) -> Unit raise Error {
  let syntaxes = applicable_syntaxes(quads)
  assert_true(syntaxes.length() > 0)
  for syntax in syntaxes {
    let text = @moonttl.format(quads, syntax~)
    let reparsed = parse_with(text, syntax)
    assert_eq(
      sorted_quads(reparsed, syntax),
      sorted_quads(quads, syntax),
      msg=label,
    )
  }
}

///|
fn rdf(type_name : String) -> String {
  "http://www.w3.org/1999/02/22-rdf-syntax-ns#\{type_name}"
}

///|
fn xsd(type_name : String) -> String {
  "http://www.w3.org/2001/XMLSchema#\{type_name}"
}

///|
/// 取解析错的哨兵形：成功即测试失败（防 catch 吞出 vacuous-pass）
fn parse_error_of(
  text : String,
  syntax : @moonttl.Syntax,
) -> @moonttl.MoonttlError {
  let outcome : Result[Unit, @moonttl.MoonttlError] = try {
    let _ = parse_with(text, syntax)
    Ok(())
  } catch {
    e => Err(e)
  }
  match outcome {
    Err(e) => e
    Ok(_) => abort("expected a parse error")
  }
}

///|
/// 诊断全文（带行列），便于逐条钉
fn issue_texts(issues : Array[@moonttl.MoonttlError]) -> Array[String] {
  issues.map(fn(i) { i.to_string() })
}

///|
test "门面: Turtle 落结构化模型（前缀展开 / base / langtag / typed / 数值布尔 / a / 匿名节点）" {
  let quads = @moonttl.parse_turtle(
    "@prefix ex: <http://e/> .\n" +
    "@base <http://e/base/> .\n" +
    "ex:s ex:p1 \"plain\" ;\n" +
    "      ex:p2 \"chat\"@en-GB ;\n" +
    "      ex:p3 \"1\"^^ex:T , 42, 3.5, -7, true ;\n" +
    "      ex:p4 <sib> ;\n" +
    "      a ex:C .\n" +
    "[] ex:p5 (\"a\" \"b\") .\n",
  )
  let subject = @moonttl.Term::Iri("http://e/s")
  // 主语 ex:s 的某谓语下的宾语集（保文档序）
  let find = fn(p : String) -> Array[@moonttl.Term] {
    let found : Array[@moonttl.Term] = []
    for q in quads {
      if q.subject == subject && q.predicate == @moonttl.Term::Iri(p) {
        found.push(q.object)
      }
    }
    found
  }
  // 任意主语下某谓语的宾语集（匿名节点 / 集合链主语是合成标签，不按 ex:s 取）
  let objects_of = fn(p : String) -> Array[@moonttl.Term] {
    let found : Array[@moonttl.Term] = []
    for q in quads {
      if q.predicate == @moonttl.Term::Iri(p) {
        found.push(q.object)
      }
    }
    found
  }
  // 主语 9 条（p1 / p2 / p3×5 / p4 / a）+ 匿名节点 1 条 + 集合链 4 条
  assert_eq(quads.length(), 14)
  assert_eq(find("http://e/p1"), [
    @moonttl.Term::Literal(@moonttl.Literal::new("plain")),
  ])
  assert_eq(find("http://e/p2"), [
    @moonttl.Term::Literal(
      @moonttl.Literal::lang(value="chat", language="en-GB"),
    ),
  ])
  assert_eq(find("http://e/p3"), [
    @moonttl.Term::Literal(
      @moonttl.Literal::typed(value="1", datatype="http://e/T"),
    ),
    @moonttl.Term::Literal(
      @moonttl.Literal::typed(value="42", datatype=xsd("integer")),
    ),
    @moonttl.Term::Literal(
      @moonttl.Literal::typed(value="3.5", datatype=xsd("decimal")),
    ),
    @moonttl.Term::Literal(
      @moonttl.Literal::typed(value="-7", datatype=xsd("integer")),
    ),
    @moonttl.Term::Literal(
      @moonttl.Literal::typed(value="true", datatype=xsd("boolean")),
    ),
  ])
  // 相对引用 <sib> 按 @base 解析
  assert_eq(find("http://e/p4"), [@moonttl.Term::Iri("http://e/base/sib")])
  assert_eq(find(rdf("type")), [@moonttl.Term::Iri("http://e/C")])
  // 匿名节点 / 集合节点 = 物化层合成标签（文档内稳定）；集合链谓词出账为词表 IRI
  assert_eq(objects_of("http://e/p5").length(), 1)
  assert_true(objects_of("http://e/p5")[0] is @moonttl.Term::BlankNode(_))
  assert_eq(objects_of(rdf("first")), [
    @moonttl.Term::Literal(@moonttl.Literal::new("a")),
    @moonttl.Term::Literal(@moonttl.Literal::new("b")),
  ])
  assert_roundtrip("turtle model", quads)
}

///|
test "门面: 字面量转义解码（ECHAR / UCHAR / 长串 / 单引号 / 连引号 / 方向性标签）" {
  let quads = @moonttl.parse_turtle(
    "<http://e/s> <http://e/p> \"a\\nb\\t\\r\\\"\\\\\" .\n" +
    "<http://e/s> <http://e/p> \"\\u4E2D\\u6587 \\U0001F600\" .\n" +
    "<http://e/s> <http://e/p> '''line1\nline2''' .\n" +
    "<http://e/s> <http://e/p> \"\"\"say \"hi\"\"\"\" .\n" +
    "<http://e/s> <http://e/p> \"x\"@en--rtl .\n",
  )
  let values : Array[@moonttl.Literal] = []
  for q in quads {
    match q.object {
      @moonttl.Term::Literal(lit) => values.push(lit)
      _ => abort("want literal")
    }
  }
  assert_eq(values.length(), 5)
  assert_eq(values[0], @moonttl.Literal::new("a\nb\t\r\"\\"))
  assert_eq(values[1], @moonttl.Literal::new("中文 \u{1F600}"))
  assert_eq(values[2], @moonttl.Literal::new("line1\nline2"))
  assert_eq(values[3], @moonttl.Literal::new("say \"hi\""))
  assert_eq(
    values[4],
    @moonttl.Literal::lang(
      value="x",
      language="en",
      direction=Some(@moonttl.BaseDirection::Rtl),
    ),
  )
  assert_roundtrip("literal escapes", quads)
}

///|
test "门面: RDF 1.2 引用三元组词项（壳内字面量后缀 + 嵌套壳）" {
  // 括号壳 = 词项本尊（tt-01 判）；裸壳 `<< s p o >>` 是 reifier 语法（rt-08 判），
  // 落 R + rdf:reifies 两行——不在本罐
  let quads = @moonttl.parse_turtle(
    "<http://e/s> <http://e/p> <<( <http://e/a> <http://e/b> \"o\"@en )>> .\n" +
    "<http://e/t> <http://e/p> <<( <http://e/q> <http://e/y> <<( <http://e/x> <http://e/z> 1 )>> )>> .\n",
  )
  assert_eq(quads.length(), 2)
  assert_eq(
    quads[0].object,
    @moonttl.Term::TripleTerm(
      @moonttl.Triple::new(
        @moonttl.Term::Iri("http://e/a"),
        @moonttl.Term::Iri("http://e/b"),
        @moonttl.Term::Literal(@moonttl.Literal::lang(value="o", language="en")),
      ),
    ),
  )
  // 嵌套壳只许在宾语位（RDF 1.2：三元组词项主语限 IRI / 空白节点）；壳内数值已展为 typed literal
  assert_eq(
    quads[1].object,
    @moonttl.Term::TripleTerm(
      @moonttl.Triple::new(
        @moonttl.Term::Iri("http://e/q"),
        @moonttl.Term::Iri("http://e/y"),
        @moonttl.Term::TripleTerm(
          @moonttl.Triple::new(
            @moonttl.Term::Iri("http://e/x"),
            @moonttl.Term::Iri("http://e/z"),
            @moonttl.Term::Literal(
              @moonttl.Literal::typed(value="1", datatype=xsd("integer")),
            ),
          ),
        ),
      ),
    ),
  )
  assert_roundtrip("triple terms", quads)
  // 壳内字面量用前缀名数据类型：数据类型随 @prefix 展开（管线的 `^^` 扫描曾把壳尾
  // ` )>` 并进字面量出坏壳，且数据类型不展开——门面此处的结构化读数即验收面）
  let typed = @moonttl.parse_turtle(
    "@prefix : <http://e/> .\n:t :p <<( :a :b \"o\"^^:T )>> .\n",
  )
  assert_eq(
    typed[0].object,
    @moonttl.Term::TripleTerm(
      @moonttl.Triple::new(
        @moonttl.Term::Iri("http://e/a"),
        @moonttl.Term::Iri("http://e/b"),
        @moonttl.Term::Literal(
          @moonttl.Literal::typed(value="o", datatype="http://e/T"),
        ),
      ),
    ),
  )
  assert_roundtrip("triple term typed literal", typed)
}

///|
test "门面: TriG 命名图（IRI / 空白节点）与默认图" {
  let quads = @moonttl.parse_trig(
    "<http://e/s> <http://e/p> <http://e/o> .\n" +
    "<http://e/g> { <http://e/s2> <http://e/p2> <http://e/o2> . }\n" +
    "_:bg { <http://e/s3> <http://e/p3> <http://e/o3> . }\n",
  )
  assert_eq(quads.length(), 3)
  assert_eq(quads[0].graph, None)
  assert_eq(quads[1].graph, Some(@moonttl.Term::Iri("http://e/g")))
  assert_eq(quads[2].graph, Some(@moonttl.Term::BlankNode("bg")))
  assert_roundtrip("trig graphs", quads)
}

///|
test "门面: N-Triples / N-Quads（图名拒收 / 空白节点 / UTF-8 直出）" {
  let quads = @moonttl.parse_nquads(
    "<http://e/s> <http://e/p> \"中文\"@zh <http://e/g> .\n_:b <http://e/p> _:o .\n",
  )
  assert_eq(quads.length(), 2)
  assert_eq(
    quads[0].object,
    @moonttl.Term::Literal(
      @moonttl.Literal::lang(value="中文", language="zh"),
    ),
  )
  assert_eq(quads[1].subject, @moonttl.Term::BlankNode("b"))
  assert_eq(quads[1].object, @moonttl.Term::BlankNode("o"))
  assert_eq(quads[1].graph, None)
  assert_eq(
    @moonttl.parse_ntriples("<http://e/s> <http://e/p> <http://e/o> .\n").length(),
    1,
  )
  // N-Triples 档出现图名 = 报错（无损保证）；N-Quads 档同文档放行
  let _ = parse_error_of(
    "<http://e/s> <http://e/p> <http://e/o> <http://e/g> .\n",
    @moonttl.Syntax::NTriples,
  )
  assert_eq(
    @moonttl.parse_nquads(
      "<http://e/s> <http://e/p> <http://e/o> <http://e/g> .\n",
    ).length(),
    1,
  )
  assert_roundtrip("nquads", quads)
}

///|
test "门面: N3 变量落 Variable；公式词项超出模型即报诊断" {
  let quads = @moonttl.parse_n3("@prefix : <http://e/> .\n?s :p :o .\n")
  assert_eq(quads.length(), 1)
  assert_eq(quads[0].subject, @moonttl.Term::Variable("s"))
  assert_roundtrip("n3 variable", quads)
  let issues = @moonttl.check(
    "{ ?s :p :o } => { ?s :q :o } .",
    syntax=@moonttl.Syntax::N3,
  )
  assert_true(issues.length() > 0)
}

///|
test "门面: 解析错带 1 基行列（短串裸换行 / 未声明前缀 / 相对 IRI 无 base）" {
  // 短串裸换行：定位到违例字节本身（第 2 行第 9 列）
  let err = parse_error_of(
    "@prefix : <http://e/> .\n:s :p \"a\nb\" .\n",
    @moonttl.Syntax::Turtle,
  )
  assert_eq(
    err,
    @moonttl.MoonttlError::Parse(
      message="Raw line break in short string literal",
      line=2,
      column=9,
      offset=32,
    ),
  )
  // 组装层轻验错 = token 级定位（严格档 span）
  let undeclared = parse_error_of(
    "<http://e/s> <http://e/p> ex:missing .\n",
    @moonttl.Syntax::Turtle,
  )
  // PrefName token 自冒号起（`ex` 是独立词元）——列落在 `:` 上
  assert_eq(undeclared.to_string(), "line 1, column 27: Undeclared prefix")
  // 物化层深验错无位置：回落所属语句起点
  let relative = parse_error_of(
    "<http://e/s> <http://e/p> </rel> .\n",
    @moonttl.Syntax::Turtle,
  )
  assert_eq(
    relative.to_string(),
    "line 1, column 1: Relative IRI with no in-scope @base",
  )
  // 外部 base 兜底相对 IRI
  assert_eq(
    @moonttl.parse_turtle(
      "<http://e/s> <http://e/p> </rel> .",
      base="http://e/base/",
    ).length(),
    1,
  )
}

///|
test "门面: check 收齐全部诊断并按偏移排序；合法文档零诊断" {
  // 未声明前缀用 `ex:`（空前缀 `:` 已声明）；深验错回落语句起点
  let issues = @moonttl.check(
    "@prefix : <http://e/> .\n:s :p \"a\nb\" .\n:s :q ex:missing .\n:s :r [\n",
  )
  assert_eq(issue_texts(issues), [
    "line 2, column 9: Raw line break in short string literal", "line 4, column 7: Undeclared prefix",
    // 字面量里的裸 LF 本身算一行（编辑器视角）：`[` 落第 5 行第 7 列
     "line 5, column 7: Incomplete triple at end of input",
  ])
  assert_eq(@moonttl.check("@prefix : <http://e/> .\n:s :p :o .\n").length(), 0)
}

///|
test "门面: format 展开形（N-Triples / Turtle / N3）与人读形逐字节钉" {
  let quads = @moonttl.parse_turtle(
    "@prefix ex: <http://e/> .\nex:s ex:p ex:o ; ex:q \"v\" .\n",
  )
  let expanded = "<http://e/s> <http://e/p> <http://e/o> .\n<http://e/s> <http://e/q> \"v\" .\n"
  assert_eq(@moonttl.format(quads, syntax=@moonttl.Syntax::NTriples), expanded)
  assert_eq(@moonttl.format(quads, syntax=@moonttl.Syntax::Turtle), expanded)
  assert_eq(@moonttl.format(quads, syntax=@moonttl.Syntax::N3), expanded)
  assert_eq(
    @moonttl.format(
      quads,
      syntax=@moonttl.Syntax::Turtle,
      prefixes=[("ex", "http://e/")],
      pretty=true,
    ),
    "@prefix ex: <http://e/> .\n\nex:s ex:p ex:o ;\n    ex:q \"v\" .\n",
  )
  // 人读形（TurtlePrettySerializer 版式契约）：bnode 内联——糖只许块内末谓词位
  let inlined = @moonttl.parse_turtle(
    "@prefix ex: <http://e/> .\nex:s ex:part [ ex:name \"Ann\" ] .\n",
  )
  assert_eq(
    @moonttl.format(
      inlined,
      syntax=@moonttl.Syntax::Turtle,
      prefixes=[("ex", "http://e/")],
      pretty=true,
    ),
    "@prefix ex: <http://e/> .\n\nex:s ex:part [\n    ex:name \"Ann\"\n] .\n",
  )
  assert_roundtrip("pretty inline", inlined)
  // 集合糖 + rdf:type → a；词项词形原样（数字糖不回缩，仍是 typed literal 词形）
  let sugared = @moonttl.parse_turtle(
    "@prefix ex: <http://e/> .\nex:s a ex:C ; ex:zlist (1 2) .\n",
  )
  assert_eq(
    @moonttl.format(
      sugared,
      syntax=@moonttl.Syntax::Turtle,
      prefixes=[("ex", "http://e/")],
      pretty=true,
    ),
    "@prefix ex: <http://e/> .\n\nex:s a ex:C ;\n    ex:zlist ( \"1\"^^<http://www.w3.org/2001/XMLSchema#integer> \"2\"^^<http://www.w3.org/2001/XMLSchema#integer> ) .\n",
  )
  assert_roundtrip("pretty sugar", sugared)
  // 非末谓词位的结构宾语降级标签块（合成标签 `_:genid<开括偏移>` + 独立主语块）；
  // 末谓词位的集合照常吃糖
  let labelled = @moonttl.parse_turtle(
    "@prefix ex: <http://e/> .\n" +
    "ex:s ex:knows [ ex:name \"Ann\" ] ; ex:list (1) .\n",
  )
  assert_eq(
    @moonttl.format(
      labelled,
      syntax=@moonttl.Syntax::Turtle,
      prefixes=[("ex", "http://e/")],
      pretty=true,
    ),
    "@prefix ex: <http://e/> .\n\nex:s ex:knows _:genid40 ;\n    ex:list ( \"1\"^^<http://www.w3.org/2001/XMLSchema#integer> ) .\n\n_:genid40 ex:name \"Ann\" .\n",
  )
  assert_roundtrip("pretty labelled", labelled)
}

///|
test "门面: format 非法词项不静默降级" {
  let subject = @moonttl.Term::Iri("http://e/s")
  let predicate = @moonttl.Term::Iri("http://e/p")
  let one = fn(object : @moonttl.Term) -> Array[@moonttl.Quad] {
    [@moonttl.Quad::new(subject~, predicate~, object~)]
  }
  let rejected = fn(
    quads : Array[@moonttl.Quad],
    syntax : @moonttl.Syntax,
  ) -> Bool {
    let outcome : Result[Bool, Unit] = try {
      let _ = @moonttl.format(quads, syntax~)
      Ok(false)
    } catch {
      _ => Err(())
    }
    match outcome {
      Ok(flag) => flag
      Err(_) => true
    }
  }
  // IRI 体禁字符 / 裸 <> / 空 IRI / 相对 IRI
  assert_true(
    rejected(one(@moonttl.Term::Iri("http://e/a b")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    rejected(one(@moonttl.Term::Iri("http://e/a<b")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    rejected(one(@moonttl.Term::Iri("http://e/a\"b")), @moonttl.Syntax::Turtle),
  )
  assert_true(rejected(one(@moonttl.Term::Iri("")), @moonttl.Syntax::Turtle))
  assert_true(
    rejected(one(@moonttl.Term::Iri("relative")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    !rejected(one(@moonttl.Term::Iri("http://e/é")), @moonttl.Syntax::Turtle),
  )
  // 空白节点标签：BLANK_NODE_LABEL 全量（首字符 / 体部码点域 / 尾点 / 空）
  assert_true(
    rejected(
      one(@moonttl.Term::BlankNode("bad label")),
      @moonttl.Syntax::Turtle,
    ),
  )
  assert_true(
    rejected(one(@moonttl.Term::BlankNode("bad.")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    rejected(one(@moonttl.Term::BlankNode("-bad")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    rejected(one(@moonttl.Term::BlankNode("")), @moonttl.Syntax::Turtle),
  )
  // 数字起头 / 中缀点 / 下划线合法（W3C BLANK_NODE_LABEL）
  assert_true(
    !rejected(one(@moonttl.Term::BlankNode("1ok")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    !rejected(one(@moonttl.Term::BlankNode("a.b")), @moonttl.Syntax::Turtle),
  )
  assert_true(
    !rejected(one(@moonttl.Term::BlankNode("_x")), @moonttl.Syntax::Turtle),
  )
  // 语言标签 / 方向无标签 / 数据类型须绝对 IRI
  assert_true(
    rejected(
      one(
        @moonttl.Term::Literal(
          @moonttl.Literal::lang(value="v", language="not a tag"),
        ),
      ),
      @moonttl.Syntax::Turtle,
    ),
  )
  let direction_only : @moonttl.Literal = {
    value: "v",
    datatype: @moonttl.rdf_dir_lang_string,
    language: None,
    direction: Some(@moonttl.BaseDirection::Ltr),
  }
  assert_true(
    rejected(
      one(@moonttl.Term::Literal(direction_only)),
      @moonttl.Syntax::Turtle,
    ),
  )
  assert_true(
    rejected(
      one(
        @moonttl.Term::Literal(@moonttl.Literal::typed(value="1", datatype="T")),
      ),
      @moonttl.Syntax::Turtle,
    ),
  )
  // 谓语位须 IRI；图名位须 IRI / 空白节点
  assert_true(
    rejected(
      [
        @moonttl.Quad::new(
          subject~,
          predicate=@moonttl.Term::Literal(@moonttl.Literal::new("x")),
          object=@moonttl.Term::Iri("http://e/o"),
        ),
      ],
      @moonttl.Syntax::Turtle,
    ),
  )
  assert_true(
    rejected(
      [
        @moonttl.Quad::new(
          subject~,
          predicate~,
          object=@moonttl.Term::Iri("http://e/o"),
          graph=Some(@moonttl.Term::Literal(@moonttl.Literal::new("g"))),
        ),
      ],
      @moonttl.Syntax::TriG,
    ),
  )
  // 变量名（VARNAME）
  assert_true(
    rejected(
      [
        @moonttl.Quad::new(
          subject=@moonttl.Term::Variable("bad name"),
          predicate~,
          object=@moonttl.Term::Iri("http://e/o"),
        ),
      ],
      @moonttl.Syntax::N3,
    ),
  )
  // N-Triples 档不收图名；人读形只对 Turtle / TriG 开放
  let named : Array[@moonttl.Quad] = [
    @moonttl.Quad::new(
      subject~,
      predicate~,
      object=@moonttl.Term::Iri("http://e/o"),
      graph=Some(@moonttl.Term::Iri("http://e/g")),
    ),
  ]
  assert_true(rejected(named, @moonttl.Syntax::NTriples))
  assert_true(!rejected(named, @moonttl.Syntax::NQuads))
  let pretty_rejected = {
    let outcome : Result[Bool, Unit] = try {
      let _ = @moonttl.format(
        named,
        syntax=@moonttl.Syntax::NQuads,
        pretty=true,
      )
      Ok(false)
    } catch {
      _ => Err(())
    }
    match outcome {
      Ok(flag) => flag
      Err(_) => true
    }
  }
  assert_true(pretty_rejected)
  // 合法样本放行
  assert_true(
    !rejected(one(@moonttl.Term::Iri("http://e/o")), @moonttl.Syntax::Turtle),
  )
  // 词形重编往返：控制符 / 引号 / 反斜杠 / 非 BMP 码点
  let tricky = @moonttl.Literal::new("a\nb\t\"\\\u{1F600}\u{4E2D}")
  let reparsed = @moonttl.parse_turtle(
    @moonttl.format(
      one(@moonttl.Term::Literal(tricky)),
      syntax=@moonttl.Syntax::Turtle,
    ),
  )
  assert_eq(reparsed.length(), 1)
  assert_eq(reparsed[0].object, @moonttl.Term::Literal(tricky))
}
