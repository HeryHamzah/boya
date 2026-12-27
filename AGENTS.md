# AGENTS.md — Boya Monorepo

Dokumen ini adalah kontrak aturan kerja wajib untuk seluruh AI coding agent (Antigravity, dsb.) yang berkontribusi pada monorepo **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

Sebelum menulis kode, **wajib baca** dokumen referensi berikut sesuai konteks task:

* `docs/PRD.md` — Visi produk, fitur MVP, dan kebutuhan pengguna.
* `docs/TECH_SPEC.md` — Skema `BoyaEvent`, `BoyaStorage`, `BoyaRedactor`, strategi overlay, dan desain adapter.
* `docs/DESIGN.md` — Panduan UI/UX khusus `boya_flutter` (wajib dibaca sebelum menyentuh widget).

---

## 1. Lingkungan & Arsitektur Monorepo

* **SDK Minimum:** Dart `>=3.6.0 <4.0.0`, Flutter `>=3.27.0`.
* **Manajemen Monorepo:** Gunakan **Dart Pub Workspaces** (native `workspace:` di `pubspec.yaml` root) dan **Melos `8.x`** (blok `melos:` di `pubspec.yaml` root, tanpa `melos.yaml`; root `sdk: ^3.9.0`, sementara 4 package rilis tetap `sdk: ^3.6.0`) untuk orkestrasi skrip lintas package.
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
* **Pre-Storage Redaction:** `BoyaRedactor` wajib dieksekusi **sebelum** payload masuk ke `BoyaStorage`. Gunakan *normalized exact match* (lowercase, strip `-`/`_`) untuk headers (`List<String>` → `['[REDACTED]']`), URL *userinfo* & query params, nested JSON keys, `FormData.fields`, `LogBoyaEvent.metadata`, dan `RouteBoyaEvent.arguments` (jika `Map`). Payload JSON valid `≤ 5 MiB` diredaksi dulu baru di-truncate ke `1 MiB`; di atas `5 MiB`, gagal parse, atau teks non-HTTP (`32 KiB`) gunakan fallback regex linear/anti-ReDoS (termasuk unquoted `key: value` untuk `toString()` Dart/Freezed/Equatable). Wajib menyertakan cycle guard (`Set.identity()`) dan `maxDepth = 20`.
* **Memory Bounded & Storage Lifecycle:**
  * `InMemoryRingBufferStorage` memakai `LinkedHashMap` (pure Dart, $O(1)$) dengan batas hybrid `maxCapacity = 500` **dan** `maxTotalBytes = 16 MiB` (hitung delta saat `update`/`updateWith`, proteksi target `id` dari *self-eviction* agar minimal 1 event boleh melebihi budget).
  * `BoyaStorage` bersifat sinkron (single-isolate MVP), `getAll()` mengembalikan snapshot *unmodifiable* oldest-first, `updates` memakai `StreamController.broadcast(sync: false)`, dan menyediakan `updateWith(...)` atomik serta `dispose()` aman (pasca-dispose: `add`/`clear` no-op, `update`/`updateWith` return `false`).
  * `BoyaPayload` memakai `enum BoyaBodyStatus { pending, captured, skippedBinary, failed }` (`null` = satu-satunya representasi *tanpa body*), batas `1 MiB` (`1024 * 1024`) **terpisah** untuk request & response pada boundary UTF-8 valid, dan bypass ketat untuk `ResponseType.stream`, `Stream<List<int>>`, serta tipe biner (`application/octet-stream`, `video/*`, `audio/*`, `image/*`, `application/pdf`, `application/zip`, `font/*`, `text/event-stream`). `FormData` hanya dicapture metadatanya; *image preview* ditunda ke `v0.2.0` (`captureImages`).
* **Pure Dart `BoyaCompute` (Web/Wasm Safe):** Parsing/redaksi JSON besar (`> 50 KiB`), pencarian *full-text*, dan generasi cURL/HAR dijalankan via `BoyaCompute` di `boya_core`. **DILARANG** memakai `kIsWeb` di `boya_core`; gunakan *conditional import* `if (dart.library.isolate)` (`Isolate.run` vs fallback *cooperative yield* + chunked async untuk Web/Wasm).
* **Race Safety di `boya_dio`:** Setiap `onRequest` menghasilkan `eventId` baru (tidak me-reuse `_boya_id` saat retry), `options.extra` hanya berisi primitif (`'_boya_id'`), dan `Expando<Stopwatch>` dikunci langsung pada objek `RequestOptions`. Untuk body `> 50 KiB` di `onRequest` maupun `onResponse`/`onError`, simpan shell `BoyaBodyStatus.pending` secara sinkron lebih dulu (mengunci `sequenceNumber`/`timestampUtc` dan `statusCode`/`durationMs`/`headers`), lalu patch hanya field body terkait lewat `updateWith` setelah `BoyaCompute` selesai. Normalisasi objek custom ber-`toJson()` sebelum dikirim ke `Isolate.run`.

### 2.3. Integrasi UI & Navigasi (`boya_flutter`)

* **Overlay via `MaterialApp.builder`:** `BoyaOverlay` tidak boleh memaksa pengguna menyerahkan `navigatorKey`. Saat `!controller.isEnabled`, langsung `return child`. Saat aktif, gunakan `Stack` dengan slot `child` tetap (tidak pernah di-reparent), sembunyikan bubble saat Inspector terbuka, teruskan `MediaQuery` (`padding` & `viewInsets`), dan blokir gestur/semantik host (`IgnorePointer`/`ExcludeSemantics`).
* **Isolated Navigator & Back Handling:** Layar Inspector wajib dibuka di dalam *dedicated `Navigator`* yang dibungkus `ScaffoldMessenger` + `Theme` (`BoyaTheme` mengikuti brightness host, dapat di-override) + `FocusScope`. Daftarkan `WidgetsBindingObserver` sekali di `BoyaOverlayState.initState` (sebelum subtree `Router` mount) untuk menangkap Back sistem bersama `go_router` + `StatefulShellRoute`.
* **Route Observer & Error Handler:** Pasang satu instance `BoyaRouteObserver` terpisah per `Navigator` (`GoRouter`, `ShellRoute`, `StatefulShellBranch`) dengan `navigatorScope` & `trackPopupRoutes`. `BoyaErrorHandler.install(controller)` harus idempoten dan `detach()` wajib mengecek `identical` sebelum memulihkan handler lama (jika sudah dibungkus SDK lain, ubah wrapper menjadi *pass-through*).
* **UI Throttling:** Stream pembaruan UI pada *Unified Timeline* wajib di-*throttle/debounce* (\~100ms) agar ledakan event tidak memicu *frame drop*.

---

## 3. Alur Kerja TDD (Test-Driven Development)

Untuk setiap fitur baru di `boya_core`, `boya_dio`, dan `boya_bloc`, wajib mengikuti siklus **Red → Green → Refactor**:

1. **Red:** Tulis *unit test* yang gagal terlebih dahulu untuk kontrak/skenario yang diinginkan (termasuk *edge case*).
2. **Green:** Tulis implementasi paling sederhana yang membuat test lulus.
3. **Refactor:** Rapikan kode tanpa mengubah perilaku dan pastikan seluruh test tetap hijau.

**Target Coverage Minimum:**

* `boya_core`: **≥ 85%** (wajib menguji overflow & delta `maxTotalBytes` + `protectedId`, keamanan `dispose()`, nested JSON/query/userinfo/`Route.arguments` `BoyaRedactor`, anti-ReDoS Dart `toString()` regex, `5 MiB` ceiling, truncation UTF-8 & binary bypass `BoyaPayload`, `BoyaCompute`, serta `NoOpBoyaController` / `Boya.reset()`).
* `boya_dio` & `boya_bloc`: Wajib menggunakan *mock adapter* (`HttpClientAdapter`) dan `Bloc`/`Cubit` tiruan (termasuk race safety shell `pending` `onRequest`/`onResponse`/`onError` `> 50 KiB`, normalisasi `toJson()`, retry `eventId` baru, `Expando<Stopwatch>`, serta bypass stream/binary).
* `boya_flutter`: Wajib menyertakan *widget/integration test* untuk `BoyaOverlay` (termasuk Back button bersama `go_router` + `StatefulShellRoute`), `BoyaRouteObserver`, `BoyaErrorHandler` (idempoten & safe `detach()`), filter `UnifiedTimeline`, `Copy as cURL`, dan rendering `JsonTreeViewer`.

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
pana --project-root . --exit-code-threshold 0 packages/boya_core
pana --project-root . --exit-code-threshold 0 packages/boya_flutter
pana --project-root . --exit-code-threshold 0 packages/boya_dio
pana --project-root . --exit-code-threshold 0 packages/boya_bloc
```

---

## 6. Etika Kerja Agent

* **Satu Perubahan Fokus per Sesi:** Jangan mengubah package di luar scope task yang sedang diminta.
* **Jangan Menebak API:** Gunakan Dart/Flutter MCP atau periksa `pubspec.lock` / dokumentasi resmi jika ragu terhadap versi API `dio`, `bloc`, atau `go_router`.
* **Laporkan Trade-off:** Jika menemukan kontradiksi antara `TECH_SPEC.md` dan batasan teknis nyata (misalnya di Flutter Web), hentikan eksekusi sementara dan ajukan opsi solusi kepada developer sebelum membuat asumsi sendiri.