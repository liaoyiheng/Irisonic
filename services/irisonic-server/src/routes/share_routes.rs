use std::collections::HashSet;

use axum::{
    Json,
    extract::{Path, State},
    http::StatusCode,
};
use rusqlite::{Connection, OptionalExtension, Row, params};
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use super::share_conversations::notify_changed;
use crate::{
    auth::AuthUser,
    error::{AppError, AppResult},
    models::{MemberGroupItem, UserBrief, avatar_url_from_file, now_ms},
    state::AppState,
};

pub(super) const REVOKE_WINDOW_MS: i64 = 180_000;

#[derive(Debug, Deserialize)]
pub struct CreateShareRequest {
    pub share_type: String,
    pub title: String,
    #[serde(default)]
    pub message: String,
    pub payload: Value,
    pub playlist_mode: Option<String>,
    #[serde(default)]
    pub target_group_ids: Vec<String>,
    #[serde(default)]
    pub target_user_ids: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct ReactRequest {
    pub reacted: bool,
}

fn read_user_brief(r: &Row<'_>, offset: usize) -> rusqlite::Result<UserBrief> {
    let avatar_file: Option<String> = r.get(offset + 3)?;
    Ok(UserBrief {
        id: r.get(offset)?,
        username: r.get(offset + 1)?,
        nickname: r.get(offset + 2)?,
        avatar_url: avatar_url_from_file(avatar_file.as_deref()),
        role: r.get(offset + 4)?,
        enabled: r.get::<_, i64>(offset + 5)? != 0,
    })
}

pub async fn list_my_groups(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let groups = state.with_db(|conn| {
        let mut g_stmt = conn.prepare(
            "SELECT g.id, g.name, g.description
             FROM groups g JOIN group_members gm ON gm.group_id = g.id
             WHERE gm.user_id = ?1 ORDER BY g.name ASC",
        )?;
        let raw = g_stmt
            .query_map(params![auth.user_id], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?, r.get::<_, String>(2)?)))?
            .collect::<Result<Vec<_>, _>>()?;
        drop(g_stmt);

        let mut m_stmt = conn.prepare(
            "SELECT u.id, u.username, u.nickname, u.avatar_file, u.role, u.enabled
             FROM users u JOIN group_members gm ON gm.user_id = u.id
             WHERE gm.group_id = ?1 AND u.enabled = 1
             ORDER BY u.nickname ASC, u.username ASC",
        )?;
        let mut out = Vec::with_capacity(raw.len());
        for (id, name, description) in raw {
            let members = m_stmt
                .query_map(params![id], |r| read_user_brief(r, 0))?
                .collect::<Result<Vec<_>, _>>()?;
            out.push(MemberGroupItem { id, name, description, members });
        }
        Ok(out)
    })?;
    Ok(Json(json!({ "groups": groups })))
}

pub async fn create_share(
    auth: AuthUser,
    State(state): State<AppState>,
    Json(req): Json<CreateShareRequest>,
) -> AppResult<(StatusCode, Json<Value>)> {
    let share_type = req.share_type.trim();
    if share_type != "track" && share_type != "playlist" {
        return Err(AppError::bad_request("share_type 只能为 track 或 playlist"));
    }
    let playlist_mode = req.playlist_mode.as_deref().unwrap_or("snapshot").trim();
    if playlist_mode != "snapshot" && playlist_mode != "live" {
        return Err(AppError::bad_request("playlist_mode 只能为 snapshot 或 live"));
    }
    let title = req.title.trim();
    if title.is_empty() || title.chars().count() > 200 {
        return Err(AppError::bad_request("分享标题不能为空且不超过 200 字符"));
    }
    if req.message.trim().chars().count() > 1000 {
        return Err(AppError::bad_request("分享附言不能超过 1000 字符"));
    }
    if req.target_group_ids.is_empty() && req.target_user_ids.is_empty() {
        return Err(AppError::bad_request("请至少选择一个目标分组或成员"));
    }
    let payload_json = serde_json::to_string(&req.payload)?;
    let message = req.message.trim().to_string();

    let (share_id, created_at, delivered_count, recipient_ids) = state.with_db(|conn| {
        let mut group_targets = Vec::new();
        let mut seen_groups = HashSet::new();
        for gid in &req.target_group_ids {
            if !seen_groups.insert(gid.clone()) {
                continue;
            }
            let gname: Option<String> = conn
                .query_row(
                    "SELECT g.name FROM groups g JOIN group_members gm ON gm.group_id = g.id WHERE g.id = ?1 AND gm.user_id = ?2",
                    params![gid, auth.user_id],
                    |r| r.get(0),
                )
                .optional()?;
            let Some(name) = gname else {
                return Err(AppError::forbidden("无权向非所属分组发送分享"));
            };
            group_targets.push((gid.clone(), name));
        }

        let mut direct_targets = Vec::new();
        let mut seen_direct = HashSet::new();
        for uid in &req.target_user_ids {
            if uid == &auth.user_id {
                return Err(AppError::bad_request("不能给自己发送分享"));
            }
            if !seen_direct.insert(uid.clone()) {
                continue;
            }
            let shared_group = conn
                .query_row(
                    "SELECT 1 FROM group_members a
                     JOIN group_members b ON a.group_id = b.group_id
                     JOIN users u ON u.id = b.user_id
                     WHERE a.user_id = ?1 AND b.user_id = ?2 AND u.enabled = 1 LIMIT 1",
                    params![auth.user_id, uid],
                    |_| Ok(true),
                )
                .optional()?
                .unwrap_or(false);
            if !shared_group {
                return Err(AppError::forbidden("只能向同分组成员发送分享"));
            }
            direct_targets.push(uid.clone());
        }

        let share_id = Uuid::new_v4().to_string();
        let now = now_ms();
        let tx = conn.transaction()?;
        tx.execute(
            "INSERT INTO shares (id, sender_id, share_type, title, message, payload_json, playlist_mode, revoked_at, created_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, NULL, ?8)",
            params![share_id, auth.user_id, share_type, title, message, payload_json, playlist_mode, now],
        )?;

        let mut deliveries = 0usize;
        let mut covered = HashSet::new();
        let mut seen_group_delivery = HashSet::new();

        for (gid, gname) in &group_targets {
            let mut stmt = tx.prepare(
                "SELECT u.id FROM users u JOIN group_members gm ON gm.user_id = u.id
                 WHERE gm.group_id = ?1 AND u.enabled = 1 AND u.id != ?2",
            )?;
            let member_ids = stmt
                .query_map(params![gid, auth.user_id], |r| r.get::<_, String>(0))?
                .collect::<Result<Vec<_>, _>>()?;
            drop(stmt);

            for rid in member_ids {
                if !seen_group_delivery.insert((rid.clone(), gid.clone())) {
                    continue;
                }
                tx.execute(
                    "INSERT INTO share_deliveries
                     (id, share_id, target_type, group_id, group_name, recipient_id, read_at, reacted_at, dismissed_at, created_at)
                     VALUES (?1, ?2, 'group', ?3, ?4, ?5, NULL, NULL, NULL, ?6)",
                    params![Uuid::new_v4().to_string(), share_id, gid, gname, rid, now],
                )?;
                covered.insert(rid);
                deliveries += 1;
            }
        }

        for rid in direct_targets {
            if covered.contains(&rid) {
                continue;
            }
            tx.execute(
                "INSERT INTO share_deliveries
                 (id, share_id, target_type, group_id, group_name, recipient_id, read_at, reacted_at, dismissed_at, created_at)
                 VALUES (?1, ?2, 'user', NULL, NULL, ?3, NULL, NULL, NULL, ?4)",
                params![Uuid::new_v4().to_string(), share_id, rid, now],
            )?;
            covered.insert(rid);
            deliveries += 1;
        }
        tx.commit()?;
        Ok((share_id, now, deliveries, covered.into_iter().collect::<Vec<_>>()))
    })?;

    state.ws().send_to_users(
        &recipient_ids,
        "share_received",
        json!({ "share_id": share_id, "share_type": share_type, "title": title, "sender_id": auth.user_id, "created_at": created_at }),
    );
    notify_changed(&state, &auth.user_id, recipient_ids);
    Ok((
        StatusCode::CREATED,
        Json(json!({
            "share": { "id": share_id, "share_type": share_type, "title": title, "message": message, "playlist_mode": playlist_mode, "created_at": created_at },
            "delivered_count": delivered_count,
        })),
    ))
}

pub(super) fn count_unread(conn: &Connection, user_id: &str) -> AppResult<i64> {
    Ok(conn.query_row(
        "SELECT COUNT(*) FROM share_deliveries d JOIN shares s ON s.id = d.share_id
         WHERE d.recipient_id = ?1 AND s.revoked_at IS NULL AND d.dismissed_at IS NULL AND d.read_at IS NULL",
        params![user_id],
        |r| r.get(0),
    )?)
}

pub(super) const INBOX_SELECT: &str = "
    SELECT d.id, d.share_id, s.share_type, s.title, s.message, s.payload_json,
           s.playlist_mode, d.target_type, d.group_id, d.group_name,
           d.read_at, d.reacted_at, d.created_at,
           u.id, u.username, u.nickname, u.avatar_file, u.role, u.enabled
    FROM share_deliveries d
    JOIN shares s ON s.id = d.share_id
    JOIN users u ON u.id = s.sender_id";

pub(super) fn read_inbox_item(r: &Row<'_>) -> rusqlite::Result<Value> {
    let delivery_id: String = r.get(0)?;
    let payload_raw: String = r.get(5)?;
    Ok(json!({
        "id": delivery_id, "delivery_id": delivery_id,
        "share_id": r.get::<_, String>(1)?, "share_type": r.get::<_, String>(2)?,
        "title": r.get::<_, String>(3)?, "message": r.get::<_, String>(4)?,
        "payload": serde_json::from_str::<Value>(&payload_raw).unwrap_or(Value::Null),
        "playlist_mode": r.get::<_, String>(6)?,
        "target_type": r.get::<_, String>(7)?, "group_id": r.get::<_, Option<String>>(8)?,
        "group_name": r.get::<_, Option<String>>(9)?, "read_at": r.get::<_, Option<i64>>(10)?,
        "reacted_at": r.get::<_, Option<i64>>(11)?, "created_at": r.get::<_, i64>(12)?,
        "sender": read_user_brief(r, 13)?,
    }))
}

pub async fn inbox(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let (items, unread_count) = state.with_db(|conn| {
        let mut stmt = conn.prepare(&format!(
            "{INBOX_SELECT}
             WHERE d.recipient_id = ?1 AND s.revoked_at IS NULL AND d.dismissed_at IS NULL
             ORDER BY d.created_at DESC",
        ))?;
        let mut items = stmt
            .query_map(params![auth.user_id], read_inbox_item)?
            .collect::<Result<Vec<_>, _>>()?;
        drop(stmt);
        for item in &mut items {
            hydrate_live_playlist_share(conn, item);
        }
        Ok((items, count_unread(conn, &auth.user_id)?))
    })?;
    Ok(Json(json!({ "items": items, "unread_count": unread_count })))
}

pub(super) fn hydrate_live_playlist_share(conn: &Connection, item: &mut Value) {
    let is_live = item.get("share_type").and_then(Value::as_str) == Some("playlist")
        && item.get("playlist_mode").and_then(Value::as_str) == Some("live");
    if !is_live {
        return;
    }
    let Some(sender_id) = item.pointer("/sender/id").and_then(Value::as_str) else {
        return;
    };
    let playlist_id = item
        .pointer("/payload/playlistId")
        .or_else(|| item.pointer("/payload/playlist_id"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let Some(pid) = playlist_id else {
        return;
    };
    let live_raw: Option<String> = conn
        .query_row(
            "SELECT payload_json FROM sync_items
             WHERE user_id = ?1 AND entity_type = 'playlist' AND entity_id = ?2 AND deleted_at IS NULL",
            params![sender_id, pid],
            |r| r.get(0),
        )
        .optional()
        .ok()
        .flatten()
        .flatten();
    let Some(raw) = live_raw else {
        return;
    };
    let Ok(live_val) = serde_json::from_str::<Value>(&raw) else {
        return;
    };
    if let Some(name) = live_val.get("name").and_then(Value::as_str).filter(|s| !s.is_empty()) {
        item["title"] = Value::String(name.to_string());
    }
    if let Some(tracks) = live_val.get("tracks").and_then(Value::as_array) {
        if let Some(payload_obj) = item.get_mut("payload").and_then(Value::as_object_mut) {
            payload_obj.insert("tracks".to_string(), Value::Array(tracks.clone()));
            if let Some(name) = live_val.get("name").and_then(Value::as_str) {
                payload_obj.insert("name".to_string(), Value::String(name.to_string()));
            }
        }
    }
}

pub(super) const SENT_SELECT: &str = "
    SELECT id, share_type, title, message, payload_json, playlist_mode, revoked_at, created_at
    FROM shares";

pub(super) fn sent_deliveries_sql(scoped: bool) -> String {
    let scope = if scoped {
        "AND d.target_type = ?2 AND CASE WHEN ?2 = 'group' THEN d.group_id ELSE d.recipient_id END = ?3"
    } else {
        ""
    };
    format!("SELECT d.id, d.target_type, d.group_id, d.group_name, d.read_at, d.reacted_at, d.dismissed_at,
                    u.id, u.username, u.nickname, u.avatar_file, u.role, u.enabled
             FROM share_deliveries d JOIN users u ON u.id = d.recipient_id
             WHERE d.share_id = ?1 {scope} ORDER BY d.created_at ASC")
}

pub(super) fn read_sent_item(r: &Row<'_>) -> rusqlite::Result<(String, Value)> {
    let id: String = r.get(0)?;
    let payload_raw: String = r.get(4)?;
    let item = json!({
        "id": id, "share_type": r.get::<_, String>(1)?, "title": r.get::<_, String>(2)?,
        "message": r.get::<_, String>(3)?,
        "payload": serde_json::from_str::<Value>(&payload_raw).unwrap_or(Value::Null),
        "playlist_mode": r.get::<_, String>(5)?, "revoked_at": r.get::<_, Option<i64>>(6)?,
        "created_at": r.get::<_, i64>(7)?,
    });
    Ok((id, item))
}

pub(super) fn attach_sent_deliveries(
    stmt: &mut rusqlite::Statement<'_>,
    params: impl rusqlite::Params,
    item: &mut Value,
) -> rusqlite::Result<()> {
    let deliveries = stmt
        .query_map(params, |r| {
            let user = read_user_brief(r, 7)?;
            Ok(json!({
                "delivery_id": r.get::<_, String>(0)?, "target_type": r.get::<_, String>(1)?,
                "group_id": r.get::<_, Option<String>>(2)?, "group_name": r.get::<_, Option<String>>(3)?,
                "read_at": r.get::<_, Option<i64>>(4)?, "reacted_at": r.get::<_, Option<i64>>(5)?,
                "dismissed_at": r.get::<_, Option<i64>>(6)?, "recipient": &user, "user": &user,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let deliveries = Value::Array(deliveries);
    item["deliveries"] = deliveries.clone();
    item["recipients"] = deliveries;
    Ok(())
}

pub async fn sent(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let items = state.with_db(|conn| {
        let mut s_stmt = conn.prepare(&format!(
            "{SENT_SELECT} WHERE sender_id = ?1 ORDER BY created_at DESC",
        ))?;
        let mut d_stmt = conn.prepare(&sent_deliveries_sql(false))?;
        let mut items = Vec::new();
        for share in s_stmt.query_map(params![auth.user_id], read_sent_item)? {
            let (id, mut item) = share?;
            attach_sent_deliveries(&mut d_stmt, params![id], &mut item)?;
            items.push(item);
        }
        Ok(items)
    })?;
    Ok(Json(json!({ "items": items })))
}

pub async fn mark_read(
    auth: AuthUser,
    State(state): State<AppState>,
    Path(delivery_id): Path<String>,
) -> AppResult<Json<Value>> {
    let (sender_id, unread_count) = state.with_db(|conn| {
        let sender_id = conn.query_row(
            "UPDATE share_deliveries SET read_at = COALESCE(read_at, ?1) WHERE id = ?2 AND recipient_id = ?3
             RETURNING (SELECT sender_id FROM shares WHERE id = share_deliveries.share_id)",
            params![now_ms(), delivery_id, auth.user_id],
            |row| row.get::<_, String>(0),
        ).optional()?.ok_or_else(|| AppError::not_found("分享投递记录不存在"))?;
        Ok((sender_id, count_unread(conn, &auth.user_id)?))
    })?;
    notify_changed(&state, &auth.user_id, vec![sender_id]);
    Ok(Json(json!({ "ok": true, "unread_count": unread_count })))
}

pub async fn react(
    auth: AuthUser,
    State(state): State<AppState>,
    Path(delivery_id): Path<String>,
    Json(req): Json<ReactRequest>,
) -> AppResult<Json<Value>> {
    let (share_id, sender_id, reacted_at) = state.with_db(|conn| {
        let row: Option<(String, String, Option<i64>)> = conn
            .query_row(
                "SELECT d.share_id, s.sender_id, s.revoked_at
                 FROM share_deliveries d JOIN shares s ON s.id = d.share_id
                 WHERE d.id = ?1 AND d.recipient_id = ?2",
                params![delivery_id, auth.user_id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        let Some((share_id, sender_id, revoked_at)) = row else {
            return Err(AppError::not_found("分享投递记录不存在"));
        };
        if revoked_at.is_some() {
            return Err(AppError::bad_request("该分享已被撤回"));
        }
        let reacted_at = if req.reacted { Some(now_ms()) } else { None };
        conn.execute("UPDATE share_deliveries SET reacted_at = ?1 WHERE id = ?2", params![reacted_at, delivery_id])?;
        Ok((share_id, sender_id, reacted_at))
    })?;

    state.ws().send_to_user(
        &sender_id,
        "share_reacted",
        json!({ "share_id": share_id, "delivery_id": delivery_id, "user_id": auth.user_id, "reacted": req.reacted, "reacted_at": reacted_at }),
        None,
    );
    notify_changed(&state, &auth.user_id, vec![sender_id]);
    Ok(Json(json!({ "ok": true, "reacted_at": reacted_at })))
}

pub async fn dismiss_delivery(
    auth: AuthUser,
    State(state): State<AppState>,
    Path(delivery_id): Path<String>,
) -> AppResult<Json<Value>> {
    let sender_id = state.with_db(|conn| {
        conn.query_row(
            "UPDATE share_deliveries SET dismissed_at = ?1 WHERE id = ?2 AND recipient_id = ?3
             RETURNING (SELECT sender_id FROM shares WHERE id = share_deliveries.share_id)",
            params![now_ms(), delivery_id, auth.user_id],
            |row| row.get::<_, String>(0),
        ).optional()?.ok_or_else(|| AppError::not_found("分享投递记录不存在"))
    })?;
    notify_changed(&state, &auth.user_id, vec![sender_id]);
    Ok(Json(json!({ "ok": true })))
}

pub async fn revoke_share(
    auth: AuthUser,
    State(state): State<AppState>,
    Path(share_id): Path<String>,
) -> AppResult<Json<Value>> {
    let recipients = state.with_db(|conn| {
        let share: Option<(String, i64, Option<i64>)> = conn
            .query_row(
                "SELECT sender_id, created_at, revoked_at FROM shares WHERE id = ?1",
                params![share_id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        let Some((sender_id, created_at, revoked_at)) = share else {
            return Err(AppError::not_found("分享不存在"));
        };
        if sender_id != auth.user_id {
            return Err(AppError::forbidden("仅发送者可撤回该分享"));
        }
        if revoked_at.is_some() {
            return Ok(Vec::new());
        }
        let now = now_ms();
        if now >= created_at.saturating_add(REVOKE_WINDOW_MS) {
            return Err(AppError::conflict("分享超过 3 分钟，无法撤回"));
        }
        conn.execute("UPDATE shares SET revoked_at = ?1 WHERE id = ?2", params![now, share_id])?;
        let mut stmt = conn.prepare("SELECT DISTINCT recipient_id FROM share_deliveries WHERE share_id = ?1")?;
        Ok(stmt.query_map(params![share_id], |r| r.get::<_, String>(0))?.collect::<Result<Vec<_>, _>>()?)
    })?;

    state.ws().send_to_users(&recipients, "share_revoked", json!({ "share_id": share_id }));
    notify_changed(&state, &auth.user_id, recipients);
    Ok(Json(json!({ "ok": true })))
}
