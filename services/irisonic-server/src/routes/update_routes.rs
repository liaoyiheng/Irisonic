use std::{io, path::Path};

use axum::{
    Json,
    body::Body,
    extract::{Path as RoutePath, State},
    http::header,
    response::Response,
};
use futures_util::stream;
use tokio::{fs::File, io::AsyncReadExt};

use crate::{
    error::{AppError, AppResult},
    state::AppState,
};

use super::update_release_store::{ReleaseStore, UpdateManifest, with_store};

fn release_io(error: io::Error) -> AppError {
    match error.kind() {
        io::ErrorKind::NotFound => AppError::not_found("暂无可用的更新文件"),
        _ => AppError::internal(format!("read update file: {error}")),
    }
}

pub(super) async fn manifest(
    State(state): State<AppState>,
    RoutePath(platform): RoutePath<String>,
) -> AppResult<(
    [(header::HeaderName, &'static str); 1],
    Json<UpdateManifest>,
)> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    let manifest = with_store(store, |store| store.active_manifest()).await?;
    Ok(([(header::CACHE_CONTROL, "no-cache")], Json(manifest)))
}

pub(super) async fn download(
    State(state): State<AppState>,
    RoutePath((platform, filename)): RoutePath<(String, String)>,
) -> AppResult<Response> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    let requested_file = filename.clone();
    let path = with_store(store, move |store| {
        store.published_package_path(&requested_file)
    })
    .await?;
    stream_package(&path, &filename).await
}

async fn stream_package(path: &Path, filename: &str) -> AppResult<Response> {
    let file = File::open(path).await.map_err(release_io)?;
    let len = file.metadata().await.map_err(release_io)?.len();
    let stream = stream::try_unfold(file, |mut file| async move {
        let mut buffer = vec![0; 64 * 1024];
        let count = file.read(&mut buffer).await?;
        buffer.truncate(count);
        Ok::<_, io::Error>((count != 0).then_some((buffer, file)))
    });
    Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CONTENT_LENGTH, len)
        .header(
            header::CONTENT_DISPOSITION,
            format!("attachment; filename=\"{filename}\""),
        )
        .body(Body::from_stream(stream))
        .map_err(|error| AppError::internal(format!("build download response: {error}")))
}
