pub mod admin_routes;
pub mod auth_routes;
pub mod handoff_routes;
mod share_conversations;
pub mod share_routes;
mod share_timeline;
pub mod source_routes;
pub mod sync_routes;
mod update_admin_routes;
mod update_release_store;
mod update_routes;
mod update_upload_routes;

use axum::{
    Json, Router,
    extract::{DefaultBodyLimit, Path, Request, State},
    http::{HeaderValue, Method, StatusCode, header},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{delete, get, post, put},
};
use rust_embed::RustEmbed;
use serde_json::{Value, json};
use tower_http::{
    cors::{AllowOrigin, CorsLayer},
    trace::TraceLayer,
};

use crate::{
    error::{AppError, AppResult},
    state::AppState,
    ws,
};

#[derive(RustEmbed)]
#[folder = "web/"]
struct AdminAssets;

pub fn build_app(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health))
        .route("/api/v1/updates/{platform}", get(update_routes::manifest))
        .route("/api/v1/updates/{platform}/packages/{filename}", get(update_routes::download))
        .route("/admin", get(|| async { (StatusCode::FOUND, [(header::LOCATION, "/admin/")]) }))
        .route("/admin/", get(admin_index))
        .route("/admin/{*path}", get(admin_static))
        .route("/api/v1/avatars/{filename}", get(serve_avatar))
        .route("/api/v1/ws", get(ws::ws_handler))
        // Auth & Profile
        .route("/api/v1/auth/login", post(auth_routes::login))
        .route("/api/v1/auth/refresh", post(auth_routes::refresh))
        .route("/api/v1/auth/logout", post(auth_routes::logout))
        .route(
            "/api/v1/me",
            get(auth_routes::get_me).patch(auth_routes::patch_me),
        )
        .route("/api/v1/me/password", post(auth_routes::change_password))
        .route(
            "/api/v1/me/avatar",
            post(auth_routes::upload_avatar).layer(DefaultBodyLimit::max(12 * 1024 * 1024)),
        )
        .route("/api/v1/me/sessions", get(auth_routes::list_my_sessions))
        .route(
            "/api/v1/me/sessions/{id}",
            delete(auth_routes::revoke_my_session),
        )
        // Cloud Sources (Member)
        .route("/api/v1/sources", get(source_routes::list_member_sources))
        .route(
            "/api/v1/sources/{id}/script",
            get(source_routes::get_member_source_script),
        )
        // Sync (Member)
        .route("/api/v1/sync/pull", get(sync_routes::pull))
        .route("/api/v1/sync/push", post(sync_routes::push))
        .route("/api/v1/sync/merge", post(sync_routes::merge))
        // Groups & Shares (Member)
        .route("/api/v1/groups", get(share_routes::list_my_groups))
        .route("/api/v1/shares", post(share_routes::create_share))
        .route("/api/v1/shares/inbox", get(share_routes::inbox))
        .route("/api/v1/shares/sent", get(share_routes::sent))
        .route("/api/v1/shares/timeline", get(share_timeline::timeline))
        .route("/api/v1/shares/conversations", get(share_conversations::list))
        .route(
            "/api/v1/shares/conversations/{kind}/{id}/timeline",
            get(share_conversations::timeline),
        )
        .route(
            "/api/v1/shares/deliveries/{id}/read",
            post(share_routes::mark_read),
        )
        .route(
            "/api/v1/shares/deliveries/{id}/react",
            post(share_routes::react),
        )
        .route(
            "/api/v1/shares/deliveries/{id}",
            delete(share_routes::dismiss_delivery),
        )
        .route("/api/v1/shares/{id}", delete(share_routes::revoke_share))
        // Handoff (Member)
        .route("/api/v1/handoff/state", put(handoff_routes::update_state))
        .route("/api/v1/handoff/latest", get(handoff_routes::latest_state))
        // Admin
        .route("/api/v1/admin/updates/{platform}", get(update_admin_routes::list))
        .route("/api/v1/admin/updates/{platform}/publish", post(update_admin_routes::publish))
        .route("/api/v1/admin/updates/{platform}/rollback", post(update_admin_routes::rollback))
        .route(
            "/api/v1/admin/updates/{platform}/packages",
            get(update_upload_routes::list).post(update_upload_routes::upload),
        )
        .route(
            "/api/v1/admin/updates/{platform}/packages/{filename}",
            delete(update_upload_routes::discard),
        )
        .route("/api/v1/admin/overview", get(admin_routes::overview))
        .route(
            "/api/v1/admin/users",
            get(admin_routes::list_users).post(admin_routes::create_user),
        )
        .route(
            "/api/v1/admin/users/{id}",
            axum::routing::patch(admin_routes::update_user).delete(admin_routes::delete_user),
        )
        .route(
            "/api/v1/admin/users/{id}/reset-password",
            post(admin_routes::reset_user_password),
        )
        .route(
            "/api/v1/admin/groups",
            get(admin_routes::list_groups).post(admin_routes::create_group),
        )
        .route(
            "/api/v1/admin/groups/{id}",
            axum::routing::patch(admin_routes::update_group).delete(admin_routes::delete_group),
        )
        .route(
            "/api/v1/admin/sources",
            get(source_routes::admin_list_sources).post(source_routes::admin_create_source),
        )
        .route(
            "/api/v1/admin/sources/{id}",
            axum::routing::patch(source_routes::admin_update_source)
                .delete(source_routes::admin_delete_source),
        )
        .route(
            "/api/v1/admin/sources/{id}/refresh",
            post(source_routes::admin_refresh_source),
        )
        .route("/api/v1/admin/sessions", get(admin_routes::list_sessions))
        .route(
            "/api/v1/admin/sessions/{id}",
            delete(admin_routes::delete_session),
        )
        .route("/api/v1/admin/backup", get(admin_routes::download_backup))
        .layer(DefaultBodyLimit::max(10 * 1024 * 1024))
        .layer(middleware::from_fn(security_headers))
        .layer(build_cors_layer(&state.config().allowed_origins))
        .layer(TraceLayer::new_for_http().make_span_with(|request: &axum::http::Request<_>| {
            tracing::debug_span!("http_request", method = %request.method(), path = request.uri().path())
        }))
        .with_state(state)
}

fn build_cors_layer(allowed_origins: &[String]) -> CorsLayer {
    let origins: Vec<HeaderValue> = allowed_origins
        .iter()
        .filter_map(|o| HeaderValue::from_str(o).ok())
        .collect();
    let base = CorsLayer::new()
        .allow_methods([
            Method::GET,
            Method::POST,
            Method::PUT,
            Method::PATCH,
            Method::DELETE,
            Method::OPTIONS,
        ])
        .allow_headers([header::AUTHORIZATION, header::CONTENT_TYPE]);
    if origins.is_empty() {
        base
    } else {
        base.allow_origin(AllowOrigin::list(origins))
    }
}

async fn security_headers(req: Request, next: Next) -> Response {
    let mut res = next.run(req).await;
    let headers = res.headers_mut();
    headers.insert(
        header::X_CONTENT_TYPE_OPTIONS,
        HeaderValue::from_static("nosniff"),
    );
    headers.insert(header::X_FRAME_OPTIONS, HeaderValue::from_static("DENY"));
    headers.insert(
        header::REFERRER_POLICY,
        HeaderValue::from_static("no-referrer"),
    );
    headers.insert(
        header::HeaderName::from_static("permissions-policy"),
        HeaderValue::from_static("camera=(), microphone=(), geolocation=()"),
    );
    res
}

async fn health() -> Json<Value> {
    Json(json!({
        "status": "ok",
        "version": env!("CARGO_PKG_VERSION"),
    }))
}

async fn admin_index() -> Response {
    serve_embedded_asset("index.html")
}

async fn admin_static(Path(path): Path<String>) -> Response {
    let trimmed = path.trim_start_matches('/');
    if trimmed.is_empty() {
        return serve_embedded_asset("index.html");
    }
    if AdminAssets::get(trimmed).is_some() {
        return serve_embedded_asset(trimmed);
    }
    serve_embedded_asset("index.html")
}

fn serve_embedded_asset(path: &str) -> Response {
    match AdminAssets::get(path) {
        Some(content) => {
            let mime = mime_guess::from_path(path).first_or_octet_stream();
            (
                [(header::CONTENT_TYPE, mime.as_ref().to_string())],
                content.data.into_owned(),
            )
                .into_response()
        }
        None => (StatusCode::NOT_FOUND, "Not Found").into_response(),
    }
}

async fn serve_avatar(
    State(state): State<AppState>,
    Path(filename): Path<String>,
) -> AppResult<impl IntoResponse> {
    if !is_safe_filename(&filename) || !filename.ends_with(".png") {
        return Err(AppError::bad_request("非法的头像文件名"));
    }
    let path = state.avatars_dir().join(&filename);
    let bytes = std::fs::read(&path).map_err(|_| AppError::not_found("头像不存在"))?;
    Ok((
        [
            (header::CONTENT_TYPE, "image/png".to_string()),
            (
                header::CACHE_CONTROL,
                "public, max-age=86400".to_string(),
            ),
            (
                header::CONTENT_SECURITY_POLICY,
                "default-src 'none'; sandbox".to_string(),
            ),
        ],
        bytes,
    ))
}

fn is_safe_filename(name: &str) -> bool {
    !name.is_empty()
        && !name.starts_with('.')
        && !name.contains("..")
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_' || c == '.')
}
