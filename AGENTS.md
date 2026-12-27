# AGENTS.md — Boya Monorepo

Dokumen ini adalah kontrak aturan kerja wajib untuk seluruh AI coding agent (Antigravity, dsb.) yang berkontribusi pada monorepo **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

Sebelum menulis kode, **wajib baca** dokumen referensi berikut sesuai konteks task:

* `docs/PRD.md` — Visi produk, fitur MVP, dan kebutuhan pengguna.
* `docs/TECH_SPEC.md` — Skema `BoyaEvent`, `BoyaStorage`, `BoyaRedactor`, strategi overlay, dan desain adapter.
* `docs/DESIGN.md` — Panduan UI/UX khusus `boya_flutter` (wajib dibaca sebelum menyentuh widget).

---

## 1. Lingkungan & Arsitektur Monorepo

* **SDK Minimum:** Dart `>=3.6.0 <4.0.0`, Flutter `>=3.27.0`.
* **Manajemen Monorepo:** Gunakan **Dart Pub Workspaces** (native `workspace:` di `pubspec.yaml` root) dan **Melos** (`melos.yaml`) untuk orkestrasi skrip lintas package.
* **Scope MVP (`v0.1.0`):** Hanya kerjakan 4 package utama dan 1 aplikasi demo:
  1. `packages/boya_core`
  2. `packages/boya_flutter`
  3. `packages/boya_dio`
  4. `packages/boya_bloc`
  5. `examples/boya_example`
* **Urutan Eksekusi Wajib:** Jangan pernah melompat ke UI sebelum fondasi hijau. Ikuti urutan: `Bootstrap Monorepo` → `boya_core` → `boya_dio` & `boya_bloc` → `boya_flutter` → `boya_example`.

---

## 2. Batasan Keras (Non-Negotiable Rules)

### 2.1. Disiplin Dependency

* **`boya_core` HARUS Pure Dart:**
  * **DILARANG** menambahkan dependency ke Flutter SDK (`flutter: sdk: flutter`).
  * **DILARANG** menambahkan *third-party package* apa pun di `dependencies:` (hanya boleh di `dev_dependencies:` untuk testing/linting, misal `test` dan `lints`).
* **`boya_flutter` DILARANG memakai State Management Eksternal:**
  * **DILARANG** mengimpor atau menambahkan `flutter_bloc`, `bloc`, `riverpod`, `flutter_riverpod`, `provider`, atau `get` di `boya_flutter`.
  * Gunakan hanya primitif bawaan Flutter (`ValueNotifier`, `ChangeNotifier`, `ListenableBuilder`, `StreamBuilder`).
* **Adapter Tipis:** `boya_dio` hanya boleh bergantung pada `boya_core` dan `dio`. `boya_bloc` hanya boleh bergantung pada `boya_core` dan `bloc`.
* **Shake-to-Open:** **DILARANG** menambahkan `sensors_plus` atau plugin native sensor ke `boya_flutter`. Sediakan hanya *Floating Bubble* dan trigger manual (`BoyaOverlay.open(context)`).

### 2.2. Keamanan, Memori & Performa

* **Release-Mode Inertness:** Saat `enabled: false`, sistem wajib menggunakan `NoOpBoyaController`. Seluruh method harus langsung *short-circuit* (`return`) tanpa mengalokasikan objek payload atau menjalankan redaksi.
* **Pre-Storage Redaction:** `BoyaRedactor` wajib dieksekusi **sebelum** event masuk ke `BoyaStorage`. Data sensitif mentah (`Authorization`, `Cookie`, `password`, `token`, dll.) tidak boleh pernah tersimpan di memori.
* **Memory Bounded:**
  * `InMemoryRingBufferStorage` wajib berjalan dengan kapasitas tetap (default `500`) dan kompleksitas penulisan/update $O(1)$.
  * `BoyaPayload` wajib membatasi *capture* body (default `1 MiB`) dengan flag `isTruncated = true` dan melakukan *bypass* untuk konten biner/stream (`application/octet-stream`, `video/*`, `audio/*`, `text/event-stream`).
* **Isolate dengan Web Fallback:** Parsing JSON besar (> 50 KB), pencarian *full-text*, dan generasi cURL/HAR wajib dijalankan via utilitas `BoyaCompute` menggunakan `Isolate.run`. Wajib menyertakan guard `kIsWeb` untuk *fallback* ke *chunked async* di Flutter Web.

### 2.3. Integrasi UI & Navigasi (`boya_flutter`)

* **Overlay via `MaterialApp.builder`:** `BoyaOverlay` tidak boleh memaksa pengguna menyerahkan `navigatorKey`.
* **Isolated Navigator:** Layar Inspector wajib dibuka di dalam *dedicated `Navigator` / `OverlayEntry`* terpisah agar tidak mengganggu *route stack* aplikasi host dan tidak tercatat oleh `BoyaRouteObserver`.
* **UI Throttling:** Stream pembaruan UI pada *Unified Timeline* wajib di-*throttle/debounce* (\~100ms) agar ledakan event tidak memicu *frame drop*.

---

## 3. Alur Kerja TDD (Test-Driven Development)

Untuk setiap fitur baru di `boya_core`, `boya_dio`, dan `boya_bloc`, wajib mengikuti siklus **Red → Green → Refactor**:

1. **Red:** Tulis *unit test* yang gagal terlebih dahulu untuk kontrak/skenario yang diinginkan (termasuk *edge case*).
2. **Green:** Tulis implementasi paling sederhana yang membuat test lulus.
3. **Refactor:** Rapikan kode tanpa mengubah perilaku dan pastikan seluruh test tetap hijau.

**Target Coverage Minimum:**

* `boya_core`: **≥ 85%** (wajib menguji overflow `RingBuffer`, nested JSON `BoyaRedactor`, truncation & binary bypass `BoyaPayload`, serta `NoOpBoyaController`).
* `boya_dio` & `boya_bloc`: Wajib menggunakan *mock adapter* (`HttpClientAdapter`) dan `Bloc`/`Cubit` tiruan.
* `boya_flutter`: Wajib menyertakan *widget test* untuk `BoyaOverlay`, filter `UnifiedTimeline`, dan rendering `JsonTreeViewer`.

---

## 4. Standar Kualitas & Target 160/160 Pub Points

Setiap package di dalam `packages/` harus siap rilis ke `pub.dev` dengan skor sempurna:

* **Barrel Exports Ketat:** Letakkan seluruh implementasi internal di `lib/src/`. Hanya ekspor kontrak API publik melalui file utama `lib/<package_name>.dart`.
* **Dokumentasi `dartdoc`:** Setiap class, enum, method, dan properti publik wajib memiliki komentar `///` yang jelas dan ringkas.
* **Strict Analysis:** Gunakan `analysis_options.yaml` bersama di root. Tidak boleh ada warning atau info tersisa (`dart analyze --fatal-infos`).
* **Formatting:** Seluruh kode wajib lolos `dart format --output=none --set-exit-if-changed .`.
* **Kelengkapan Metadata:** Setiap package wajib memiliki `README.md`, `CHANGELOG.md`, `LICENSE`, `description` yang informatif (60–180 karakter), serta `repository`/`issue_tracker` di `pubspec.yaml`.

---

## 5. Perintah Verifikasi (Definition of Done)

Agent **DILARANG** menyatakan sebuah task selesai sebelum menjalankan seluruh perintah verifikasi berikut dan memastikan semuanya lulus dengan **exit code 0**:

```bash
# 1. Pastikan format kode sesuai standar Dart
dart format --output=none --set-exit-if-changed .

# 2. Analisis statis ketat di seluruh workspace
melos run analyze

# 3. Jalankan seluruh unit & widget test
melos run test
```

Untuk verifikasi akhir sebelum rilis package (atau saat diminta audit `pub.dev`):

```bash
# Simulasi skor pub.dev secara lokal pada masing-masing package
pana packages/boya_core
pana packages/boya_flutter
pana packages/boya_dio
pana packages/boya_bloc
```

---

## 6. Etika Kerja Agent

* **Satu Perubahan Fokus per Sesi:** Jangan mengubah package di luar scope task yang sedang diminta.
* **Jangan Menebak API:** Gunakan Dart/Flutter MCP atau periksa `pubspec.lock` / dokumentasi resmi jika ragu terhadap versi API `dio`, `bloc`, atau `go_router`.
* **Laporkan Trade-off:** Jika menemukan kontradiksi antara `TECH_SPEC.md` dan batasan teknis nyata (misalnya di Flutter Web), hentikan eksekusi sementara dan ajukan opsi solusi kepada developer sebelum membuat asumsi sendiri.