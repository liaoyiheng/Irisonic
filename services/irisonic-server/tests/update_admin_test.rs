use std::{fs, path::Path};

use axum::{
    Router,
    body::Body,
    http::{Method, Request, StatusCode, header},
    response::Response,
};
use http_body_util::BodyExt;
use irisonic_server::{AppState, build_app, config::Config};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::tempdir;
use tower::ServiceExt;

const ADMIN: &str = "/api/v1/admin/updates/windows";
const PUBLISH: &str = "/api/v1/admin/updates/windows/publish";
const ROLLBACK: &str = "/api/v1/admin/updates/windows/rollback";
const PUBLIC: &str = "/api/v1/updates/windows";

#[tokio::test]
async fn publish_requires_explicit_expected_active_and_increases_semver_and_code() {
    let data = tempdir().unwrap();
    let app = app(data.path());
    let root = data.path().join("updates/windows");
    let admin = login(&app, "admin").await;
    let token = admin["access_token"].as_str();
    let first = stage(&root, "1.0.0-rc.2", 2);
    let missing_expected = send(
        &app,
        Method::POST,
        PUBLISH,
        token,
        json!({"manifest": first}),
    )
    .await;
    assert_eq!(missing_expected.status(), StatusCode::UNPROCESSABLE_ENTITY);
    let first = send(
        &app,
        Method::POST,
        PUBLISH,
        token,
        json!({"manifest": first, "expected_active": null}),
    )
    .await;
    assert_eq!(first.status(), StatusCode::OK);

    let base = stage(&root, "1.0.0-rc.10", 3);
    for (version, code, status) in [
        ("1.0.0-rc.03", 3, StatusCode::BAD_REQUEST),
        ("1.0.0-rc.2+rebuild", 3, StatusCode::CONFLICT),
        ("1.0.0", 2, StatusCode::CONFLICT),
        ("1.0.0-rc.10", 3, StatusCode::OK),
    ] {
        let mut manifest = base.clone();
        manifest["version"] = json!(version);
        manifest["version_code"] = json!(code);
        let response = send(
            &app,
            Method::POST,
            PUBLISH,
            token,
            json!({"manifest": manifest, "expected_active": "1.0.0-rc.2"}),
        )
        .await;
        assert_eq!(response.status(), status, "version {version}");
    }
}

async fn send(
    app: &Router,
    method: Method,
    uri: &str,
    token: Option<&str>,
    body: Value,
) -> Response {
    let mut request = Request::builder().method(method).uri(uri);
    if let Some(token) = token {
        request = request.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    let request = request
        .header(header::CONTENT_TYPE, "application/json")
        .body(Body::from(body.to_string()))
        .unwrap();
    app.clone().oneshot(request).await.unwrap()
}

async fn json_body(response: Response) -> Value {
    let body = response.into_body().collect().await.unwrap().to_bytes();
    serde_json::from_slice(&body).unwrap()
}

async fn login(app: &Router, name: &str) -> Value {
    let response = send(
        app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        json!({"username": name, "password": "test-passphrase", "device_id": "test-pc",
            "device_name": "Test PC", "platform": "windows"}),
    )
    .await;
    assert_eq!(response.status(), StatusCode::OK);
    json_body(response).await
}

fn app(dir: &Path) -> Router {
    build_app(
        AppState::in_memory_with_config(Config::for_test(dir.into(), "admin", "test-passphrase"))
            .unwrap(),
    )
}

fn stage(root: &Path, version: &str, code: u64) -> Value {
    let packages = root.join("packages");
    fs::create_dir_all(&packages).unwrap();
    let name = format!("irisonic-{code}.exe");
    let bytes = format!("package version {version}");
    fs::write(packages.join(&name), &bytes).unwrap();
    json!({"version": version, "version_code": code, "notes": "Release notes", "packages": [{
        "arch": "x86_64", "filename": name, "size": bytes.len(), "sha256": hex::encode(Sha256::digest(bytes.as_bytes()))
    }]})
}

#[tokio::test]
async fn registry_routes_require_admin_for_reads_and_writes() {
    let data = tempdir().unwrap();
    let app = app(data.path());
    let admin = login(&app, "admin").await;
    let created = send(
        &app,
        Method::POST,
        "/api/v1/admin/users",
        admin["access_token"].as_str(),
        json!({"username": "member", "password": "test-passphrase", "role": "member"}),
    )
    .await;
    assert_eq!(created.status(), StatusCode::CREATED);
    let member = login(&app, "member").await;
    for (method, path, body) in [
        (Method::GET, ADMIN, Value::Null),
        (
            Method::POST,
            PUBLISH,
            json!({"manifest": {}, "expected_active": null}),
        ),
        (
            Method::POST,
            ROLLBACK,
            json!({"version": "1.0.0", "expected_active": null, "confirm": true}),
        ),
    ] {
        assert_eq!(
            send(&app, method.clone(), path, None, body.clone())
                .await
                .status(),
            StatusCode::UNAUTHORIZED
        );
        assert_eq!(
            send(&app, method, path, member["access_token"].as_str(), body)
                .await
                .status(),
            StatusCode::FORBIDDEN
        );
    }
}

#[tokio::test]
async fn registry_changes_only_after_valid_checked_publish_or_rollback() {
    let data = tempdir().unwrap();
    let app = app(data.path());
    let root = data.path().join("updates/windows");
    let admin = login(&app, "admin").await;
    let token = admin["access_token"].as_str();
    let actor = admin["user"]["id"].as_str().unwrap();
    let empty = send(&app, Method::GET, ADMIN, token, Value::Null).await;
    assert_eq!(
        json_body(empty).await,
        json!({"active": null, "releases": [], "audit": []})
    );

    let legacy = stage(&root, "1.0.0", 1);
    fs::write(root.join("current.json"), legacy.to_string()).unwrap();
    let public = send(&app, Method::GET, PUBLIC, None, Value::Null).await;
    assert_eq!(json_body(public).await, legacy);
    let newer = stage(&root, "2.0.0", 2);
    let download = format!("{PUBLIC}/packages/irisonic-2.exe");
    assert_eq!(
        send(&app, Method::GET, &download, None, Value::Null)
            .await
            .status(),
        StatusCode::NOT_FOUND
    );
    let response = send(
        &app,
        Method::POST,
        PUBLISH,
        token,
        json!({"manifest": newer, "expected_active": "1.0.0"}),
    )
    .await;
    assert_eq!(response.status(), StatusCode::OK);
    let registry = json_body(response).await;
    assert_eq!(registry["active"], "2.0.0");
    assert_eq!(
        send(&app, Method::GET, &download, None, Value::Null)
            .await
            .status(),
        StatusCode::OK
    );
    assert_eq!(registry["releases"][0]["manifest"], legacy);
    assert_eq!(registry["releases"][1]["manifest"], newer);
    assert_eq!(registry["releases"][1]["published_by"], actor);
    assert_eq!(registry["audit"][0]["actor"], actor);
    assert_eq!(registry["audit"][0]["action"], "publish");
    assert!(registry["audit"][0]["at"].is_i64());
    let public = send(&app, Method::GET, PUBLIC, None, Value::Null).await;
    assert_eq!(public.headers()[header::CACHE_CONTROL], "no-cache");
    assert_eq!(json_body(public).await, newer);

    let next = stage(&root, "3.0.0", 3);
    let legacy_path = root.join("packages/irisonic-1.exe");
    let different_bytes = b"package version 3.0.0";
    fs::write(&legacy_path, different_bytes).unwrap();
    let mut reused = next.clone();
    reused["packages"][0]["filename"] = json!("irisonic-1.exe");
    assert_eq!(
        send(
            &app,
            Method::POST,
            PUBLISH,
            token,
            json!({"manifest": reused, "expected_active": "2.0.0"})
        )
        .await
        .status(),
        StatusCode::CONFLICT
    );
    fs::write(&legacy_path, b"package version 1.0.0").unwrap();
    let mut bad_hash = next.clone();
    bad_hash["packages"][0]["sha256"] = json!("a".repeat(64));
    for (manifest, expected, status) in [
        (bad_hash, "2.0.0", StatusCode::BAD_REQUEST),
        (next, "1.0.0", StatusCode::CONFLICT),
    ] {
        let response = send(
            &app,
            Method::POST,
            PUBLISH,
            token,
            json!({"manifest": manifest, "expected_active": expected}),
        )
        .await;
        assert_eq!(response.status(), status);
    }
    for (expected, confirm, status) in [
        ("2.0.0", false, StatusCode::BAD_REQUEST),
        ("1.0.0", true, StatusCode::CONFLICT),
    ] {
        let response = send(
            &app,
            Method::POST,
            ROLLBACK,
            token,
            json!({"version": "1.0.0", "expected_active": expected, "confirm": confirm}),
        )
        .await;
        assert_eq!(response.status(), status);
    }
    fs::write(&legacy_path, b"package version 9.9.9").unwrap();
    let request = json!({"version": "1.0.0", "expected_active": "2.0.0", "confirm": true});
    assert_eq!(
        send(&app, Method::POST, ROLLBACK, token, request.clone())
            .await
            .status(),
        StatusCode::BAD_REQUEST
    );
    assert_eq!(
        json_body(send(&app, Method::GET, ADMIN, token, Value::Null).await).await,
        registry
    );

    fs::write(legacy_path, b"package version 1.0.0").unwrap();
    let response = send(&app, Method::POST, ROLLBACK, token, request).await;
    assert_eq!(response.status(), StatusCode::OK);
    let rolled_back = json_body(response).await;
    assert_eq!(rolled_back["active"], "1.0.0");
    assert_eq!(rolled_back["releases"], registry["releases"]);
    assert_eq!(rolled_back["audit"][1]["action"], "rollback");
    assert_eq!(rolled_back["audit"][1]["version"], "1.0.0");
    assert_eq!(rolled_back["audit"][1]["actor"], actor);
    assert_eq!(
        json_body(send(&app, Method::GET, PUBLIC, None, Value::Null).await).await,
        legacy
    );
    assert_eq!(
        fs::read_to_string(root.join("current.json")).unwrap(),
        legacy.to_string()
    );
    assert!(!root.join("previous.json").exists());

    let response = send(
        &app,
        Method::POST,
        PUBLISH,
        token,
        json!({"manifest": newer, "expected_active": "1.0.0"}),
    )
    .await;
    assert_eq!(response.status(), StatusCode::CONFLICT);
}
