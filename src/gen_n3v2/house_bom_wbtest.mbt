// ===== house BOM 套件正例（拍3，2026-12-04）=====
// 同 gen_nquads/house_bom_wbtest.mbt 头注（规范沉默 / 宽 intake / 位置 0 律
// / 罐落 .rdf-tests/house/bom/，W3C 镜像与 parser_index.tsv 名单零触碰）。
// n3v2 全链 = N3Engine → N3SliceParser → N3Materializer（base_fallback
// 套件口径）；词法器经 N3LexerAdapter 包 @nquads.Lexermoon——咽喉同修点。

///|
/// n3 头 BOM 罐：全链零错 + quad 数钉 + 线形逐字节钉（前缀展开正确）。
async test "house BOM: n3 头 BOM 全链正例" {
  let data = @fs.read_file(".rdf-tests/house/bom/bom_prefix.n3")
    .binary()
    .to_array()
  let sec = data[:]
  let engine = N3Engine::from_bytes(data)
  let slice = N3SliceParser::new(engine, sec)
  let (spans, perrs) = slice.parse_all()
  assert_eq(perrs.length(), 0)
  let mat = N3Materializer::new(
    sec,
    slice.engine.ctx.prefixes,
    bases=slice.engine.ctx.bases,
    base_fallback=Some("https://example.org/house/bom_prefix.n3"),
  )
  let (emits, merrs) = mat.materialize_all(spans)
  assert_eq(merrs.length(), 0)
  assert_eq(emits.length(), 1)
  let text = @nquads.Serializer::new(format=@nquads.SerializeFormat::Quad).serialize_all(
    emits,
  ) catch {
    e => {
      assert_eq("serialize-error", e.to_string())
      ""
    }
  }
  assert_eq(
    text, "<http://example.org/s> <http://example.org/p> <http://example.org/o> .\n",
  )
}

///|
/// 位置 0 律负罐：@prefix 指令句点后直贴 BOM（非 WS 位）照旧拒——链上任一
/// 环报错即成立。
async test "house BOM: 位置 0 律负罐（n3 中部 BOM 拒）" {
  let data = @fs.read_file(".rdf-tests/house/bom/bom_mid.n3")
    .binary()
    .to_array()
  let sec = data[:]
  let engine = N3Engine::from_bytes(data)
  let slice = N3SliceParser::new(engine, sec)
  let (spans, perrs) = slice.parse_all()
  let mat = N3Materializer::new(
    sec,
    slice.engine.ctx.prefixes,
    bases=slice.engine.ctx.bases,
    base_fallback=Some("https://example.org/house/bom_mid.n3"),
  )
  let (_, merrs) = mat.materialize_all(spans)
  assert_true(perrs.length() + merrs.length() > 0)
}
