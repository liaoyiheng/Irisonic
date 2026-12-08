use std::{convert::Infallible, net::SocketAddr};

use axum::{
    extract::{ConnectInfo, FromRequestParts},
    http::{HeaderMap, header::AUTHORIZATION, request::Parts},
};
use chrono::Utc;
use jsonwebtoken::{Algorithm, DecodingKey, EncodingKey, Header, Validation, decode, encode};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};

use crate::{
    config::{Config, random_hex},
    error::{AppError, AppResult},
    models::now_ms,
    state::AppState,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Claims {
    pub sub: String,
    pub sid: String,
    pub tv: i64,
    pub role: String,
    pub iat: usize,
    pub exp: usize,
}

#[derive(Debug, Clone)]
pub struct AuthUser {
    pub user_id: String,
    pub session_id: String,
    pub device_id: String,
    pub role: String,
    pub token_version: i64,
}

#[derive(Debug, Clone)]
pub struct AdminUser(pub AuthUser);

#[derive(Debug, Clone)]
pub struct ClientIp(pub Option<String>);

fn sanitize_ip(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > 64 {
        return None;
    }
    if trimmed.chars().any(|c| c.is_control() || c.is_whitespace()) {
        return None;
    }
    Some(trimmed.to_string())
}

pub fn extract_client_ip(headers: &HeaderMap, peer: Option<SocketAddr>) -> Option<String> {
    for name in ["cf-connecting-ip", "x-real-ip"] {
        if let Some(ip) = headers
            .get(name)
            .and_then(|v| v.to_str().ok())
            .and_then(sanitize_ip)
        {
            return Some(ip);
        }
    }
    if let Some(ip) = headers
        .get("x-forwarded-for")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split(',').next())
        .and_then(sanitize_ip)
    {
        return Some(ip);
    }
    peer.map(|addr| addr.ip().to_string())
}

impl<S: Send + Sync> FromRequestParts<S> for ClientIp {
    type Rejection = Infallible;

    async fn from_request_parts(parts: &mut Parts, _state: &S) -> Result<Self, Self::Rejection> {
        let peer = parts
            .extensions
            .get::<ConnectInfo<SocketAddr>>()
            .map(|c| c.0);
        Ok(ClientIp(extract_client_ip(&parts.headers, peer)))
    }
}

pub fn mint_access_token(
    config: &Config,
    user_id: &str,
    session_id: &str,
    token_version: i64,
    role: &str,
) -> AppResult<String> {
    let now = Utc::now().timestamp();
    let claims = Claims {
        sub: user_id.to_string(),
        sid: session_id.to_string(),
        tv: token_version,
        role: role.to_string(),
        iat: now.max(0) as usize,
        exp: (now + config.access_token_ttl_secs).max(0) as usize,
    };
    encode(
        &Header::new(Algorithm::HS256),
        &claims,
        &EncodingKey::from_secret(config.jwt_secret.as_bytes()),
    )
    .map_err(|e| AppError::internal(format!("failed to sign token: {e}")))
}

pub fn generate_refresh_token() -> String {
    random_hex(32)
}

pub fn verify_access_token(state: &AppState, token: &str) -> AppResult<AuthUser> {
    verify_access_token_with_ip(state, token, None)
}

pub fn verify_access_token_with_ip(
    state: &AppState,
    token: &str,
    client_ip: Option<&str>,
) -> AppResult<AuthUser> {
    if token.trim().is_empty() {
        return Err(AppError::unauthorized("缺少认证令牌"));
    }
    let mut validation = Validation::new(Algorithm::HS256);
    validation.validate_exp = true;
    let decoded = decode::<Claims>(
        token,
        &DecodingKey::from_secret(state.config().jwt_secret.as_bytes()),
        &validation,
    )
    .map_err(|_| AppError::unauthorized("认证令牌无效或已过期"))?;
    let claims = decoded.claims;

    state.with_db(|conn| {
        let row: Option<(String, i64, i64, String, Option<i64>, i64, Option<String>)> = conn
            .query_row(
                "SELECT u.role, u.enabled, u.token_version, s.device_id, s.revoked_at, s.last_active_at, s.last_ip
                 FROM users u
                 JOIN user_sessions s ON s.user_id = u.id
                 WHERE u.id = ?1 AND s.id = ?2",
                params![claims.sub, claims.sid],
                |r| {
                    Ok((
                        r.get(0)?,
                        r.get(1)?,
                        r.get(2)?,
                        r.get(3)?,
                        r.get(4)?,
                        r.get(5)?,
                        r.get(6)?,
                    ))
                },
            )
            .optional()?;

        let Some((role, enabled, token_version, device_id, revoked_at, last_active_at, last_ip)) =
            row
        else {
            return Err(AppError::unauthorized("会话不存在或已失效"));
        };
        if enabled == 0 {
            return Err(AppError::unauthorized("账号已被禁用"));
        }
        if token_version != claims.tv {
            return Err(AppError::unauthorized("认证已失效，请重新登录"));
        }
        if revoked_at.is_some() {
            return Err(AppError::unauthorized("当前设备会话已被下线"));
        }

        let now = now_ms();
        let ip_changed = client_ip.is_some_and(|ip| last_ip.as_deref() != Some(ip));
        if now - last_active_at > 60_000 || ip_changed {
            let _ = conn.execute(
                "UPDATE user_sessions SET last_active_at = ?1, last_ip = COALESCE(?2, last_ip) WHERE id = ?3",
                params![now, client_ip, claims.sid],
            );
        }

        Ok(AuthUser {
            user_id: claims.sub,
            session_id: claims.sid,
            device_id,
            role,
            token_version,
        })
    })
}

impl FromRequestParts<AppState> for AuthUser {
    type Rejection = AppError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        let header = parts
            .headers
            .get(AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .ok_or_else(|| AppError::unauthorized("缺少 Authorization 请求头"))?;

        let token = header
            .strip_prefix("Bearer ")
            .or_else(|| header.strip_prefix("bearer "))
            .map(str::trim)
            .ok_or_else(|| AppError::unauthorized("Authorization 格式应为 Bearer <token>"))?;

        let peer = parts
            .extensions
            .get::<ConnectInfo<SocketAddr>>()
            .map(|c| c.0);
        let client_ip = extract_client_ip(&parts.headers, peer);
        verify_access_token_with_ip(state, token, client_ip.as_deref())
    }
}

impl FromRequestParts<AppState> for AdminUser {
    type Rejection = AppError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        let user = AuthUser::from_request_parts(parts, state).await?;
        if user.role != "admin" {
            return Err(AppError::forbidden("需要管理员权限"));
        }
        Ok(AdminUser(user))
    }
}
