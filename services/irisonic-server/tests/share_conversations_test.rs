use axum::{
    Router,
    body::Body,
    http::{Method, Request, StatusCode, header},
};
use http_body_util::BodyExt;
use irisonic_server::{
    AppState, auth::mint_access_token, build_app, models::now_ms, ws::WsOutbound,
};
use rusqlite::params;
use serde_json::{Value, json};
use tokio::sync::mpsc;
use tower::ServiceExt;

const ROOT: &str = "/api/v1/shares/conversations";

struct Fixture {
    state: AppState,
    app: Router,
}

impl Fixture {
    fn new() -> Self {
        let state = AppState::in_memory("admin", "AdminTestPassword123!").unwrap();
        state.with_db(|conn| {
            conn.execute_batch(
                "INSERT INTO users (id, username, password_hash, nickname, created_at, updated_at)
                 VALUES ('alice','alice','','Alice',0,0), ('bob','bob','','Bob',0,0),
                        ('charlie','charlie','','Charlie',0,0), ('late','late','','Late',0,0),
                        ('former','former','','Former',0,0);
                 INSERT INTO groups (id,name,created_at,updated_at)
                 VALUES ('red','Red',0,0), ('blue','Blue',0,0);
                 INSERT INTO group_members (group_id,user_id,joined_at)
                 VALUES ('red','alice',0), ('blue','alice',0), ('red','bob',0),
                        ('blue','charlie',0), ('red','late',2000);
                 INSERT INTO shares (id,sender_id,share_type,title,message,payload_json,created_at)
                 VALUES ('mixed','alice','track','Mix','Note','{}',1000),
                        ('red-only','bob','track','Red only','','{}',1001),
                        ('direct-old','former','track','Direct old','','{}',999);
                 INSERT INTO share_deliveries (id,share_id,target_type,group_id,recipient_id,created_at)
                 VALUES ('dr','mixed','group','red','bob',1000),
                        ('db','mixed','group','blue','charlie',1000),
                        ('du','mixed','user',NULL,'former',1000),
                        ('ro','red-only','group','red','alice',1001),
                        ('uo','direct-old','user',NULL,'alice',999);"
            )?;
            for user in ["alice", "bob", "charlie", "late", "former"] {
                conn.execute(
                    "INSERT INTO user_sessions (id,user_id,device_id,device_name,platform,refresh_hash,last_active_at,created_at)
                     VALUES (?1,?1,?1,?1,'test',?1,?2,?2)",
                    params![user, now_ms()],
                )?;
            }
            Ok(())
        }).unwrap();
        let app = build_app(state.clone());
        Self { state, app }
    }

    async fn request(
        &self,
        user: &str,
        method: Method,
        uri: &str,
        body: Value,
    ) -> (StatusCode, Value) {
        let token = mint_access_token(self.state.config(), user, user, 1, "member").unwrap();
        let request = Request::builder()
            .method(method)
            .uri(uri)
            .header(header::AUTHORIZATION, format!("Bearer {token}"))
            .header(header::CONTENT_TYPE, "application/json")
            .body(Body::from(body.to_string()))
            .unwrap();
        let response = self.app.clone().oneshot(request).await.unwrap();
        let status = response.status();
        let bytes = response.into_body().collect().await.unwrap().to_bytes();
        (status, serde_json::from_slice(&bytes).unwrap())
    }

    async fn get(&self, user: &str, suffix: &str, expected: StatusCode) -> Value {
        let (status, body) = self
            .request(user, Method::GET, &format!("{ROOT}{suffix}"), Value::Null)
            .await;
        assert_eq!(status, expected, "{suffix}: {body}");
        body
    }
}

fn conversation<'a>(list: &'a Value, kind: &str, id: &str) -> &'a Value {
    list["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|entry| entry["kind"] == kind && entry["id"] == id)
        .unwrap()
}

#[tokio::test]
async fn scopes_latest_unread_and_deliveries_to_actual_targets() {
    let f = Fixture::new();
    let list = f.get("alice", "", StatusCode::OK).await;
    assert_eq!(list["unread_count"], 2);
    assert_eq!(
        conversation(&list, "group", "red")["latest"]["share_id"],
        "red-only"
    );
    assert_eq!(conversation(&list, "group", "red")["unread_count"], 1);
    assert_eq!(
        conversation(&list, "group", "blue")["latest"]["direction"],
        "outgoing"
    );
    assert!(conversation(&list, "user", "bob")["latest"].is_null());
    assert_eq!(conversation(&list, "user", "former")["unread_count"], 1);

    let red = f.get("alice", "/group/red/timeline", StatusCode::OK).await;
    assert_eq!(red["items"].as_array().unwrap().len(), 2);
    assert_eq!(red["items"][0]["delivery_id"], "ro");
    assert_eq!(red["items"][1]["deliveries"].as_array().unwrap().len(), 1);
    assert_eq!(red["items"][1]["deliveries"][0]["delivery_id"], "dr");
    assert_eq!(red["items"][1]["revoke_deadline"], 181000);
    assert_eq!(red["unread_count"], 1);
    assert!(red["server_time"].as_i64().unwrap() > 1_000_000_000_000);

    let blue = f.get("alice", "/group/blue/timeline", StatusCode::OK).await;
    assert_eq!(blue["items"].as_array().unwrap().len(), 1);
    assert_eq!(blue["items"][0]["deliveries"].as_array().unwrap().len(), 1);
    assert_eq!(blue["items"][0]["deliveries"][0]["delivery_id"], "db");

    let direct = f
        .get("alice", "/user/former/timeline", StatusCode::OK)
        .await;
    assert_eq!(direct["items"].as_array().unwrap().len(), 2);
    assert_eq!(
        direct["items"][0]["deliveries"].as_array().unwrap().len(),
        1
    );
    assert_eq!(direct["items"][0]["deliveries"][0]["delivery_id"], "du");
    assert_eq!(direct["items"][1]["delivery_id"], "uo");
    assert!(
        f.get("bob", "/user/alice/timeline", StatusCode::OK).await["items"]
            .as_array()
            .unwrap()
            .is_empty()
    );

    let late = f.get("late", "", StatusCode::OK).await;
    assert!(conversation(&late, "group", "red")["latest"].is_null());
    assert!(
        f.get("late", "/group/red/timeline", StatusCode::OK).await["items"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    f.get(
        "late",
        "/group/red/timeline?around=mixed",
        StatusCode::NOT_FOUND,
    )
    .await;
    f.get("bob", "/group/blue/timeline", StatusCode::NOT_FOUND)
        .await;
    f.get(
        "alice",
        "/group/blue/timeline?around=red-only",
        StatusCode::NOT_FOUND,
    )
    .await;
}

#[tokio::test]
async fn pages_descending_with_scoped_cursors_and_visible_anchors() {
    let f = Fixture::new();
    f.state.with_db(|conn| {
        conn.execute_batch(
            "WITH RECURSIVE ids(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM ids WHERE n < 55)
             INSERT INTO shares (id,sender_id,share_type,title,payload_json,created_at)
             SELECT printf('page-%02d',n),'alice','track','Page','{}',1002 FROM ids;
             INSERT INTO share_deliveries (id,share_id,target_type,group_id,recipient_id,created_at)
             SELECT 'red-' || id,id,'group','red','bob',created_at FROM shares WHERE id LIKE 'page-%';"
        )?;
        Ok(())
    }).unwrap();
    let red = "/group/red/timeline";
    let first = f.get("alice", red, StatusCode::OK).await;
    assert_eq!(first["items"].as_array().unwrap().len(), 20);
    assert_eq!(first["items"][0]["share_id"], "page-55");
    assert_eq!(first["items"][19]["share_id"], "page-36");
    assert_eq!(first["has_newer"], false);
    let cursor = first["next_cursor"].as_str().unwrap();
    let second = f
        .get("alice", &format!("{red}?before={cursor}"), StatusCode::OK)
        .await;
    assert_eq!(second["items"][0]["share_id"], "page-35");
    assert_eq!(second["has_newer"], true);
    f.get(
        "alice",
        &format!("/group/blue/timeline?before={cursor}"),
        StatusCode::BAD_REQUEST,
    )
    .await;
    f.get(
        "bob",
        &format!("{red}?before={cursor}"),
        StatusCode::BAD_REQUEST,
    )
    .await;
    let centered = f
        .get("alice", &format!("{red}?around=page-25"), StatusCode::OK)
        .await;
    assert_eq!(centered["items"].as_array().unwrap().len(), 20);
    assert_eq!(centered["items"][9]["share_id"], "page-25");
    assert_eq!(centered["items"][19]["share_id"], "page-15");
    assert_eq!(centered["has_newer"], true);
    f.get(
        "alice",
        &format!("{red}?around=direct-old"),
        StatusCode::NOT_FOUND,
    )
    .await;
}

fn assert_events(queue: &mut mpsc::UnboundedReceiver<WsOutbound>, names: &[&str]) {
    for name in names {
        let WsOutbound::Text(text) = queue.try_recv().unwrap() else {
            panic!("unexpected close")
        };
        let event: Value = serde_json::from_str(&text).unwrap();
        assert_eq!(event["event"], *name);
        if *name == "share_conversations_changed" {
            assert!(event["data"].is_null());
        }
    }
    assert!(queue.try_recv().is_err());
}

#[tokio::test]
async fn mutations_invalidate_both_sides_and_preserve_compatibility_events() {
    let f = Fixture::new();
    let (_, mut alice) = f
        .state
        .ws()
        .register("alice".into(), "alice-other-device".into());
    let (_, mut bob) = f
        .state
        .ws()
        .register("bob".into(), "bob-other-device".into());
    let (_, mut charlie) = f
        .state
        .ws()
        .register("charlie".into(), "charlie-other-device".into());
    let changed = "share_conversations_changed";
    let (status, result) = f.request("alice", Method::POST, "/api/v1/shares", json!({
        "share_type": "track", "title": "New", "payload": {}, "target_group_ids": ["red"], "target_user_ids": ["bob"],
    })).await;
    assert_eq!(status, StatusCode::CREATED, "{result}");
    assert_events(&mut alice, &[changed]);
    assert_events(&mut bob, &["share_received", changed]);
    let share_id = result["share"]["id"].as_str().unwrap();
    assert!(
        f.get("bob", "/user/alice/timeline", StatusCode::OK).await["items"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    let page = f.get("bob", "/group/red/timeline", StatusCode::OK).await;
    assert_eq!(page["items"][0]["share_id"], share_id);
    let delivery = page["items"][0]["delivery_id"].as_str().unwrap();
    let url = format!("/api/v1/shares/deliveries/{delivery}");
    for (method, suffix, payload, sender_events) in [
        (Method::POST, "/read", Value::Null, vec![changed]),
        (
            Method::POST,
            "/react",
            json!({"reacted": true}),
            vec!["share_reacted", changed],
        ),
        (Method::DELETE, "", Value::Null, vec![changed]),
    ] {
        let (status, body) = f
            .request("bob", method, &format!("{url}{suffix}"), payload)
            .await;
        assert_eq!(status, StatusCode::OK, "{suffix}: {body}");
        assert_events(&mut alice, &sender_events);
        assert_events(&mut bob, &[changed]);
    }
    f.get(
        "bob",
        &format!("/group/red/timeline?around={share_id}"),
        StatusCode::NOT_FOUND,
    )
    .await;
    let (status, body) = f
        .request(
            "alice",
            Method::DELETE,
            &format!("/api/v1/shares/{share_id}"),
            Value::Null,
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_events(&mut alice, &[changed]);
    assert_events(&mut bob, &["share_revoked", changed]);
    assert_events(&mut charlie, &[]);
}
