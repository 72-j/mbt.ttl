///| corpus_probe——语料先行役探针:任意方言文件 → 解析+物化 → N-Quads 线形。
/// 用法: corpus_probe <file> <dialect: nq|nt|ttl|trig|n3>
/// stdout = N-Quads 线(Serializer Quad 形);stderr = 计数/错误面。
/// 退出码: 0 全绿 / 2 用法错 / 3 解析·物化错(仍输出已解析计数)。
/// 役内工具面(语料判别力审计用),不入 CHANGELOG;役末随判词定去留。

///|
priv enum ProbeDialect {
  NQ
  Family(@trig.TrigDialect)
  N3V2
}

///|
/// 相对径 → 绝对径(base_fallback 要 file:// 绝对形;驱动侧恒传绝对,此为冒烟兜底)。
fn abspath(path : String) -> String {
  if path.length() > 0 && path[0] == 47 {
    return path
  }
  match @env.current_dir() {
    Some(dir) => "\{dir}/\{path}"
    None => path
  }
}

///|
/// 方言词 → 引擎路径参数。n3v2 = 专职 N3 引擎(gen_n3v2,N3Tests 消费者);
/// n3 = gen_trig 族内方言档(子集面,选面裁定见役卷)。
fn dialect_of(word : String) -> ProbeDialect? {
  match word {
    "nq" | "nquads" | "nt" | "ntriples" => Some(ProbeDialect::NQ)
    "ttl" | "turtle" => Some(ProbeDialect::Family(@trig.TrigDialect::Turtle))
    "trig" => Some(ProbeDialect::Family(@trig.TrigDialect::TriG))
    "n3" => Some(ProbeDialect::Family(@trig.TrigDialect::N3))
    "n3v2" => Some(ProbeDialect::N3V2)
    _ => None
  }
}

///|
/// 专职 N3 路径(n3tests_suite_wbtest 同形调用链:严格主判定 + 引擎 ctx 传物化)。
fn parse_n3v2(
  bytes : Array[Byte],
  file : String,
) -> Result[
  (Array[@nquads.QuadSpan]?, Array[@nquads.QuadEmit]),
  Array[@n3v2.ParseError],
] {
  let engine = @n3v2.N3Engine::from_bytes(bytes)
  let slice = @n3v2.N3SliceParser::new(engine, bytes[:])
  let (spans, errors) = slice.parse_all()
  if errors.length() > 0 {
    Err(errors)
  } else {
    let mat = @n3v2.N3Materializer::new(
      bytes[:],
      slice.prefixes(),
      bases=slice.bases(),
      base_fallback=Some("file://\{file}"),
    )
    let (quads, materialize_errors) = mat.materialize_all(spans)
    if materialize_errors.length() > 0 {
      Err(materialize_errors)
    } else {
      Ok((None, quads))
    }
  }
}

///|
/// N-Quads 路径(0.3.0 同形调用链)。canon 档要 spans(c14n 面入参),故双产物。
/// spans 载于 Some;family 路径 span 是 @trig.QuadSpan 异型,恒 None。
fn parse_nq(
  bytes : Array[Byte],
) -> Result[
  (Array[@nquads.QuadSpan]?, Array[@nquads.QuadEmit]),
  Array[@nquads.ParseError],
] {
  let engine = @nquads.NQuadsEngine::from_bytes(bytes)
  let parser = @nquads.SliceParser::new(engine, bytes[:])
  let (spans, errors) = parser.parse_all()
  if errors.length() > 0 {
    Err(errors)
  } else {
    let (quads, materialize_errors) = @nquads.materialize_all(spans)
    if materialize_errors.length() > 0 {
      Err(materialize_errors)
    } else {
      Ok((Some(spans), quads))
    }
  }
}

///|
/// Trig 族路径(Turtle/TriG/N3)。对齐 rdf_suite_wbtest 管线:lenient=true +
/// base_fallback=file://绝对径(rdflib publicID 缺省同律,相对 IRI 双侧同解)。
fn parse_family(
  bytes : Array[Byte],
  dialect : @trig.TrigDialect,
  file : String,
) -> Result[
  (Array[@nquads.QuadSpan]?, Array[@nquads.QuadEmit]),
  Array[@nquads.ParseError],
] {
  let engine = @trig.TrigEngine::from_bytes(bytes, dialect~)
  let parser = @trig.TrigSliceParser::new(engine, bytes[:], lenient=true)
  let (spans, errors) = parser.parse_all()
  if errors.length() > 0 {
    Err(errors)
  } else {
    let materializer = @trig.TrigMaterializer::new(
      bytes[:],
      parser.prefixes(),
      bases=parser.bases(),
      base_fallback=Some("file://\{file}"),
    )
    let (quads, materialize_errors) = materializer.materialize_all(spans)
    if materialize_errors.length() > 0 {
      Err(materialize_errors)
    } else {
      Ok((None, quads))
    }
  }
}

///|
/// 探针主体 → 状态码(0/2/3/4/5);码面同 ttl 命令面口径,经 stderr 行回传。
/// canon=true 走 canonical_document(值语义解码面)而非 Serializer(表面直通面);
/// c14n 面入参是 nquads 侧 spans,故仅 NQ 路径支持。
async fn probe(file : String, dialect : ProbeDialect, canon : Bool) -> Int32 {
  if canon {
    match dialect {
      ProbeDialect::Family(_) | ProbeDialect::N3V2 => {
        eprintln("canon mode: NQ path only")
        return 2
      }
      _ => ()
    }
  }
  let bytes = @fs.read_file(file).binary().to_array() catch {
      _ => {
        eprintln("read fail: \{file}")
        return 5
      }
    }
  let parsed = match dialect {
    ProbeDialect::NQ => parse_nq(bytes)
    ProbeDialect::Family(d) => parse_family(bytes, d, abspath(file))
    ProbeDialect::N3V2 => parse_n3v2(bytes, abspath(file))
  }
  match parsed {
    Err(errors) => {
      for e in errors {
        eprintln("parse error: \{e.to_string()}")
      }
      eprintln("QUADS 0 ERRORS \{errors.length()}")
      3
    }
    Ok((spans, quads)) => {
      // 主干 serialize_all / canonical_document 均 raise 形;
      // 失败臂经 return 直出(臂值发散形)
      let text = if canon {
        match spans {
          None => {
            eprintln("canon mode: spans unavailable for family path")
            return 2
          }
          Some(spans) =>
            @nquads.canonical_document(spans) catch {
              e => {
                eprintln("canonical error: \{e.to_string()}")
                return 4
              }
            }
        }
      } else {
        @nquads.Serializer::new(format=@nquads.SerializeFormat::Quad).serialize_all(
          quads,
        ) catch {
          e => {
            eprintln("serialize error: \{e.to_string()}")
            return 4
          }
        }
      }
      println(text)
      eprintln("QUADS \{quads.length()} ERRORS 0")
      0
    }
  }
}

///|
async fn main {
  let argv = @env.args()
  if argv.length() < 3 {
    eprintln("usage: corpus_probe <file> <nq|nt|ttl|trig|n3|n3v2> [canon]")
    return
  }
  let canon = argv.length() > 3 && argv[3] == "canon"
  match dialect_of(argv[2]) {
    None => eprintln("unknown dialect: \{argv[2]}")
    Some(dialect) => {
      let code = probe(argv[1], dialect, canon)
      eprintln("CODE \{code}")
    }
  }
}
