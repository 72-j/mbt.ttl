// ===== 装配层（Assembly）：基础类型 =====
// Span / QuadSpan 由生成的 nquads.mbt（NQuadsEvent / NQuadsEffect）引用。
// 本文件即真实类型定义；文件存在即让生成器 CLI 的 types.mbt 桩守卫跳过（无桩冲突）。

///|
/// (offset, length)
pub type Span = (Int32, Int32)

///|
/// 词项类型
#derive(Debug, Eq)
pub(all) enum TermType {
  Iri
  BNode
  Literal
  TripleTerm // <<( s p o )>>（RDF 1.2，只出现于宾语位）
}

///|
pub extend TermType with Eq::{equal, not_equal}

///|
pub extend TermType with @moonbitlang/core/debug.Debug::{to_repr}

///|
/// 已切片的四元组（span → 数据视图 + 词项类型）
#derive(Debug)
pub struct QuadSpan {
  subj : ArrayView[Byte]
  pred : ArrayView[Byte]
  obj : ArrayView[Byte]
  graph : ArrayView[Byte]? // 图名 span，缺省 None
  subj_type : TermType
  obj_type : TermType
}

///|
pub extend QuadSpan with @moonbitlang/core/debug.Debug::{to_repr}

// PendingQuad 已由生成的 nquads.mbt 自带（槽位名 subject/predicate/object/graph），
// 此处手抄副本退役——字段名以生成契约为准。

///|
// `ResetScope`/`NQuadsPendingQuad` 的提升由模板直产（codegen_effects.mbt / codegen.mbt
// 各发显式提升，黄金门逐字节钉）——手写件不重复声明，防 [4056] 撞车。
