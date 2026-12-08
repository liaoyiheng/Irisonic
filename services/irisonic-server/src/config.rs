use std::path::PathBuf;

use rand_core::{OsRng, RngCore};

#[derive(Clone)]
pub struct Config {
    pub bind_addr: String,
    pub data_dir: PathBuf,
    pub jwt_secret: String,
    pub admin_username: String,
    pub admin_password: String,
    pub access_token_ttl_secs: i64,
    pub allow_private_source_urls: bool,
    pub allowed_origins: Vec<String>,
}

impl Config {
    pub fn from_env() -> Self {
        let bind_addr =
            std::env::var("IRISONIC_BIND").unwrap_or_else(|_| "0.0.0.0:8080".to_string());
        let data_dir = PathBuf::from(
            std::env::var("IRISONIC_DATA_DIR").unwrap_or_else(|_| "./data".to_string()),
        );
        let admin_username =
            std::env::var("IRISONIC_ADMIN_USERNAME").unwrap_or_else(|_| "admin".to_string());
        let admin_password = std::env::var("IRISONIC_ADMIN_PASSWORD")
            .ok()
            .filter(|password| password.len() >= 6)
            .expect("IRISONIC_ADMIN_PASSWORD must be set to at least 6 characters");
        let access_token_ttl_secs = std::env::var("IRISONIC_ACCESS_TTL_SECS")
            .ok()
            .and_then(|v| v.parse::<i64>().ok())
            .filter(|&v| v >= 60)
            .unwrap_or(3600);

        let jwt_secret = std::env::var("IRISONIC_JWT_SECRET")
            .ok()
            .filter(|secret| secret.trim().len() >= 32)
            .expect("IRISONIC_JWT_SECRET must contain at least 32 bytes");
        let allow_private_source_urls = std::env::var("IRISONIC_ALLOW_PRIVATE_SOURCE_URLS")
            .ok()
            .is_some_and(|v| v == "1" || v.eq_ignore_ascii_case("true"));
        let allowed_origins = std::env::var("IRISONIC_ALLOWED_ORIGINS")
            .ok()
            .map(|raw| {
                raw.split(',')
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string)
                    .collect()
            })
            .unwrap_or_default();

        Self {
            bind_addr,
            data_dir,
            jwt_secret,
            admin_username,
            admin_password,
            access_token_ttl_secs,
            allow_private_source_urls,
            allowed_origins,
        }
    }

    pub fn for_test(data_dir: PathBuf, admin_username: &str, admin_password: &str) -> Self {
        Self {
            bind_addr: "127.0.0.1:0".to_string(),
            data_dir,
            jwt_secret: random_hex(32),
            admin_username: admin_username.to_string(),
            admin_password: admin_password.to_string(),
            access_token_ttl_secs: 3600,
            allow_private_source_urls: true,
            allowed_origins: Vec::new(),
        }
    }
}

pub fn random_hex(num_bytes: usize) -> String {
    let mut bytes = vec![0u8; num_bytes];
    OsRng.fill_bytes(&mut bytes);
    hex::encode(bytes)
}
