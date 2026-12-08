use std::collections::{HashMap, VecDeque};
use std::sync::Mutex;
use std::time::{Duration, Instant};

const WINDOW: Duration = Duration::from_secs(300);
const MAX_ATTEMPTS_PER_IP: usize = 20;
const MAX_ATTEMPTS_PER_USER: usize = 10;
const MAX_BUCKETS: usize = 2048;

pub struct LoginRateLimiter {
    ip_failures: Mutex<HashMap<String, VecDeque<Instant>>>,
    user_failures: Mutex<HashMap<String, VecDeque<Instant>>>,
}

impl Default for LoginRateLimiter {
    fn default() -> Self {
        Self::new()
    }
}

impl LoginRateLimiter {
    pub fn new() -> Self {
        Self {
            ip_failures: Mutex::new(HashMap::new()),
            user_failures: Mutex::new(HashMap::new()),
        }
    }

    pub fn check_allowed(&self, ip: &str, username: &str) -> Result<(), u64> {
        let now = Instant::now();
        let ip_wait = Self::check_map(&self.ip_failures, ip, MAX_ATTEMPTS_PER_IP, now);
        let user_wait = Self::check_map(
            &self.user_failures,
            &username.to_ascii_lowercase(),
            MAX_ATTEMPTS_PER_USER,
            now,
        );
        match (ip_wait, user_wait) {
            (Some(a), Some(b)) => Err(a.max(b)),
            (Some(a), None) | (None, Some(a)) => Err(a),
            (None, None) => Ok(()),
        }
    }

    pub fn record_failure(&self, ip: &str, username: &str) {
        let now = Instant::now();
        Self::push_attempt(&self.ip_failures, ip, now);
        Self::push_attempt(&self.user_failures, &username.to_ascii_lowercase(), now);
    }

    pub fn record_success(&self, username: &str) {
        if let Ok(mut guard) = self.user_failures.lock() {
            guard.remove(&username.to_ascii_lowercase());
        }
    }

    fn check_map(
        map: &Mutex<HashMap<String, VecDeque<Instant>>>,
        key: &str,
        limit: usize,
        now: Instant,
    ) -> Option<u64> {
        let mut guard = map.lock().ok()?;
        let queue = guard.get_mut(key)?;
        prune_queue(queue, now);
        if queue.len() >= limit {
            let oldest = *queue.front()?;
            let elapsed = now.saturating_duration_since(oldest);
            let remaining = WINDOW.saturating_sub(elapsed).as_secs().max(1);
            return Some(remaining);
        }
        if queue.is_empty() {
            guard.remove(key);
        }
        None
    }

    fn push_attempt(map: &Mutex<HashMap<String, VecDeque<Instant>>>, key: &str, now: Instant) {
        let Ok(mut guard) = map.lock() else {
            return;
        };
        if guard.len() >= MAX_BUCKETS {
            guard.retain(|_, q| {
                prune_queue(q, now);
                !q.is_empty()
            });
        }
        let queue = guard.entry(key.to_string()).or_default();
        prune_queue(queue, now);
        queue.push_back(now);
    }
}

fn prune_queue(queue: &mut VecDeque<Instant>, now: Instant) {
    while let Some(&front) = queue.front() {
        if now.saturating_duration_since(front) >= WINDOW {
            queue.pop_front();
        } else {
            break;
        }
    }
}
