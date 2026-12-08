use std::collections::{HashMap, HashSet};

use axum::{
    Json,
    extract::{Query, State},
};
use rusqlite::{Connection, OptionalExtension, Transaction, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::{
    auth::AuthUser,
    error::{AppError, AppResult},
    models::{SyncItemDto, now_ms},
    state::AppState,
};

#[derive(Debug, Deserialize)]
pub struct PullQuery {
    #[serde(default)]
    pub since: i64,
}

#[derive(Debug, Deserialize)]
pub struct SyncMutationInput {
    pub entity_type: String,
    pub entity_id: String,
    pub payload: Option<Value>,
    #[serde(default)]
    pub deleted: bool,
    pub updated_at: Option<i64>,
}

#[derive(Debug, Deserialize)]
pub struct PushRequest {
    pub mutations: Vec<SyncMutationInput>,
}

#[derive(Debug, Deserialize)]
pub struct MergeRequest {
    pub strategy: String,
    #[serde(default)]
    pub items: Vec<SyncMutationInput>,
}

fn validate_mutation(m: &SyncMutationInput) -> AppResult<()> {
    let (et, eid) = (m.entity_type.trim(), m.entity_id.trim());
    if et.is_empty() || eid.is_empty() {
        return Err(AppError::bad_request("entity_type 和 entity_id 不能为空"));
    }
    if et == "online_playlist" && eid.starts_with("leaderboard:") {
        return Err(AppError::bad_request("不允许同步排行榜 online_playlist"));
    }
    Ok(())
}

fn current_cursor(conn: &Connection, user_id: &str) -> AppResult<i64> {
    Ok(conn
        .query_row("SELECT last_cursor FROM sync_cursors WHERE user_id = ?1", params![user_id], |r| r.get(0))
        .optional()?
        .unwrap_or(0))
}

fn next_cursor(tx: &Transaction<'_>, user_id: &str) -> AppResult<i64> {
    tx.execute(
        "INSERT INTO sync_cursors (user_id, last_cursor) VALUES (?1, 1)
         ON CONFLICT(user_id) DO UPDATE SET last_cursor = last_cursor + 1",
        params![user_id],
    )?;
    Ok(tx.query_row("SELECT last_cursor FROM sync_cursors WHERE user_id = ?1", params![user_id], |r| r.get(0))?)
}

fn upsert_sync_item(
    tx: &Transaction<'_>,
    user_id: &str,
    entity_type: &str,
    entity_id: &str,
    payload: Option<&Value>,
    deleted: bool,
    updated_at: i64,
) -> AppResult<SyncItemDto> {
    let cursor = next_cursor(tx, user_id)?;
    let payload_json = match payload {
        Some(v) if !deleted => Some(serde_json::to_string(v)?),
        _ => None,
    };
    let deleted_at = if deleted { Some(updated_at) } else { None };
    tx.execute(
        "INSERT INTO sync_items (user_id, entity_type, entity_id, cursor, payload_json, version, deleted_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, 1, ?6, ?7)
         ON CONFLICT(user_id, entity_type, entity_id) DO UPDATE SET
             cursor = excluded.cursor, payload_json = excluded.payload_json,
             version = sync_items.version + 1, deleted_at = excluded.deleted_at,
             updated_at = excluded.updated_at",
        params![user_id, entity_type, entity_id, cursor, payload_json, deleted_at, updated_at],
    )?;
    let version: i64 = tx.query_row(
        "SELECT version FROM sync_items WHERE user_id = ?1 AND entity_type = ?2 AND entity_id = ?3",
        params![user_id, entity_type, entity_id],
        |r| r.get(0),
    )?;
    Ok(SyncItemDto {
        entity_type: entity_type.to_string(),
        entity_id: entity_id.to_string(),
        cursor,
        payload: if deleted { None } else { payload.cloned() },
        version,
        deleted,
        deleted_at,
        updated_at,
    })
}

fn load_sync_items(
    conn: &Connection,
    user_id: &str,
    since: Option<i64>,
    active_only: bool,
) -> AppResult<Vec<SyncItemDto>> {
    let sql = match (since.is_some(), active_only) {
        (true, false) => {
            "SELECT entity_type, entity_id, cursor, payload_json, version, deleted_at, updated_at
             FROM sync_items WHERE user_id = ?1 AND cursor > ?2 ORDER BY cursor ASC"
        }
        (false, true) => {
            "SELECT entity_type, entity_id, cursor, payload_json, version, deleted_at, updated_at
             FROM sync_items WHERE user_id = ?1 AND deleted_at IS NULL ORDER BY cursor ASC"
        }
        (false, false) => {
            "SELECT entity_type, entity_id, cursor, payload_json, version, deleted_at, updated_at
             FROM sync_items WHERE user_id = ?1 ORDER BY cursor ASC"
        }
        (true, true) => {
            "SELECT entity_type, entity_id, cursor, payload_json, version, deleted_at, updated_at
             FROM sync_items WHERE user_id = ?1 AND cursor > ?2 AND deleted_at IS NULL ORDER BY cursor ASC"
        }
    };
    let mut stmt = conn.prepare(sql)?;
    let map_row = |r: &rusqlite::Row<'_>| -> rusqlite::Result<SyncItemDto> {
        let payload_json: Option<String> = r.get(3)?;
        let deleted_at: Option<i64> = r.get(5)?;
        Ok(SyncItemDto {
            entity_type: r.get(0)?,
            entity_id: r.get(1)?,
            cursor: r.get(2)?,
            payload: payload_json.and_then(|raw| serde_json::from_str::<Value>(&raw).ok()),
            version: r.get(4)?,
            deleted: deleted_at.is_some(),
            deleted_at,
            updated_at: r.get(6)?,
        })
    };
    let items = if let Some(since_val) = since {
        stmt.query_map(params![user_id, since_val], map_row)?.collect::<Result<Vec<_>, _>>()?
    } else {
        stmt.query_map(params![user_id], map_row)?.collect::<Result<Vec<_>, _>>()?
    };
    Ok(items)
}

pub async fn pull(
    auth: AuthUser,
    State(state): State<AppState>,
    Query(query): Query<PullQuery>,
) -> AppResult<Json<Value>> {
    let since = query.since.max(0);
    let (cursor, items) = state.with_db(|conn| {
        Ok((
            current_cursor(conn, &auth.user_id)?,
            load_sync_items(conn, &auth.user_id, Some(since), false)?,
        ))
    })?;
    Ok(Json(json!({ "cursor": cursor, "items": items })))
}

pub async fn push(
    auth: AuthUser,
    State(state): State<AppState>,
    Json(req): Json<PushRequest>,
) -> AppResult<Json<Value>> {
    if req.mutations.len() > 500 {
        return Err(AppError::bad_request("单次同步推送不能超过 500 条变更"));
    }
    for m in &req.mutations {
        validate_mutation(m)?;
    }
    let now = now_ms();
    let (cursor, applied_items) = state.with_db(|conn| {
        let tx = conn.transaction()?;
        let mut applied = Vec::with_capacity(req.mutations.len());
        for m in &req.mutations {
            applied.push(upsert_sync_item(
                &tx,
                &auth.user_id,
                m.entity_type.trim(),
                m.entity_id.trim(),
                m.payload.as_ref(),
                m.deleted,
                m.updated_at.unwrap_or(now),
            )?);
        }
        tx.commit()?;
        Ok((current_cursor(conn, &auth.user_id)?, applied))
    })?;

    if !applied_items.is_empty() {
        state.ws().send_to_user(
            &auth.user_id,
            "sync_needed",
            json!({ "cursor": cursor, "source_device_id": auth.device_id }),
            Some(&auth.session_id),
        );
    }
    Ok(Json(json!({ "cursor": cursor, "applied": applied_items.len(), "items": applied_items })))
}

pub async fn merge(
    auth: AuthUser,
    State(state): State<AppState>,
    Json(req): Json<MergeRequest>,
) -> AppResult<Json<Value>> {
    let strategy = req.strategy.trim();
    if !matches!(strategy, "merge" | "cloud_wins" | "local_wins") {
        return Err(AppError::bad_request("strategy 只能为 merge、cloud_wins 或 local_wins"));
    }
    if strategy != "cloud_wins" {
        for m in &req.items {
            validate_mutation(m)?;
        }
    }

    let now = now_ms();
    let (cursor, items, changed) = state.with_db(|conn| {
        if strategy == "cloud_wins" {
            return Ok((current_cursor(conn, &auth.user_id)?, load_sync_items(conn, &auth.user_id, None, true)?, false));
        }

        let mut existing_map: HashMap<(String, String), SyncItemDto> = load_sync_items(conn, &auth.user_id, None, false)?
            .into_iter()
            .map(|item| ((item.entity_type.clone(), item.entity_id.clone()), item))
            .collect();

        let tx = conn.transaction()?;
        let mut changed = false;

        if strategy == "local_wins" {
            let incoming_keys: HashSet<(String, String)> = req
                .items
                .iter()
                .filter(|m| !m.deleted)
                .map(|m| (m.entity_type.trim().to_string(), m.entity_id.trim().to_string()))
                .collect();
            for (key, existing) in &existing_map {
                if !existing.deleted && !incoming_keys.contains(key) {
                    upsert_sync_item(&tx, &auth.user_id, &key.0, &key.1, None, true, now)?;
                    changed = true;
                }
            }
            for m in &req.items {
                upsert_sync_item(&tx, &auth.user_id, m.entity_type.trim(), m.entity_id.trim(), m.payload.as_ref(), m.deleted, m.updated_at.unwrap_or(now))?;
                changed = true;
            }
        } else {
            for m in &req.items {
                let key = (m.entity_type.trim().to_string(), m.entity_id.trim().to_string());
                let incoming_ts = m.updated_at.unwrap_or(now);
                let next_op = match existing_map.get(&key) {
                    None if !m.deleted => Some((m.payload.clone(), false, incoming_ts)),
                    None => None,
                    Some(ex) if ex.deleted && !m.deleted && incoming_ts >= ex.updated_at => {
                        Some((m.payload.clone(), false, incoming_ts))
                    }
                    Some(ex) if ex.deleted => None,
                    Some(ex) if m.deleted && incoming_ts >= ex.updated_at => Some((None, true, incoming_ts)),
                    Some(_) if m.deleted => None,
                    Some(ex) if key.0 == "playlist" => Some((
                        merge_playlist_payload(ex.payload.as_ref(), m.payload.as_ref(), ex.updated_at, incoming_ts),
                        false,
                        ex.updated_at.max(incoming_ts),
                    )),
                    Some(ex) if incoming_ts >= ex.updated_at => Some((m.payload.clone(), false, incoming_ts)),
                    Some(_) => None,
                };
                if let Some((payload, deleted, ts)) = next_op {
                    let item = upsert_sync_item(&tx, &auth.user_id, &key.0, &key.1, payload.as_ref(), deleted, ts)?;
                    existing_map.insert(key, item);
                    changed = true;
                }
            }
        }

        tx.commit()?;
        Ok((current_cursor(conn, &auth.user_id)?, load_sync_items(conn, &auth.user_id, None, true)?, changed))
    })?;

    if changed {
        state.ws().send_to_user(
            &auth.user_id,
            "sync_needed",
            json!({ "cursor": cursor, "source_device_id": auth.device_id }),
            Some(&auth.session_id),
        );
    }
    Ok(Json(json!({ "cursor": cursor, "items": items })))
}

fn merge_playlist_payload(cloud: Option<&Value>, local: Option<&Value>, cloud_ts: i64, local_ts: i64) -> Option<Value> {
    let (Some(c), Some(l)) = (cloud, local) else {
        return cloud.or(local).cloned();
    };
    let (Some(c_obj), Some(l_obj)) = (c.as_object(), l.as_object()) else {
        return Some(if local_ts >= cloud_ts { l.clone() } else { c.clone() });
    };
    let track_key = ["tracks", "list", "songs"]
        .into_iter()
        .find(|k| c_obj.contains_key(*k) || l_obj.contains_key(*k));

    let (base, overlay) = if local_ts >= cloud_ts { (c_obj, l_obj) } else { (l_obj, c_obj) };
    let mut out = base.clone();
    for (k, v) in overlay {
        out.insert(k.clone(), v.clone());
    }
    if let Some(key) = track_key {
        let mut merged = Vec::new();
        let mut seen = HashSet::new();
        for track in c_obj.get(key).and_then(Value::as_array).into_iter().flatten()
            .chain(l_obj.get(key).and_then(Value::as_array).into_iter().flatten())
        {
            if seen.insert(track_dedup_key(track)) {
                merged.push(track.clone());
            }
        }
        out.insert(key.to_string(), Value::Array(merged));
    }
    Some(Value::Object(out))
}

fn track_dedup_key(track: &Value) -> String {
    if let Some(obj) = track.as_object() {
        let source = obj.get("source").and_then(Value::as_str).unwrap_or("");
        let song_id = obj.get("songId").or_else(|| obj.get("song_id")).or_else(|| obj.get("songmid")).and_then(value_to_key_str);
        if !source.is_empty()
            && let Some(sid) = song_id
        {
            return format!("{source}:{sid}");
        }
        if let Some(id) = obj.get("id").and_then(value_to_key_str) {
            return id;
        }
    }
    track.to_string()
}

fn value_to_key_str(v: &Value) -> Option<String> {
    match v {
        Value::String(s) if !s.is_empty() => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}
