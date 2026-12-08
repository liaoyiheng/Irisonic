use chrono::Utc;
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub fn now_ms() -> i64 {
    Utc::now().timestamp_millis()
}

pub fn avatar_url_from_file(avatar_file: Option<&str>) -> Option<String> {
    avatar_file
        .filter(|s| !s.is_empty())
        .map(|file| format!("/api/v1/avatars/{file}"))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserPublic {
    pub id: String,
    pub username: String,
    pub nickname: String,
    pub avatar_url: Option<String>,
    pub role: String,
    pub enabled: bool,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserBrief {
    pub id: String,
    pub username: String,
    pub nickname: String,
    pub avatar_url: Option<String>,
    pub role: String,
    pub enabled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GroupBrief {
    pub id: String,
    pub name: String,
    pub description: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AdminUserItem {
    pub id: String,
    pub username: String,
    pub nickname: String,
    pub avatar_url: Option<String>,
    pub role: String,
    pub enabled: bool,
    pub created_at: i64,
    pub updated_at: i64,
    pub groups: Vec<GroupBrief>,
    pub session_count: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AdminGroupItem {
    pub id: String,
    pub name: String,
    pub description: String,
    pub created_at: i64,
    pub updated_at: i64,
    pub member_ids: Vec<String>,
    pub members: Vec<UserBrief>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MemberGroupItem {
    pub id: String,
    pub name: String,
    pub description: String,
    pub members: Vec<UserBrief>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AdminSourceItem {
    pub id: String,
    pub name: String,
    pub version: String,
    pub description: String,
    pub author: String,
    pub source_url: Option<String>,
    pub script_hash: String,
    pub script_size: usize,
    pub enabled: bool,
    pub scope: String,
    pub group_ids: Vec<String>,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MemberSourceItem {
    pub id: String,
    pub name: String,
    pub version: String,
    pub description: String,
    pub author: String,
    pub script_hash: String,
    pub scope: String,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MemberSourceScript {
    pub id: String,
    pub name: String,
    pub version: String,
    pub description: String,
    pub author: String,
    pub script_hash: String,
    pub script_content: String,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AdminSessionItem {
    pub id: String,
    pub user_id: String,
    pub username: String,
    pub nickname: String,
    pub avatar_url: Option<String>,
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub last_ip: Option<String>,
    pub last_active_at: i64,
    pub created_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserSessionItem {
    pub id: String,
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub last_ip: Option<String>,
    pub last_active_at: i64,
    pub created_at: i64,
    pub is_current: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OverviewResponse {
    pub users_total: i64,
    pub users_enabled: i64,
    pub groups_total: i64,
    pub online_connections: usize,
    pub active_sessions: i64,
    pub sources_total: i64,
    pub sources_enabled: i64,
    pub shares_total: i64,
    pub db_size_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncItemDto {
    pub entity_type: String,
    pub entity_id: String,
    pub cursor: i64,
    pub payload: Option<Value>,
    pub version: i64,
    pub deleted: bool,
    pub deleted_at: Option<i64>,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlaybackStateDto {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub track: Value,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub is_playing: bool,
    pub queue_preview: Option<Value>,
    pub updated_at: i64,
}
