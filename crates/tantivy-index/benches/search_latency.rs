use criterion::{criterion_group, criterion_main, Criterion};
use tantivy_index::dictionary::{DictionaryEntryDoc, DictionaryIndex};
use tantivy_index::normalizer::SearchMode;
use tantivy_index::{PassageDoc, PassageSearchIndex, SearchQueryRequest};

fn bench_tantivy_lookup(c: &mut Criterion) {
    let dir = std::env::temp_dir().join("mk_bench_tantivy");
    let _ = std::fs::remove_dir_all(&dir);

    let dict_idx = DictionaryIndex::open_or_create(&dir.join("dict")).unwrap();
    let entries: Vec<DictionaryEntryDoc> = (0..1000)
        .map(|i| DictionaryEntryDoc {
            entry_id: format!("e-{i}"),
            book_id: "dict-1".to_string(),
            passage_id: format!("p-{i}"),
            headword_display: format!("کتاب {i}"),
            root_ar: Some("كتب".to_string()),
        })
        .collect();
    dict_idx.index_entries(&entries).unwrap();

    c.bench_function("dictionary_lookup_p95_target_under_10ms", |b| {
        b.iter(|| {
            let hits = dict_idx.lookup("کتاب", SearchMode::Broad, 10).unwrap();
            assert!(!hits.is_empty());
        });
    });

    let passage_idx = PassageSearchIndex::open_or_create(&dir.join("passages")).unwrap();
    let passages: Vec<PassageDoc> = (0..1000)
        .map(|i| PassageDoc {
            book_id: "b1".to_string(),
            edition_id: "ed1".to_string(),
            passage_id: format!("p-{i}"),
            volume_no: None,
            printed_page_no: None,
            author_id: "a1".to_string(),
            category_id: "c1".to_string(),
            century_hijri: 4,
            book_format: "unicode".to_string(),
            is_print_verified: true,
            is_footnote: false,
            body_display: format!("حدثنا عبد الله رقم {i} فی باب العلم"),
            book_title: "Book".into(), author_name: "Author".into(), footnote_id: None,
        })
        .collect();
    passage_idx.index_passages(&passages).unwrap();

    c.bench_function("passage_search_p95_target_under_10ms", |b| {
        b.iter(|| {
            let hits = passage_idx
                .search(&SearchQueryRequest {
                    query: "العلم".to_string(),
                    mode: SearchMode::Broad,
                    book_ids_filter: vec![],
                    print_verified_only: false,
                    limit: 20,
                ..SearchQueryRequest::default()
                })
                .unwrap();
            assert!(!hits.is_empty());
        });
    });

    let _ = std::fs::remove_dir_all(&dir);
}

criterion_group!(benches, bench_tantivy_lookup);
criterion_main!(benches);
