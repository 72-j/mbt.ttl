///|
/// 合法化通道测试（ADR-NQ-013）——三壳归一 + 内容转义 + 直通不变 + 往返幂等。
/// 表驱动：源 span 文本 → 期望字面量输出文本（行形 = s p 期望 .）
test "合法化: 三壳归一 + 内容转义(ADR-NQ-013)" {
  let subj = @utf8.encode("<http://e.org/s>").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  // (源 span, 期望字面量)
  let cases : Array[(String, String)] = [
    ("'''x'y'''", "\"x'y\""), // LONG1 壳
    ("\"\"\"x\"\"\"", "\"x\""), // LONG2 壳
    ("\"\"\"a\"b\"\"\"", "\"a\\\"b\""), // LONG2 内容 raw " → 转义
    ("'a\\'b'", "\"a'b\""), // 单 ' 壳 + Turtle-only \' 转义对去反斜杠
    ("'a\"b'", "\"a\\\"b\""), // ' 壳内容 raw " → 转义（壳化后劈裂防护）
    ("\"\"\"a\nb\"\"\"", "\"a\\nb\""), // LONG2 裸 LF → 转义（行结构保住）
    ("\"\"\"a\r\nb\"\"\"", "\"a\\r\\nb\""), // LONG2 裸 CR/LF → 转义
    ("\"a\\'b\"", "\"a'b\""), // `"` 壳内 Turtle-only \' 同律
    ("\"\"\"\\U0001F600\"\"\"", "\"\\U0001F600\""), // UCHAR 转义对原样保真
    ("\"\"\"x\"\"\"@en", "\"x\"@en"), // 后缀（langtag）原样
    ("'''x'''^^<http://e/dt>", "\"x\"^^<http://e/dt>"), // 后缀（datatype）原样
    ("\"\"", "\"\""), // 空字面量：免触发直通（LONG2 误判防护）
    ("\"\"@en", "\"\"@en"), // 空字面量 + 后缀：免触发直通
    ("\"x\"", "\"x\""), // 合法单壳：免触发直通
  ]
  for case in cases {
    let (src, want_lit) = case
    let obj = @utf8.encode(src).to_array()
    let quad : QuadEmit = {
      s_kind: TermKind::Iri,
      s_view: subj[:],
      predicate: pred[:],
      o_kind: TermKind::Literal,
      o_view: obj[:],
      g_kind: TermKind::DefaultGraph,
      g_view: pred[0:0],
    }
    let out = Serializer::new(format=Quad).serialize(quad)
    let want = "<http://e.org/s> <http://e.org/p> \{want_lit} .\n"
    assert_eq(out, want)
  }
}

///|
/// 往返幂等：合法化输出必须能被自家 N-Quads 引擎重解析，且再序列化同线
///（round-trip 不变量在合法化通道下的保持）
test "合法化: 输出重解析往返幂等" {
  let subj = @utf8.encode("<http://e.org/s>").to_array()
  let pred = @utf8.encode("<http://e.org/p>").to_array()
  let obj = @utf8.encode("\"\"\"a\nb\"\"\"").to_array()
  let quad : QuadEmit = {
    s_kind: TermKind::Iri,
    s_view: subj[:],
    predicate: pred[:],
    o_kind: TermKind::Literal,
    o_view: obj[:],
    g_kind: TermKind::DefaultGraph,
    g_view: pred[0:0],
  }
  let line1 = Serializer::new(format=Quad).serialize(quad)
  // 重解析（N-Quads 管线）
  let bytes = @utf8.encode(line1).to_array()
  let engine = NQuadsEngine::from_bytes(bytes)
  let parser = SliceParser::new(engine, bytes[:])
  let (spans, perrs) = parser.parse_all()
  assert_eq(perrs.length(), 0)
  let (quads, merrs) = materialize_all(spans)
  assert_eq(merrs.length(), 0)
  assert_eq(quads.length(), 1)
  let line2 = Serializer::new(format=Quad).serialize_all(quads)
  assert_eq(line2, line1)
}
