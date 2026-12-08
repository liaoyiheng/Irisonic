use std::io::Cursor;

use axum::{
    Json,
    extract::{FromRequest, Multipart, Path, Request, State},
    http::header::CONTENT_TYPE,
};
use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64_STANDARD};
use image::{GenericImageView, ImageFormat, imageops::FilterType};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::{
    auth::{AuthUser, ClientIp, generate_refresh_token, mint_access_token},
    db::{get_user_public, hash_password, list_user_groups, sha256_hex, verify_password},
    error::{AppError, AppResult},
    models::{UserSessionItem, now_ms},
    state::AppState,
};

const MAX_AVATAR_BYTES: usize = 8 * 1024 * 1024;
const SESSION_INACTIVE_TTL_MS: i64 = 90 * 24 * 60 * 60 * 1000;

fn clamp_str(input: &str, max_chars: usize) -> String {
    input.chars().take(max_chars).collect()
}

#[derive(Debug, Deserialize)]
pub struct LoginRequest {
    pub username: String,
    pub password: String,
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub platform: String,
}

#[derive(Debug, Deserialize)]
pub struct RefreshRequest {
    pub refresh_token: String,
}

#[derive(Debug, Deserialize)]
pub struct UpdateMeRequest {
    pub nickname: String,
}

#[derive(Debug, Deserialize)]
pub struct ChangePasswordRequest {
    pub old_password: String,
    pub new_password: String,
    #[serde(default)]
    pub revoke_others: bool,
}

#[derive(Debug, Deserialize)]
struct AvatarBase64Request {
    data_base64: String,
}

pub async fn login(
    State(state): State<AppState>,
    ClientIp(client_ip): ClientIp,
    Json(req): Json<LoginRequest>,
) -> AppResult<Json<Value>> {
    let username = req.username.trim();
    if username.is_empty() || req.password.is_empty() {
        return Err(AppError::bad_request("请输入用户名和密码"));
    }
    let limiter_ip = client_ip.as_deref().unwrap_or("local");
    if let Err(wait_secs) = state.login_limiter().check_allowed(limiter_ip, username) {
        return Err(AppError::too_many_requests(format!(
            "登录尝试过于频繁，请在 {wait_secs} 秒后重试"
        )));
    }

    let device_id = if req.device_id.trim().is_empty() {
        Uuid::new_v4().to_string()
    } else {
        clamp_str(req.device_id.trim(), 128)
    };
    let device_name = if req.device_name.trim().is_empty() {
        "Unknown Device".to_string()
    } else {
        clamp_str(req.device_name.trim(), 128)
    };
    let platform = if req.platform.trim().is_empty() {
        "unknown".to_string()
    } else {
        clamp_str(req.platform.trim(), 32)
    };

    let login_res = state.with_db(|conn| {
        let row: Option<(String, String, String, i64, i64)> = conn
            .query_row(
                "SELECT id, password_hash, role, enabled, token_version
                 FROM users WHERE username = ?1",
                params![username],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
            )
            .optional()?;

        let Some((user_id, password_hash, role, enabled, token_version)) = row else {
            return Err(AppError::unauthorized("用户名或密码错误"));
        };
        if enabled == 0 {
            return Err(AppError::unauthorized("该账号已被禁用"));
        }
        if !verify_password(&req.password, &password_hash) {
            return Err(AppError::unauthorized("用户名或密码错误"));
        }

        let now = now_ms();
        let mut stmt = conn.prepare(
            "SELECT id FROM user_sessions
             WHERE user_id = ?1 AND device_id = ?2 AND revoked_at IS NULL",
        )?;
        let old_session_ids = stmt
            .query_map(params![user_id, device_id], |r| r.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        drop(stmt);

        let tx = conn.transaction()?;
        tx.execute(
            "UPDATE user_sessions SET revoked_at = ?1
             WHERE user_id = ?2 AND device_id = ?3 AND revoked_at IS NULL",
            params![now, user_id, device_id],
        )?;

        let session_id = Uuid::new_v4().to_string();
        let refresh_token = generate_refresh_token();
        let refresh_hash = sha256_hex(refresh_token.as_bytes());
        tx.execute(
            "INSERT INTO user_sessions (id, user_id, device_id, device_name, platform, last_ip, refresh_hash, revoked_at, last_active_at, created_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, NULL, ?8, ?8)",
            params![session_id, user_id, device_id, device_name, platform, client_ip.as_deref(), refresh_hash, now],
        )?;
        tx.commit()?;

        let user = get_user_public(conn, &user_id)?;
        Ok((
            user_id,
            role,
            token_version,
            old_session_ids,
            session_id,
            refresh_token,
            user,
        ))
    });

    let (user_id, role, token_version, old_session_ids, session_id, refresh_token, user) =
        match login_res {
            Ok(data) => {
                state.login_limiter().record_success(username);
                data
            }
            Err(err) => {
                state.login_limiter().record_failure(limiter_ip, username);
                return Err(err);
            }
        };

    for old_sid in old_session_ids {
        state.ws().kick_session(&old_sid, "replaced_by_new_login");
    }

    let access_token = mint_access_token(
        state.config(),
        &user_id,
        &session_id,
        token_version,
        &role,
    )?;

    Ok(Json(json!({
        "access_token": access_token,
        "refresh_token": refresh_token,
        "expires_in": state.config().access_token_ttl_secs,
        "user": user,
    })))
}

pub async fn refresh(
    State(state): State<AppState>,
    ClientIp(client_ip): ClientIp,
    Json(req): Json<RefreshRequest>,
) -> AppResult<Json<Value>> {
    let raw = req.refresh_token.trim();
    if raw.is_empty() {
        return Err(AppError::unauthorized("缺少刷新令牌"));
    }
    let old_hash = sha256_hex(raw.as_bytes());

    let (user_id, session_id, token_version, role, new_refresh, user) = state.with_db(|conn| {
        let tx = conn.transaction()?;
        let row: Option<(String, String, i64, String, i64, i64)> = tx
            .query_row(
                "SELECT s.id, u.id, u.token_version, u.role, u.enabled, s.last_active_at
                 FROM user_sessions s
                 JOIN users u ON u.id = s.user_id
                 WHERE s.refresh_hash = ?1 AND s.revoked_at IS NULL",
                params![old_hash],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?)),
            )
            .optional()?;

        let Some((session_id, user_id, token_version, role, enabled, last_active_at)) = row else {
            return Err(AppError::unauthorized("刷新令牌无效或已过期"));
        };
        if enabled == 0 {
            return Err(AppError::unauthorized("该账号已被禁用"));
        }
        let now = now_ms();
        if now - last_active_at > SESSION_INACTIVE_TTL_MS {
            tx.execute(
                "UPDATE user_sessions SET revoked_at = ?1 WHERE id = ?2",
                params![now, session_id],
            )?;
            tx.commit()?;
            return Err(AppError::unauthorized("登录会话已过期，请重新登录"));
        }

        let new_refresh = generate_refresh_token();
        let new_hash = sha256_hex(new_refresh.as_bytes());
        let updated = tx.execute(
            "UPDATE user_sessions SET refresh_hash = ?1, last_active_at = ?2, last_ip = COALESCE(?3, last_ip)
             WHERE id = ?4 AND refresh_hash = ?5 AND revoked_at IS NULL",
            params![new_hash, now, client_ip.as_deref(), session_id, old_hash],
        )?;
        if updated != 1 {
            return Err(AppError::unauthorized("刷新令牌已失效，请重新登录"));
        }
        tx.commit()?;

        let user = get_user_public(conn, &user_id)?;
        Ok((user_id, session_id, token_version, role, new_refresh, user))
    })?;

    let access_token = mint_access_token(
        state.config(),
        &user_id,
        &session_id,
        token_version,
        &role,
    )?;

    Ok(Json(json!({
        "access_token": access_token,
        "refresh_token": new_refresh,
        "expires_in": state.config().access_token_ttl_secs,
        "user": user,
    })))
}

pub async fn logout(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    state.with_db(|conn| {
        conn.execute(
            "UPDATE user_sessions SET revoked_at = ?1 WHERE id = ?2 AND revoked_at IS NULL",
            params![now_ms(), auth.session_id],
        )?;
        Ok(())
    })?;
    state.ws().kick_session(&auth.session_id, "logout");
    Ok(Json(json!({ "ok": true })))
}

pub async fn get_me(auth: AuthUser, State(state): State<AppState>) -> AppResult<Json<Value>> {
    let (user, groups) = state.with_db(|conn| {
        let user = get_user_public(conn, &auth.user_id)?;
        let groups = list_user_groups(conn, &auth.user_id)?;
        Ok((user, groups))
    })?;
    Ok(Json(json!({ "user": user, "groups": groups })))
}

pub async fn patch_me(
    auth: AuthUser,
    State(state): State<AppState>,
    Json(req): Json<UpdateMeRequest>,
) -> AppResult<Json<Value>> {
    let nickname = req.nickname.trim();
    if nickname.is_empty() || nickname.chars().count() > 64 {
        return Err(AppError::bad_request("昵称长度需在 1 到 64 个字符之间"));
    }
    let user = state.with_db(|conn| {
        conn.execute(
            "UPDATE users SET nickname = ?1, updated_at = ?2 WHERE id = ?3",
            params![nickname, now_ms(), auth.user_id],
        )?;
        get_user_public(conn, &auth.user_id)
    })?;
    Ok(Json(json!({ "user": user })))
}

pub async fn change_password(
    auth: AuthUser,
    State(state): State<AppState>,
    Json(req): Json<ChangePasswordRequest>,
) -> AppResult<Json<Value>> {
    if req.new_password.len() < 6 {
        return Err(AppError::bad_request("新密码至少需要 6 位"));
    }
    let new_hash = hash_password(&req.new_password)?;
    state.with_db(|conn| {
        let current_hash: String = conn.query_row(
            "SELECT password_hash FROM users WHERE id = ?1",
            params![auth.user_id],
            |r| r.get(0),
        )?;
        if !verify_password(&req.old_password, &current_hash) {
            return Err(AppError::bad_request("原密码不正确"));
        }
        let now = now_ms();
        let tx = conn.transaction()?;
        tx.execute(
            "UPDATE users SET password_hash = ?1, updated_at = ?2 WHERE id = ?3",
            params![new_hash, now, auth.user_id],
        )?;
        if req.revoke_others {
            tx.execute(
                "UPDATE user_sessions SET revoked_at = ?1
                 WHERE user_id = ?2 AND id != ?3 AND revoked_at IS NULL",
                params![now, auth.user_id, auth.session_id],
            )?;
        }
        tx.commit()?;
        Ok(())
    })?;

    if req.revoke_others {
        state
            .ws()
            .kick_user(&auth.user_id, Some(&auth.session_id), "password_changed");
    }
    Ok(Json(json!({ "ok": true })))
}

pub async fn upload_avatar(
    auth: AuthUser,
    State(state): State<AppState>,
    req: Request,
) -> AppResult<Json<Value>> {
    let content_type = req
        .headers()
        .get(CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_lowercase();

    let raw_bytes = if content_type.starts_with("multipart/form-data") {
        extract_multipart_avatar(req, &state).await?
    } else {
        let Json(payload) = Json::<AvatarBase64Request>::from_request(req, &state)
            .await
            .map_err(|_| AppError::bad_request("请提供 data_base64 或 multipart file"))?;
        decode_base64_avatar(&payload.data_base64)?
    };

    if raw_bytes.is_empty() {
        return Err(AppError::bad_request("头像文件不能为空"));
    }
    if raw_bytes.len() > MAX_AVATAR_BYTES {
        return Err(AppError::payload_too_large("头像文件不能超过 8 MB"));
    }

    let png_bytes = process_avatar_image(&raw_bytes)?;
    let now = now_ms();
    let filename = format!("{}_{}.png", auth.user_id, now);
    let dest = state.avatars_dir().join(&filename);
    std::fs::write(&dest, &png_bytes)
        .map_err(|e| AppError::internal(format!("failed to write avatar file: {e}")))?;

    let (old_file, user) = state.with_db(|conn| {
        let old_file: Option<String> = conn
            .query_row(
                "SELECT avatar_file FROM users WHERE id = ?1",
                params![auth.user_id],
                |r| r.get(0),
            )
            .optional()?
            .flatten();
        conn.execute(
            "UPDATE users SET avatar_file = ?1, updated_at = ?2 WHERE id = ?3",
            params![filename, now, auth.user_id],
        )?;
        let user = get_user_public(conn, &auth.user_id)?;
        Ok((old_file, user))
    })?;

    if let Some(old) = old_file
        && old != filename
    {
        let _ = std::fs::remove_file(state.avatars_dir().join(old));
    }

    Ok(Json(json!({ "user": user })))
}

async fn extract_multipart_avatar(req: Request, state: &AppState) -> AppResult<Vec<u8>> {
    let mut multipart = Multipart::from_request(req, state)
        .await
        .map_err(|_| AppError::bad_request("无效的 multipart 请求"))?;
    while let Some(field) = multipart
        .next_field()
        .await
        .map_err(|_| AppError::bad_request("读取上传文件失败"))?
    {
        if field.name() == Some("file") {
            let bytes = field
                .bytes()
                .await
                .map_err(|_| AppError::bad_request("读取上传文件内容失败"))?;
            return Ok(bytes.to_vec());
        }
    }
    Err(AppError::bad_request("未找到 file 上传字段"))
}

fn decode_base64_avatar(input: &str) -> AppResult<Vec<u8>> {
    let trimmed = input.trim();
    let b64 = match trimmed.find("base64,") {
        Some(idx) => &trimmed[idx + 7..],
        None => trimmed,
    };
    BASE64_STANDARD
        .decode(b64.trim())
        .map_err(|_| AppError::bad_request("无效的 Base64 图片数据"))
}

fn process_avatar_image(raw: &[u8]) -> AppResult<Vec<u8>> {
    let img = image::load_from_memory(raw)
        .map_err(|_| AppError::bad_request("不支持的图片格式，请上传 PNG/JPEG/WebP"))?;
    let (w, h) = img.dimensions();
    if w == 0 || h == 0 {
        return Err(AppError::bad_request("无效的图片尺寸"));
    }
    let side = w.min(h);
    let x = (w - side) / 2;
    let y = (h - side) / 2;
    let cropped = img.crop_imm(x, y, side, side);
    let resized = cropped.resize_exact(256, 256, FilterType::Lanczos3);

    let mut out = Vec::new();
    resized
        .write_to(&mut Cursor::new(&mut out), ImageFormat::Png)
        .map_err(|e| AppError::internal(format!("failed to encode avatar png: {e}")))?;
    Ok(out)
}

pub async fn list_my_sessions(
    auth: AuthUser,
    State(state): State<AppState>,
) -> AppResult<Json<Value>> {
    let sessions = state.with_db(|conn| {
        let mut stmt = conn.prepare(
            "SELECT id, device_id, device_name, platform, last_ip, last_active_at, created_at
             FROM user_sessions
             WHERE user_id = ?1 AND revoked_at IS NULL
             ORDER BY last_active_at DESC",
        )?;
        let rows = stmt
            .query_map(params![auth.user_id], |r| {
                let id: String = r.get(0)?;
                Ok(UserSessionItem {
                    is_current: id == auth.session_id,
                    id,
                    device_id: r.get(1)?,
                    device_name: r.get(2)?,
                    platform: r.get(3)?,
                    last_ip: r.get(4)?,
                    last_active_at: r.get(5)?,
                    created_at: r.get(6)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    })?;
    Ok(Json(json!({ "sessions": sessions })))
}

pub async fn revoke_my_session(
    auth: AuthUser,
    State(state): State<AppState>,
    Path(session_id): Path<String>,
) -> AppResult<Json<Value>> {
    let changed = state.with_db(|conn| {
        let n = conn.execute(
            "UPDATE user_sessions SET revoked_at = ?1
             WHERE id = ?2 AND user_id = ?3 AND revoked_at IS NULL",
            params![now_ms(), session_id, auth.user_id],
        )?;
        Ok(n)
    })?;
    if changed == 0 {
        return Err(AppError::not_found("会话不存在或已失效"));
    }
    state.ws().kick_session(&session_id, "revoked_by_user");
    Ok(Json(json!({ "ok": true })))
}
