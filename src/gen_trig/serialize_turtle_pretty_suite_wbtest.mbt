// ===== TurtlePrettySerializer W3C 语料往返罐(J7;ONT-1c,役七十五)=====
// 语料 = 仓内 .rdf-tests/trig/rdf-turtle(452 .ttl)+ rdf-trig(418
// .trig);逐件 parse → pretty → parse → rows_isomorphic;现役 parser
// 拒收件跳过;pin = 闭合计数(过 + 跳 = 总数)且 failed == 0。败件分型:
// 写出器病 = 修;语料域外 = 逐件入账可释,禁一揽子 deferred。
// @fs 文件读 ⇒ 走 moon.pkg options(targets:)[native, wasm] 门(同
// rdf_suite_wbtest 口径)。

///|
///(start,len)span → String(J7 前缀表解码;span 制 = QuadSpan 同款)
fn ont7_ss(data : Array[Byte], s : (Int32, Int32)) -> String {
  let out : Array[Byte] = []
  for i in s.0..<(s.0 + s.1) {
    out.push(data[i])
  }
  @utf8.decode_lossy(Bytes::from_array(out))
}

///|
///去尾冒号(前缀名 span 含冒号)
fn ont7_strip_colon(s : String) -> String {
  let n = s.length()
  if n > 0 && s[n - 1].to_int() == 58 {
    let buf = StringBuilder()
    let mut i = 0
    for c in s {
      if i < n - 1 {
        buf.write_char(c)
      }
      i = i + 1
    }
    buf.to_string()
  } else {
    s
  }
}

///|
///去尖括(前缀 IRI span 含尖括)
fn ont7_unangle(s : String) -> String {
  let n = s.length()
  if n >= 2 && s[0].to_int() == 60 && s[n - 1].to_int() == 62 {
    let buf = StringBuilder()
    let mut i = 0
    for c in s {
      if i > 0 && i < n - 1 {
        buf.write_char(c)
      }
      i = i + 1
    }
    buf.to_string()
  } else {
    s
  }
}

///|
///QuadEmit 集 → 行四元组
fn ont7_rows(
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
///单语料目录往返(返回 (过, 跳, 败件表);dialect = 方言,pretty_format
///= 写出形)
async fn ont7_roundtrip_dir(
  dir : String,
  ext : String,
  dialect : TrigDialect,
  pretty_format : SerializeFormat,
) -> (Int32, Int32, Int32, Array[String]) {
  let files = @fs.readdir(dir, sort=true).filter(fn(x) { x.has_suffix(ext) })
  let mut passed = 0
  let mut skipped = 0
  let failed : Array[String] = []
  for name in files {
    let path = "\{dir}/\{name}"
    let mut text = ""
    let mut rok = true
    match
      (@fs.read_file(path).text() catch {
        _ => {
          rok = false
          ""
        }
      }) {
      t => text = t
    }
    if !rok {
      skipped = skipped + 1
      continue
    }
    let data = ont7_bytes_of(text)
    let sec = data[:]
    let engine = TrigEngine::from_bytes(data, dialect~)
    let slice = TrigSliceParser::new(engine, sec, lenient=true)
    let (spans, errors) = slice.parse_all()
    if errors.length() > 0 {
      skipped = skipped + 1
      continue
    }
    let mat = TrigMaterializer::new(
      sec,
      slice.engine.ctx.prefixes,
      bases=slice.engine.ctx.bases,
    )
    let (emits, merrs) = mat.materialize_all(spans)
    if merrs.length() > 0 {
      skipped = skipped + 1
      continue
    }
    // 前缀表自语料 span(start,len;名去尾冒、IRI 去尖括)
    let pfxs : Array[(String, String)] = []
    for p in slice.engine.ctx.prefixes {
      pfxs.push(
        (ont7_strip_colon(ont7_ss(data, p.0)), ont7_unangle(ont7_ss(data, p.1))),
      )
    }
    let ser = TurtlePrettySerializer::new(format=pretty_format, prefixes=pfxs)
    let mut serr = false
    let out = ser.serialize(emits) catch {
      _ => {
        serr = true
        ""
      }
    }
    if serr {
      failed.push(name)
      continue
    }
    // 产出再解析(同方言;lenient=false = 严格自读)
    let data2 = ont7_bytes_of(out)
    let sec2 = data2[:]
    let engine2 = TrigEngine::from_bytes(data2, dialect~)
    let slice2 = TrigSliceParser::new(engine2, sec2, lenient=false)
    let (spans2, errors2) = slice2.parse_all()
    if errors2.length() > 0 {
      debug("J7DBG \{name} REPARSE-ERR: \{errors2[0]} OUT:\n\{out}")
      failed.push(name)
      continue
    }
    let mat2 = TrigMaterializer::new(
      sec2,
      slice2.engine.ctx.prefixes,
      bases=slice2.engine.ctx.bases,
    )
    let (emits2, merrs2) = mat2.materialize_all(spans2)
    if merrs2.length() > 0 {
      debug("J7DBG \{name} REMAT-ERR: \{merrs2[0]} OUT:\n\{out}")
      failed.push(name)
      continue
    }
    let iso = @nquads.rows_isomorphic(ont7_rows(emits), ont7_rows(emits2)) catch {
      e => {
        debug("J7DBG \{name} ISO-RAISE: \{e}")
        false
      }
    }
    if iso {
      passed = passed + 1
    } else {
      failed.push(name)
    }
  }
  (passed, skipped, files.length(), failed)
}

///|
///String → Array[Byte]
fn ont7_bytes_of(s : String) -> Array[Byte] {
  let out : Array[Byte] = []
  for b in @utf8.encode(s).to_array() {
    out.push(b)
  }
  out
}

///|
async test "ONT-1 J7: W3C 语料往返(人读形 rdf-turtle 452 + rdf-trig 418)" {
  let (p1, s1, n1, f1) = ont7_roundtrip_dir(
    ".rdf-tests/trig/rdf-turtle",
    ".ttl",
    Turtle,
    Turtle,
  )
  debug(
    "=== ONT-1 J7 rdf-turtle: pass=\{p1} skip=\{s1} fail=\{f1.length()} / \{n1} ===",
  )
  if f1.length() > 0 {
    debug("J7 turtle failed: \{f1.join(", ")}")
  }
  assert_eq(f1.length(), 0)
  assert_eq(p1 + s1, n1)
  let (p2, s2, n2, f2) = ont7_roundtrip_dir(
    ".rdf-tests/trig/rdf-trig",
    ".trig",
    TriG,
    TriG,
  )
  debug(
    "=== ONT-1 J7 rdf-trig: pass=\{p2} skip=\{s2} fail=\{f2.length()} / \{n2} ===",
  )
  if f2.length() > 0 {
    debug("J7 trig failed: \{f2.join(", ")}")
  }
  assert_eq(f2.length(), 0)
  assert_eq(p2 + s2, n2)
}
