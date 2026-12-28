// ===== 门面数据模型：结构化词项（自有字符串，不借用输入缓冲）=====
// 口径：解析产物一律落到本模型——IRI 已按 @prefix / @base 展开、字面量转义已解码、
// 数值与布尔已由物化层展为带数据类型的字面量；格式化入口只吃本模型。
// 与 gen_nquads 的零拷贝 QuadEmit（序列化文本视图）是两个角：QuadEmit 服务内部
// 管线与字节保真回写，本模型服务"拿到 RDF 数据就去做别的事"的消费方。

///|
/// 文本基方向（RDF 1.2 方向性语言标签字面量，如 `"chat"@en--ltr`）
pub using @nquads {type BaseDirection}

///|
/// `http://www.w3.org/2001/XMLSchema#string`——简单字面量的数据类型
pub let xsd_string : String = "http://www.w3.org/2001/XMLSchema#string"

///|
/// `http://www.w3.org/1999/02/22-rdf-syntax-ns#langString`——语言标签字面量的数据类型
pub let rdf_lang_string : String = "http://www.w3.org/1999/02/22-rdf-syntax-ns#langString"

///|
/// `http://www.w3.org/1999/02/22-rdf-syntax-ns#dirLangString`——方向性语言标签字面量的数据类型
pub let rdf_dir_lang_string : String = "http://www.w3.org/1999/02/22-rdf-syntax-ns#dirLangString"

///|
/// RDF 词项
#derive(Eq, Debug, ToJson)
pub(all) enum Term {
  Iri(String) // 绝对 IRI（尖括号已剥，相对引用已按 base 解析）
  BlankNode(String) // 空白节点标签（不含 `_:`；文档内唯一，跨文档不保证）
  Literal(Literal)
  TripleTerm(Triple) // RDF 1.2 引用三元组词项 `<< s p o >>`
  Variable(String) // N3 变量名（不含 `?`；仅 `parse_n3` 产出）
}

///|
/// 三元组；亦作 RDF 1.2 引用三元组词项的载体
#derive(Eq, Debug, ToJson)
pub(all) struct Triple {
  subject : Term
  predicate : Term
  object : Term
}

///|
/// 四元组（图名位可为 IRI / 空白节点；`None` = 默认图）
#derive(Eq, Debug, ToJson)
pub(all) struct Quad {
  subject : Term
  predicate : Term
  object : Term
  graph : Term?
}

///|
/// 字面量（`datatype` 恒在位：简单字面量 = `xsd:string`）
#derive(Eq, Debug, ToJson)
pub(all) struct Literal {
  value : String // 词形（转义已解码）
  datatype : String // 数据类型 IRI
  language : String? // 语言标签（BCP 47，原样大小写）
  direction : BaseDirection? // 基方向（RDF 1.2；须 `language` 在场）
}

///|
/// 构造三元组
pub fn Triple::new(subject : Term, predicate : Term, object : Term) -> Triple {
  { subject, predicate, object, }
}

///|
/// 构造四元组（`graph` 缺省 = 默认图）
pub fn Quad::new(
  subject~ : Term,
  predicate~ : Term,
  object~ : Term,
  graph~ : Term? = None,
) -> Quad {
  { subject, predicate, object, graph, }
}

///|
/// 简单字面量（数据类型 `xsd:string`，无后缀写出）
pub fn Literal::new(value : String) -> Literal {
  { value, datatype: xsd_string, language: None, direction: None, }
}

///|
/// 带数据类型的字面量；`datatype` 为 `xsd:string` 时等价于简单字面量
pub fn Literal::typed(value~ : String, datatype~ : String) -> Literal {
  { value, datatype, language: None, direction: None, }
}

///|
/// 语言标签字面量（RDF 1.2 可带基方向；此时数据类型为 `rdf:dirLangString`，
/// 否则 `rdf:langString`）
pub fn Literal::lang(
  value~ : String,
  language~ : String,
  direction~ : BaseDirection? = None,
) -> Literal {
  let datatype = match direction {
    Some(_) => rdf_dir_lang_string
    None => rdf_lang_string
  }
  { value, datatype, language: Some(language), direction, }
}
