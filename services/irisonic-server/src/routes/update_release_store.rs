use std::{
    cmp::Ordering,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    sync::Mutex,
};

use serde::{Deserialize, Serialize, de::DeserializeOwned};
use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::{
    error::{AppError, AppResult},
    models::now_ms,
};

const REGISTRY: &str = "registry.json";
const MAX_FILENAME_BYTES: usize = 128;
const MAX_VERSION_BYTES: usize = 128;
const MAX_NOTES_BYTES: usize = 64 * 1024;
pub(super) const MAX_PACKAGE_BYTES: u64 = 1024 * 1024 * 1024;
const MAX_VERSION_CODE: u64 = (1 << 53) - 1;

// There is one writing server process. Keep the entire read/verify/replace under this lock.
static WRITER: Mutex<()> = Mutex::new(());

#[derive(Deserialize, Serialize)]
pub(super) struct UpdateManifest {
    version: String,
    version_code: u64,
    notes: String,
    packages: Vec<UpdatePackage>,
}

#[derive(Deserialize, Serialize)]
pub(super) struct UpdatePackage {
    pub(super) arch: String,
    pub(super) filename: String,
    pub(super) size: u64,
    pub(super) sha256: String,
}

#[derive(Default, Deserialize, Serialize)]
pub(super) struct ReleaseRegistry {
    active: Option<String>,
    releases: Vec<Release>,
    audit: Vec<AuditEntry>,
}

#[derive(Deserialize, Serialize)]
struct Release {
    manifest: UpdateManifest,
    published_at: Option<i64>,
    published_by: Option<String>,
}

#[derive(Deserialize, Serialize)]
struct AuditEntry {
    action: ReleaseAction,
    version: String,
    at: i64,
    actor: String,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
enum ReleaseAction {
    Publish,
    Rollback,
}

pub(super) struct ReleaseStore {
    root: PathBuf,
    extension: &'static str,
    architectures: &'static [&'static str],
}

impl ReleaseStore {
    pub(super) fn new(data_dir: &Path, platform: &str) -> AppResult<Self> {
        let (extension, architectures): (_, &'static [&'static str]) = match platform {
            "android" => (
                ".apk",
                &["arm64-v8a", "armeabi-v7a", "x86_64", "x86", "universal"],
            ),
            "windows" => (".exe", &["x86_64"]),
            _ => return Err(AppError::not_found("不支持此更新平台")),
        };
        Ok(Self {
            root: data_dir.join("updates").join(platform),
            extension,
            architectures,
        })
    }

    pub(super) fn package_path(&self, filename: &str) -> AppResult<PathBuf> {
        if !valid_filename(filename, self.extension) {
            return Err(AppError::not_found("更新文件不存在"));
        }
        Ok(self.root.join("packages").join(filename))
    }

    pub(super) fn published_package_path(&self, filename: &str) -> AppResult<PathBuf> {
        let path = self.package_path(filename)?;
        let registry = self.list()?;
        if !registry
            .packages()
            .any(|package| package.filename == filename)
        {
            return Err(AppError::not_found("更新文件不存在"));
        }
        Ok(path)
    }

    pub(super) fn extension(&self) -> &'static str {
        self.extension
    }

    pub(super) fn allows_arch(&self, arch: &str) -> bool {
        self.architectures.contains(&arch)
    }

    pub(super) fn draft_dir(&self) -> PathBuf {
        self.root.join(".web-drafts")
    }

    pub(super) fn draft_metadata(&self, filename: &str) -> AppResult<Option<UpdatePackage>> {
        read_json(&self.draft_dir().join(format!("{filename}.json")))
    }

    pub(super) fn active_manifest(&self) -> AppResult<UpdateManifest> {
        let registry = self.list()?;
        let manifest = match registry.active {
            Some(active) => {
                registry
                    .releases
                    .into_iter()
                    .find(|r| r.manifest.version == active)
                    .ok_or_else(|| AppError::internal("active update is missing from registry"))?
                    .manifest
            }
            None => return Err(AppError::not_found("暂无可用的更新文件")),
        };
        if manifest.packages.is_empty()
            || manifest.packages.iter().any(|p| !p.valid(self.extension))
        {
            return Err(AppError::internal("invalid packages in update manifest"));
        }
        Ok(manifest)
    }

    pub(super) fn list(&self) -> AppResult<ReleaseRegistry> {
        if let Some(registry) = read_json(&self.root.join(REGISTRY))? {
            return Ok(registry);
        }
        let Some(manifest): Option<UpdateManifest> = read_json(&self.root.join("current.json"))?
        else {
            return Ok(ReleaseRegistry::default());
        };
        // Legacy manifests have no publication timestamp or actor. Do not invent either.
        Ok(ReleaseRegistry {
            active: Some(manifest.version.clone()),
            releases: vec![Release {
                manifest,
                published_at: None,
                published_by: None,
            }],
            audit: Vec::new(),
        })
    }

    pub(super) fn publish(
        &self,
        manifest: UpdateManifest,
        expected: Option<String>,
        actor: String,
    ) -> AppResult<ReleaseRegistry> {
        self.change(
            expected,
            actor,
            ReleaseAction::Publish,
            |registry, at, actor| {
                let new_version = parse_semver(&manifest.version)
                    .ok_or_else(|| AppError::bad_request("更新版本必须符合 SemVer"))?;
                if !(1..=MAX_VERSION_CODE).contains(&manifest.version_code) {
                    return Err(AppError::bad_request("更新版本号超出范围"));
                }
                if let Some(latest) = registry.releases.last() {
                    let previous = parse_semver(&latest.manifest.version)
                        .ok_or_else(|| AppError::conflict("历史版本不符合 SemVer"))?;
                    if new_version.compare(&previous) != Ordering::Greater
                        || manifest.version_code <= latest.manifest.version_code
                    {
                        return Err(AppError::conflict("新版本必须高于历史最新版本和版本号"));
                    }
                }
                verify_package_identity(registry, &manifest)?;
                self.verify_packages(registry, &manifest)?;
                let version = manifest.version.clone();
                registry.releases.push(Release {
                    manifest,
                    published_at: Some(at),
                    published_by: Some(actor.to_owned()),
                });
                Ok(version)
            },
        )
    }

    pub(super) fn rollback(
        &self,
        version: String,
        expected: Option<String>,
        actor: String,
    ) -> AppResult<ReleaseRegistry> {
        self.change(
            expected,
            actor,
            ReleaseAction::Rollback,
            |registry, _, _| {
                if registry.active.as_ref() == Some(&version) {
                    return Err(AppError::conflict("不能回滚到当前版本"));
                }
                let release = registry
                    .releases
                    .iter()
                    .find(|r| r.manifest.version == version)
                    .ok_or_else(|| AppError::not_found("找不到要回滚的历史版本"))?;
                self.verify_packages(registry, &release.manifest)?;
                Ok(version)
            },
        )
    }

    fn change(
        &self,
        expected: Option<String>,
        actor: String,
        action: ReleaseAction,
        apply: impl FnOnce(&mut ReleaseRegistry, i64, &str) -> AppResult<String>,
    ) -> AppResult<ReleaseRegistry> {
        self.with_writer(|mut registry| {
            if expected != registry.active {
                return Err(AppError::conflict("当前更新版本已变化，请刷新后重试"));
            }
            let at = now_ms();
            let version = apply(&mut registry, at, &actor)?;
            registry.active = Some(version.clone());
            registry.audit.push(AuditEntry {
                action,
                version,
                at,
                actor,
            });
            replace_registry(&self.root, &registry)?;
            Ok(registry)
        })
    }

    pub(super) fn with_writer<T>(
        &self,
        action: impl FnOnce(ReleaseRegistry) -> AppResult<T>,
    ) -> AppResult<T> {
        let _guard = WRITER.lock().map_err(store_error)?;
        action(self.list()?)
    }

    fn verify_packages(
        &self,
        registry: &ReleaseRegistry,
        manifest: &UpdateManifest,
    ) -> AppResult<()> {
        if manifest.notes.len() > MAX_NOTES_BYTES
            || manifest.packages.is_empty()
            || manifest.packages.len() > self.architectures.len()
        {
            return Err(AppError::bad_request("更新说明过长或更新包数量无效"));
        }
        for (i, package) in manifest.packages.iter().enumerate() {
            if !package.valid(self.extension)
                || package.size > MAX_PACKAGE_BYTES
                || !self.architectures.contains(&package.arch.as_str())
                || manifest.packages[..i]
                    .iter()
                    .any(|p| p.arch == package.arch)
            {
                return Err(AppError::bad_request("更新包信息无效"));
            }
            if !registry.references_package(&package.filename)
                && self
                    .draft_metadata(&package.filename)?
                    .is_some_and(|draft| draft.arch != package.arch)
            {
                return Err(AppError::bad_request("更新包架构与暂存信息不匹配"));
            }
            verify_package(&self.package_path(&package.filename)?, package)?;
        }
        Ok(())
    }
}

impl UpdatePackage {
    fn valid(&self, extension: &str) -> bool {
        valid_filename(&self.filename, extension)
            && self.size != 0
            && self.sha256.len() == 64
            && self.sha256.bytes().all(|b| b.is_ascii_hexdigit())
    }
}

impl ReleaseRegistry {
    fn packages(&self) -> impl Iterator<Item = &UpdatePackage> + Clone {
        self.releases
            .iter()
            .flat_map(|release| &release.manifest.packages)
    }

    pub(super) fn references_package(&self, filename: &str) -> bool {
        self.packages()
            .any(|package| package.filename.eq_ignore_ascii_case(filename))
    }
}

fn verify_package_identity(registry: &ReleaseRegistry, manifest: &UpdateManifest) -> AppResult<()> {
    let published = registry.packages();
    for incoming in &manifest.packages {
        if published.clone().any(|previous| {
            previous.filename.eq_ignore_ascii_case(&incoming.filename)
                && (previous.size != incoming.size
                    || !previous.sha256.eq_ignore_ascii_case(&incoming.sha256))
        }) {
            return Err(AppError::conflict("已发布的安装包文件名不能用于不同内容"));
        }
    }
    Ok(())
}

fn valid_filename(name: &str, extension: &str) -> bool {
    name.len() <= MAX_FILENAME_BYTES
        && name.ends_with(extension)
        && name
            .as_bytes()
            .first()
            .is_some_and(u8::is_ascii_alphanumeric)
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_'))
        && !reserved_filename(name.split('.').next().unwrap_or_default())
}

fn reserved_filename(stem: &str) -> bool {
    let stem = stem.to_ascii_uppercase();
    matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || matches!(
            stem.as_bytes(),
            [b'C', b'O', b'M', b'0'..=b'9'] | [b'L', b'P', b'T', b'0'..=b'9']
        )
}

fn verify_package(path: &Path, package: &UpdatePackage) -> AppResult<()> {
    let bad_io = |error: io::Error| match error.kind() {
        io::ErrorKind::NotFound => {
            AppError::bad_request(format!("缺少暂存包：{}", package.filename))
        }
        _ => store_error(error),
    };
    let metadata = fs::symlink_metadata(path).map_err(bad_io)?;
    if !metadata.is_file() || metadata.len() != package.size {
        return Err(AppError::bad_request(format!(
            "更新包类型或大小不匹配：{}",
            package.filename
        )));
    }
    let mut data = File::open(path).map_err(bad_io)?.take(package.size + 1);
    let mut hasher = Sha256::new();
    let mut remaining = package.size;
    let mut buffer = [0; 64 * 1024];
    loop {
        let count = data.read(&mut buffer).map_err(bad_io)?;
        if count == 0 {
            break;
        }
        remaining = remaining
            .checked_sub(count as u64)
            .ok_or_else(|| AppError::bad_request("更新包大于声明大小"))?;
        hasher.update(&buffer[..count]);
    }
    if remaining != 0 || !hex::encode(hasher.finalize()).eq_ignore_ascii_case(&package.sha256) {
        return Err(AppError::bad_request(format!(
            "更新包大小或 SHA-256 不匹配：{}",
            package.filename
        )));
    }
    Ok(())
}

fn read_json<T: DeserializeOwned>(path: &Path) -> AppResult<Option<T>> {
    match fs::read(path) {
        Ok(bytes) => serde_json::from_slice(&bytes)
            .map(Some)
            .map_err(store_error),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(store_error(error)),
    }
}

fn replace_registry(root: &Path, registry: &ReleaseRegistry) -> AppResult<()> {
    let bytes = serde_json::to_vec(registry).map_err(store_error)?;
    let temporary = root.join(format!(".registry-{}.tmp", Uuid::new_v4()));
    let mut file = OpenOptions::new()
        .create_new(true)
        .write(true)
        .open(&temporary)
        .map_err(store_error)?;
    let result = file.write_all(&bytes).and_then(|()| file.sync_all());
    drop(file);
    if let Err(error) = result.and_then(|()| fs::rename(&temporary, root.join(REGISTRY))) {
        if let Err(cleanup) = fs::remove_file(&temporary) {
            tracing::warn!(%cleanup, "could not clean up temporary update registry");
        }
        return Err(store_error(error));
    }
    Ok(())
}

pub(super) fn store_error(error: impl std::fmt::Display) -> AppError {
    AppError::internal(format!("update release store: {error}"))
}

pub(super) async fn with_store<T: Send + 'static>(
    store: ReleaseStore,
    action: impl FnOnce(ReleaseStore) -> AppResult<T> + Send + 'static,
) -> AppResult<T> {
    tokio::task::spawn_blocking(move || action(store))
        .await
        .map_err(store_error)?
}

struct SemVer<'a> {
    core: [&'a str; 3],
    pre: Option<&'a str>,
}

fn parse_semver(version: &str) -> Option<SemVer<'_>> {
    if version.len() > MAX_VERSION_BYTES {
        return None;
    }
    let (version, build) = split_optional(version, '+');
    let (core, pre) = split_optional(version, '-');
    let core: [&str; 3] = core.split('.').collect::<Vec<_>>().try_into().ok()?;
    if !core.iter().all(|s| canonical_number(s))
        || pre.is_some_and(|s| {
            !s.split('.')
                .all(|id| valid_identifier(id) && (!numeric(id) || canonical_number(id)))
        })
        || build.is_some_and(|s| !s.split('.').all(valid_identifier))
    {
        return None;
    }
    Some(SemVer { core, pre })
}

impl SemVer<'_> {
    fn compare(&self, other: &Self) -> Ordering {
        let core = self
            .core
            .into_iter()
            .zip(other.core)
            .map(|(a, b)| compare_numbers(a, b))
            .find(|&cmp| cmp != Ordering::Equal);
        core.unwrap_or_else(|| match (self.pre, other.pre) {
            (None, None) => Ordering::Equal,
            (None, Some(_)) => Ordering::Greater,
            (Some(_), None) => Ordering::Less,
            (Some(a), Some(b)) => compare_prereleases(a, b),
        })
    }
}

fn split_optional(s: &str, separator: char) -> (&str, Option<&str>) {
    s.split_once(separator)
        .map_or((s, None), |(a, b)| (a, Some(b)))
}

fn numeric(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit())
}

fn canonical_number(s: &str) -> bool {
    numeric(s) && (s.len() == 1 || !s.starts_with('0'))
}

fn valid_identifier(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
}

fn compare_numbers(a: &str, b: &str) -> Ordering {
    a.len().cmp(&b.len()).then_with(|| a.cmp(b))
}

fn compare_prereleases(a: &str, b: &str) -> Ordering {
    a.split('.')
        .zip(b.split('.'))
        .map(|(a, b)| compare_identifiers(a, b))
        .find(|&cmp| cmp != Ordering::Equal)
        .unwrap_or_else(|| a.split('.').count().cmp(&b.split('.').count()))
}

fn compare_identifiers(a: &str, b: &str) -> Ordering {
    match (numeric(a), numeric(b)) {
        (true, true) => compare_numbers(a, b),
        (true, false) => Ordering::Less,
        (false, true) => Ordering::Greater,
        (false, false) => a.cmp(b),
    }
}
