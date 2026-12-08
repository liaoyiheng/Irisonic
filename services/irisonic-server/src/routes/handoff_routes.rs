use axum::{
    Json,
    extract::{Query, State},
};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::{
    auth::AuthUser,
    error::{AppError, AppResult},
    models::{PlaybackStateDto, now_ms},
    state::AppState,
};

const HANDOFF_TTL_MS: i64 = 24 * 60 * 60 * 1000;

#[derive(Debug, Deserialize)]
pub struct UpdateHandoffRequest {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub track: Value,
    pub position_ms: i64,
    pub duration_ms: i64,
    #[serde(default)]
    pub is_playing: bool,
    pub queue_preview: Option<Value>,
}

#[derive(Debug, Deserialize)]
pub struct LatestHandoffQuery {
    pub exclude_device_id: Option<String>,
}

pub async fn update_state(
    auth: AuthUser,
    State(state): State<AppState>,
    Json(req): Json<UpdateHandoffRequest>,
) -> AppResult<Json<Value>> {
    let device_id = req.device_id.trim();
    if device_id.is_empty() {
        return Err(AppError::bad_request("device_id 不能为空"));
    }
    let device_name = req.device_name.trim();
    let platform = req.platform.trim();
    let track_json = serde_json::to_string(&req.track)?;
    let queue_preview_json = match &req.queue_preview {
        Some(v) => Some(serde_json::to_string(v)?),
        None => None,
    };
    let updated_at = now_ms();

    state.with_db(|conn| {
        conn.execute(
            "INSERT INTO playback_states
             (user_id, device_id, device_name, platform, track_json, position_ms, duration_ms, is_playing, queue_preview_json, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
             ON CONFLICT(user_id, device_id) DO UPDATE SET
                 device_name = excluded.device_name,
                 platform = excluded.platform,
                 track_json = excluded.track_json,
                 position_ms = excluded.position_ms,
                 duration_ms = excluded.duration_ms,
                 is_playing = excluded.is_playing,
                 queue_preview_json = excluded.queue_preview_json,
                 updated_at = excluded.updated_at",
            params![
                auth.user_id,
                device_id,
                device_name,
                platform,
                track_json,
                req.position_ms.max(0),
                req.duration_ms.max(0),
                i64::from(req.is_playing),
                queue_preview_json,
                updated_at
            ],
        )?;
        Ok(())
    })?;

    let dto = PlaybackStateDto {
        device_id: device_id.to_string(),
        device_name: device_name.to_string(),
        platform: platform.to_string(),
        track: req.track,
        position_ms: req.position_ms.max(0),
        duration_ms: req.duration_ms.max(0),
        is_playing: req.is_playing,
        queue_preview: req.queue_preview,
        updated_at,
    };

    state.ws().send_to_user(
        &auth.user_id,
        "handoff_updated",
        json!({ "state": dto }),
        Some(&auth.session_id),
    );

    Ok(Json(json!({ "ok": true, "updated_at": updated_at })))
}

pub async fn latest_state(
    auth: AuthUser,
    State(state): State<AppState>,
    Query(query): Query<LatestHandoffQuery>,
) -> AppResult<Json<Value>> {
    let min_updated_at = now_ms() - HANDOFF_TTL_MS;
    let exclude = query
        .exclude_device_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);

    let state_dto = state.with_db(|conn| {
        let map_row = |r: &rusqlite::Row<'_>| -> rusqlite::Result<PlaybackStateDto> {
            let track_raw: String = r.get(3)?;
            let queue_raw: Option<String> = r.get(7)?;
            Ok(PlaybackStateDto {
                device_id: r.get(0)?,
                device_name: r.get(1)?,
                platform: r.get(2)?,
                track: serde_json::from_str(&track_raw).unwrap_or(Value::Null),
                position_ms: r.get(4)?,
                duration_ms: r.get(5)?,
                is_playing: r.get::<_, i64>(6)? != 0,
                queue_preview: queue_raw.and_then(|s| serde_json::from_str(&s).ok()),
                updated_at: r.get(8)?,
            })
        };

        let row = if let Some(exclude_id) = exclude {
            conn.query_row(
                "SELECT device_id, device_name, platform, track_json, position_ms, duration_ms,
                        is_playing, queue_preview_json, updated_at
                 FROM playback_states
                 WHERE user_id = ?1 AND device_id != ?2 AND updated_at >= ?3
                 ORDER BY updated_at DESC
                 LIMIT 1",
                params![auth.user_id, exclude_id, min_updated_at],
                map_row,
            )
            .optional()?
        } else {
            conn.query_row(
                "SELECT device_id, device_name, platform, track_json, position_ms, duration_ms,
                        is_playing, queue_preview_json, updated_at
                 FROM playback_states
                 WHERE user_id = ?1 AND updated_at >= ?2
                 ORDER BY updated_at DESC
                 LIMIT 1",
                params![auth.user_id, min_updated_at],
                map_row,
            )
            .optional()?
        };
        Ok(row)
    })?;

    Ok(Json(json!({ "state": state_dto })))
}
