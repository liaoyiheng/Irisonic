use std::{fs, io};

use axum::{
    Router,
    body::{Body, Bytes},
    http::{Method, Request, StatusCode, header},
    response::Response,
};
use futures_util::stream;
use http_body_util::BodyExt;
use irisonic_server::{AppState, build_app, config::Config};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::tempdir;
use tower::ServiceExt;

const PACKAGES: &str = "/api/v1/admin/updates/windows/packages";
const UPLOAD: &str = "/api/v1/admin/updates/windows/packages?arch=x86_64";
const PUBLISH: &str = "/api/v1/admin/updates/windows/publish";
const PUBLIC: &str = "/api/v1/updates/windows/packages";

async fn send(
    app: &Router,
    method: Method,
    path: &str,
    token: Option<&str>,
    body: Body,
    content_type: &str,
    length: Option<u64>,
) -> Response {
    let mut req = Request::builder()
        .method(method)
        .uri(path)
        .header(header::CONTENT_TYPE, content_type);
    if let Some(token) = token {
        req = req.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    if let Some(length) = length {
        req = req.header(header::CONTENT_LENGTH, length);
    }
    app.clone().oneshot(req.body(body).unwrap()).await.unwrap()
}

async fn json_request(
    app: &Router,
    method: Method,
    path: &str,
    token: Option<&str>,
    body: Value,
) -> Response {
    send(
        app,
        method,
        path,
        token,
        Body::from(body.to_string()),
        "application/json",
        None,
    )
    .await
}

async fn json_body(response: Response) -> Value {
    serde_json::from_slice(&response.into_body().collect().await.unwrap().to_bytes()).unwrap()
}

async fn login(app: &Router, name: &str) -> String {
    let response = json_request(
        app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        json!({
            "username": name, "password": "test-passphrase", "device_id": "test-pc",
            "device_name": "Test PC", "platform": "windows"
        }),
    )
    .await;
    assert_eq!(response.status(), StatusCode::OK);
    json_body(response).await["access_token"]
        .as_str()
        .unwrap()
        .to_owned()
}

async fn upload(app: &Router, token: Option<&str>, body: Body, length: Option<u64>) -> Response {
    send(
        app,
        Method::POST,
        UPLOAD,
        token,
        body,
        "application/octet-stream",
        length,
    )
    .await
}

async fn draft_response(app: &Router, admin: &str, bytes: &[u8]) -> Value {
    let chunks = bytes
        .chunks(7)
        .map(Bytes::copy_from_slice)
        .map(Ok::<_, io::Error>)
        .collect::<Vec<_>>();
    let response = upload(
        app,
        Some(admin),
        Body::from_stream(stream::iter(chunks)),
        None,
    )
    .await;
    assert_eq!(response.status(), StatusCode::CREATED);
    json_body(response).await
}

fn exe() -> Vec<u8> {
    let mut bytes = vec![0; 128];
    bytes[..2].copy_from_slice(b"MZ");
    bytes[60] = 64;
    bytes[64..70].copy_from_slice(b"PE\0\0\x4c\x01"); // Inno x86 loader
    bytes
}

#[tokio::test]
async fn staged_upload_is_bounded_private_and_requires_explicit_publication() {
    let dir = tempdir().unwrap();
    let app = build_app(
        AppState::in_memory_with_config(Config::for_test(
            dir.path().into(),
            "admin",
            "test-passphrase",
        ))
        .unwrap(),
    );
    let admin = login(&app, "admin").await;
    let token = Some(admin.as_str());
    let response = json_request(
        &app,
        Method::POST,
        "/api/v1/admin/users",
        token,
        json!({
            "username": "member", "password": "test-passphrase", "role": "member"
        }),
    )
    .await;
    assert_eq!(response.status(), StatusCode::CREATED);
    let member = login(&app, "member").await;
    check_auth(&app, &member).await;

    let bytes = exe();
    let root = dir.path().join("updates/windows");
    let private = root.join(".web-drafts");
    let interrupted = Body::from_stream(stream::iter([
        Ok(Bytes::copy_from_slice(&bytes)),
        Err(io::Error::other("input stream interrupted")),
    ]));
    for (body, length, expected) in [
        (Body::from("not a PE"), None, StatusCode::BAD_REQUEST),
        (interrupted, None, StatusCode::BAD_REQUEST),
        (
            Body::empty(),
            Some((1 << 30) + 1),
            StatusCode::PAYLOAD_TOO_LARGE,
        ),
    ] {
        let response = upload(&app, token, body, length).await;
        assert_eq!(response.status(), expected);
        assert_eq!(fs::read_dir(&private).unwrap().count(), 0);
    }

    let package = draft_response(&app, &admin, &bytes).await;
    let filename = package["filename"].as_str().unwrap();
    assert!(filename.starts_with("web-") && filename.ends_with(".exe"));
    assert_eq!(package["arch"], "x86_64");
    assert_eq!(package["size"], bytes.len());
    assert_eq!(package["sha256"], hex::encode(Sha256::digest(&bytes)));
    let download = format!("{PUBLIC}/{filename}");
    let discard = format!("{PACKAGES}/{filename}");
    let listed = json_request(&app, Method::GET, PACKAGES, token, Value::Null).await;
    assert_eq!(json_body(listed).await, json!({"packages": [package]}));
    assert_eq!(
        json_request(&app, Method::GET, &download, None, Value::Null)
            .await
            .status(),
        StatusCode::NOT_FOUND
    );

    let spare = draft_response(&app, &admin, &bytes).await;
    let spare = spare["filename"].as_str().unwrap();
    let response = json_request(
        &app,
        Method::DELETE,
        &format!("{PACKAGES}/{spare}"),
        token,
        Value::Null,
    )
    .await;
    assert_eq!(response.status(), StatusCode::NO_CONTENT);
    assert!(!root.join("packages").join(spare).exists());

    let mut request = json!({"expected_active": null, "manifest": {
        "version": "1.0.0", "version_code": 1, "notes": "test", "packages": [package]
    }});
    request["manifest"]["packages"][0]["sha256"] = json!("0".repeat(64));
    assert_eq!(
        json_request(&app, Method::POST, PUBLISH, token, request.clone())
            .await
            .status(),
        StatusCode::BAD_REQUEST
    );
    request["manifest"]["packages"][0] = package;
    assert_eq!(
        json_request(&app, Method::POST, PUBLISH, token, request)
            .await
            .status(),
        StatusCode::OK
    );
    let listed = json_request(&app, Method::GET, PACKAGES, token, Value::Null).await;
    assert_eq!(json_body(listed).await, json!({"packages": []}));
    assert_eq!(
        json_request(&app, Method::DELETE, &discard, token, Value::Null)
            .await
            .status(),
        StatusCode::CONFLICT
    );
    let response = json_request(&app, Method::GET, &download, None, Value::Null).await;
    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(
        response
            .into_body()
            .collect()
            .await
            .unwrap()
            .to_bytes()
            .as_ref(),
        bytes.as_slice()
    );
}

async fn check_auth(app: &Router, member: &str) {
    for (token, status) in [
        (None, StatusCode::UNAUTHORIZED),
        (Some(member), StatusCode::FORBIDDEN),
    ] {
        assert_eq!(
            upload(app, token, Body::empty(), None).await.status(),
            status
        );
        assert_eq!(
            json_request(app, Method::GET, PACKAGES, token, Value::Null)
                .await
                .status(),
            status
        );
        assert_eq!(
            json_request(
                app,
                Method::DELETE,
                &format!("{PACKAGES}/test.exe"),
                token,
                Value::Null
            )
            .await
            .status(),
            status
        );
    }
}
