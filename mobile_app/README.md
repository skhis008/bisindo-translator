# BISINDO Translator (Mobile App)

Aplikasi Flutter untuk penerjemahan **BISINDO dua arah** (Isyarat ↔ Teks/Suara) dengan kamera real-time, stabilisasi gestur Rust, dan avatar isyarat.  
Flutter app for **two-way BISINDO translation** (Sign ↔ Text/Speech) with real-time camera, Rust gesture stabilization, and a sign avatar.

---

## 🇮🇩 Bahasa Indonesia

### Fitur Utama
- **UI modern & aksesibel**: Material 3, responsif (HP/tablet), mode gelap/terang, **kontras tinggi**, ukuran teks bisa diatur, tombol besar, umpan balik suara (TTS), salin teks.
- **Kamera live + deteksi tangan real-time (gratis, on-device)**: memakai model **MediaPipe Hand Landmarker** (bundled, gratis) lewat plugin `hand_landmarker` di Android. Landmark tangan diklasifikasi ke gloss lalu distabilkan oleh engine Rust (`flutter_rust_bridge`) sebelum dikirim ke backend.
- **Mode demo/fallback**: jika model ML tidak tersedia (non-Android / gagal load), aplikasi otomatis pakai mode demo agar alur tetap bisa diuji end-to-end.
- **Avatar / Gesture Player**: memvisualisasikan urutan gloss BISINDO menjadi animasi avatar (ringan, CustomPainter) beserta daftar token/asset animasi.
- **Teks/Suara → Isyarat**: teks diringkas & dipetakan ke gloss oleh backend (Gemini + kamus), lalu dimainkan oleh avatar.
- **Isyarat → Teks/Suara**: gloss stabil diterjemahkan ke kalimat Bahasa Indonesia natural dan bisa dibacakan.
- **Keamanan**: validasi input, timeout, CORS allowlist, JWT auth (opsional), rate limit Redis, security headers, WebSocket origin check, body size limit.

### Struktur Folder (mudah dipelihara)
```text
lib/
  main.dart                         # bootstrap (Rust init)
  app.dart                          # tema & state aksesibilitas
  core/
    config/app_config.dart          # konfigurasi (base URL, flag)
    services/bisindo_api_service.dart # HTTP client ke backend
  features/translation/
    models/translation_models.dart  # model data API
    screens/translator_screen.dart  # UI utama (kamera, deteksi, hasil)
    services/gesture_classifier.dart# aturan klasifikasi landmark -> gloss
    widgets/avatar_player.dart      # avatar/gesture player
  src/rust/                         # kode hasil flutter_rust_bridge (generated)
```

### Prasyarat
- Flutter SDK (Dart >= 3.10)
- Android SDK / device Android (deteksi real-time ML didukung di Android)
- Docker & Docker Compose (untuk backend)
- API key Gemini (gratis di Google AI Studio)

### 1) Jalankan Backend
```bash
cd ../backend_go
cp .env.example .env
# edit .env: isi GEMINI_API_KEY dan ganti JWT_SECRET (minimal 32 karakter)
docker compose up --build
```
Backend berjalan di `http://localhost:8080` (cek: `GET /health`).

### 2) Jalankan Aplikasi
```bash
cd ../mobile_app
flutter pub get
flutter run
```

Konfigurasi alamat API:
- **Emulator Android**: default sudah `http://10.0.2.2:8080/api/v1`.
- **HP fisik**: buka ikon **Aksesibilitas** (kanan atas) → ubah **Base URL API** ke `http://IP_LAPTOP:8080/api/v1` → Simpan.
- Atau lewat flag:
```bash
flutter run --dart-define=API_BASE_URL=http://IP_LAPTOP:8080/api/v1
```

### Cara Pakai
1. **Isyarat → Teks/Suara**
   - Izinkan akses kamera.
   - Tekan **Mulai deteksi**. Arahkan tangan ke kotak panduan.
   - Sistem mendeteksi landmark tangan (MediaPipe) → mengklasifikasi gloss → menstabilkan dengan Rust → tampil di buffer.
   - (Opsional) pilih **Ekspresi** lalu tekan **Terjemahkan & Suarakan**.
   - Bisa **Salin** teks atau putar ulang suara. **Reset** untuk mengosongkan buffer.
   - Jika model tidak tersedia, mode demo bisa dipakai untuk simulasi alur.
2. **Teks/Suara → Isyarat**
   - Ketik kalimat (atau pilih contoh cepat) → tekan **Ubah ke Isyarat BISINDO**.
   - Avatar memainkan urutan gloss; gunakan **Putar/Jeda/Ulangi**.
3. **Aksesibilitas**
   - Ikon aksesibilitas (kanan atas): mode gelap, kontras tinggi, ukuran teks.

### Catatan Model & Deteksi
- Model hand landmark: **MediaPipe Hand Landmarker** (gratis, on-device) melalui package `hand_landmarker` (model dibundel oleh plugin).
- Klasifikasi gloss saat ini berbasis aturan landmark (ringan, tanpa biaya). Untuk akurasi BISINDO lebih tinggi, latih classifier TFLite di atas landmark dan hubungkan ke `gesture_classifier.dart` / pipeline deteksi.
- Jalankan dengan `--dart-define=DEMO_DETECTION_MODE=false` untuk mematikan simulasi dan mengandalkan model ML saat tersedia.

### Keamanan (ringkas)
- Backend: CORS origin allowlist, JWT (opsional/guest mode), rate limiting (Redis), security headers, batas ukuran body, timeout, origin check WebSocket.
- Mobile: timeout request, penanganan error aman, tidak menyimpan secret di kode (konfigurasi via env/dart-define).

---

## 🇬🇧 English

### Key Features
- **Modern & accessible UI**: Material 3, responsive (phone/tablet), dark/light mode, **high contrast**, adjustable text size, large controls, TTS, copy-to-clipboard.
- **Live camera + real-time hand detection (free, on-device)**: uses the **MediaPipe Hand Landmarker** model (bundled, free) via the `hand_landmarker` plugin on Android. Hand landmarks are classified into gloss tokens and stabilized by the Rust engine (`flutter_rust_bridge`) before being sent to the backend.
- **Demo/fallback mode**: when the ML model is unavailable (non-Android / load failure), the app falls back to demo mode so the end-to-end flow remains testable.
- **Avatar / Gesture Player**: visualizes BISINDO gloss sequences as a lightweight animated avatar (CustomPainter) with token/animation-asset mapping.
- **Text/Speech → Sign**: text is simplified and mapped to gloss tokens by the backend (Gemini + dictionary), then played by the avatar.
- **Sign → Text/Speech**: stabilized gloss tokens are translated into natural Indonesian text and can be spoken aloud.
- **Security**: input validation, timeouts, CORS allowlist, JWT auth (optional), Redis rate limiting, security headers, WebSocket origin check, body size limit.

### Project Structure (maintainable)
```text
lib/
  main.dart                          # bootstrap (Rust init)
  app.dart                           # theme & accessibility state
  core/
    config/app_config.dart           # config (base URL, flags)
    services/bisindo_api_service.dart# backend HTTP client
  features/translation/
    models/translation_models.dart   # API data models
    screens/translator_screen.dart   # main UI (camera, detection, results)
    services/gesture_classifier.dart # landmark -> gloss rule classifier
    widgets/avatar_player.dart       # avatar/gesture player
  src/rust/                          # flutter_rust_bridge generated code
```

### Prerequisites
- Flutter SDK (Dart >= 3.10)
- Android SDK / Android device (real-time ML detection is supported on Android)
- Docker & Docker Compose (for backend)
- Gemini API key (free from Google AI Studio)

### 1) Run the Backend
```bash
cd ../backend_go
cp .env.example .env
# edit .env: set GEMINI_API_KEY and replace JWT_SECRET (>= 32 chars)
docker compose up --build
```
Backend runs at `http://localhost:8080` (health: `GET /health`).

### 2) Run the App
```bash
cd ../mobile_app
flutter pub get
flutter run
```

API endpoint config:
- **Android emulator**: defaults to `http://10.0.2.2:8080/api/v1`.
- **Physical device**: open the **Accessibility** icon (top right) → set **Base URL API** to `http://YOUR_LAPTOP_IP:8080/api/v1` → Save.
- Or via flag:
```bash
flutter run --dart-define=API_BASE_URL=http://YOUR_LAPTOP_IP:8080/api/v1
```

### How to Use
1. **Sign → Text/Speech**: allow camera → tap **Start detection** → show your hand in the guide box → gloss is detected, stabilized (Rust), and shown in the buffer → tap **Translate & Speak**. Copy/speak the result; **Reset** clears the buffer.
2. **Text/Speech → Sign**: type a sentence (or pick a quick example) → tap **Convert to BISINDO Sign** → the avatar plays the gloss sequence (Play/Pause/Replay).
3. **Accessibility**: top-right accessibility icon for dark mode, high contrast, and text size.

### Model & Detection Notes
- Hand landmark model: **MediaPipe Hand Landmarker** (free, on-device) via the `hand_landmarker` package (model bundled by the plugin).
- Current gloss classification is a lightweight rule-based landmark classifier (no cost). For higher BISINDO accuracy, train a TFLite classifier on top of landmarks and connect it in `gesture_classifier.dart` / the detection pipeline.
- Use `--dart-define=DEMO_DETECTION_MODE=false` to disable simulation and rely on the ML model when available.

### Security (summary)
- Backend: CORS origin allowlist, JWT (optional/guest), Redis rate limiting, hardened security headers, body size limit, timeouts, WebSocket origin check.
- Mobile: request timeouts, safe error handling, no secrets hardcoded (config via env/dart-define).
