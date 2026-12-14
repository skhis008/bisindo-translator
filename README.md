# BISINDO Translator

Aplikasi penerjemah **BISINDO dua arah** (Isyarat ↔ Teks/Suara) — Flutter (mobile) + Go (backend).  
Two-way **BISINDO translator** (Sign ↔ Text/Speech) — Flutter (mobile) + Go (backend).

## Struktur / Structure
- `mobile_app/` — Flutter app (kamera live, deteksi tangan real-time, avatar isyarat, UI aksesibel). Lihat [mobile_app/README.md](mobile_app/README.md).
- `backend_go/` — Go API (Gin, Gemini, PostgreSQL, Redis, WebSocket). Lihat [backend_go/.env.example](backend_go/.env.example).

## Fitur / Features
- Live camera + **real-time hand detection** (gratis/on-device): MediaPipe Hand Landmarker (`hand_landmarker`) + klasifikasi landmark → gloss, distabilkan oleh Rust engine.
- Avatar / gesture player untuk urutan gloss BISINDO.
- Terjemahan dua arah: Isyarat→Teks/Suara dan Teks/Suara→Isyarat.
- UI modern, responsif, ramah disabilitas (kontras tinggi, ukuran teks, TTS).
- Keamanan backend: CORS allowlist, JWT (opsional), rate limit Redis, security headers, WS origin check.

## Menjalankan / Run

### Backend
```bash
cd backend_go
cp .env.example .env   # isi GEMINI_API_KEY & JWT_SECRET
docker compose up --build
# API: http://localhost:8080 (GET /health)
```

### Mobile
```bash
cd mobile_app
flutter pub get
flutter run
# HP fisik: set Base URL ke http://IP_LAPTOP:8080/api/v1 (menu Aksesibilitas di app)
# atau: flutter run --dart-define=API_BASE_URL=http://IP_LAPTOP:8080/api/v1
```

## Catatan / Notes
- Model deteksi tangan: **MediaPipe Hand Landmarker** (gratis, bundel di plugin) — Android. Mode demo otomatis aktif jika model tidak tersedia.
- Lihat panduan lengkap (ID/EN) di [mobile_app/README.md](mobile_app/README.md).
