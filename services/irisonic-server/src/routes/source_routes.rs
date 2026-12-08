use std::collections::HashSet;

use axum::{
    Json,
    extract::{Path, State},
    http::StatusCode,
};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    auth::{AdminUser, AuthUser},
    db::{affected_user_ids_for_source, get_admin_source_item, sha256_hex},
    error::{AppError, AppResult},
    models::{MemberSourceItem, MemberSourceScript, now_ms},
    state::AppState,
};

const MAX_SCRIPT_BYTES: usize = 4 * 1024 * 1024;

#[derive(Debug, Deserialize)]
pub struct SourcePayloadRequest {
    pub name: Option<String>,
    pub version: Option<String>,
    pub description: Option<String>,
    pub author: Option<String>,
    pub source_url: Option<String>,
    pub script_content: Option<String>,
    pub enabled: Option<bool>,
    pub scope: Option<String>,
    pub group_ids: Option<Vec<String>>,
}

#[derive(Debug, Default)]
pub struct ScriptMeta {
    pub name: Option<String>,
    pub version: Option<String>,
    pub description: Option<String>,
    pub author: Option<String>,
}

pub fn parse_lx_script_meta(script: &str) -> ScriptMeta {
    let mut meta = ScriptMeta::default();
    for line in script.lines().take(60) {
        let t = line.trim().trim_start_matches(['/', '*']).trim();
        for (tag, slot) in [
            ("@name", &mut meta.name),
            ("@version", &mut meta.version),
            ("@description", &mut meta.description),
            ("@author", &mut meta.author),
        ] {
            if slot.is_none()
                && let Some(rest) = t.strip_prefix(tag)
            {
                let val = rest.trim().trim_start_matches(':').trim();
                if !val.is_empty() {
                    *slot = Some(val.to_string());
                }
            }
        }
    }
    meta
}

fn is_private_host(url: &reqwest::Url) -> bool {
    let Some(raw_host) = url.host_str() else {
        return true;
    };
    let host = raw_host.trim_matches(|c| c == '[' || c == ']');
    let low = host.to_ascii_lowercase();
    if low == "localhost" || low.ends_with(".localhost") || low.ends_with(".local") {
        return true;
    }
    if let Ok(ip) = host.parse::<std::net::IpAddr>() {
        return match ip {
            std::net::IpAddr::V4(v4) => {
                v4.is_private()
                    || v4.is_loopback()
                    || v4.is_link_local()
                    || v4.is_broadcast()
                    || v4.is_documentation()
                    || v4.is_unspecified()
                    || v4.is_multicast()
                    || (v4.octets()[0] == 100 && (v4.octets()[1] & 0b1100_0000) == 64)
            }
            std::net::IpAddr::V6(v6) => {
                v6.is_loopback()
                    || v6.is_unspecified()
                    || v6.is_multicast()
                    || (v6.segments()[0] & 0xfe00) == 0xfc00
                    || (v6.segments()[0] & 0xffc0) == 0xfe80
            }
        };
    }
    false
}

fn validate_remote_url(url: &str, allow_private: bool) -> AppResult<reqwest::Url> {
    let parsed = reqwest::Url::parse(url.trim())
        .map_err(|_| AppError::bad_request("无效的远程脚本 URL"))?;
    if !matches!(parsed.scheme(), "http" | "https") || parsed.host().is_none() {
        return Err(AppError::bad_request("远程脚本 URL 仅支持 http:// 或 https://"));
    }
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(AppError::bad_request("远程脚本 URL 不允许包含认证凭据"));
    }
    if !allow_private && is_private_host(&parsed) {
        return Err(AppError::bad_request("禁止拉取内网或本机地址的远程脚本"));
    }
    Ok(parsed)
}

async fn fetch_remote_script(state: &AppState, url: &str) -> AppResult<String> {
    let valid_url = validate_remote_url(url, state.config().allow_private_source_urls)?;
    let mut resp = state
        .http_client()
        .get(valid_url)
        .send()
        .await
        .map_err(|_| AppError::bad_gateway("拉取远程音源脚本失败"))?;
    if !resp.status().is_success() {
        return Err(AppError::bad_gateway(format!("远程脚本返回状态码 {}", resp.status())));
    }
    let too_large = || AppError::payload_too_large("远程脚本大小超过 4 MiB 限制");
    if resp.content_length().is_some_and(|len| len > MAX_SCRIPT_BYTES as u64) {
        return Err(too_large());
    }
    let mut bytes = Vec::new();
    while let Some(chunk) = resp.chunk().await.map_err(|_| AppError::bad_gateway("读取远程脚本内容失败"))? {
        if chunk.len() > MAX_SCRIPT_BYTES - bytes.len() {
            return Err(too_large());
        }
        bytes.extend_from_slice(&chunk);
    }
    let text = String::from_utf8(bytes)
        .map_err(|_| AppError::bad_request("远程脚本不是有效的 UTF-8 文本"))?;
    if text.trim().is_empty() {
        return Err(AppError::bad_request("远程脚本内容为空"));
    }
    Ok(text)
}

fn notify_sources_updated(
    state: &AppState,
    source_id: &str,
    first: Option<Vec<String>>,
    second: Option<Vec<String>>,
) {
    let data = json!({ "source_id": source_id });
    match (first, second) {
        (None, _) | (_, None) => state.ws().broadcast_all("sources_updated", data),
        (Some(a), Some(b)) => {
            let mut seen = HashSet::new();
            let merged: Vec<String> = a.into_iter().chain(b).filter(|u| seen.insert(u.clone())).collect();
            state.ws().send_to_users(&merged, "sources_updated", data);
        }
    }
}

pub async fn list_member_sources(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let sources = state.with_db(|conn| {
        let mut stmt = conn.prepare(
            "SELECT cs.id, cs.name, cs.version, cs.description, cs.author, cs.script_hash, cs.scope, cs.updated_at
             FROM cloud_sources cs
             WHERE cs.enabled = 1 AND (
                 cs.scope = 'global' OR EXISTS (
                     SELECT 1 FROM cloud_source_groups csg
                     JOIN group_members gm ON gm.group_id = csg.group_id
                     WHERE csg.source_id = cs.id AND gm.user_id = ?1
                 )
             ) ORDER BY cs.updated_at DESC",
        )?;
        let rows = stmt
            .query_map(params![auth.user_id], |r| {
                Ok(MemberSourceItem {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    version: r.get(2)?,
                    description: r.get(3)?,
                    author: r.get(4)?,
                    script_hash: r.get(5)?,
                    scope: r.get(6)?,
                    updated_at: r.get(7)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    })?;
    Ok(Json(json!({ "sources": sources })))
}

pub async fn get_member_source_script(
    auth: AuthUser,
    State(state): State<AppState>,
    Path(source_id): Path<String>,
) -> AppResult<Json<MemberSourceScript>> {
    let item = state.with_db(|conn| {
        conn.query_row(
            "SELECT cs.id, cs.name, cs.version, cs.description, cs.author, cs.script_hash, cs.script_content, cs.updated_at
             FROM cloud_sources cs
             WHERE cs.id = ?1 AND cs.enabled = 1 AND (
                 cs.scope = 'global' OR EXISTS (
                     SELECT 1 FROM cloud_source_groups csg
                     JOIN group_members gm ON gm.group_id = csg.group_id
                     WHERE csg.source_id = cs.id AND gm.user_id = ?2
                 )
             )",
            params![source_id, auth.user_id],
            |r| {
                Ok(MemberSourceScript {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    version: r.get(2)?,
                    description: r.get(3)?,
                    author: r.get(4)?,
                    script_hash: r.get(5)?,
                    script_content: r.get(6)?,
                    updated_at: r.get(7)?,
                })
            },
        )
        .optional()?
        .ok_or_else(|| AppError::not_found("云端音源不存在或无权限访问"))
    })?;
    Ok(Json(item))
}

pub async fn admin_list_sources(AdminUser(_): AdminUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let sources = state.with_db(|conn| {
        let mut stmt = conn.prepare("SELECT id FROM cloud_sources ORDER BY updated_at DESC")?;
        let ids = stmt.query_map([], |r| r.get::<_, String>(0))?.collect::<Result<Vec<_>, _>>()?;
        drop(stmt);
        ids.iter().map(|id| get_admin_source_item(conn, id)).collect::<AppResult<Vec<_>>>()
    })?;
    Ok(Json(json!({ "sources": sources })))
}

pub async fn admin_create_source(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Json(req): Json<SourcePayloadRequest>,
) -> AppResult<(StatusCode, Json<Value>)> {
    let scope = req.scope.as_deref().unwrap_or("global").trim();
    if scope != "global" && scope != "group" {
        return Err(AppError::bad_request("scope 只能为 global 或 group"));
    }
    let group_ids = if scope == "group" { req.group_ids.unwrap_or_default() } else { Vec::new() };
    let source_url = req.source_url.as_deref().map(str::trim).filter(|s| !s.is_empty()).map(str::to_string);

    let script_content = match (req.script_content.filter(|s| !s.trim().is_empty()), &source_url) {
        (Some(content), _) => {
            if content.len() > MAX_SCRIPT_BYTES {
                return Err(AppError::payload_too_large("脚本大小超过 4 MiB 限制"));
            }
            if let Some(url) = &source_url {
                validate_remote_url(url, state.config().allow_private_source_urls)?;
            }
            content
        }
        (None, Some(url)) => fetch_remote_script(&state, url).await?,
        (None, None) => return Err(AppError::bad_request("请提供 script_content 或 source_url")),
    };

    let meta = parse_lx_script_meta(&script_content);
    let name = pick_field(req.name, meta.name, "未命名音源");
    let version = pick_field(req.version, meta.version, "");
    let description = pick_field(req.description, meta.description, "");
    let author = pick_field(req.author, meta.author, "");
    let script_hash = sha256_hex(script_content.as_bytes());
    let enabled = req.enabled.unwrap_or(true);

    let (source, affected) = state.with_db(|conn| {
        let id = Uuid::new_v4().to_string();
        let now = now_ms();
        let tx = conn.transaction()?;
        tx.execute(
            "INSERT INTO cloud_sources
             (id, name, version, description, author, source_url, script_content, script_hash, enabled, scope, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?11)",
            params![id, name, version, description, author, source_url, script_content, script_hash, i64::from(enabled), scope, now],
        )?;
        for gid in &group_ids {
            tx.execute("INSERT OR IGNORE INTO cloud_source_groups (source_id, group_id) VALUES (?1, ?2)", params![id, gid])?;
        }
        tx.commit()?;
        Ok((get_admin_source_item(conn, &id)?, affected_user_ids_for_source(conn, scope, &group_ids)?))
    })?;

    notify_sources_updated(&state, &source.id, affected, Some(Vec::new()));
    Ok((StatusCode::CREATED, Json(json!({ "source": source }))))
}

pub async fn admin_update_source(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(source_id): Path<String>,
    Json(req): Json<SourcePayloadRequest>,
) -> AppResult<Json<Value>> {
    let (cur, mut script_content, old_affected) = state.with_db(|conn| {
        let item = get_admin_source_item(conn, &source_id)?;
        let code: String = conn.query_row("SELECT script_content FROM cloud_sources WHERE id = ?1", params![source_id], |r| r.get(0))?;
        let old = affected_user_ids_for_source(conn, &item.scope, &item.group_ids)?;
        Ok((item, code, old))
    })?;

    let next_scope = req.scope.as_deref().map(str::trim).unwrap_or(&cur.scope).to_string();
    if next_scope != "global" && next_scope != "group" {
        return Err(AppError::bad_request("scope 只能为 global 或 group"));
    }

    let req_url = req.source_url.as_deref().filter(|s| !s.trim().is_empty())
        .map(|u| validate_remote_url(u, state.config().allow_private_source_urls))
        .transpose()?.map(|url| url.to_string());
    let mut next_url = cur.source_url.clone();
    if let Some(new_code) = req.script_content.filter(|s| !s.trim().is_empty()) {
        if new_code.len() > MAX_SCRIPT_BYTES {
            return Err(AppError::payload_too_large("脚本大小超过 4 MiB 限制"));
        }
        script_content = new_code;
        next_url = req_url;
    } else if let Some(url) = req_url {
        if cur.source_url.as_deref() != Some(url.as_str()) {
            script_content = fetch_remote_script(&state, &url).await?;
        }
        next_url = Some(url);
    }

    let meta = parse_lx_script_meta(&script_content);
    let next_name = pick_update_field(req.name, &cur.name, meta.name);
    let next_version = pick_update_field(req.version, &cur.version, meta.version);
    let next_desc = pick_update_field(req.description, &cur.description, meta.description);
    let next_author = pick_update_field(req.author, &cur.author, meta.author);
    let next_enabled = req.enabled.unwrap_or(cur.enabled);
    let next_hash = sha256_hex(script_content.as_bytes());
    let next_group_ids = if next_scope == "group" {
        req.group_ids.unwrap_or_else(|| cur.group_ids.clone())
    } else {
        Vec::new()
    };

    let (source, new_affected) = state.with_db(|conn| {
        let tx = conn.transaction()?;
        tx.execute(
            "UPDATE cloud_sources
             SET name = ?1, version = ?2, description = ?3, author = ?4, source_url = ?5,
                 script_content = ?6, script_hash = ?7, enabled = ?8, scope = ?9, updated_at = ?10
             WHERE id = ?11",
            params![next_name, next_version, next_desc, next_author, next_url, script_content, next_hash, i64::from(next_enabled), next_scope, now_ms(), source_id],
        )?;
        tx.execute("DELETE FROM cloud_source_groups WHERE source_id = ?1", params![source_id])?;
        for gid in &next_group_ids {
            tx.execute("INSERT OR IGNORE INTO cloud_source_groups (source_id, group_id) VALUES (?1, ?2)", params![source_id, gid])?;
        }
        tx.commit()?;
        Ok((get_admin_source_item(conn, &source_id)?, affected_user_ids_for_source(conn, &next_scope, &next_group_ids)?))
    })?;

    notify_sources_updated(&state, &source.id, old_affected, new_affected);
    Ok(Json(json!({ "source": source })))
}

pub async fn admin_refresh_source(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(source_id): Path<String>,
) -> AppResult<Json<Value>> {
    let cur = state.with_db(|conn| get_admin_source_item(conn, &source_id))?;
    let Some(url) = cur.source_url.as_deref() else {
        return Err(AppError::bad_request("该音源未配置远程链接，无法拉取刷新"));
    };
    let script_content = fetch_remote_script(&state, url).await?;
    let meta = parse_lx_script_meta(&script_content);
    let next_hash = sha256_hex(script_content.as_bytes());
    let next_version = pick_update_field(None, &cur.version, meta.version);
    let next_name = pick_update_field(None, &cur.name, meta.name);
    let next_desc = pick_update_field(None, &cur.description, meta.description);
    let next_author = pick_update_field(None, &cur.author, meta.author);

    let (source, affected) = state.with_db(|conn| {
        conn.execute(
            "UPDATE cloud_sources SET name = ?1, version = ?2, description = ?3, author = ?4, script_content = ?5, script_hash = ?6, updated_at = ?7 WHERE id = ?8",
            params![next_name, next_version, next_desc, next_author, script_content, next_hash, now_ms(), source_id],
        )?;
        let item = get_admin_source_item(conn, &source_id)?;
        let affected = affected_user_ids_for_source(conn, &item.scope, &item.group_ids)?;
        Ok((item, affected))
    })?;

    notify_sources_updated(&state, &source.id, affected, Some(Vec::new()));
    Ok(Json(json!({ "source": source })))
}

pub async fn admin_delete_source(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(source_id): Path<String>,
) -> AppResult<Json<Value>> {
    let affected = state.with_db(|conn| {
        let item = get_admin_source_item(conn, &source_id)?;
        let affected = affected_user_ids_for_source(conn, &item.scope, &item.group_ids)?;
        conn.execute("DELETE FROM cloud_sources WHERE id = ?1", params![source_id])?;
        Ok(affected)
    })?;
    notify_sources_updated(&state, &source_id, affected, Some(Vec::new()));
    Ok(Json(json!({ "ok": true })))
}

fn pick_field(explicit: Option<String>, parsed: Option<String>, fallback: &str) -> String {
    explicit
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .or(parsed)
        .unwrap_or_else(|| fallback.to_string())
}

fn pick_update_field(explicit: Option<String>, current: &str, parsed: Option<String>) -> String {
    if let Some(val) = explicit.map(|s| s.trim().to_string())
        && !val.is_empty()
    {
        return val;
    }
    if !current.trim().is_empty() {
        return current.to_string();
    }
    parsed.unwrap_or_default()
}
