use std::io::Cursor;

use axum::{
    Router,
    body::Body,
    http::{Method, Request, StatusCode, header},
    response::Response,
    routing::get,
};
use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use http_body_util::BodyExt;
use image::{ImageFormat, Rgba, RgbaImage};
use irisonic_server::{AppState, build_app};
use serde_json::{Value, json};
use tokio::net::TcpListener;
use tower::ServiceExt;

async fn send(app: &Router, method: Method, uri: &str, token: Option<&str>, body: Option<Value>) -> Response {
    let mut b = Request::builder().method(method).uri(uri);
    if let Some(t) = token {
        b = b.header(header::AUTHORIZATION, format!("Bearer {t}"));
    }
    let req = match body {
        Some(v) => b.header(header::CONTENT_TYPE, "application/json").body(Body::from(v.to_string())).unwrap(),
        None => b.body(Body::empty()).unwrap(),
    };
    app.clone().oneshot(req).await.unwrap()
}

async fn body_json(resp: Response) -> Value {
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    serde_json::from_slice(&bytes).unwrap()
}

async fn login(app: &Router, user: &str, pass: &str, dev: &str) -> (String, String, Value) {
    let resp = send(
        app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": user, "password": pass, "device_id": dev, "device_name": dev, "platform": "windows" })),
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    let d = body_json(resp).await;
    (d["access_token"].as_str().unwrap().into(), d["refresh_token"].as_str().unwrap().into(), d["user"].clone())
}

async fn add_member(app: &Router, admin: &str, name: &str, pass: &str, groups: &[&str]) -> String {
    let r = send(
        app,
        Method::POST,
        "/api/v1/admin/users",
        Some(admin),
        Some(json!({ "username": name, "password": pass, "nickname": name, "role": "member", "group_ids": groups })),
    )
    .await;
    assert_eq!(r.status(), StatusCode::CREATED);
    body_json(r).await["user"]["id"].as_str().unwrap().into()
}

async fn add_group(app: &Router, admin: &str, name: &str, members: &[&str]) -> String {
    let r = send(
        app,
        Method::POST,
        "/api/v1/admin/groups",
        Some(admin),
        Some(json!({ "name": name, "description": name, "member_ids": members })),
    )
    .await;
    assert_eq!(r.status(), StatusCode::CREATED);
    body_json(r).await["group"]["id"].as_str().unwrap().into()
}

#[tokio::test]
async fn health_admin_assets_and_no_registration() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());

    let health = send(&app, Method::GET, "/health", None, None).await;
    assert_eq!(health.status(), StatusCode::OK);
    assert_eq!(body_json(health).await["status"], "ok");

    assert_eq!(send(&app, Method::POST, "/api/v1/auth/register", None, None).await.status(), StatusCode::NOT_FOUND);

    let redirect = send(&app, Method::GET, "/admin", None, None).await;
    assert_eq!(redirect.status(), StatusCode::FOUND);
    assert_eq!(redirect.headers()[header::LOCATION], "/admin/");
    assert_eq!(send(&app, Method::GET, "/admin/", None, None).await.status(), StatusCode::OK);
}

#[tokio::test]
async fn auth_refresh_rotation_password_revoke_and_admin_disable() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (admin, _, _) = login(&app, "admin", "secret123", "admin-dev").await;

    let alice_id = add_member(&app, &admin, "alice", "alice123", &[]).await;
    let (tok1, rt1, _) = login(&app, "alice", "alice123", "alice-pc").await;
    let (tok2, _, _) = login(&app, "alice", "alice123", "alice-phone").await;

    // Non-admin rejected from admin endpoints
    assert_eq!(send(&app, Method::GET, "/api/v1/admin/users", Some(&tok1), None).await.status(), StatusCode::FORBIDDEN);

    // Refresh rotates token and invalidates old refresh token
    let r = send(&app, Method::POST, "/api/v1/auth/refresh", None, Some(json!({ "refresh_token": rt1 }))).await;
    assert_eq!(r.status(), StatusCode::OK);
    let refreshed = body_json(r).await;
    let tok1_new = refreshed["access_token"].as_str().unwrap().to_string();
    let rt1_new = refreshed["refresh_token"].as_str().unwrap().to_string();
    assert_ne!(rt1, rt1_new);
    assert_eq!(
        send(&app, Method::POST, "/api/v1/auth/refresh", None, Some(json!({ "refresh_token": rt1 }))).await.status(),
        StatusCode::UNAUTHORIZED
    );

    // Changing password with revoke_others keeps current session and revokes phone session
    let chpwd = send(
        &app,
        Method::POST,
        "/api/v1/me/password",
        Some(&tok1_new),
        Some(json!({ "old_password": "alice123", "new_password": "newpass99", "revoke_others": true })),
    )
    .await;
    assert_eq!(chpwd.status(), StatusCode::OK);
    assert_eq!(send(&app, Method::GET, "/api/v1/me", Some(&tok1_new), None).await.status(), StatusCode::OK);
    assert_eq!(send(&app, Method::GET, "/api/v1/me", Some(&tok2), None).await.status(), StatusCode::UNAUTHORIZED);

    // Admin disables Alice -> immediate access & refresh revocation
    let dis = send(&app, Method::PATCH, &format!("/api/v1/admin/users/{alice_id}"), Some(&admin), Some(json!({ "enabled": false }))).await;
    assert_eq!(dis.status(), StatusCode::OK);
    assert_eq!(send(&app, Method::GET, "/api/v1/me", Some(&tok1_new), None).await.status(), StatusCode::UNAUTHORIZED);
    assert_eq!(
        send(&app, Method::POST, "/api/v1/auth/refresh", None, Some(json!({ "refresh_token": rt1_new }))).await.status(),
        StatusCode::UNAUTHORIZED
    );
}

#[tokio::test]
async fn avatar_upload_resizes_to_256_and_blocks_traversal() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (admin, _, _) = login(&app, "admin", "secret123", "admin-dev").await;

    let img = RgbaImage::from_pixel(40, 20, Rgba([220, 40, 80, 255]));
    let mut raw_png = Vec::new();
    img.write_to(&mut Cursor::new(&mut raw_png), ImageFormat::Png).unwrap();
    let data_uri = format!("data:image/png;base64,{}", BASE64.encode(&raw_png));

    let up = send(&app, Method::POST, "/api/v1/me/avatar", Some(&admin), Some(json!({ "data_base64": data_uri }))).await;
    assert_eq!(up.status(), StatusCode::OK);
    let url = body_json(up).await["user"]["avatar_url"].as_str().unwrap().to_string();
    assert!(url.starts_with("/api/v1/avatars/"));

    let fetch = send(&app, Method::GET, &url, None, None).await;
    assert_eq!(fetch.status(), StatusCode::OK);
    let decoded = image::load_from_memory(&fetch.into_body().collect().await.unwrap().to_bytes()).unwrap();
    assert_eq!((decoded.width(), decoded.height()), (256, 256));

    let mut multipart = b"--avatar\r\nContent-Disposition: form-data; name=\"file\"; filename=\"avatar.png\"\r\nContent-Type: image/png\r\n\r\n".to_vec();
    multipart.extend_from_slice(&raw_png);
    multipart.extend_from_slice(b"\r\n--avatar--\r\n");
    let request = Request::post("/api/v1/me/avatar")
        .header(header::AUTHORIZATION, format!("Bearer {admin}"))
        .header(header::CONTENT_TYPE, "multipart/form-data; boundary=avatar")
        .body(Body::from(multipart)).unwrap();
    let uploaded = app.clone().oneshot(request).await.unwrap();
    assert_eq!(uploaded.status(), StatusCode::OK);
    assert!(body_json(uploaded).await["user"]["avatar_url"].is_string());

    assert_eq!(send(&app, Method::GET, "/api/v1/avatars/..secret.png", None, None).await.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn groups_isolation_and_share_lifecycle_excludes_late_joiners() {
    let state = AppState::in_memory("admin", "secret123").unwrap();
    let app = build_app(state.clone());
    let (admin, _, _) = login(&app, "admin", "secret123", "admin-dev").await;

    let alice_id = add_member(&app, &admin, "alice", "pass1234", &[]).await;
    let bob_id = add_member(&app, &admin, "bob", "pass1234", &[]).await;
    let carol_id = add_member(&app, &admin, "carol", "pass1234", &[]).await;
    let dave_id = add_member(&app, &admin, "dave", "pass1234", &[]).await;

    let group_a = add_group(&app, &admin, "Family", &[&alice_id, &bob_id]).await;
    let group_b = add_group(&app, &admin, "Friends", &[&carol_id]).await;

    let (alice, _, _) = login(&app, "alice", "pass1234", "a-1").await;
    let (bob, _, _) = login(&app, "bob", "pass1234", "b-1").await;
    let (dave, _, _) = login(&app, "dave", "pass1234", "d-1").await;

    let groups = body_json(send(&app, Method::GET, "/api/v1/groups", Some(&alice), None).await).await;
    assert_eq!(groups["groups"].as_array().unwrap().len(), 1);
    assert_eq!(groups["groups"][0]["id"], group_a);

    // Cross-group & non-member sharing blocked
    assert_eq!(
        send(&app, Method::POST, "/api/v1/shares", Some(&alice), Some(json!({ "share_type": "track", "title": "X", "payload": {}, "target_user_ids": [carol_id] }))).await.status(),
        StatusCode::FORBIDDEN
    );
    assert_eq!(
        send(&app, Method::POST, "/api/v1/shares", Some(&alice), Some(json!({ "share_type": "track", "title": "X", "payload": {}, "target_group_ids": [group_b] }))).await.status(),
        StatusCode::FORBIDDEN
    );

    // Alice shares to Family -> delivered to Bob only
    let shared = send(
        &app,
        Method::POST,
        "/api/v1/shares",
        Some(&alice),
        Some(json!({ "share_type": "track", "title": "Night Drive", "message": "listen", "payload": { "source": "wy", "songId": "42" }, "target_group_ids": [group_a] })),
    )
    .await;
    assert_eq!(shared.status(), StatusCode::CREATED);
    let shared_body = body_json(shared).await;
    assert_eq!(shared_body["delivered_count"], 1);
    let share_id = shared_body["share"]["id"].as_str().unwrap().to_string();

    // Dave joins Family AFTER the share -> MUST NOT see historical share
    assert_eq!(
        send(&app, Method::PATCH, &format!("/api/v1/admin/groups/{group_a}"), Some(&admin), Some(json!({ "member_ids": [alice_id, bob_id, dave_id] }))).await.status(),
        StatusCode::OK
    );
    let dave_inbox = body_json(send(&app, Method::GET, "/api/v1/shares/inbox", Some(&dave), None).await).await;
    assert_eq!(dave_inbox["items"].as_array().unwrap().len(), 0);

    // Bob reads & reacts; Alice sees reaction in sent
    let bob_inbox = body_json(send(&app, Method::GET, "/api/v1/shares/inbox", Some(&bob), None).await).await;
    assert_eq!(bob_inbox["unread_count"], 1);
    let delivery_id = bob_inbox["items"][0]["delivery_id"].as_str().unwrap().to_string();

    let rd = body_json(send(&app, Method::POST, &format!("/api/v1/shares/deliveries/{delivery_id}/read"), Some(&bob), None).await).await;
    assert_eq!(rd["unread_count"], 0);
    let rx = body_json(send(&app, Method::POST, &format!("/api/v1/shares/deliveries/{delivery_id}/react"), Some(&bob), Some(json!({ "reacted": true }))).await).await;
    assert!(rx["reacted_at"].is_i64());

    let sent = body_json(send(&app, Method::GET, "/api/v1/shares/sent", Some(&alice), None).await).await;
    assert!(sent["items"][0]["deliveries"][0]["reacted_at"].is_i64());

    let revoke_path = format!("/api/v1/shares/{share_id}");
    assert_eq!(send(&app, Method::DELETE, &revoke_path, Some(&bob), None).await.status(), StatusCode::FORBIDDEN);

    let set_share_age = |age_ms: i64| state.with_db(|conn| {
        conn.execute(
            "UPDATE shares SET created_at = ?1 WHERE id = ?2",
            rusqlite::params![irisonic_server::models::now_ms() - age_ms, share_id],
        )?;
        Ok(())
    }).unwrap();
    set_share_age(180_000);
    assert_eq!(send(&app, Method::DELETE, &revoke_path, Some(&alice), None).await.status(), StatusCode::CONFLICT);
    let bob_still_has_share = body_json(send(&app, Method::GET, "/api/v1/shares/inbox", Some(&bob), None).await).await;
    assert_eq!(bob_still_has_share["items"][0]["share_id"], share_id);

    set_share_age(179_000);
    assert_eq!(send(&app, Method::DELETE, &revoke_path, Some(&alice), None).await.status(), StatusCode::OK);
    set_share_age(180_000);
    assert_eq!(send(&app, Method::DELETE, &revoke_path, Some(&alice), None).await.status(), StatusCode::OK);
    let bob_after = body_json(send(&app, Method::GET, "/api/v1/shares/inbox", Some(&bob), None).await).await;
    assert_eq!(bob_after["items"].as_array().unwrap().len(), 0);
}

#[tokio::test]
async fn sync_push_pull_merge_and_leaderboard_rejection() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (tok, _, _) = login(&app, "admin", "secret123", "sync-dev").await;

    // Leaderboard online_playlist rejected
    let bad = send(
        &app,
        Method::POST,
        "/api/v1/sync/push",
        Some(&tok),
        Some(json!({ "mutations": [{ "entity_type": "online_playlist", "entity_id": "leaderboard:wy_hot", "payload": {} }] })),
    )
    .await;
    assert_eq!(bad.status(), StatusCode::BAD_REQUEST);

    // Push initial playlist
    let p1 = body_json(
        send(
            &app,
            Method::POST,
            "/api/v1/sync/push",
            Some(&tok),
            Some(json!({
                "mutations": [{
                    "entity_type": "playlist", "entity_id": "pl-1", "updated_at": 1000,
                    "payload": { "name": "Roadtrip", "tracks": [{ "source": "wy", "songId": "1" }, { "source": "wy", "songId": "2" }] }
                }]
            })),
        )
        .await,
    )
    .await;
    let c1 = p1["cursor"].as_i64().unwrap();
    assert_eq!(c1, 1);

    // Merge unions playlist tracks preserving order & deduping source:songId
    let merged = send(
        &app,
        Method::POST,
        "/api/v1/sync/merge",
        Some(&tok),
        Some(json!({
            "strategy": "merge",
            "items": [
                {
                    "entity_type": "playlist", "entity_id": "pl-1", "updated_at": 2000,
                    "payload": { "name": "Roadtrip v2", "tracks": [{ "source": "wy", "songId": "2" }, { "source": "qq", "songId": "3" }] }
                },
                { "entity_type": "favorite", "entity_id": "wy:9", "updated_at": 2000, "payload": { "source": "wy", "songId": "9" } }
            ]
        })),
    )
    .await;
    assert_eq!(merged.status(), StatusCode::OK);

    let pull = body_json(send(&app, Method::GET, &format!("/api/v1/sync/pull?since={c1}"), Some(&tok), None).await).await;
    let items = pull["items"].as_array().unwrap();
    assert_eq!(items.len(), 2);
    let pl = items.iter().find(|i| i["entity_id"] == "pl-1").unwrap();
    assert_eq!(pl["payload"]["name"], "Roadtrip v2");
    let ids: Vec<&str> = pl["payload"]["tracks"].as_array().unwrap().iter().map(|t| t["songId"].as_str().unwrap()).collect();
    assert_eq!(ids, vec!["1", "2", "3"]);

    let cloud = send(
        &app,
        Method::POST,
        "/api/v1/sync/merge",
        Some(&tok),
        Some(json!({ "strategy": "cloud_wins", "items": [{ "entity_type": "online_playlist", "entity_id": "leaderboard:old" }] })),
    ).await;
    assert_eq!(cloud.status(), StatusCode::OK);
    let cloud = body_json(cloud).await;
    assert_eq!(cloud["cursor"], pull["cursor"]);
    assert_eq!(cloud["items"], pull["items"]);

    // local_wins removes cloud items absent from incoming set
    let lw = body_json(
        send(
            &app,
            Method::POST,
            "/api/v1/sync/merge",
            Some(&tok),
            Some(json!({ "strategy": "local_wins", "items": [{ "entity_type": "favorite", "entity_id": "wy:9", "updated_at": 3000, "payload": { "source": "wy", "songId": "9" } }] })),
        )
        .await,
    )
    .await;
    assert_eq!(lw["items"].as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn cloud_sources_scope_remote_refresh_sessions_and_backup() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (admin, _, _) = login(&app, "admin", "secret123", "admin-dev").await;

    let vip_id = add_member(&app, &admin, "vip", "pass1234", &[]).await;
    let _norm_id = add_member(&app, &admin, "norm", "pass1234", &[]).await;
    let vip_group = add_group(&app, &admin, "VIP", &[&vip_id]).await;

    let (vip, _, _) = login(&app, "vip", "pass1234", "vip-1").await;
    let (norm, _, _) = login(&app, "norm", "pass1234", "norm-1").await;

    // Local mock remote JS server
    let remote = Router::new().route(
        "/src.js",
        get(|| async { "/**\n * @name RemoteLX\n * @version 2.1.0\n * @author Team\n */\nconsole.log('ok');\n" }),
    );
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move { axum::serve(listener, remote).await.unwrap() });

    let g_res = send(&app, Method::POST, "/api/v1/admin/sources", Some(&admin), Some(json!({ "source_url": format!("http://{addr}/src.js"), "scope": "global" }))).await;
    assert_eq!(g_res.status(), StatusCode::CREATED);
    let g_src = body_json(g_res).await["source"].clone();
    assert_eq!((g_src["name"].as_str(), g_src["version"].as_str()), (Some("RemoteLX"), Some("2.1.0")));
    let g_id = g_src["id"].as_str().unwrap().to_string();

    let v_res = send(
        &app,
        Method::POST,
        "/api/v1/admin/sources",
        Some(&admin),
        Some(json!({ "script_content": "// @name VipFlac\n// @version 1.0.0\nmodule.exports = {};", "scope": "group", "group_ids": [vip_group] })),
    )
    .await;
    assert_eq!(v_res.status(), StatusCode::CREATED);
    let v_id = body_json(v_res).await["source"]["id"].as_str().unwrap().to_string();
    let patch = send(&app, Method::PATCH, &format!("/api/v1/admin/sources/{v_id}"), Some(&admin),
        Some(json!({"script_content": "// @name Replacement", "source_url": "file:///tmp/source.js"}))).await;
    assert_eq!(patch.status(), StatusCode::BAD_REQUEST);

    assert_eq!(body_json(send(&app, Method::GET, "/api/v1/sources", Some(&vip), None).await).await["sources"].as_array().unwrap().len(), 2);
    assert_eq!(body_json(send(&app, Method::GET, "/api/v1/sources", Some(&norm), None).await).await["sources"].as_array().unwrap().len(), 1);
    assert_eq!(send(&app, Method::GET, &format!("/api/v1/sources/{v_id}/script"), Some(&norm), None).await.status(), StatusCode::NOT_FOUND);
    assert!(body_json(send(&app, Method::GET, &format!("/api/v1/sources/{v_id}/script"), Some(&vip), None).await).await["script_content"].as_str().unwrap().contains("VipFlac"));

    assert_eq!(send(&app, Method::POST, &format!("/api/v1/admin/sources/{g_id}/refresh"), Some(&admin), None).await.status(), StatusCode::OK);

    // Overview, session kick & SQLite backup
    let ov = body_json(send(&app, Method::GET, "/api/v1/admin/overview", Some(&admin), None).await).await;
    assert_eq!(ov["users_total"], 3);
    assert_eq!(ov["sources_total"], 2);

    let sessions = body_json(send(&app, Method::GET, "/api/v1/admin/sessions", Some(&admin), None).await).await;
    let norm_sid = sessions["sessions"].as_array().unwrap().iter().find(|s| s["username"] == "norm").unwrap()["id"].as_str().unwrap().to_string();
    assert_eq!(send(&app, Method::DELETE, &format!("/api/v1/admin/sessions/{norm_sid}"), Some(&admin), None).await.status(), StatusCode::OK);
    assert_eq!(send(&app, Method::GET, "/api/v1/me", Some(&norm), None).await.status(), StatusCode::UNAUTHORIZED);

    let backup = send(&app, Method::GET, "/api/v1/admin/backup", Some(&admin), None).await;
    assert_eq!(backup.status(), StatusCode::OK);
    assert!(backup.into_body().collect().await.unwrap().to_bytes().starts_with(b"SQLite format 3\0"));
}

#[tokio::test]
async fn remote_script_limit_applies_before_stream_ends() {
    use axum::body::Bytes;
    use futures_util::{StreamExt, stream};
    use std::{convert::Infallible, time::Duration};

    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (admin, _, _) = login(&app, "admin", "secret123", "admin-dev").await;
    let remote = Router::new().route("/src.js", get(|| async {
        let chunks = stream::iter((0..65).map(|_| Ok::<_, Infallible>(Bytes::from(vec![b' '; 65536]))));
        Body::from_stream(chunks.chain(stream::pending()))
    }));
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let upstream = tokio::spawn(async move { axum::serve(listener, remote).await.unwrap() });
    let response = tokio::time::timeout(Duration::from_secs(5), send(
        &app, Method::POST, "/api/v1/admin/sources", Some(&admin),
        Some(json!({"source_url": format!("http://{addr}/src.js")})),
    )).await;
    upstream.abort();
    assert_eq!(response.expect("must reject without waiting for EOF").status(), StatusCode::PAYLOAD_TOO_LARGE);
}

#[tokio::test]
async fn websocket_fans_out_to_other_sessions_and_closes_on_logout() {
    use futures_util::{SinkExt, StreamExt};
    use std::time::Duration;
    use tokio_tungstenite::{connect_async, tungstenite::Message};

    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (desktop, _, _) = login(&app, "admin", "secret123", "desktop").await;
    let (phone, _, _) = login(&app, "admin", "secret123", "phone").await;
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let router = app.clone();
    let server = tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
    let (mut socket, _) = connect_async(format!("ws://{addr}/api/v1/ws?token={phone}")).await.unwrap();
    let deadline = Duration::from_secs(5);
    socket.send(Message::Text(r#"{"type":"ping"}"#.into())).await.unwrap();
    let pong = tokio::time::timeout(deadline, socket.next()).await.unwrap().unwrap().unwrap();
    assert_eq!(serde_json::from_str::<Value>(pong.to_text().unwrap()).unwrap()["type"], "pong");
    let response = send(&app, Method::POST, "/api/v1/sync/push", Some(&desktop),
        Some(json!({"mutations": [{"entity_type": "favorite", "entity_id": "song", "payload": {}}]}))).await;
    assert_eq!(response.status(), StatusCode::OK);
    let sync = tokio::time::timeout(deadline, socket.next()).await.unwrap().unwrap().unwrap();
    let event: Value = serde_json::from_str(sync.to_text().unwrap()).unwrap();
    assert_eq!(event["event"], "sync_needed");
    assert_eq!(event["data"]["source_device_id"], "desktop");
    assert_eq!(send(&app, Method::POST, "/api/v1/auth/logout", Some(&phone), None).await.status(), StatusCode::OK);
    let revoked = tokio::time::timeout(deadline, socket.next()).await.unwrap().unwrap().unwrap();
    assert_eq!(serde_json::from_str::<Value>(revoked.to_text().unwrap()).unwrap()["event"], "session_revoked");
    let close = tokio::time::timeout(deadline, socket.next()).await.unwrap().unwrap().unwrap();
    assert!(matches!(close, Message::Close(_)));
    server.abort();
}

#[tokio::test]
async fn handoff_updates_and_excludes_calling_device() {
    let app = build_app(AppState::in_memory("admin", "secret123").unwrap());
    let (tok, _, _) = login(&app, "admin", "secret123", "dev-desktop").await;

    let put_res = send(
        &app,
        Method::PUT,
        "/api/v1/handoff/state",
        Some(&tok),
        Some(json!({
            "device_id": "dev-desktop", "device_name": "Work PC", "platform": "windows",
            "track": { "source": "wy", "songId": "777", "name": "Midnight City" },
            "position_ms": 42000, "duration_ms": 243000, "is_playing": true,
            "queue_preview": [{ "songId": "778" }],
        })),
    )
    .await;
    assert_eq!(put_res.status(), StatusCode::OK);

    let same = body_json(send(&app, Method::GET, "/api/v1/handoff/latest?exclude_device_id=dev-desktop", Some(&tok), None).await).await;
    assert!(same["state"].is_null());

    let other = body_json(send(&app, Method::GET, "/api/v1/handoff/latest?exclude_device_id=dev-phone", Some(&tok), None).await).await;
    assert_eq!(other["state"]["device_id"], "dev-desktop");
    assert_eq!(other["state"]["position_ms"], 42000);
    assert_eq!(other["state"]["is_playing"], true);
}
