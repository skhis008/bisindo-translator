use std::collections::VecDeque;
use std::sync::Mutex;

#[derive(Debug, Clone)]
pub struct LandmarkPoint {
    pub x: f32,
    pub y: f32,
    pub z: f32,
}

#[derive(Debug, Clone)]
pub struct GestureResult {
    pub stable_gloss: Option<String>,
    pub confidence: f32,
    pub is_new_token: bool,
    pub sentence_buffer: Vec<String>,
}

pub struct BisindoSession {
    window: VecDeque<String>,
    window_size: usize,
    last_committed: Option<String>,
    buffer: Vec<String>,
}

impl BisindoSession {
    pub fn new(window_size: usize) -> Self {
        Self {
            window: VecDeque::with_capacity(window_size),
            window_size: window_size.max(3),
            last_committed: None,
            buffer: Vec::new(),
        }
    }

    pub fn push_prediction(&mut self, raw_gloss: String, confidence: f32) -> GestureResult {
        if confidence < 0.72 || raw_gloss.trim().is_empty() {
            return GestureResult {
                stable_gloss: None,
                confidence,
                is_new_token: false,
                sentence_buffer: self.buffer.clone(),
            };
        }

        let normalized = raw_gloss.trim().to_uppercase();
        if self.window.len() >= self.window_size {
            self.window.pop_front();
        }
        self.window.push_back(normalized.clone());

        let count = self.window.iter().filter(|&t| t == &normalized).count();
        let threshold = (self.window_size * 2) / 3;

        if count >= threshold {
            let is_new = self.last_committed.as_deref() != Some(normalized.as_str());
            if is_new {
                self.last_committed = Some(normalized.clone());
                self.buffer.push(normalized.clone());
            }
            return GestureResult {
                stable_gloss: Some(normalized),
                confidence,
                is_new_token: is_new,
                sentence_buffer: self.buffer.clone(),
            };
        }

        GestureResult {
            stable_gloss: None,
            confidence,
            is_new_token: false,
            sentence_buffer: self.buffer.clone(),
        }
    }

    pub fn clear_buffer(&mut self) -> Vec<String> {
        self.window.clear();
        self.last_committed = None;
        self.buffer.clear();
        Vec::new()
    }
}

static SESSION: Mutex<Option<BisindoSession>> = Mutex::new(None);

#[flutter_rust_bridge::frb(sync)]
pub fn init_bisindo_session(window_size: u32) {
    let mut guard = SESSION.lock().unwrap();
    *guard = Some(BisindoSession::new(window_size as usize));
}

#[flutter_rust_bridge::frb(sync)]
pub fn process_gesture_frame(raw_gloss: String, confidence: f32) -> GestureResult {
    let mut guard = SESSION.lock().unwrap();
    let session = guard.get_or_insert_with(|| BisindoSession::new(6));
    session.push_prediction(raw_gloss, confidence)
}

#[flutter_rust_bridge::frb(sync)]
pub fn reset_gesture_buffer() -> Vec<String> {
    let mut guard = SESSION.lock().unwrap();
    if let Some(session) = guard.as_mut() {
        return session.clear_buffer();
    }
    Vec::new()
}

#[flutter_rust_bridge::frb(sync)]
pub fn compute_landmark_distance(a: LandmarkPoint, b: LandmarkPoint) -> f32 {
    let dx = a.x - b.x;
    let dy = a.y - b.y;
    let dz = a.z - b.z;
    (dx * dx + dy * dy + dz * dz).sqrt()
}
