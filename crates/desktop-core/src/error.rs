use thiserror::Error;

#[derive(Debug, Error)]
pub enum DesktopCoreError {
    #[error("database error: {0}")]
    Database(#[from] rusqlite::Error),

    #[error("search engine error: {0}")]
    Search(#[from] tantivy_index::SearchError),

    #[error("search engines have not been initialized")]
    SearchNotInitialized,

    #[error("local user store has not been initialized")]
    UserStoreNotInitialized,

    #[error("database identity mismatch: expected {expected}, found {found}")]
    DbIdentityMismatch { expected: String, found: String },

    #[error("validation error: {0}")]
    Validation(String),

    #[error("internal lock poisoned")]
    LockPoisoned,
}
