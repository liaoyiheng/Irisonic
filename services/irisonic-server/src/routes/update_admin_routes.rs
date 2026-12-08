use axum::{
    Json,
    extract::{Path, State},
};
use serde::{Deserialize, Deserializer};

use crate::{
    auth::AdminUser,
    error::{AppError, AppResult},
    state::AppState,
};

use super::update_release_store::{ReleaseRegistry, ReleaseStore, UpdateManifest, with_store};

#[derive(Deserialize)]
pub(super) struct PublishRequest {
    manifest: UpdateManifest,
    #[serde(deserialize_with = "required_nullable_version")]
    expected_active: Option<String>,
}

#[derive(Deserialize)]
pub(super) struct RollbackRequest {
    version: String,
    #[serde(deserialize_with = "required_nullable_version")]
    expected_active: Option<String>,
    confirm: bool,
}

fn required_nullable_version<'de, D: Deserializer<'de>>(d: D) -> Result<Option<String>, D::Error> {
    Option::deserialize(d)
}

pub(super) async fn list(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(platform): Path<String>,
) -> AppResult<Json<ReleaseRegistry>> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    with_store(store, |store| store.list()).await.map(Json)
}

pub(super) async fn publish(
    AdminUser(admin): AdminUser,
    State(state): State<AppState>,
    Path(platform): Path<String>,
    Json(body): Json<PublishRequest>,
) -> AppResult<Json<ReleaseRegistry>> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    with_store(store, move |store| {
        store.publish(body.manifest, body.expected_active, admin.user_id)
    })
    .await
    .map(Json)
}

pub(super) async fn rollback(
    AdminUser(admin): AdminUser,
    State(state): State<AppState>,
    Path(platform): Path<String>,
    Json(body): Json<RollbackRequest>,
) -> AppResult<Json<ReleaseRegistry>> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    if !body.confirm {
        return Err(AppError::bad_request("必须确认回滚"));
    }
    with_store(store, move |store| {
        store.rollback(body.version, body.expected_active, admin.user_id)
    })
    .await
    .map(Json)
}
