use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use rusqlite::Connection;
use uuid::Uuid;

use crate::{
    config::Config,
    db,
    error::{AppError, AppResult},
    rate_limit::LoginRateLimiter,
    ws::WsHub,
};

struct AppStateInner {
    db: Mutex<Connection>,
    db_path: Option<PathBuf>,
    avatars_dir: PathBuf,
    config: Config,
    ws: WsHub,
    http_client: reqwest::Client,
    login_limiter: LoginRateLimiter,
}

#[derive(Clone)]
pub struct AppState {
    inner: Arc<AppStateInner>,
}

impl AppState {
    pub fn from_config(config: Config) -> AppResult<Self> {
        std::fs::create_dir_all(&config.data_dir)
            .map_err(|e| AppError::internal(format!("failed to create data dir: {e}")))?;
        let avatars_dir = config.data_dir.join("avatars");
        std::fs::create_dir_all(&avatars_dir)
            .map_err(|e| AppError::internal(format!("failed to create avatars dir: {e}")))?;

        let db_path = config.data_dir.join("irisonic.db");
        let conn = db::open_file(&db_path)?;
        db::bootstrap_admin(&conn, &config.admin_username, &config.admin_password)?;

        Ok(Self {
            inner: Arc::new(AppStateInner {
                db: Mutex::new(conn),
                db_path: Some(db_path),
                avatars_dir,
                config,
                ws: WsHub::new(),
                http_client: build_http_client()?,
                login_limiter: LoginRateLimiter::new(),
            }),
        })
    }

    pub fn in_memory(admin_username: &str, admin_password: &str) -> AppResult<Self> {
        let data_dir = std::env::temp_dir().join(format!("irisonic-test-{}", Uuid::new_v4()));
        let avatars_dir = data_dir.join("avatars");
        std::fs::create_dir_all(&avatars_dir)
            .map_err(|e| AppError::internal(format!("failed to create test avatars dir: {e}")))?;

        let config = Config::for_test(data_dir, admin_username, admin_password);
        let conn = db::open_in_memory()?;
        db::bootstrap_admin(&conn, &config.admin_username, &config.admin_password)?;

        Ok(Self {
            inner: Arc::new(AppStateInner {
                db: Mutex::new(conn),
                db_path: None,
                avatars_dir,
                config,
                ws: WsHub::new(),
                http_client: build_http_client()?,
                login_limiter: LoginRateLimiter::new(),
            }),
        })
    }

    pub fn in_memory_with_config(config: Config) -> AppResult<Self> {
        let avatars_dir = config.data_dir.join("avatars");
        std::fs::create_dir_all(&avatars_dir)
            .map_err(|e| AppError::internal(format!("failed to create test avatars dir: {e}")))?;
        let conn = db::open_in_memory()?;
        db::bootstrap_admin(&conn, &config.admin_username, &config.admin_password)?;
        Ok(Self {
            inner: Arc::new(AppStateInner {
                db: Mutex::new(conn),
                db_path: None,
                avatars_dir,
                config,
                ws: WsHub::new(),
                http_client: build_http_client()?,
                login_limiter: LoginRateLimiter::new(),
            }),
        })
    }

    pub fn with_db<F, T>(&self, f: F) -> AppResult<T>
    where
        F: FnOnce(&mut Connection) -> AppResult<T>,
    {
        let mut guard = self
            .inner
            .db
            .lock()
            .map_err(|_| AppError::internal("database mutex poisoned"))?;
        f(&mut guard)
    }

    pub fn config(&self) -> &Config {
        &self.inner.config
    }

    pub fn ws(&self) -> &WsHub {
        &self.inner.ws
    }

    pub fn db_path(&self) -> Option<&Path> {
        self.inner.db_path.as_deref()
    }

    pub fn avatars_dir(&self) -> &Path {
        &self.inner.avatars_dir
    }

    pub fn http_client(&self) -> &reqwest::Client {
        &self.inner.http_client
    }

    pub fn login_limiter(&self) -> &LoginRateLimiter {
        &self.inner.login_limiter
    }
}

fn build_http_client() -> AppResult<reqwest::Client> {
    reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .user_agent("IrisonicServer/1.0")
        .build()
        .map_err(|e| AppError::internal(format!("failed to create http client: {e}")))
}
