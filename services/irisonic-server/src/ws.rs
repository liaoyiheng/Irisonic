use std::collections::{HashMap, HashSet};
use std::sync::RwLock;

use axum::{
    extract::{
        Query, State,
        ws::{Message, WebSocket, WebSocketUpgrade},
    },
    http::{HeaderMap, header::AUTHORIZATION},
    response::IntoResponse,
};
use futures_util::{SinkExt, StreamExt};
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::sync::mpsc;
use uuid::Uuid;

use crate::{auth::{ClientIp, verify_access_token_with_ip}, error::AppResult, state::AppState};

#[derive(Debug, Clone)]
pub enum WsOutbound {
    Text(String),
    Close,
}

struct WsClient {
    user_id: String,
    session_id: String,
    tx: mpsc::UnboundedSender<WsOutbound>,
}

#[derive(Default)]
pub struct WsHub {
    clients: RwLock<HashMap<Uuid, WsClient>>,
}

impl WsHub {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn connection_count(&self) -> usize {
        self.clients.read().map(|m| m.len()).unwrap_or(0)
    }

    pub fn register(
        &self,
        user_id: String,
        session_id: String,
    ) -> (Uuid, mpsc::UnboundedReceiver<WsOutbound>) {
        let id = Uuid::new_v4();
        let (tx, rx) = mpsc::unbounded_channel();
        if let Ok(mut guard) = self.clients.write() {
            guard.insert(
                id,
                WsClient {
                    user_id,
                    session_id,
                    tx,
                },
            );
        }
        (id, rx)
    }

    pub fn unregister(&self, conn_id: Uuid) {
        if let Ok(mut guard) = self.clients.write() {
            guard.remove(&conn_id);
        }
    }

    pub fn send_to_user(
        &self,
        user_id: &str,
        event: &str,
        data: Value,
        exclude_session: Option<&str>,
    ) {
        let payload = encode_event(event, data);
        if let Ok(guard) = self.clients.read() {
            for client in guard.values() {
                if client.user_id != user_id {
                    continue;
                }
                if exclude_session.is_some_and(|sid| client.session_id == sid) {
                    continue;
                }
                let _ = client.tx.send(WsOutbound::Text(payload.clone()));
            }
        }
    }

    pub fn send_to_users(&self, user_ids: &[String], event: &str, data: Value) {
        if user_ids.is_empty() {
            return;
        }
        let targets: HashSet<&str> = user_ids.iter().map(String::as_str).collect();
        let payload = encode_event(event, data);
        if let Ok(guard) = self.clients.read() {
            for client in guard.values() {
                if targets.contains(client.user_id.as_str()) {
                    let _ = client.tx.send(WsOutbound::Text(payload.clone()));
                }
            }
        }
    }

    pub fn broadcast_all(&self, event: &str, data: Value) {
        let payload = encode_event(event, data);
        if let Ok(guard) = self.clients.read() {
            for client in guard.values() {
                let _ = client.tx.send(WsOutbound::Text(payload.clone()));
            }
        }
    }

    pub fn kick_session(&self, session_id: &str, reason: &str) {
        let payload = encode_event("session_revoked", json!({ "reason": reason }));
        if let Ok(mut guard) = self.clients.write() {
            guard.retain(|_, client| {
                if client.session_id == session_id {
                    let _ = client.tx.send(WsOutbound::Text(payload.clone()));
                    let _ = client.tx.send(WsOutbound::Close);
                    return false;
                }
                true
            });
        }
    }

    pub fn kick_user(&self, user_id: &str, exclude_session: Option<&str>, reason: &str) {
        let payload = encode_event("session_revoked", json!({ "reason": reason }));
        if let Ok(mut guard) = self.clients.write() {
            guard.retain(|_, client| {
                if client.user_id == user_id
                    && !exclude_session.is_some_and(|sid| client.session_id == sid)
                {
                    let _ = client.tx.send(WsOutbound::Text(payload.clone()));
                    let _ = client.tx.send(WsOutbound::Close);
                    return false;
                }
                true
            });
        }
    }
}

fn encode_event(event: &str, data: Value) -> String {
    json!({
        "event": event,
        "data": data,
    })
    .to_string()
}

#[derive(Debug, Deserialize)]
pub struct WsQuery {
    #[serde(default)]
    pub token: Option<String>,
}

pub async fn ws_handler(
    State(state): State<AppState>,
    headers: HeaderMap,
    ClientIp(client_ip): ClientIp,
    Query(query): Query<WsQuery>,
    ws: WebSocketUpgrade,
) -> AppResult<impl IntoResponse> {
    let header_token = headers
        .get(AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|h| h.strip_prefix("Bearer ").or_else(|| h.strip_prefix("bearer ")))
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let token = header_token
        .or_else(|| query.token.as_deref().map(str::trim).filter(|s| !s.is_empty()))
        .unwrap_or("");
    let auth = verify_access_token_with_ip(&state, token, client_ip.as_deref())?;
    Ok(ws.on_upgrade(move |socket| handle_socket(state, socket, auth.user_id, auth.session_id)))
}

async fn handle_socket(state: AppState, socket: WebSocket, user_id: String, session_id: String) {
    let (conn_id, mut rx) = state.ws().register(user_id, session_id);
    let (mut sender, mut receiver) = socket.split();

    let send_task = tokio::spawn(async move {
        while let Some(msg) = rx.recv().await {
            match msg {
                WsOutbound::Text(text) => {
                    if sender.send(Message::Text(text.into())).await.is_err() {
                        break;
                    }
                }
                WsOutbound::Close => {
                    let _ = sender.send(Message::Close(None)).await;
                    break;
                }
            }
        }
    });

    while let Some(Ok(msg)) = receiver.next().await {
        match msg {
            Message::Text(text) => {
                if let Ok(val) = serde_json::from_str::<Value>(&text)
                    && val.get("type").and_then(Value::as_str) == Some("ping")
                {
                    let pong = json!({ "type": "pong" }).to_string();
                    if let Ok(guard) = state.ws().clients.read()
                        && let Some(client) = guard.get(&conn_id)
                    {
                        let _ = client.tx.send(WsOutbound::Text(pong));
                    }
                }
            }
            Message::Close(_) => break,
            _ => {}
        }
    }

    state.ws().unregister(conn_id);
    send_task.abort();
}
