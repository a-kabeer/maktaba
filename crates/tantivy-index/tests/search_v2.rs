use std::path::PathBuf;
use tantivy_index::{MatchMode, PassageDoc, PassageSearchIndex, SearchQueryRequest, SearchScope, TextScope};
use tantivy_index::normalizer::SearchMode;

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        Self(std::env::temp_dir().join(format!("maktaba-v2-{}-{}", std::process::id(),
            std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos())))
    }
}
impl Drop for TempDir { fn drop(&mut self) { let _ = std::fs::remove_dir_all(&self.0); } }
fn doc(id: &str, body: &str) -> PassageDoc {
    PassageDoc { book_id: "book1".into(), edition_id: "ed1".into(), passage_id: id.into(),
        volume_no: Some(1), printed_page_no: Some(4), author_id: "author1".into(), category_id: "cat1".into(),
        century_hijri: 5, book_format: "unicode".into(), is_print_verified: true, is_footnote: false,
        body_display: body.into(), book_title: "كتاب الحديث".into(), author_name: "مصنف نمونہ".into(), footnote_id: None }
}
fn req(q: &str) -> SearchQueryRequest {
    SearchQueryRequest { query: q.into(), mode: SearchMode::Broad, ..Default::default() }
}
#[test]
fn phrase_and_or_and_empty_queries() {
    let dir = TempDir::new(); let idx = PassageSearchIndex::open_or_create(&dir.0).unwrap();
    idx.index_passages(&[doc("1", "كتاب العلم"), doc("2", "العلم كتاب"), doc("3", "كتاب"), doc("4", "كتاب في العلم")]).unwrap();
    assert_eq!(idx.search_with_total(&req("كتاب العلم")).unwrap().total_hits, 3);
    assert_eq!(idx.search_with_total(&req("\"كتاب العلم\"")).unwrap().total_hits, 1);
    assert_eq!(idx.search_with_total(&SearchQueryRequest { match_mode: MatchMode::Phrase, ..req("كتاب العلم") }).unwrap().total_hits, 1);
    assert_eq!(idx.search_with_total(&SearchQueryRequest { match_mode: MatchMode::Any, ..req("كتاب العلم") }).unwrap().total_hits, 4);
    assert_eq!(idx.search_with_total(&req("\"كتاب العلم\" كتاب")).unwrap().total_hits, 1);
    assert_eq!(idx.search_with_total(&req("?!")).unwrap().total_hits, 0);
    assert!(idx.search_with_total(&req("\"كتاب")).is_err());
}
#[test]
fn marks_and_zwnj_exact_and_broad() {
    let dir = TempDir::new(); let idx = PassageSearchIndex::open_or_create(&dir.0).unwrap();
    idx.index_passages(&[doc("1", "عِلْم خوب\u{200c}صورت گھر"), doc("2", "علم خوبصورت گر")]).unwrap();
    let exact = |q: &str| SearchQueryRequest { mode: SearchMode::Exact, ..req(q) };
    assert_eq!(idx.search_with_total(&exact("عِلْم")).unwrap().total_hits, 1);
    assert_eq!(idx.search_with_total(&exact("علم")).unwrap().total_hits, 1);
    assert_eq!(idx.search_with_total(&req("علم")).unwrap().total_hits, 2);
    assert_eq!(idx.search_with_total(&exact("خوب\u{200c}صورت")).unwrap().total_hits, 1);
    assert_eq!(idx.search_with_total(&req("خوبصورت")).unwrap().total_hits, 2);
    assert_eq!(idx.search_with_total(&req("گر")).unwrap().total_hits, 1);
}
#[test]
fn footnotes_metadata_filters_highlights_and_paging() {
    let dir = TempDir::new(); let idx = PassageSearchIndex::open_or_create(&dir.0).unwrap();
    let mut foot = doc("1", "حوالہ علم"); foot.is_footnote = true; foot.footnote_id = Some("1-fn-1".into());
    let mut other = doc("3", "علم"); other.book_id = "book2".into(); other.author_id = "author2".into(); other.category_id = "cat2".into(); other.century_hijri = 7;
    idx.index_passages(&[doc("1", "علم"), doc("2", "علم"), foot, other]).unwrap();
    let res = idx.search_with_total(&SearchQueryRequest { text_scope: TextScope::Footnotes, highlight: true, ..req("علم") }).unwrap();
    assert_eq!(res.total_hits, 1); assert_eq!(res.hits[0].footnote_id.as_deref(), Some("1-fn-1"));
    assert_eq!(res.hits[0].passage_id, "1"); assert!(res.hits[0].is_footnote); assert_eq!(res.hits[0].highlights.len(), 1);
    for r in [SearchQueryRequest { author_ids_filter: vec!["author2".into()], ..req("علم") }, SearchQueryRequest { category_ids_filter: vec!["cat2".into()], ..req("علم") }, SearchQueryRequest { centuries_hijri_filter: vec![7], ..req("علم") }] {
        assert_eq!(idx.search_with_total(&r).unwrap().total_hits, 1);
    }
    assert_eq!(idx.search_with_total(&SearchQueryRequest { scope: SearchScope::Title, ..req("الحديث") }).unwrap().total_hits, 4);
    assert_eq!(idx.search_with_total(&SearchQueryRequest { scope: SearchScope::Author, ..req("مصنف") }).unwrap().total_hits, 4);
    let page1 = idx.search_with_total(&SearchQueryRequest { limit: 2, include_total: false, ..req("علم") }).unwrap();
    let page2 = idx.search_with_total(&SearchQueryRequest { limit: 2, offset: 2, include_total: false, ..req("علم") }).unwrap();
    assert!(!page1.total_counted); assert!(page1.has_more); assert!(!page2.has_more); assert_eq!(page2.hits.len(), 2);
    let key = |h: &tantivy_index::SearchHit| (h.book_id.clone(), h.passage_id.clone(), h.footnote_id.clone());
    assert!(page1.hits.iter().all(|a| page2.hits.iter().all(|b| key(a) != key(b))));
}
#[test]
fn compaction_preserves_hits() {
    let dir = TempDir::new(); let idx = PassageSearchIndex::open_or_create(&dir.0).unwrap();
    for i in 0..12 { idx.index_passages(&[doc(&i.to_string(), "علم")]).unwrap(); }
    let before = idx.search_with_total(&req("علم")).unwrap().total_hits;
    let (segments_before, segments_after) = idx.compact_segments().unwrap();
    assert!(segments_after <= segments_before); assert_eq!(idx.search_with_total(&req("علم")).unwrap().total_hits, before);
    assert_eq!(before, 12);
}
