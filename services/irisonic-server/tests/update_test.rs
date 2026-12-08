use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
    response::Response,
};
use http_body_util::BodyExt;
use irisonic_server::{AppState, build_app, config::Config};
use serde_json::{Value, json};
use tempfile::tempdir;
use tower::ServiceExt;

async fn get(app: &Router, path: &str) -> Response {
    app.clone()
        .oneshot(Request::builder().uri(path).body(Body::empty()).unwrap())
        .await
        .unwrap()
}

#[tokio::test]
async fn public_update_routes_serve_manifest_and_package_only() {
    let data = tempdir().unwrap();
    let root = data.path().join("updates/windows");
    let packages = root.join("packages");
    std::fs::create_dir_all(&packages).unwrap();
    let bytes = vec![42; 150_000];
    std::fs::write(packages.join("irisonic-2.exe"), &bytes).unwrap();
    let manifest = json!({
        "version": "2.0.0", "version_code": 2, "notes": "Release notes",
        "packages": [{"arch": "x86_64", "filename": "irisonic-2.exe", "size": bytes.len(), "sha256": "a".repeat(64)}]
    });
    std::fs::write(root.join("current.json"), manifest.to_string()).unwrap();
    let app = build_app(
        AppState::in_memory_with_config(Config::for_test(
            data.path().into(),
            "admin",
            "test-passphrase",
        ))
        .unwrap(),
    );

    let response = get(&app, "/api/v1/updates/windows").await;
    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(response.headers()[header::CACHE_CONTROL], "no-cache");
    let body = response.into_body().collect().await.unwrap().to_bytes();
    assert_eq!(serde_json::from_slice::<Value>(&body).unwrap(), manifest);

    let response = get(&app, "/api/v1/updates/windows/packages/irisonic-2.exe").await;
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

    for path in [
        "/api/v1/updates/android",
        "/api/v1/updates/other",
        "/api/v1/updates/windows/packages/..%2Fcurrent.json.exe",
    ] {
        assert_eq!(get(&app, path).await.status(), StatusCode::NOT_FOUND);
    }
}
