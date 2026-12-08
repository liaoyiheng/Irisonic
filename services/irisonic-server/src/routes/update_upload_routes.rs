use std::{
    fs::{self, File, OpenOptions},
    io::{self, Write},
    path::{Path as FsPath, PathBuf},
    time::Duration,
};

use axum::{
    Json,
    body::Body,
    extract::{Path, Query, State, rejection::QueryRejection},
    http::{HeaderMap, StatusCode, header},
};
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio::{
    io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt},
    sync::Semaphore,
    time::timeout,
};
use uuid::Uuid;

use crate::{
    auth::AdminUser,
    error::{AppError, AppResult},
    state::AppState,
};

use super::update_release_store::{
    MAX_PACKAGE_BYTES, ReleaseRegistry, ReleaseStore, UpdatePackage, store_error, with_store,
};

// Committed drafts are limited per platform; the process-wide stream limit additionally
// bounds uncommitted partial data to 2 GiB, including bodies without Content-Length.
const MAX_DRAFTS: usize = 8;
const MAX_DRAFT_BYTES: u64 = 2 * MAX_PACKAGE_BYTES;
const MAX_STREAMS: u32 = 2;
const IDLE_TIMEOUT: Duration = Duration::from_secs(30);
const TRANSFER_TIMEOUT: Duration = Duration::from_secs(30 * 60);
static STREAMS: Semaphore = Semaphore::const_new(MAX_STREAMS as usize);

#[derive(Deserialize)]
pub(super) struct UploadQuery {
    arch: String,
}

#[derive(Serialize)]
pub(super) struct DraftList {
    packages: Vec<UpdatePackage>,
}

pub(super) async fn list(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(platform): Path<String>,
) -> AppResult<Json<DraftList>> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    with_store(store, |store| {
        store.with_writer(|registry| {
            Ok(Json(DraftList {
                packages: drafts(&store, &registry)?,
            }))
        })
    })
    .await
}

pub(super) async fn discard(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path((platform, filename)): Path<(String, String)>,
) -> AppResult<StatusCode> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    with_store(store, move |store| {
        store.with_writer(|registry| {
            if registry.references_package(&filename) {
                return Err(AppError::conflict("不能删除历史版本引用的更新包"));
            }
            if !generated_name(&filename, store.extension())
                || store.draft_metadata(&filename)?.is_none()
            {
                return Err(AppError::not_found("更新包未暂存"));
            }
            fs::remove_file(store.package_path(&filename)?).map_err(|error| {
                if error.kind() == io::ErrorKind::NotFound {
                    AppError::not_found("更新包未暂存")
                } else {
                    store_error(error)
                }
            })?;
            cleanup(&sidecar_path(&store, &filename));
            Ok(StatusCode::NO_CONTENT)
        })
    })
    .await
}

pub(super) async fn upload(
    AdminUser(_): AdminUser,
    State(state): State<AppState>,
    Path(platform): Path<String>,
    query: Result<Query<UploadQuery>, QueryRejection>,
    headers: HeaderMap,
    body: Body,
) -> AppResult<(StatusCode, Json<UpdatePackage>)> {
    let store = ReleaseStore::new(&state.config().data_dir, &platform)?;
    let Query(query) = query.map_err(|_| AppError::bad_request("必须提供有效的架构参数"))?;
    if !store.allows_arch(&query.arch)
        || !headers
            .get(header::CONTENT_TYPE)
            .and_then(|h| h.to_str().ok())
            .is_some_and(|s| s.eq_ignore_ascii_case("application/octet-stream"))
    {
        return Err(AppError::bad_request("更新包架构或请求内容类型无效"));
    }
    let declared = headers
        .get(header::CONTENT_LENGTH)
        .map(|h| {
            h.to_str()
                .ok()
                .and_then(|s| s.parse::<u64>().ok())
                .ok_or_else(|| AppError::bad_request("更新包长度无效"))
        })
        .transpose()?;
    if declared.is_some_and(|size| size > MAX_PACKAGE_BYTES) {
        return Err(too_large());
    }

    // If there are no live streams, recover abandoned temporary files for this platform.
    if let Ok(exclusive) = STREAMS.try_acquire_many(MAX_STREAMS) {
        let recovery_store = ReleaseStore::new(&state.config().data_dir, &platform)?;
        with_store(recovery_store, move |store| {
            let _exclusive = exclusive;
            store.with_writer(|registry| recover(&store, &registry))
        })
        .await?;
    }
    let permit = STREAMS
        .try_acquire()
        .map_err(|_| AppError::conflict("同时上传的更新包过多，请重试"))?;
    let (store, temporary, file, permit) = with_store(store, move |store| {
        let temporary = store.with_writer(|registry| {
            check_capacity(&drafts(&store, &registry)?, declared.unwrap_or(1).max(1))?;
            fs::create_dir_all(store.draft_dir()).map_err(store_error)?;
            Temporary::create(&store.draft_dir())
        })?;
        Ok((store, temporary.0, temporary.1, permit))
    })
    .await?;
    let (size, sha256) = timeout(
        TRANSFER_TIMEOUT,
        receive(file, body, declared, store.extension()),
    )
    .await
    .map_err(|_| AppError::bad_request("上传更新包超时"))??;
    let package = UpdatePackage {
        arch: query.arch,
        filename: format!("web-{}{}", Uuid::new_v4(), store.extension()),
        size,
        sha256,
    };
    with_store(store, move |store| {
        let _permit = permit;
        let result = store.with_writer(|registry| commit(&store, &registry, &temporary, &package));
        drop(temporary);
        result.map(|()| (StatusCode::CREATED, Json(package)))
    })
    .await
}

async fn receive(
    file: File,
    body: Body,
    declared: Option<u64>,
    extension: &str,
) -> AppResult<(u64, String)> {
    let mut file = tokio::fs::File::from_std(file);
    let mut stream = body.into_data_stream();
    let mut size = 0;
    let mut hasher = Sha256::new();
    while let Some(chunk) = timeout(IDLE_TIMEOUT, stream.next())
        .await
        .map_err(|_| AppError::bad_request("上传数据等待超时"))?
    {
        let chunk = chunk.map_err(|_| AppError::bad_request("上传数据已中断"))?;
        size += chunk.len() as u64;
        if size > MAX_PACKAGE_BYTES {
            return Err(too_large());
        }
        if declared.is_some_and(|expected| size > expected) {
            return Err(AppError::bad_request("上传更新包长度不匹配"));
        }
        file.write_all(&chunk).await.map_err(store_error)?;
        hasher.update(&chunk);
    }
    file.flush().await.map_err(store_error)?;
    if declared.is_some_and(|expected| size != expected)
        || !plausible(&mut file, size, extension).await?
    {
        return Err(AppError::bad_request("更新包长度或文件格式无效"));
    }
    file.sync_all().await.map_err(store_error)?;
    Ok((size, hex::encode(hasher.finalize())))
}

// Plausibility only; nothing here authenticates a signer, APK package name, or publisher.
async fn plausible(file: &mut tokio::fs::File, size: u64, extension: &str) -> AppResult<bool> {
    let mut header = [0; 64];
    let header_len = if extension == ".exe" { 64 } else { 30 };
    if size < header_len as u64 {
        return Ok(false);
    }
    file.rewind().await.map_err(store_error)?;
    file.read_exact(&mut header[..header_len])
        .await
        .map_err(store_error)?;
    if extension == ".apk" {
        return Ok(header[..4] == *b"PK\x03\x04");
    }
    let pe_offset = u32::from_le_bytes(header[60..64].try_into().unwrap()) as u64;
    if header[..2] != *b"MZ" || pe_offset < 64 || pe_offset + 24 > size {
        return Ok(false);
    }
    file.seek(io::SeekFrom::Start(pe_offset))
        .await
        .map_err(store_error)?;
    // Inno can use an x86 loader to install an x86_64 application. The loader's
    // machine type does not establish the target architecture of the bundled app.
    file.read_exact(&mut header[..4])
        .await
        .map_err(store_error)?;
    Ok(header[..4] == *b"PE\0\0")
}

fn too_large() -> AppError {
    AppError::payload_too_large("单个更新包不能超过 1 GiB")
}

fn check_capacity(packages: &[UpdatePackage], additional: u64) -> AppResult<()> {
    let used = packages
        .iter()
        .map(|p| p.size)
        .fold(0u64, u64::saturating_add);
    if packages.len() >= MAX_DRAFTS || used.saturating_add(additional) > MAX_DRAFT_BYTES {
        return Err(AppError::conflict("暂存区已满，请先发布或删除暂存包"));
    }
    Ok(())
}

fn commit(
    store: &ReleaseStore,
    registry: &ReleaseRegistry,
    temp: &Temporary,
    package: &UpdatePackage,
) -> AppResult<()> {
    check_capacity(&drafts(store, registry)?, package.size)?;
    let target = store.package_path(&package.filename)?;
    if registry.references_package(&package.filename) {
        return Err(AppError::conflict("更新包文件名已被使用，请重试"));
    }
    fs::create_dir_all(target.parent().unwrap()).map_err(store_error)?;
    let (sidecar, mut file) = Temporary::create(&store.draft_dir())?;
    let json = serde_json::to_vec(package).map_err(store_error)?;
    file.write_all(&json)
        .and_then(|()| file.sync_all())
        .map_err(store_error)?;
    drop(file);
    let metadata = sidecar_path(store, &package.filename);
    link_new(&sidecar.0, &metadata)?;
    if let Err(error) = sync_directory(&store.draft_dir()) {
        cleanup(&metadata);
        return Err(error);
    }
    // Link only complete bytes, without ever replacing an existing file. List/discard/publish
    // take the same writer lock; public downloads continue to use the registry alone.
    if let Err(error) = link_new(&temp.0, &target) {
        cleanup(&metadata);
        return Err(error);
    }
    // If durability fails after both links exist, retain the listable draft for the admin.
    sync_directory(target.parent().unwrap())
}

fn sync_directory(path: &FsPath) -> AppResult<()> {
    #[cfg(unix)]
    File::open(path)
        .and_then(|dir| dir.sync_all())
        .map_err(store_error)?;
    #[cfg(not(unix))]
    let _ = path; // No portable directory fsync; startup recovery handles interrupted operations.
    Ok(())
}

fn link_new(from: &FsPath, to: &FsPath) -> AppResult<()> {
    fs::hard_link(from, to).map_err(|error| match error.kind() {
        io::ErrorKind::AlreadyExists => AppError::conflict("更新包文件名已被使用，请重试"),
        _ => store_error(error),
    })
}

fn drafts(store: &ReleaseStore, registry: &ReleaseRegistry) -> AppResult<Vec<UpdatePackage>> {
    let mut packages = Vec::new();
    for_each_entry(&store.draft_dir(), |path, name| {
        let Some(filename) = draft_name(store, name) else {
            return Ok(());
        };
        if registry.references_package(filename) {
            return Ok(());
        }
        let Some(size) = draft_size(store, filename)? else {
            return Ok(());
        };
        let Some(package) = store.draft_metadata(filename)? else {
            return Ok(());
        };
        if package.filename != filename || package.size != size || !store.allows_arch(&package.arch)
        {
            return Err(store_error(format_args!(
                "invalid update draft: {}",
                path.display()
            )));
        }
        packages.push(package);
        Ok(())
    })?;
    packages.sort_unstable_by(|a, b| a.filename.cmp(&b.filename));
    Ok(packages)
}

fn recover(store: &ReleaseStore, registry: &ReleaseRegistry) -> AppResult<()> {
    for_each_entry(&store.draft_dir(), |path, name| {
        if let Some(filename) = draft_name(store, name) {
            if registry.references_package(filename) || draft_size(store, filename)?.is_none() {
                cleanup(path);
            }
        } else if name.strip_suffix(".part").is_some_and(generated_id) {
            cleanup(path);
        }
        Ok(())
    })
}

fn draft_size(store: &ReleaseStore, filename: &str) -> AppResult<Option<u64>> {
    match fs::symlink_metadata(store.package_path(filename)?) {
        Ok(metadata) if metadata.is_file() => Ok(Some(metadata.len())),
        Ok(_) => Err(store_error("invalid update draft file type")),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(store_error(error)),
    }
}

fn for_each_entry(
    dir: &FsPath,
    mut visit: impl FnMut(&FsPath, &str) -> AppResult<()>,
) -> AppResult<()> {
    let entries = match fs::read_dir(dir) {
        Ok(entries) => entries,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(error) => return Err(store_error(error)),
    };
    for entry in entries {
        let entry = entry.map_err(store_error)?;
        if let Some(name) = entry.file_name().to_str() {
            visit(&entry.path(), name)?;
        }
    }
    Ok(())
}

fn sidecar_path(store: &ReleaseStore, filename: &str) -> PathBuf {
    store.draft_dir().join(format!("{filename}.json"))
}

fn draft_name<'a>(store: &ReleaseStore, sidecar: &'a str) -> Option<&'a str> {
    sidecar
        .strip_suffix(".json")
        .filter(|name| generated_name(name, store.extension()))
}

fn generated_name(filename: &str, extension: &str) -> bool {
    filename.strip_suffix(extension).is_some_and(generated_id)
}

fn generated_id(name: &str) -> bool {
    name.strip_prefix("web-")
        .and_then(|id| Uuid::parse_str(id).ok())
        .is_some_and(|id| name == format!("web-{id}"))
}

struct Temporary(PathBuf);

impl Temporary {
    fn create(dir: &FsPath) -> AppResult<(Self, File)> {
        let path = dir.join(format!("web-{}.part", Uuid::new_v4()));
        let file = OpenOptions::new()
            .create_new(true)
            .read(true)
            .write(true)
            .open(&path)
            .map_err(store_error)?;
        Ok((Self(path), file))
    }
}

impl Drop for Temporary {
    fn drop(&mut self) {
        cleanup(&self.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn draft_quota_rejects_bytes_over_capacity_even_below_count_limit() {
        let draft = UpdatePackage {
            arch: "x86_64".into(),
            filename: "unused.exe".into(),
            size: MAX_PACKAGE_BYTES,
            sha256: String::new(),
        };
        let drafts = [draft];
        assert!(check_capacity(&drafts, MAX_PACKAGE_BYTES).is_ok());
        assert!(matches!(
            check_capacity(&drafts, MAX_PACKAGE_BYTES + 1),
            Err(AppError::Conflict(_))
        ));
    }
}

fn cleanup(path: &FsPath) {
    if let Err(error) = fs::remove_file(path) {
        if error.kind() != io::ErrorKind::NotFound {
            tracing::warn!(%error, "could not clean up temporary update file");
        }
    }
}
