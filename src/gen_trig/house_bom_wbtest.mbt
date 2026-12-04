// ===== house BOM 套件正例（拍3，2026-12-04）=====
// 同 gen_nquads/house_bom_wbtest.mbt 头注（规范沉默 / 宽 intake / 位置 0 律
// / 罐落 .rdf-tests/house/bom/，W3C 镜像零触碰）。trig 族全链 = 引擎（方言
// 开关）→ TrigSliceParser → TrigMaterializer（base_fallback 套件口径）。

///|
/// ttl/trig 头 BOM 罐：全链零错 + quad 数钉（ttl=1；trig 图块内 1）。
async test "house BOM: ttl/trig 头 BOM 全链正例" {
  let dir = ".rdf-tests/house/bom"
  for
    pair in [
      (
        "bom_prefix.ttl",
        TrigDialect::Turtle,
        "<http://example.org/s> <http://example.org/p> <http://example.org/o> .\n",
      ),
      (
        "bom_prefix.trig",
        TrigDialect::TriG,
        "<http://example.org/s> <http://example.org/p> <http://example.org/o> <http://example.org/g> .\n",
      ),
    ] {
    let (name, dialect, want_line) = pair
    let data = @fs.read_file("\{dir}/\{name}").binary().to_array()
    let sec = data[:]
    let engine = TrigEngine::from_bytes(data, dialect~)
    let slice = TrigSliceParser::new(engine, sec, lenient=true)
    let (spans, perrs) = slice.parse_all()
    assert_eq(perrs.length(), 0)
    let mat = TrigMaterializer::new(
      sec,
      slice.engine.ctx.prefixes,
      bases=slice.engine.ctx.bases,
      base_fallback=Some("https://example.org/house/\{name}"),
    )
    let (emits, merrs) = mat.materialize_all(spans)
    assert_eq(merrs.length(), 0)
    assert_eq(emits.length(), 1)
    // 线形逐字节钉：前缀展开正确（span 切片过 BOM 无损；trig 罐带图位=四项线）
    let text = @nquads.Serializer::new(format=@nquads.SerializeFormat::Quad).serialize_all(
      emits,
    ) catch {
      e => {
        assert_eq("serialize-error", e.to_string())
        ""
      }
    }
    assert_eq(text, want_line)
  }
}

///|
/// 空档罐：BOM-only 文档（turtleDoc ::= statement* 零语句合法）→ 零错零 quad。
async test "house BOM: BOM-only 空档正例" {
  let data = @fs.read_file(".rdf-tests/house/bom/bom_only.ttl")
    .binary()
    .to_array()
  let engine = TrigEngine::from_bytes(data, dialect=Turtle)
  let slice = TrigSliceParser::new(engine, data[:], lenient=true)
  let (spans, perrs) = slice.parse_all()
  assert_eq(perrs.length(), 0)
  assert_eq(spans.length(), 0)
}

///|
/// 位置 0 律负罐：@prefix 指令句点后直贴 BOM（非 WS 位）照旧拒——链上任一
/// 环报错即成立。
async test "house BOM: 位置 0 律负罐（ttl 中部 BOM 拒）" {
  let data = @fs.read_file(".rdf-tests/house/bom/bom_mid.ttl")
    .binary()
    .to_array()
  let engine = TrigEngine::from_bytes(data, dialect=Turtle)
  let slice = TrigSliceParser::new(engine, data[:], lenient=true)
  let (spans, perrs) = slice.parse_all()
  let mat = TrigMaterializer::new(
    data[:],
    slice.engine.ctx.prefixes,
    bases=slice.engine.ctx.bases,
    base_fallback=Some("https://example.org/house/bom_mid.ttl"),
  )
  let (_, merrs) = mat.materialize_all(spans)
  assert_true(perrs.length() + merrs.length() > 0)
}
