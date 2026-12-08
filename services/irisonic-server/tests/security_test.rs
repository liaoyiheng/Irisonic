use std::path::PathBuf;

use axum::{
    Router,
    body::{Body, to_bytes},
    http::{Method, Request, StatusCode, header},
};
use serde_json::{Value, json};
use tower::ServiceExt;
use uuid::Uuid;

use irisonic_server::{AppState, build_app, config::Config};

async fn req_json(
    app: &Router,
    method: Method,
    uri: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> axum::response::Response {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(tok) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {tok}"));
    }
    let req = match body {
        Some(val) => builder
            .header(header::CONTENT_TYPE, "application/json")
            .body(Body::from(val.to_string()))
            .unwrap(),
        None => builder.body(Body::empty()).unwrap(),
    };
    app.clone().oneshot(req).await.unwrap()
}

async fn read_json(resp: axum::response::Response) -> Value {
    let bytes = to_bytes(resp.into_body(), 10 * 1024 * 1024).await.unwrap();
    serde_json::from_slice(&bytes).unwrap()
}

#[tokio::test]
async fn security_headers_rate_limit_and_refresh_replay() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());

    // Security headers on health endpoint
    let health = req_json(&app, Method::GET, "/health", None, None).await;
    assert_eq!(health.status(), StatusCode::OK);
    assert_eq!(
        health.headers().get(header::X_CONTENT_TYPE_OPTIONS).and_then(|v| v.to_str().ok()),
        Some("nosniff")
    );
    assert_eq!(
        health.headers().get(header::X_FRAME_OPTIONS).and_then(|v| v.to_str().ok()),
        Some("DENY")
    );
    assert_eq!(
        health.headers().get(header::REFERRER_POLICY).and_then(|v| v.to_str().ok()),
        Some("no-referrer")
    );

    // Brute-force login triggers 429 Too Many Requests after 10 failures
    for _ in 0..10 {
        let r = req_json(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": "victim", "password": "wrongpassword", "device_id": "d1" })),
        )
        .await;
        assert_eq!(r.status(), StatusCode::UNAUTHORIZED);
    }
    let blocked = req_json(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "victim", "password": "wrongpassword", "device_id": "d1" })),
    )
    .await;
    assert_eq!(blocked.status(), StatusCode::TOO_MANY_REQUESTS);

    // Refresh token rotation rejects replay of old refresh token
    let login = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": "admin", "password": "secret123", "device_id": "adm-1" })),
        )
        .await,
    )
    .await;
    let old_refresh = login["refresh_token"].as_str().unwrap().to_string();
    let r1 = req_json(
        &app,
        Method::POST,
        "/api/v1/auth/refresh",
        None,
        Some(json!({ "refresh_token": old_refresh })),
    )
    .await;
    assert_eq!(r1.status(), StatusCode::OK);
    let replay = req_json(
        &app,
        Method::POST,
        "/api/v1/auth/refresh",
        None,
        Some(json!({ "refresh_token": old_refresh })),
    )
    .await;
    assert_eq!(replay.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn ssrf_guard_role_downgrade_and_live_playlist_share() {
    let mut cfg = Config::for_test(
        PathBuf::from(std::env::temp_dir()).join(format!("irisonic-sec-{}", Uuid::new_v4())),
        "admin",
        "secret123",
    );
    cfg.allow_private_source_urls = false;
    let app = build_app(AppState::in_memory_with_config(cfg).unwrap());

    let admin_tok = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": "admin", "password": "secret123", "device_id": "adm-1" })),
        )
        .await,
    )
    .await["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // SSRF guard blocks loopback & metadata URLs when allow_private_source_urls = false
    for bad_url in [
        "http://127.0.0.1:8080/x.js",
        "http://localhost/x.js",
        "http://169.254.169.254/latest/meta-data",
        "https://user:pass@example.com/a.js",
    ] {
        let res = req_json(
            &app,
            Method::POST,
            "/api/v1/admin/sources",
            Some(&admin_tok),
            Some(json!({ "source_url": bad_url, "scope": "global" })),
        )
        .await;
        assert_eq!(res.status(), StatusCode::BAD_REQUEST, "expected SSRF rejection for {bad_url}");
    }

    // Create co-admin and member in same group
    let u2 = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/admin/users",
            Some(&admin_tok),
            Some(json!({ "username": "coadmin", "password": "pass1234", "role": "admin" })),
        )
        .await,
    )
    .await["user"]["id"]
        .as_str()
        .unwrap()
        .to_string();
    let u3 = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/admin/users",
            Some(&admin_tok),
            Some(json!({ "username": "family1", "password": "pass1234", "role": "member" })),
        )
        .await,
    )
    .await["user"]["id"]
        .as_str()
        .unwrap()
        .to_string();
    let g_res = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/admin/groups",
            Some(&admin_tok),
            Some(json!({ "name": "Family", "member_ids": [&u2, &u3] })),
        )
        .await,
    )
    .await;
    let gid = g_res["group"]["id"].as_str().unwrap().to_string();

    let u2_tok = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": "coadmin", "password": "pass1234", "device_id": "c1" })),
        )
        .await,
    )
    .await["access_token"]
        .as_str()
        .unwrap()
        .to_string();
    let u3_tok = read_json(
        req_json(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": "family1", "password": "pass1234", "device_id": "f1" })),
        )
        .await,
    )
    .await["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // Member cannot access admin API
    assert_eq!(
        req_json(&app, Method::GET, "/api/v1/admin/users", Some(&u3_tok), None)
            .await
            .status(),
        StatusCode::FORBIDDEN
    );

    // Live playlist share hydrates updated synced playlist tracks
    assert_eq!(
        req_json(
            &app,
            Method::POST,
            "/api/v1/sync/push",
            Some(&u2_tok),
            Some(json!({
                "mutations": [{
                    "entity_type": "playlist",
                    "entity_id": "car-pl",
                    "payload": { "name": "车载歌单 v1", "tracks": [{ "id": "wy_1", "name": "Song1" }] }
                }]
            }))
        )
        .await
        .status(),
        StatusCode::OK
    );
    assert_eq!(
        req_json(
            &app,
            Method::POST,
            "/api/v1/shares",
            Some(&u2_tok),
            Some(json!({
                "share_type": "playlist",
                "title": "车载歌单 v1",
                "playlist_mode": "live",
                "payload": { "playlistId": "car-pl", "tracks": [{ "id": "wy_1", "name": "Song1" }] },
                "target_group_ids": [&gid]
            }))
        )
        .await
        .status(),
        StatusCode::CREATED
    );
    // Sender updates playlist via sync
    assert_eq!(
        req_json(
            &app,
            Method::POST,
            "/api/v1/sync/push",
            Some(&u2_tok),
            Some(json!({
                "mutations": [{
                    "entity_type": "playlist",
                    "entity_id": "car-pl",
                    "payload": { "name": "车载歌单 v2", "tracks": [{ "id": "wy_1", "name": "Song1" }, { "id": "wy_2", "name": "Song2" }] }
                }]
            }))
        )
        .await
        .status(),
        StatusCode::OK
    );
    let inbox = read_json(req_json(&app, Method::GET, "/api/v1/shares/inbox", Some(&u3_tok), None).await).await;
    assert_eq!(inbox["items"][0]["title"], "车载歌单 v2");
    assert_eq!(inbox["items"][0]["payload"]["tracks"].as_array().unwrap().len(), 2);

    // Role downgrade invalidates previous JWT immediately via token_version bump
    assert_eq!(
        req_json(
            &app,
            Method::PATCH,
            &format!("/api/v1/admin/users/{u2}"),
            Some(&admin_tok),
            Some(json!({ "role": "member" }))
        )
        .await
        .status(),
        StatusCode::OK
    );
    assert_eq!(
        req_json(&app, Method::GET, "/api/v1/admin/overview", Some(&u2_tok), None)
            .await
            .status(),
        StatusCode::UNAUTHORIZED
    );
}

#[tokio::test]
async fn session_captures_and_updates_client_ip() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let login_req = Request::builder()
        .method(Method::POST)
        .uri("/api/v1/auth/login")
        .header(header::CONTENT_TYPE, "application/json")
        .header("x-forwarded-for", "203.0.113.42, 10.0.0.1")
        .body(Body::from(
            json!({ "username": "admin", "password": "secret123", "device_id": "ip-dev-1" })
                .to_string(),
        ))
        .unwrap();
    let login = read_json(app.clone().oneshot(login_req).await.unwrap()).await;
    let tok = login["access_token"].as_str().unwrap().to_string();

    let my_sessions = read_json(req_json(&app, Method::GET, "/api/v1/me/sessions", Some(&tok), None).await).await;
    assert_eq!(my_sessions["sessions"][0]["last_ip"], "203.0.113.42");

    let admin_sessions = read_json(req_json(&app, Method::GET, "/api/v1/admin/sessions", Some(&tok), None).await).await;
    assert_eq!(admin_sessions["sessions"][0]["last_ip"], "203.0.113.42");

    // Subsequent authenticated request from a new IP updates last_ip
    let me_req = Request::builder()
        .method(Method::GET)
        .uri("/api/v1/me")
        .header(header::AUTHORIZATION, format!("Bearer {tok}"))
        .header("x-real-ip", "198.51.100.7")
        .body(Body::empty())
        .unwrap();
    assert_eq!(app.clone().oneshot(me_req).await.unwrap().status(), StatusCode::OK);

    let updated = read_json(req_json(&app, Method::GET, "/api/v1/admin/sessions", Some(&tok), None).await).await;
    assert_eq!(updated["sessions"][0]["last_ip"], "198.51.100.7");
}
