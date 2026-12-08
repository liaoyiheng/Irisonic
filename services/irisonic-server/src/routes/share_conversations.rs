use axum::{
    Json,
    extract::{Path, Query, State},
};
use rusqlite::{Connection, params};
use serde_json::{Value, json};

use super::share_timeline::{self, TimelineQuery};
use crate::{
    auth::AuthUser,
    error::{AppError, AppResult},
    models::{avatar_url_from_file, now_ms},
    state::AppState,
};

// Membership gates group conversations, but never grants access to a share
// without an actual delivery in that conversation. Direct history needs no
// current friendship. The NULL scope is used for the conversation list only.
pub(super) const CONVERSATION_SHARES: &str = "
    WITH current_groups AS (
        SELECT group_id FROM group_members WHERE user_id = ?1
    ), candidate_deliveries AS (
        SELECT s.id AS share_id, s.created_at, d.target_type AS kind,
               CASE WHEN d.target_type = 'group' THEN d.group_id
                    WHEN s.sender_id = ?1 THEN d.recipient_id ELSE s.sender_id END AS peer_id,
               CASE WHEN s.sender_id = ?1 THEN NULL ELSE d.id END AS delivery_id,
               CASE WHEN s.sender_id != ?1 AND d.read_at IS NULL THEN 1 ELSE 0 END AS unread
        FROM shares s JOIN share_deliveries d ON d.share_id = s.id
        WHERE (s.sender_id = ?1 OR (d.recipient_id = ?1 AND s.revoked_at IS NULL AND d.dismissed_at IS NULL))
          AND (d.target_type = 'user' OR (d.target_type = 'group' AND d.group_id IN (SELECT group_id FROM current_groups)))
    ), visible_shares AS (
        SELECT created_at, share_id, kind, peer_id,
               COALESCE(MIN(CASE WHEN unread = 1 THEN delivery_id END), MIN(delivery_id)) AS delivery_id,
               SUM(unread) AS unread
        FROM candidate_deliveries
        WHERE (?2 IS NULL OR kind = ?2) AND (?3 IS NULL OR peer_id = ?3)
        GROUP BY kind, peer_id, share_id, created_at
    )";

const CONVERSATION_DIRECTORY: &str = "
    , user_peers AS (
        SELECT gm.user_id AS id
        FROM group_members gm JOIN users u ON u.id = gm.user_id
        WHERE gm.group_id IN (SELECT group_id FROM current_groups) AND gm.user_id != ?1 AND u.enabled = 1
        UNION
        SELECT peer_id FROM visible_shares WHERE kind = 'user'
    ), conversations AS (
        SELECT g.id, 'group' AS kind, g.name, NULL AS avatar_file
        FROM groups g JOIN current_groups cg ON cg.group_id = g.id
        UNION ALL
        SELECT u.id, 'user', COALESCE(NULLIF(u.nickname, ''), u.username), u.avatar_file
        FROM users u JOIN user_peers p ON p.id = u.id
    )";

pub(super) async fn list(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    state.with_db(|conn| {
        let mut stmt = conn.prepare(&format!(
            "{CONVERSATION_SHARES}{CONVERSATION_DIRECTORY}, ranked AS (
                SELECT *, ROW_NUMBER() OVER (PARTITION BY kind, peer_id ORDER BY created_at DESC, share_id DESC) AS position,
                       SUM(unread) OVER (PARTITION BY kind, peer_id) AS unread_count
                FROM visible_shares
            )
            SELECT c.id, c.kind, c.name, c.avatar_file, COALESCE(r.unread_count, 0),
                   r.share_id, r.created_at, r.delivery_id, s.title, s.message, s.share_type
            FROM conversations c LEFT JOIN ranked r ON r.kind = c.kind AND r.peer_id = c.id AND r.position = 1
            LEFT JOIN shares s ON s.id = r.share_id
            ORDER BY r.created_at DESC, r.share_id DESC, c.name, c.kind, c.id"
        ))?;
        let items = stmt.query_map(params![auth.user_id, None::<String>, None::<String>], |row| {
            let unread_count: i64 = row.get(4)?;
            let latest = if let Some(share_id) = row.get::<_, Option<String>>(5)? {
                json!({
                    "share_id": share_id, "created_at": row.get::<_, i64>(6)?,
                    "direction": if row.get::<_, Option<String>>(7)?.is_some() { "incoming" } else { "outgoing" },
                    "title": row.get::<_, String>(8)?, "message": row.get::<_, String>(9)?,
                    "share_type": row.get::<_, String>(10)?,
                })
            } else {
                Value::Null
            };
            Ok((unread_count, json!({
                "id": row.get::<_, String>(0)?, "kind": row.get::<_, String>(1)?,
                "name": row.get::<_, String>(2)?,
                "avatar_url": avatar_url_from_file(row.get::<_, Option<String>>(3)?.as_deref()),
                "latest": latest, "unread_count": unread_count,
            })))
        })?;
        let mut unread_count = 0;
        let mut conversations = Vec::new();
        for item in items {
            let (unread, conversation) = item?;
            unread_count += unread;
            conversations.push(conversation);
        }
        Ok(Json(json!({ "items": conversations, "unread_count": unread_count })))
    })
}

pub(super) async fn timeline(
    auth: AuthUser,
    State(state): State<AppState>,
    Path((kind, id)): Path<(String, String)>,
    Query(query): Query<TimelineQuery>,
) -> AppResult<Json<Value>> {
    if kind != "user" && kind != "group" {
        return Err(AppError::bad_request("无效的分享会话类型"));
    }
    state.with_db(|conn| {
        let tx = conn.transaction()?;
        let unread_count = conversation_unread(&tx, &auth.user_id, &kind, &id)?;
        let mut page = share_timeline::conversation_page(&tx, &auth.user_id, &kind, &id, query)?;
        tx.commit()?;
        page["unread_count"] = json!(unread_count);
        page["server_time"] = json!(now_ms());
        Ok(Json(page))
    })
}

fn conversation_unread(conn: &Connection, user_id: &str, kind: &str, id: &str) -> AppResult<i64> {
    let (permitted, unread): (bool, i64) = conn.query_row(
        &format!(
            "{CONVERSATION_SHARES}{CONVERSATION_DIRECTORY}
             SELECT EXISTS(SELECT 1 FROM conversations WHERE kind = ?2 AND id = ?3),
                    COALESCE(SUM(unread), 0) FROM visible_shares"
        ),
        params![user_id, kind, id],
        |row| Ok((row.get(0)?, row.get(1)?)),
    )?;
    if !permitted {
        return Err(AppError::not_found("分享会话不存在"));
    }
    Ok(unread)
}

pub(super) fn notify_changed(state: &AppState, actor: &str, mut peers: Vec<String>) {
    peers.push(actor.to_owned());
    state
        .ws()
        .send_to_users(&peers, "share_conversations_changed", Value::Null);
}
