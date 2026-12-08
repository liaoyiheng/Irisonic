use axum::{
    Json,
    extract::{Query, State},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use rusqlite::{Connection, OptionalExtension, Row, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use super::{
    share_conversations::CONVERSATION_SHARES,
    share_routes::{
        INBOX_SELECT, REVOKE_WINDOW_MS, SENT_SELECT, attach_sent_deliveries, count_unread,
        hydrate_live_playlist_share, read_inbox_item, read_sent_item, sent_deliveries_sql,
    },
};
use crate::{
    auth::AuthUser,
    error::{AppError, AppResult},
    state::AppState,
};

const PAGE_SIZE: usize = 20;

// A share can reach the same recipient through several groups. Prefer an unread
// delivery and break ties by ID so remaining unread deliveries stay actionable.
const VISIBLE_SHARES: &str = "
    WITH visible_shares AS (
        SELECT s.created_at, s.id AS share_id, NULL AS delivery_id
        FROM shares s WHERE s.sender_id = ?1
        UNION ALL
        SELECT s.created_at, s.id AS share_id,
               COALESCE(MIN(CASE WHEN d.read_at IS NULL THEN d.id END), MIN(d.id)) AS delivery_id
        FROM share_deliveries d JOIN shares s ON s.id = d.share_id
        WHERE d.recipient_id = ?1 AND s.revoked_at IS NULL AND d.dismissed_at IS NULL
          AND s.sender_id != ?1
        GROUP BY s.id, s.created_at
    )";

#[derive(Deserialize)]
pub(super) struct TimelineQuery {
    before: Option<String>,
    around: Option<String>,
}

#[derive(Deserialize, Serialize)]
struct Cursor {
    created_at: i64,
    share_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    scope: Option<(String, String, String)>,
}

impl Cursor {
    fn decode(encoded: &str) -> AppResult<Self> {
        let invalid = || AppError::bad_request("无效的分享时间线游标");
        let bytes = URL_SAFE_NO_PAD.decode(encoded).map_err(|_| invalid())?;
        let cursor: Self = serde_json::from_slice(&bytes).map_err(|_| invalid())?;
        if cursor.share_id.is_empty() {
            return Err(invalid());
        }
        Ok(cursor)
    }

    fn encode(&self) -> AppResult<String> {
        Ok(URL_SAFE_NO_PAD.encode(serde_json::to_vec(self)?))
    }
}

struct TimelineRow {
    cursor: Cursor,
    delivery_id: Option<String>,
}

fn read_timeline_row(row: &Row<'_>) -> rusqlite::Result<TimelineRow> {
    Ok(TimelineRow {
        cursor: Cursor {
            created_at: row.get(0)?,
            share_id: row.get(1)?,
            scope: None,
        },
        delivery_id: row.get(2)?,
    })
}

pub(super) async fn timeline(
    auth: AuthUser,
    State(state): State<AppState>,
    Query(query): Query<TimelineQuery>,
) -> AppResult<Json<Value>> {
    state.with_db(|conn| {
        let tx = conn.transaction()?;
        let mut page = page(&tx, &auth.user_id, None, query)?;
        page["unread_count"] = json!(count_unread(&tx, &auth.user_id)?);
        tx.commit()?;
        Ok(Json(page))
    })
}

type Conversation<'a> = (&'a str, &'a str);

pub(super) fn conversation_page(
    conn: &Connection,
    user_id: &str,
    kind: &str,
    id: &str,
    query: TimelineQuery,
) -> AppResult<Value> {
    page(conn, user_id, Some((kind, id)), query)
}

fn page(
    conn: &Connection,
    user_id: &str,
    conversation: Option<Conversation<'_>>,
    query: TimelineQuery,
) -> AppResult<Value> {
    if query.before.is_some() && query.around.is_some() {
        return Err(AppError::bad_request("before 和 around 不能同时使用"));
    }
    let scope = conversation.map(|(kind, id)| (user_id.into(), kind.into(), id.into()));
    let before = query.before.as_deref().map(Cursor::decode).transpose()?;
    if before.as_ref().is_some_and(|key| key.scope != scope) {
        return Err(AppError::bad_request("游标不属于该分享会话"));
    }
    let (mut rows, has_older, has_newer) = match query.around.as_deref() {
        Some(anchor_id) => around_page(conn, user_id, conversation, anchor_id)?,
        None => {
            let mut rows =
                select_rows(conn, user_id, conversation, before.as_ref(), Window::Before)?;
            let has_older = rows.len() > PAGE_SIZE;
            rows.truncate(PAGE_SIZE);
            let has_newer = conversation.is_some()
                && before.is_some()
                && !select_rows(
                    conn,
                    user_id,
                    conversation,
                    before.as_ref(),
                    Window::AnchorOrNewer,
                )?
                .is_empty();
            (rows, has_older, has_newer)
        }
    };
    let next_cursor = if has_older {
        rows.last_mut()
            .map(|row| {
                row.cursor.scope = scope;
                row.cursor.encode()
            })
            .transpose()?
    } else {
        None
    };
    let items = load_items(conn, user_id, conversation, rows)?;
    let mut response = json!({ "items": items, "next_cursor": next_cursor });
    if conversation.is_some() {
        response["has_newer"] = json!(has_newer);
    }
    Ok(response)
}

enum Window {
    Before,
    AnchorAndOlder,
    Newer,
    AnchorOrNewer,
}

fn visibility_sql(conversation: Option<Conversation<'_>>) -> &'static str {
    if conversation.is_some() {
        CONVERSATION_SHARES
    } else {
        VISIBLE_SHARES
    }
}

fn select_rows(
    conn: &Connection,
    user_id: &str,
    conversation: Option<Conversation<'_>>,
    cursor: Option<&Cursor>,
    window: Window,
) -> AppResult<Vec<TimelineRow>> {
    let (condition, ordering, limit) = match window {
        Window::Before => (
            "?4 IS NULL OR (created_at, share_id) < (?4, ?5)",
            "created_at DESC, share_id DESC",
            PAGE_SIZE + 1,
        ),
        Window::AnchorAndOlder => (
            "(created_at, share_id) <= (?4, ?5)",
            "created_at DESC, share_id DESC",
            PAGE_SIZE + 1,
        ),
        Window::Newer => (
            "(created_at, share_id) > (?4, ?5)",
            "created_at ASC, share_id ASC",
            PAGE_SIZE,
        ),
        Window::AnchorOrNewer => (
            "(created_at, share_id) >= (?4, ?5)",
            "created_at ASC, share_id ASC",
            1,
        ),
    };
    let visibility = visibility_sql(conversation);
    let mut stmt = conn.prepare(&format!(
        "{visibility}
         SELECT created_at, share_id, delivery_id FROM visible_shares
         WHERE {condition} ORDER BY {ordering} LIMIT ?6",
    ))?;
    let rows = stmt.query_map(
        params![
            user_id,
            conversation.map(|(kind, _)| kind),
            conversation.map(|(_, id)| id),
            cursor.map(|key| key.created_at),
            cursor.map(|key| key.share_id.as_str()),
            limit,
        ],
        read_timeline_row,
    )?;
    Ok(rows.collect::<Result<Vec<_>, _>>()?)
}

fn around_page(
    conn: &Connection,
    user_id: &str,
    conversation: Option<Conversation<'_>>,
    share_id: &str,
) -> AppResult<(Vec<TimelineRow>, bool, bool)> {
    let visibility = visibility_sql(conversation);
    let anchor = conn
        .query_row(
            &format!(
                "{visibility}
                 SELECT created_at, share_id, delivery_id FROM visible_shares WHERE share_id = ?4",
            ),
            params![
                user_id,
                conversation.map(|(kind, _)| kind),
                conversation.map(|(_, id)| id),
                share_id
            ],
            read_timeline_row,
        )
        .optional()?
        .ok_or_else(|| AppError::not_found("分享不存在"))?;
    let mut newer = select_rows(
        conn,
        user_id,
        conversation,
        Some(&anchor.cursor),
        Window::Newer,
    )?;
    let mut older = select_rows(
        conn,
        user_id,
        conversation,
        Some(&anchor.cursor),
        Window::AnchorAndOlder,
    )?;

    // Center the anchor when possible and use the other side to fill short pages.
    let newer_slots = newer
        .len()
        .min((PAGE_SIZE / 2 - 1).max(PAGE_SIZE.saturating_sub(older.len())));
    let older_slots = PAGE_SIZE - newer_slots;
    let has_older = older.len() > older_slots;
    let has_newer = newer.len() > newer_slots;
    newer.truncate(newer_slots);
    newer.reverse();
    older.truncate(older_slots);
    newer.extend(older);
    Ok((newer, has_older, has_newer))
}

fn load_items(
    conn: &Connection,
    user_id: &str,
    conversation: Option<Conversation<'_>>,
    rows: Vec<TimelineRow>,
) -> AppResult<Vec<Value>> {
    let mut inbox = conn.prepare(&format!(
        "{INBOX_SELECT} WHERE d.id = ?1 AND d.recipient_id = ?2",
    ))?;
    let mut sent = conn.prepare(&format!("{SENT_SELECT} WHERE id = ?1 AND sender_id = ?2"))?;
    let mut deliveries = conn.prepare(&sent_deliveries_sql(conversation.is_some()))?;
    let mut items = Vec::with_capacity(rows.len());
    for row in rows {
        let Cursor {
            created_at,
            share_id,
            ..
        } = row.cursor;
        let (direction, mut item) = if let Some(delivery_id) = row.delivery_id {
            let mut item = inbox.query_row(params![delivery_id, user_id], read_inbox_item)?;
            hydrate_live_playlist_share(conn, &mut item);
            ("incoming", item)
        } else {
            let (id, mut item) = sent.query_row(params![share_id, user_id], read_sent_item)?;
            if let Some((kind, peer_id)) = conversation {
                attach_sent_deliveries(&mut deliveries, params![id, kind, peer_id], &mut item)?;
                item["revoke_deadline"] = json!(created_at.saturating_add(REVOKE_WINDOW_MS));
            } else {
                attach_sent_deliveries(&mut deliveries, params![id], &mut item)?;
            }
            ("outgoing", item)
        };
        item["direction"] = json!(direction);
        item["created_at"] = json!(created_at);
        item["share_id"] = json!(share_id);
        items.push(item);
    }
    Ok(items)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn share_timeline_merges_and_pages_only_visible_shares() {
        let state = AppState::in_memory("admin", "AdminTestPassword123!").unwrap();
        state
            .with_db(|conn| {
                conn.execute_batch(
                    "INSERT INTO users (id, username, password_hash, nickname, created_at, updated_at)
                     VALUES ('me', 'me', '', 'Me', 0, 0), ('other', 'other', '', 'Other', 0, 0);
                     WITH RECURSIVE ids(n) AS (SELECT 0 UNION ALL SELECT n + 1 FROM ids WHERE n < 29)
                     INSERT INTO shares (id, sender_id, share_type, title, payload_json, created_at)
                     SELECT printf('sent-%02d', n), 'me', 'track', 'Sent', '{}', 1 FROM ids;
                     INSERT INTO shares (id, sender_id, share_type, title, payload_json, playlist_mode, revoked_at, created_at)
                     VALUES ('live', 'other', 'playlist', 'Snapshot', '{\"playlistId\":\"p\"}', 'live', NULL, 2),
                            ('hidden', 'other', 'track', 'Hidden', '{}', 'snapshot', NULL, 3),
                            ('revoked', 'other', 'track', 'Revoked', '{}', 'snapshot', 5, 4),
                            ('unrelated', 'other', 'track', 'Unrelated', '{}', 'snapshot', NULL, 5);
                     INSERT INTO share_deliveries (id, share_id, target_type, recipient_id, dismissed_at, created_at)
                     VALUES ('a', 'live', 'group', 'me', NULL, 2),
                            ('b', 'live', 'group', 'me', NULL, 2),
                            ('c', 'hidden', 'user', 'me', 5, 3),
                            ('d', 'revoked', 'user', 'me', NULL, 4),
                            ('e', 'sent-29', 'user', 'other', 5, 1);
                     UPDATE shares SET revoked_at = 5 WHERE id = 'sent-29';
                     INSERT INTO sync_items (user_id, entity_type, entity_id, cursor, payload_json, updated_at)
                     VALUES ('other', 'playlist', 'p', 1, '{\"name\":\"Live\",\"tracks\":[]}', 2);",
                )?;
                Ok(())
            })
            .unwrap();

        let page = get_page(&state, None, None).await.unwrap();
        let items = page["items"].as_array().unwrap();
        assert_eq!(items.len(), 20);
        assert_eq!(items[0]["share_id"], "live");
        assert_eq!(items[0]["direction"], "incoming");
        assert_eq!(items[0]["delivery_id"], "a");
        assert_eq!(items[0]["title"], "Live");
        assert_eq!(items[1]["share_id"], "sent-29");
        assert_eq!(items[1]["direction"], "outgoing");
        assert_eq!(items[1]["revoked_at"], 5);
        assert_eq!(items[1]["deliveries"][0]["dismissed_at"], 5);
        assert_eq!(items[19]["share_id"], "sent-11");
        assert_eq!(page["unread_count"], 2);

        let next = get_page(&state, page["next_cursor"].as_str(), None)
            .await
            .unwrap();
        assert_eq!(next["items"].as_array().unwrap().len(), 11);
        assert_eq!(next["items"][0]["share_id"], "sent-10");
        assert!(next["next_cursor"].is_null());
        assert_eq!(next["unread_count"], 2);

        let around = get_page(&state, None, Some("sent-14")).await.unwrap();
        assert_eq!(around["items"].as_array().unwrap().len(), 20);
        assert_eq!(around["items"][9]["share_id"], "sent-14");
        assert_eq!(around["items"][19]["share_id"], "sent-04");
        let after_around = get_page(&state, around["next_cursor"].as_str(), None)
            .await
            .unwrap();
        assert_eq!(after_around["items"][0]["share_id"], "sent-03");
        for share_id in ["hidden", "revoked", "unrelated"] {
            assert!(matches!(
                get_page(&state, None, Some(share_id)).await,
                Err(AppError::NotFound(_))
            ));
        }
    }

    #[tokio::test]
    async fn share_timeline_rejects_invalid_queries_and_invisible_anchors() {
        let state = AppState::in_memory("admin", "AdminTestPassword123!").unwrap();
        assert!(matches!(
            get_page(&state, Some("invalid!"), None).await,
            Err(AppError::BadRequest(_))
        ));
        assert!(matches!(
            get_page(&state, Some(""), Some("unknown")).await,
            Err(AppError::BadRequest(_))
        ));
        assert!(matches!(
            get_page(&state, None, Some("unknown")).await,
            Err(AppError::NotFound(_))
        ));
    }

    async fn get_page(
        state: &AppState,
        before: Option<&str>,
        around: Option<&str>,
    ) -> AppResult<Value> {
        let auth = AuthUser {
            user_id: "me".into(),
            session_id: String::new(),
            device_id: String::new(),
            role: "member".into(),
            token_version: 1,
        };
        timeline(
            auth,
            State(state.clone()),
            Query(TimelineQuery {
                before: before.map(str::to_owned),
                around: around.map(str::to_owned),
            }),
        )
        .await
        .map(|Json(body)| body)
    }
}
