use rusqlite::{Connection, params, params_from_iter};
use std::sync::{Mutex, MutexGuard};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum StoreError {
    #[error("Database error: {0}")]
    Database(String),
}

impl From<rusqlite::Error> for StoreError {
    fn from(err: rusqlite::Error) -> Self {
        StoreError::Database(err.to_string())
    }
}

#[derive(uniffi::Record)]
pub struct ClipboardEntry {
    pub id: i64,
    pub content: String,
    pub timestamp: i64,
    pub change_count: i64,
}

#[derive(uniffi::Object)]
pub struct ClipboardStore {
    conn: Mutex<Connection>,
}

#[uniffi::export]
impl ClipboardStore {
    #[uniffi::constructor]
    pub fn new(db_path: String) -> Result<Self, StoreError> {
        let conn = Connection::open(&db_path)?;
        conn.busy_timeout(Duration::from_secs(5))?;

        conn.execute(
            "CREATE TABLE IF NOT EXISTS entries (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                content TEXT NOT NULL UNIQUE,
                timestamp INTEGER NOT NULL
            )",
            [],
        )?;

        let has_change_count = {
            let mut statement = conn.prepare("PRAGMA table_info(entries)")?;
            let columns = statement.query_map([], |row| row.get::<_, String>(1))?;
            columns
                .collect::<Result<Vec<_>, _>>()?
                .iter()
                .any(|name| name == "change_count")
        };
        if !has_change_count {
            conn.execute(
                "ALTER TABLE entries ADD COLUMN change_count INTEGER NOT NULL DEFAULT -1",
                [],
            )?;
        }

        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn add_entry(&self, text: String, change_count: i64) -> Result<bool, StoreError> {
        let conn = self.connection()?;
        let added = conn.execute(
            "INSERT OR IGNORE INTO entries (content, timestamp, change_count) VALUES (?1, ?2, ?3)",
            params![text, now_seconds(), change_count],
        )?;
        Ok(added > 0)
    }

    pub fn replace_entry(
        &self,
        text: String,
        change_count: i64,
        previous_id: Option<i64>,
    ) -> Result<bool, StoreError> {
        let mut conn = self.connection()?;
        let transaction = conn.transaction()?;
        if let Some(id) = previous_id {
            transaction.execute("DELETE FROM entries WHERE id = ?1", params![id])?;
        }
        transaction.execute(
            "INSERT INTO entries (content, timestamp, change_count) VALUES (?1, ?2, ?3)
             ON CONFLICT(content) DO UPDATE SET timestamp = excluded.timestamp, change_count = excluded.change_count",
            params![text, now_seconds(), change_count],
        )?;
        transaction.commit()?;
        Ok(true)
    }

    pub fn prune(&self, limit: u32, max_age_secs: u64) -> Result<(), StoreError> {
        let conn = self.connection()?;

        if max_age_secs > 0 {
            let current_time = now_seconds();
            let threshold =
                current_time.saturating_sub(i64::try_from(max_age_secs).unwrap_or(i64::MAX));
            conn.execute(
                "DELETE FROM entries WHERE timestamp < ?1",
                params![threshold],
            )?;
        }

        if limit > 0 {
            conn.execute(
                "DELETE FROM entries WHERE id NOT IN (
                    SELECT id FROM entries ORDER BY timestamp DESC, id DESC LIMIT ?1
                )",
                params![limit],
            )?;
        }

        Ok(())
    }

    pub fn get_entries(&self) -> Result<Vec<ClipboardEntry>, StoreError> {
        let conn = self.connection()?;
        let mut stmt = conn.prepare("SELECT id, content, timestamp, change_count FROM entries ORDER BY timestamp DESC, id DESC")?;

        let entry_iter = stmt.query_map([], |row| {
            Ok(ClipboardEntry {
                id: row.get(0)?,
                content: row.get(1)?,
                timestamp: row.get(2)?,
                change_count: row.get(3)?,
            })
        })?;

        Ok(entry_iter.collect::<Result<_, _>>()?)
    }

    pub fn delete_entries(&self, ids: Vec<i64>) -> Result<(), StoreError> {
        let conn = self.connection()?;

        if ids.is_empty() {
            return Ok(());
        }

        let placeholders = ids.iter().map(|_| "?").collect::<Vec<_>>().join(",");
        let sql = format!("DELETE FROM entries WHERE id IN ({})", placeholders);

        conn.execute(&sql, params_from_iter(ids))?;

        Ok(())
    }
}

impl ClipboardStore {
    fn connection(&self) -> Result<MutexGuard<'_, Connection>, StoreError> {
        self.conn
            .lock()
            .map_err(|_| StoreError::Database("Database lock was poisoned".into()))
    }
}

fn now_seconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as i64
}
