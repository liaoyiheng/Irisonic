use std::path::Path;

use argon2::{
    Argon2,
    password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString, rand_core::OsRng},
};
use rusqlite::{Connection, OptionalExtension, params};
use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::{
    error::{AppError, AppResult},
    models::{
        AdminGroupItem, AdminSourceItem, AdminUserItem, GroupBrief, UserBrief, UserPublic,
        avatar_url_from_file, now_ms,
    },
};

pub fn open_file(path: &Path) -> AppResult<Connection> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| AppError::internal(format!("failed to create db dir: {e}")))?;
    }
    let conn = Connection::open(path)?;
    configure_and_init(&conn)?;
    Ok(conn)
}

pub fn open_in_memory() -> AppResult<Connection> {
    let conn = Connection::open_in_memory()?;
    configure_and_init(&conn)?;
    Ok(conn)
}

fn configure_and_init(conn: &Connection) -> AppResult<()> {
    conn.execute_batch(
        "
        PRAGMA foreign_keys = ON;
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA busy_timeout = 5000;

        CREATE TABLE IF NOT EXISTS users (
            id TEXT PRIMARY KEY,
            username TEXT UNIQUE NOT NULL,
            password_hash TEXT NOT NULL,
            nickname TEXT NOT NULL,
            avatar_file TEXT,
            role TEXT NOT NULL DEFAULT 'member',
            enabled INTEGER NOT NULL DEFAULT 1,
            token_version INTEGER NOT NULL DEFAULT 1,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS user_sessions (
            id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            device_id TEXT NOT NULL,
            device_name TEXT NOT NULL,
            platform TEXT NOT NULL,
            last_ip TEXT,
            refresh_hash TEXT NOT NULL,
            revoked_at INTEGER,
            last_active_at INTEGER NOT NULL,
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_user_sessions_user ON user_sessions(user_id);
        CREATE INDEX IF NOT EXISTS idx_user_sessions_refresh ON user_sessions(refresh_hash);

        CREATE TABLE IF NOT EXISTS groups (
            id TEXT PRIMARY KEY,
            name TEXT UNIQUE NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS group_members (
            group_id TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
            user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            joined_at INTEGER NOT NULL,
            PRIMARY KEY (group_id, user_id)
        );
        CREATE INDEX IF NOT EXISTS idx_group_members_user ON group_members(user_id);

        CREATE TABLE IF NOT EXISTS cloud_sources (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            version TEXT NOT NULL DEFAULT '',
            description TEXT NOT NULL DEFAULT '',
            author TEXT NOT NULL DEFAULT '',
            source_url TEXT,
            script_content TEXT NOT NULL,
            script_hash TEXT NOT NULL,
            enabled INTEGER NOT NULL DEFAULT 1,
            scope TEXT NOT NULL DEFAULT 'global',
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS cloud_source_groups (
            source_id TEXT NOT NULL REFERENCES cloud_sources(id) ON DELETE CASCADE,
            group_id TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
            PRIMARY KEY (source_id, group_id)
        );
        CREATE INDEX IF NOT EXISTS idx_cloud_source_groups_group ON cloud_source_groups(group_id);

        CREATE TABLE IF NOT EXISTS sync_cursors (
            user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
            last_cursor INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS sync_items (
            user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            entity_type TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            cursor INTEGER NOT NULL,
            payload_json TEXT,
            version INTEGER NOT NULL DEFAULT 1,
            deleted_at INTEGER,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (user_id, entity_type, entity_id)
        );
        CREATE INDEX IF NOT EXISTS idx_sync_items_user_cursor ON sync_items(user_id, cursor);

        CREATE TABLE IF NOT EXISTS shares (
            id TEXT PRIMARY KEY,
            sender_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            share_type TEXT NOT NULL,
            title TEXT NOT NULL,
            message TEXT NOT NULL DEFAULT '',
            payload_json TEXT NOT NULL,
            playlist_mode TEXT NOT NULL DEFAULT 'snapshot',
            revoked_at INTEGER,
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_shares_sender ON shares(sender_id, created_at DESC);

        CREATE TABLE IF NOT EXISTS share_deliveries (
            id TEXT PRIMARY KEY,
            share_id TEXT NOT NULL REFERENCES shares(id) ON DELETE CASCADE,
            target_type TEXT NOT NULL,
            group_id TEXT,
            group_name TEXT,
            recipient_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            read_at INTEGER,
            reacted_at INTEGER,
            dismissed_at INTEGER,
            created_at INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_share_deliveries_recipient
            ON share_deliveries(recipient_id, created_at DESC);
        CREATE INDEX IF NOT EXISTS idx_share_deliveries_share ON share_deliveries(share_id);

        CREATE TABLE IF NOT EXISTS playback_states (
            user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            device_id TEXT NOT NULL,
            device_name TEXT NOT NULL,
            platform TEXT NOT NULL,
            track_json TEXT NOT NULL,
            position_ms INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            is_playing INTEGER NOT NULL DEFAULT 0,
            queue_preview_json TEXT,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (user_id, device_id)
        );
        CREATE INDEX IF NOT EXISTS idx_playback_states_user_updated
            ON playback_states(user_id, updated_at DESC);
        ",
    )?;
    ensure_session_ip_column(conn)?;
    Ok(())
}

fn ensure_session_ip_column(conn: &Connection) -> AppResult<()> {
    let mut stmt = conn.prepare("PRAGMA table_info(user_sessions)")?;
    let has_last_ip = stmt
        .query_map([], |r| r.get::<_, String>(1))?
        .filter_map(Result::ok)
        .any(|col| col == "last_ip");
    drop(stmt);
    if !has_last_ip {
        conn.execute("ALTER TABLE user_sessions ADD COLUMN last_ip TEXT", [])?;
    }
    Ok(())
}

pub fn bootstrap_admin(conn: &Connection, username: &str, password: &str) -> AppResult<()> {
    let count: i64 = conn.query_row("SELECT COUNT(*) FROM users", [], |row| row.get(0))?;
    if count > 0 {
        return Ok(());
    }
    let id = Uuid::new_v4().to_string();
    let now = now_ms();
    let hash = hash_password(password)?;
    let uname = username.trim();
    conn.execute(
        "INSERT INTO users (id, username, password_hash, nickname, role, enabled, token_version, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, 'admin', 1, 1, ?5, ?5)",
        params![id, uname, hash, "管理员", now],
    )?;
    tracing::info!(username = uname, "Bootstrapped initial admin user");
    Ok(())
}

pub fn hash_password(password: &str) -> AppResult<String> {
    let salt = SaltString::generate(&mut OsRng);
    Argon2::default()
        .hash_password(password.as_bytes(), &salt)
        .map(|h| h.to_string())
        .map_err(|e| AppError::internal(format!("password hashing failed: {e}")))
}

pub fn verify_password(password: &str, hash: &str) -> bool {
    let Ok(parsed) = PasswordHash::new(hash) else {
        return false;
    };
    Argon2::default()
        .verify_password(password.as_bytes(), &parsed)
        .is_ok()
}

pub fn sha256_hex(input: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(input);
    hex::encode(hasher.finalize())
}

pub fn get_user_public(conn: &Connection, user_id: &str) -> AppResult<UserPublic> {
    conn.query_row(
        "SELECT id, username, nickname, avatar_file, role, enabled, created_at, updated_at
         FROM users WHERE id = ?1",
        params![user_id],
        |row| {
            let avatar_file: Option<String> = row.get(3)?;
            Ok(UserPublic {
                id: row.get(0)?,
                username: row.get(1)?,
                nickname: row.get(2)?,
                avatar_url: avatar_url_from_file(avatar_file.as_deref()),
                role: row.get(4)?,
                enabled: row.get::<_, i64>(5)? != 0,
                created_at: row.get(6)?,
                updated_at: row.get(7)?,
            })
        },
    )
    .optional()?
    .ok_or_else(|| AppError::not_found("用户不存在"))
}

pub fn list_user_groups(conn: &Connection, user_id: &str) -> AppResult<Vec<GroupBrief>> {
    let mut stmt = conn.prepare(
        "SELECT g.id, g.name, g.description
         FROM groups g
         JOIN group_members gm ON g.id = gm.group_id
         WHERE gm.user_id = ?1
         ORDER BY g.name ASC",
    )?;
    let rows = stmt
        .query_map(params![user_id], |row| {
            Ok(GroupBrief {
                id: row.get(0)?,
                name: row.get(1)?,
                description: row.get(2)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(rows)
}

pub fn get_admin_user_item(conn: &Connection, user_id: &str) -> AppResult<AdminUserItem> {
    let user = get_user_public(conn, user_id)?;
    let groups = list_user_groups(conn, user_id)?;
    let session_count: i64 = conn.query_row(
        "SELECT COUNT(*) FROM user_sessions WHERE user_id = ?1 AND revoked_at IS NULL",
        params![user_id],
        |row| row.get(0),
    )?;
    Ok(AdminUserItem {
        id: user.id,
        username: user.username,
        nickname: user.nickname,
        avatar_url: user.avatar_url,
        role: user.role,
        enabled: user.enabled,
        created_at: user.created_at,
        updated_at: user.updated_at,
        groups,
        session_count,
    })
}

pub fn get_admin_group_item(conn: &Connection, group_id: &str) -> AppResult<AdminGroupItem> {
    let (id, name, description, created_at, updated_at): (String, String, String, i64, i64) = conn
        .query_row(
            "SELECT id, name, description, created_at, updated_at FROM groups WHERE id = ?1",
            params![group_id],
            |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?, row.get(4)?)),
        )
        .optional()?
        .ok_or_else(|| AppError::not_found("分组不存在"))?;

    let mut stmt = conn.prepare(
        "SELECT u.id, u.username, u.nickname, u.avatar_file, u.role, u.enabled
         FROM users u
         JOIN group_members gm ON u.id = gm.user_id
         WHERE gm.group_id = ?1
         ORDER BY u.nickname ASC, u.username ASC",
    )?;
    let members = stmt
        .query_map(params![group_id], |row| {
            let avatar_file: Option<String> = row.get(3)?;
            Ok(UserBrief {
                id: row.get(0)?,
                username: row.get(1)?,
                nickname: row.get(2)?,
                avatar_url: avatar_url_from_file(avatar_file.as_deref()),
                role: row.get(4)?,
                enabled: row.get::<_, i64>(5)? != 0,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let member_ids = members.iter().map(|m| m.id.clone()).collect();

    Ok(AdminGroupItem {
        id,
        name,
        description,
        created_at,
        updated_at,
        member_ids,
        members,
    })
}

pub fn get_admin_source_item(conn: &Connection, source_id: &str) -> AppResult<AdminSourceItem> {
    let row = conn
        .query_row(
            "SELECT id, name, version, description, author, source_url, script_hash,
                    LENGTH(CAST(script_content AS BLOB)), enabled, scope, created_at, updated_at
             FROM cloud_sources WHERE id = ?1",
            params![source_id],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, Option<String>>(5)?,
                    r.get::<_, String>(6)?,
                    r.get::<_, i64>(7)? as usize,
                    r.get::<_, i64>(8)? != 0,
                    r.get::<_, String>(9)?,
                    r.get::<_, i64>(10)?,
                    r.get::<_, i64>(11)?,
                ))
            },
        )
        .optional()?
        .ok_or_else(|| AppError::not_found("云端音源不存在"))?;

    let mut stmt = conn.prepare(
        "SELECT group_id FROM cloud_source_groups WHERE source_id = ?1 ORDER BY group_id ASC",
    )?;
    let group_ids = stmt
        .query_map(params![source_id], |r| r.get::<_, String>(0))?
        .collect::<Result<Vec<_>, _>>()?;

    Ok(AdminSourceItem {
        id: row.0,
        name: row.1,
        version: row.2,
        description: row.3,
        author: row.4,
        source_url: row.5,
        script_hash: row.6,
        script_size: row.7,
        enabled: row.8,
        scope: row.9,
        group_ids,
        created_at: row.10,
        updated_at: row.11,
    })
}

pub fn affected_user_ids_for_source(
    conn: &Connection,
    scope: &str,
    group_ids: &[String],
) -> AppResult<Option<Vec<String>>> {
    if scope == "global" {
        return Ok(None);
    }
    if group_ids.is_empty() {
        return Ok(Some(Vec::new()));
    }
    let mut users = Vec::new();
    let mut stmt = conn.prepare(
        "SELECT DISTINCT gm.user_id
         FROM group_members gm
         JOIN users u ON u.id = gm.user_id
         WHERE gm.group_id = ?1 AND u.enabled = 1",
    )?;
    for gid in group_ids {
        let rows = stmt
            .query_map(params![gid], |r| r.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        for uid in rows {
            if !users.contains(&uid) {
                users.push(uid);
            }
        }
    }
    Ok(Some(users))
}

pub fn db_size_bytes(conn: &Connection, db_path: Option<&Path>) -> u64 {
    if let Some(path) = db_path
        && let Ok(meta) = std::fs::metadata(path)
    {
        return meta.len();
    }
    let pages: i64 = conn
        .query_row("PRAGMA page_count", [], |r| r.get(0))
        .unwrap_or(0);
    let page_size: i64 = conn
        .query_row("PRAGMA page_size", [], |r| r.get(0))
        .unwrap_or(0);
    pages.saturating_mul(page_size).max(0) as u64
}
