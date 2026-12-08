use axum::{
    Json,
    extract::{Path, State},
    http::{StatusCode, header},
    response::IntoResponse,
};
use rusqlite::{OptionalExtension, Transaction, params};
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    auth::AdminUser,
    db::{db_size_bytes, get_admin_group_item, get_admin_user_item, hash_password},
    error::{AppError, AppResult},
    models::{AdminSessionItem, OverviewResponse, avatar_url_from_file, now_ms},
    state::AppState,
};

#[derive(Debug, Deserialize)]
pub struct CreateUserRequest {
    pub username: String,
    pub password: String,
    pub nickname: Option<String>,
    pub role: Option<String>,
    pub enabled: Option<bool>,
    pub group_ids: Option<Vec<String>>,
}

#[derive(Debug, Deserialize)]
pub struct UpdateUserRequest {
    pub nickname: Option<String>,
    pub role: Option<String>,
    pub enabled: Option<bool>,
    pub group_ids: Option<Vec<String>>,
}

#[derive(Debug, Deserialize)]
pub struct ResetPasswordRequest {
    pub new_password: String,
}

#[derive(Debug, Deserialize)]
pub struct CreateGroupRequest {
    pub name: String,
    pub description: Option<String>,
    pub member_ids: Option<Vec<String>>,
}

#[derive(Debug, Deserialize)]
pub struct UpdateGroupRequest {
    pub name: Option<String>,
    pub description: Option<String>,
    pub member_ids: Option<Vec<String>>,
}

fn replace_user_groups(tx: &Transaction<'_>, user_id: &str, group_ids: &[String], now: i64) -> AppResult<()> {
    tx.execute("DELETE FROM group_members WHERE user_id = ?1", params![user_id])?;
    for gid in group_ids {
        tx.execute(
            "INSERT OR IGNORE INTO group_members (group_id, user_id, joined_at) VALUES (?1, ?2, ?3)",
            params![gid, user_id, now],
        )?;
    }
    Ok(())
}

fn replace_group_members(tx: &Transaction<'_>, group_id: &str, member_ids: &[String], now: i64) -> AppResult<()> {
    tx.execute("DELETE FROM group_members WHERE group_id = ?1", params![group_id])?;
    for uid in member_ids {
        tx.execute(
            "INSERT OR IGNORE INTO group_members (group_id, user_id, joined_at) VALUES (?1, ?2, ?3)",
            params![group_id, uid, now],
        )?;
    }
    Ok(())
}

pub async fn overview(AdminUser(_): AdminUser, State(state): State<AppState>) -> AppResult<Json<OverviewResponse>> {
    let online_connections = state.ws().connection_count();
    let db_path = state.db_path().map(std::path::Path::to_path_buf);
    let stats = state.with_db(|conn| {
        let count = |sql: &str| conn.query_row(sql, [], |r| r.get::<_, i64>(0));
        Ok(OverviewResponse {
            users_total: count("SELECT COUNT(*) FROM users")?,
            users_enabled: count("SELECT COUNT(*) FROM users WHERE enabled = 1")?,
            groups_total: count("SELECT COUNT(*) FROM groups")?,
            online_connections,
            active_sessions: count("SELECT COUNT(*) FROM user_sessions WHERE revoked_at IS NULL")?,
            sources_total: count("SELECT COUNT(*) FROM cloud_sources")?,
            sources_enabled: count("SELECT COUNT(*) FROM cloud_sources WHERE enabled = 1")?,
            shares_total: count("SELECT COUNT(*) FROM shares")?,
            db_size_bytes: db_size_bytes(conn, db_path.as_deref()),
        })
    })?;
    Ok(Json(stats))
}

pub async fn list_users(AdminUser(_): AdminUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let users = state.with_db(|conn| {
        let mut stmt = conn.prepare("SELECT id FROM users ORDER BY created_at ASC")?;
        let ids = stmt.query_map([], |r| r.get::<_, String>(0))?.collect::<Result<Vec<_>, _>>()?;
        drop(stmt);
        ids.iter().map(|id| get_admin_user_item(conn, id)).collect::<AppResult<Vec<_>>>()
    })?;
    Ok(Json(json!({ "users": users })))
}

pub async fn create_user(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Json(req): Json<CreateUserRequest>,
) -> AppResult<(StatusCode, Json<Value>)> {
    let username = req.username.trim();
    if username.is_empty() || username.len() > 64 {
        return Err(AppError::bad_request("用户名不能为空且不超过 64 位"));
    }
    if req.password.len() < 6 {
        return Err(AppError::bad_request("密码至少需要 6 位"));
    }
    let role = req.role.as_deref().unwrap_or("member").trim();
    if role != "admin" && role != "member" {
        return Err(AppError::bad_request("角色只能为 admin 或 member"));
    }
    let nickname = req
        .nickname
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(username)
        .to_string();
    let enabled = req.enabled.unwrap_or(true);
    let password_hash = hash_password(&req.password)?;

    let user = state.with_db(|conn| {
        let exists = conn
            .query_row("SELECT 1 FROM users WHERE username = ?1", params![username], |_| Ok(true))
            .optional()?
            .unwrap_or(false);
        if exists {
            return Err(AppError::conflict("用户名已存在"));
        }
        let id = Uuid::new_v4().to_string();
        let now = now_ms();
        let tx = conn.transaction()?;
        tx.execute(
            "INSERT INTO users (id, username, password_hash, nickname, role, enabled, token_version, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, 1, ?7, ?7)",
            params![id, username, password_hash, nickname, role, i64::from(enabled), now],
        )?;
        if let Some(group_ids) = &req.group_ids {
            replace_user_groups(&tx, &id, group_ids, now)?;
        }
        tx.commit()?;
        get_admin_user_item(conn, &id)
    })?;
    Ok((StatusCode::CREATED, Json(json!({ "user": user }))))
}

pub async fn update_user(
    AdminUser(admin): AdminUser,
    State(state): State<AppState>,
    Path(user_id): Path<String>,
    Json(req): Json<UpdateUserRequest>,
) -> AppResult<Json<Value>> {
    if let Some(role) = req.role.as_deref()
        && role != "admin"
        && role != "member"
    {
        return Err(AppError::bad_request("角色只能为 admin 或 member"));
    }
    if req.enabled == Some(false) && user_id == admin.user_id {
        return Err(AppError::bad_request("不能禁用当前登录的管理员账号"));
    }

    let (user, became_disabled) = state.with_db(|conn| {
        let existing: Option<(String, String, i64)> = conn
            .query_row(
                "SELECT nickname, role, enabled FROM users WHERE id = ?1",
                params![user_id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        let Some((cur_nick, cur_role, cur_enabled)) = existing else {
            return Err(AppError::not_found("用户不存在"));
        };
        let next_nick = req
            .nickname
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(&cur_nick)
            .to_string();
        let next_role = req.role.as_deref().unwrap_or(&cur_role).to_string();
        let next_enabled = req.enabled.unwrap_or(cur_enabled != 0);
        let became_disabled = cur_enabled != 0 && !next_enabled;
        let role_changed = next_role != cur_role;
        let now = now_ms();

        let tx = conn.transaction()?;
        if became_disabled {
            tx.execute(
                "UPDATE users SET nickname = ?1, role = ?2, enabled = 0, token_version = token_version + 1, updated_at = ?3 WHERE id = ?4",
                params![next_nick, next_role, now, user_id],
            )?;
            tx.execute(
                "UPDATE user_sessions SET revoked_at = ?1 WHERE user_id = ?2 AND revoked_at IS NULL",
                params![now, user_id],
            )?;
        } else if role_changed {
            tx.execute(
                "UPDATE users SET nickname = ?1, role = ?2, enabled = ?3, token_version = token_version + 1, updated_at = ?4 WHERE id = ?5",
                params![next_nick, next_role, i64::from(next_enabled), now, user_id],
            )?;
        } else {
            tx.execute(
                "UPDATE users SET nickname = ?1, role = ?2, enabled = ?3, updated_at = ?4 WHERE id = ?5",
                params![next_nick, next_role, i64::from(next_enabled), now, user_id],
            )?;
        }
        if let Some(group_ids) = &req.group_ids {
            replace_user_groups(&tx, &user_id, group_ids, now)?;
        }
        tx.commit()?;
        Ok((get_admin_user_item(conn, &user_id)?, became_disabled))
    })?;

    if became_disabled {
        state.ws().kick_user(&user_id, None, "account_disabled");
    }
    Ok(Json(json!({ "user": user })))
}

pub async fn reset_user_password(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(user_id): Path<String>,
    Json(req): Json<ResetPasswordRequest>,
) -> AppResult<Json<Value>> {
    if req.new_password.len() < 6 {
        return Err(AppError::bad_request("新密码至少需要 6 位"));
    }
    let hash = hash_password(&req.new_password)?;
    state.with_db(|conn| {
        let now = now_ms();
        let tx = conn.transaction()?;
        let changed = tx.execute(
            "UPDATE users SET password_hash = ?1, token_version = token_version + 1, updated_at = ?2 WHERE id = ?3",
            params![hash, now, user_id],
        )?;
        if changed == 0 {
            return Err(AppError::not_found("用户不存在"));
        }
        tx.execute(
            "UPDATE user_sessions SET revoked_at = ?1 WHERE user_id = ?2 AND revoked_at IS NULL",
            params![now, user_id],
        )?;
        tx.commit()?;
        Ok(())
    })?;
    state.ws().kick_user(&user_id, None, "password_reset");
    Ok(Json(json!({ "ok": true })))
}

pub async fn delete_user(
    AdminUser(admin): AdminUser,
    State(state): State<AppState>,
    Path(user_id): Path<String>,
) -> AppResult<Json<Value>> {
    if user_id == admin.user_id {
        return Err(AppError::bad_request("不能删除当前登录的管理员账号"));
    }
    let old_avatar = state.with_db(|conn| {
        let avatar_file: Option<String> = conn
            .query_row("SELECT avatar_file FROM users WHERE id = ?1", params![user_id], |r| r.get(0))
            .optional()?
            .flatten();
        if conn.execute("DELETE FROM users WHERE id = ?1", params![user_id])? == 0 {
            return Err(AppError::not_found("用户不存在"));
        }
        Ok(avatar_file)
    })?;
    state.ws().kick_user(&user_id, None, "account_deleted");
    if let Some(file) = old_avatar {
        let _ = std::fs::remove_file(state.avatars_dir().join(file));
    }
    Ok(Json(json!({ "ok": true })))
}

pub async fn list_groups(AdminUser(_): AdminUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let groups = state.with_db(|conn| {
        let mut stmt = conn.prepare("SELECT id FROM groups ORDER BY created_at ASC")?;
        let ids = stmt.query_map([], |r| r.get::<_, String>(0))?.collect::<Result<Vec<_>, _>>()?;
        drop(stmt);
        ids.iter().map(|id| get_admin_group_item(conn, id)).collect::<AppResult<Vec<_>>>()
    })?;
    Ok(Json(json!({ "groups": groups })))
}

pub async fn create_group(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Json(req): Json<CreateGroupRequest>,
) -> AppResult<(StatusCode, Json<Value>)> {
    let name = req.name.trim();
    if name.is_empty() || name.len() > 64 {
        return Err(AppError::bad_request("分组名称不能为空且不超过 64 位"));
    }
    let description = req.description.unwrap_or_default().trim().to_string();
    let group = state.with_db(|conn| {
        let exists = conn
            .query_row("SELECT 1 FROM groups WHERE name = ?1", params![name], |_| Ok(true))
            .optional()?
            .unwrap_or(false);
        if exists {
            return Err(AppError::conflict("分组名称已存在"));
        }
        let id = Uuid::new_v4().to_string();
        let now = now_ms();
        let tx = conn.transaction()?;
        tx.execute(
            "INSERT INTO groups (id, name, description, created_at, updated_at) VALUES (?1, ?2, ?3, ?4, ?4)",
            params![id, name, description, now],
        )?;
        if let Some(member_ids) = &req.member_ids {
            replace_group_members(&tx, &id, member_ids, now)?;
        }
        tx.commit()?;
        get_admin_group_item(conn, &id)
    })?;
    Ok((StatusCode::CREATED, Json(json!({ "group": group }))))
}

pub async fn update_group(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(group_id): Path<String>,
    Json(req): Json<UpdateGroupRequest>,
) -> AppResult<Json<Value>> {
    let group = state.with_db(|conn| {
        let existing: Option<(String, String)> = conn
            .query_row("SELECT name, description FROM groups WHERE id = ?1", params![group_id], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .optional()?;
        let Some((cur_name, cur_desc)) = existing else {
            return Err(AppError::not_found("分组不存在"));
        };
        let next_name = req
            .name
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(&cur_name)
            .to_string();
        let next_desc = req.description.as_deref().map(str::trim).unwrap_or(&cur_desc).to_string();
        let now = now_ms();
        let tx = conn.transaction()?;
        tx.execute(
            "UPDATE groups SET name = ?1, description = ?2, updated_at = ?3 WHERE id = ?4",
            params![next_name, next_desc, now, group_id],
        )?;
        if let Some(member_ids) = &req.member_ids {
            replace_group_members(&tx, &group_id, member_ids, now)?;
        }
        tx.commit()?;
        get_admin_group_item(conn, &group_id)
    })?;
    Ok(Json(json!({ "group": group })))
}

pub async fn delete_group(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(group_id): Path<String>,
) -> AppResult<Json<Value>> {
    state.with_db(|conn| {
        if conn.execute("DELETE FROM groups WHERE id = ?1", params![group_id])? == 0 {
            return Err(AppError::not_found("分组不存在"));
        }
        Ok(())
    })?;
    Ok(Json(json!({ "ok": true })))
}

pub async fn list_sessions(AdminUser(_): AdminUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let sessions = state.with_db(|conn| {
        let mut stmt = conn.prepare(
            "SELECT s.id, s.user_id, u.username, u.nickname, u.avatar_file,
                    s.device_id, s.device_name, s.platform, s.last_ip, s.last_active_at, s.created_at
             FROM user_sessions s JOIN users u ON u.id = s.user_id
             WHERE s.revoked_at IS NULL ORDER BY s.last_active_at DESC",
        )?;
        let rows = stmt
            .query_map([], |r| {
                let avatar_file: Option<String> = r.get(4)?;
                Ok(AdminSessionItem {
                    id: r.get(0)?,
                    user_id: r.get(1)?,
                    username: r.get(2)?,
                    nickname: r.get(3)?,
                    avatar_url: avatar_url_from_file(avatar_file.as_deref()),
                    device_id: r.get(5)?,
                    device_name: r.get(6)?,
                    platform: r.get(7)?,
                    last_ip: r.get(8)?,
                    last_active_at: r.get(9)?,
                    created_at: r.get(10)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    })?;
    Ok(Json(json!({ "sessions": sessions })))
}

pub async fn delete_session(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(session_id): Path<String>,
) -> AppResult<Json<Value>> {
    let changed = state.with_db(|conn| {
        Ok(conn.execute(
            "UPDATE user_sessions SET revoked_at = ?1 WHERE id = ?2 AND revoked_at IS NULL",
            params![now_ms(), session_id],
        )?)
    })?;
    if changed == 0 {
        return Err(AppError::not_found("会话不存在或已下线"));
    }
    state.ws().kick_session(&session_id, "revoked_by_admin");
    Ok(Json(json!({ "ok": true })))
}

pub async fn download_backup(AdminUser(_): AdminUser, State(state): State<AppState>) -> AppResult<impl IntoResponse> {
    let temp_path = std::env::temp_dir().join(format!("irisonic-backup-{}.db", Uuid::new_v4()));
    let temp_str = temp_path.to_string_lossy().to_string();
    let res = state.with_db(|conn| {
        conn.execute("VACUUM INTO ?1", params![temp_str])?;
        Ok(())
    });
    if let Err(err) = res {
        let _ = std::fs::remove_file(&temp_path);
        return Err(err);
    }
    let bytes = std::fs::read(&temp_path)
        .map_err(|e| AppError::internal(format!("failed to read backup file: {e}")));
    let _ = std::fs::remove_file(&temp_path);
    Ok((
        [
            (header::CONTENT_TYPE, "application/octet-stream"),
            (header::CONTENT_DISPOSITION, "attachment; filename=\"irisonic-backup.db\""),
        ],
        bytes?,
    ))
}
