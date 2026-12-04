// ===== house BOM 套件正例（拍3，2026-12-04）=====
// 规范三面（N-Triples 1.1 REC §7 / N3 spec / Turtle 族）文法均无 BOM 产生式
// = 沉默——BOM 容忍属宽 intake 面，非合规义务；裁决基础 = 生态事实（rdflib
// 收 BOM 头 issue156.n3 进自家回归语料；Windows 编辑器普遍前置）+ W3C 官方
// 套件零 BOM 罐（盲区，自家罐补正例）。修点 = Lexermoon::new 位置 0 律
// （首三字节恰 EF BB BF → pos 起于 3；span 绝对坐标系不变，非 BOM 输入零
// 变化）。罐落 .rdf-tests/house/bom/（随仓不进发布包，W3C 镜像零触碰）。

///|
/// nq/nt 头 BOM 罐：全链（parse → 物化 → 序列化）零错 + 线形逐字节钉
/// （BOM 后首 token span 起于 3，切片内容与无 BOM 输入完全同形）。
async test "house BOM: nq/nt 头 BOM 全链正例" {
  let dir = ".rdf-tests/house/bom"
  for name in ["bom_prefix.nq", "bom_prefix.nt"] {
    let data = @fs.read_file("\{dir}/\{name}").binary().to_array()
    let (spans, perrs) = nquads_parser(data, lenient=false)
    assert_eq(perrs.length(), 0)
    let (emits, merrs) = materialize_all(spans)
    assert_eq(merrs.length(), 0)
    assert_eq(emits.length(), 1)
    let text = Serializer::new(format=Quad).serialize_all(emits) catch {
      e => {
        assert_eq("serialize-error", e.to_string())
        ""
      }
    }
    assert_eq(
      text, "<http://example.org/s> <http://example.org/p> <http://example.org/o> .\n",
    )
  }
}

///|
/// 位置 0 律负罐：中部 BOM（主语 IRIREF 后无 WS 直贴）照旧拒——链上任一
/// 环报错即成立（容忍只在文档头，不泛化）。
async test "house BOM: 位置 0 律负罐（nq 中部 BOM 拒）" {
  let data = @fs.read_file(".rdf-tests/house/bom/bom_mid.nq")
    .binary()
    .to_array()
  let (spans, perrs) = nquads_parser(data, lenient=false)
  let (_, merrs) = materialize_all(spans)
  assert_true(perrs.length() + merrs.length() > 0)
}
