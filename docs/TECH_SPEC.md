# Technical Specification (TECH_SPEC)

**Nama Produk:** Boya\
**Versi Dokumen:** 1.0 (MVP Baseline)\
**Target SDK:** Dart `>=3.6.0 <4.0.0`, Flutter `>=3.27.0`\
**Arsitektur:** Modular Monorepo (Dart Pub Workspaces + Melos)

---

## 1. Tujuan & Prinsip Arsitektur

Dokumen ini merinci desain teknis untuk **Boya**, sebuah *in-app HTTP Inspector* dan *Unified Event Logger* untuk Flutter. Seluruh keputusan teknis di bawah ini tunduk pada lima prinsip utama:

1. **Zero Dependency Bloat:** `boya_core` adalah pure Dart tanpa *third-party dependencies*. `boya_flutter` tidak bergantung pada library *state management* eksternal (`bloc`, `riverpod`, `provider`).
2. **Release-Mode Inertness:** Saat `enabled: false` (default di *release mode*), seluruh pemanggilan API melakukan *short-circuit* (*no-op*) tanpa alokasi payload.
3. **UI Thread Safety:** Pemrosesan payload berat (> 50 KB) dipindahkan ke *Isolate* dengan *fallback* aman untuk Flutter Web.
4. **Memory Bounded:** Penggunaan RAM selalu terkendali melalui *Ring Buffer* dan batas ukuran *capture* body.
5. **DI-Friendly & Ergonomic:** Inti sistem berbasis instance (`BoyaController`) agar mudah diuji dan diinjeksikan, dilengkapi *convenience singleton* opsional (`Boya.instance`).

---

## 2. Struktur Monorepo & Grafik Dependensi

Boya menggunakan **Dart Pub Workspaces** (fitur native Dart 3.6+) yang dipadukan dengan **Melos** untuk otomasi testing, analisis statis, dan publikasi ke `pub.dev`.

### 2.1. Struktur Direktori

```text
boya/
├── pubspec.yaml                  # Root workspace manifest
├── melos.yaml                    # Melos scripts (test, analyze, publish)
├── analysis_options.yaml         # Shared strict lint rules
├── packages/
│   ├── boya_core/                # Pure Dart: models, storage, redaction, controller
│   ├── boya_flutter/             # Flutter UI: overlay, timeline, JSON viewer, route observer
│   ├── boya_dio/                 # Dio Interceptor adapter
│   └── boya_bloc/                # BlocObserver adapter
└── examples/
    └── boya_example/             # Demo app terintegrasi (Dio + BLoC + GoRouter)
```

### 2.2. Grafik Dependensi MVP (`v0.1.0`)

```text
                  ┌───────────────┐
                  │   boya_core   │  (Pure Dart, 0 external deps)
                  └───────┬───────┘
          ┌───────────────┼───────────────┐
          ▼               ▼               ▼
   ┌──────────────┐ ┌───────────┐ ┌─────────────┐
   │ boya_flutter │ │  boya_dio │ │  boya_bloc  │
   └──────────────┘ └─────┬─────┘ └──────┬──────┘
    (Flutter SDK)         │              │
                        (dio)          (bloc)
```

*Catatan:* Paket opsional seperti `boya_http`, `boya_riverpod`, dan `boya_shake` akan ditambahkan di fase 2 dengan pola ketergantungan yang sama (hanya bergantung pada `boya_core` atau `boya_flutter`).

---

## 3. Desain `boya_core`

### 3.1. Event Schema (`sealed class BoyaEvent`)

Seluruh kejadian dalam aplikasi direpresentasikan sebagai turunan dari `sealed class BoyaEvent`. Penggunaan `sealed class` memastikan *exhaustive pattern matching* di UI maupun *exporter*.

```dart
enum BoyaEventLevel { debug, info, warning, error, critical }

sealed class BoyaEvent {
  const BoyaEvent({
    required this.id,
    required this.sequenceNumber,
    required this.timestampUtc,
    required this.level,
  });

  final String id;               // UUID v4 atau monotonic ID
  final int sequenceNumber;      // Monotonic counter untuk urutan deterministik
  final DateTime timestampUtc;   // Presisi mikrodetik
  final BoyaEventLevel level;
}
```

**Subkelas Event:**

1. **`HttpBoyaEvent`**:
   * `method` (`String`), `url` (`Uri`), `statusCode` (`int?`), `durationMs` (`int?`)
   * `requestHeaders`, `responseHeaders` (`Map<String, dynamic>`)
   * `requestBody`, `responseBody` (`BoyaPayload?`)
   * `isCompleted` (`bool`), `errorMessage` (`String?`)
2. **`ErrorBoyaEvent`**:
   * `error` (`String`), `stackTrace` (`String?`), `source` (`flutterError`, `platformDispatcher`, `manual`, `zone`)
3. **`RouteBoyaEvent`**:
   * `action` (`push`, `pop`, `replace`, `remove`), `routeName` (`String?`), `previousRouteName` (`String?`), `arguments` (`String?`)
4. **`StateBoyaEvent`**:
   * `observerType` (`bloc`, `cubit`, `riverpod`), `targetName` (`String`), `eventName` (`String?`), `previousState` (`String?`), `nextState` (`String?`)
5. **`LogBoyaEvent`**:
   * `message` (`String`), `tag` (`String?`), `metadata` (`Map<String, dynamic>?`)

### 3.2. Proteksi Payload (`BoyaPayload`)

Untuk mencegah *Out of Memory (OOM)* saat aplikasi mengunduh file besar atau menerima *stream* (SSE):

* **`maxBodyBytes`**: Default `1024 * 1024` (1 MiB).
* Jika ukuran body melebihi batas, `BoyaPayload` menyimpan potongan data hingga batas maksimum, menandai `isTruncated = true`, dan mencatat `originalByteLength`.
* Tipe konten biner/stream (`application/octet-stream`, `video/*`, `audio/*`, `text/event-stream`) otomatis di-*bypass* (`isSkippedBinary = true`) tanpa menahan atau menyalin *stream* asli.

### 3.3. Abstraksi Storage & Ring Buffer (`BoyaStorage`)

Kontrak penyimpanan dibuat abstrak sejak MVP agar *disk persistence* (JSONL/SQLite) dapat ditambahkan di `v0.2.0` tanpa *breaking change*.

```dart
abstract interface class BoyaStorage {
  void add(BoyaEvent event);
  void update(String id, BoyaEvent updatedEvent); // Untuk update HTTP pending -> completed
  List<BoyaEvent> getAll();
  BoyaEvent? getById(String id);
  void clear();
  Stream<BoyaStorageUpdate> get updates;
}
```

**Implementasi Default MVP (`InMemoryRingBufferStorage`):**

* Menggunakan *circular buffer* berkapasitas tetap (default `maxCapacity = 500`).
* Operasi penulisan (`add`) berjalan dalam kompleksitas waktu $O(1)$. Saat kapasitas penuh, elemen tertua otomatis tertimpa.
* Menyimpan indeks sekunder `Map<String, int>` (ID ke slot buffer) agar `update` pada `HttpBoyaEvent` (saat response tiba) berjalan dalam $O(1)$.

### 3.4. Pre-Storage Redaction Pipeline (`BoyaRedactor`)

Redaksi dijalankan **sebelum** event masuk ke `BoyaStorage`, sehingga data sensitif mentah tidak pernah menetap di memori inspector.

* **Default Redacted Headers (case-insensitive):** `authorization`, `cookie`, `set-cookie`, `x-api-key`, `proxy-authorization`.
* **Default Redacted JSON Keys:** `password`, `token`, `access_token`, `refresh_token`, `secret`, `credit_card`.
* **Custom Rules:** Developer dapat menambahkan daftar `RegExp` atau fungsi transformasi kustom melalui `BoyaConfig.redactionRules`.
* Nilai yang disensor diganti dengan placeholder `[REDACTED]`.

### 3.5. Controller & Dual API Design

* **`BoyaController` (Interface):** Menangani pencatatan event (`record`, `updateHttp`, `info`, `warning`, `error`), konfigurasi, dan akses ke `BoyaStorage`.
* **`ActiveBoyaController`:** Implementasi aktif yang menjalankan pipeline redaksi dan menulis ke storage.
* **`NoOpBoyaController`:** Implementasi kosong untuk *release mode* (`enabled: false`). Seluruh method langsung `return` tanpa alokasi memori.
* **`Boya` (Convenience Singleton):**

  ```dart
  // Opsi 1: Singleton cepat
  Boya.init(config: BoyaConfig(enabled: kDebugMode));
  Boya.instance.info('App started');
  
  // Opsi 2: Dependency Injection (GetIt / Provider / Riverpod)
  final boya = BoyaController.create(config: BoyaConfig(enabled: kDebugMode));
  ```

---

## 4. Desain `boya_flutter` (UI, Overlay & Performa)

### 4.1. Strategi Overlay & Navigasi (`BoyaOverlay`)

Untuk menghindari konflik dengan `Navigator` 1.0 maupun `go_router` (termasuk *nested `ShellRoute`*):

* `BoyaOverlay` dipasang di dalam `MaterialApp.builder`:

  ```dart
  MaterialApp(
    builder: (context, child) => BoyaOverlay(
      controller: Boya.instance,
      child: child!,
    ),
  )
  ```
* `BoyaOverlay` merender `Stack` berisi `child` aplikasi utama dan **Floating Draggable Bubble** (dengan *snap-to-edge* dan *safe-area padding*).
* Saat bubble ditekan (atau dipicu secara manual via `BoyaOverlay.open(context)`), layar Inspector dibuka di dalam **dedicated `Navigator` / `OverlayEntry`** terpisah.
* **Keuntungan:** *Route stack* aplikasi utama tidak terganggu, dan `BoyaRouteObserver` tidak akan mencatat perpindahan layar internal milik Boya.

### 4.2. Manajemen State Internal UI

* Menggunakan `ValueNotifier` dan `ListenableBuilder` / `StreamBuilder` bawaan Flutter.
* **Throttling UI Updates:** Jika terjadi ledakan event (misalnya 50 event dalam 100 ms), stream UI di-*debounce/throttle* setiap `100ms` agar `ListView.builder` tidak melakukan *rebuild* berlebihan.

### 4.3. Strategi Isolate & Kompatibilitas Web

Operasi berat seperti *pretty-print* JSON besar (> 50 KB), pencarian *full-text* pada payload, serta pembentukan string `cURL` atau *Bug Report* dijalankan lewat utilitas `BoyaCompute`:

* **Mobile & Desktop:** Menggunakan `Isolate.run(...)`.
* **Web (`kIsWeb == true`):** Otomatis *fallback* ke eksekusi asinkron terpotong (*chunked* `Future.delayed(Duration.zero)`) agar tidak memblokir *event loop* browser.

### 4.4. Fitur Bawaan di `boya_flutter`

1. **Unified Timeline Screen:**
   * Filter chip horizontal: `All`, `HTTP`, `Error`, `State`, `Route`, `Log`.
   * Search bar global dengan highlight kata kunci.
   * Badge warna per kategori dan indikator status HTTP (2xx hijau, 3xx biru, 4xx oranye, 5xx merah).
2. **HTTP Detail Screen:**
   * Tab `Overview`, `Request`, `Response`.
   * *Collapsible JSON Tree Viewer* dengan tombol *Copy Node* dan *Copy All*.
   * Tombol aksi cepat: **Copy as cURL** dan **Share Summary**.
3. **Built-in `BoyaRouteObserver`:**
   * Turunan `NavigatorObserver` standar Flutter yang kompatibel langsung dengan `MaterialApp.navigatorObservers` maupun `GoRouter(observers: [...])`.
4. **Built-in Crash & Error Catcher (`BoyaErrorHandler`):**
   * Helper untuk mengaitkan `FlutterError.onError` dan `PlatformDispatcher.instance.onError` ke `BoyaController` sambil tetap meneruskan (*chain*) ke handler sebelumnya (seperti Firebase Crashlytics atau Sentry).

---

## 5. Desain Adapter MVP

### 5.1. `boya_dio` (`BoyaDioInterceptor`)

* Meng-extend `Interceptor` dari package `dio`.
* **`onRequest`:** Jika `!controller.isEnabled`, langsung `handler.next(options)`. Jika aktif, membuat `HttpBoyaEvent` berstatus pending (`isCompleted: false`), menyimpan `eventId` di `options.extra['_boya_id']`, dan mencatat waktu mulai (`Stopwatch`).
* **`onResponse`:** Mengambil `eventId` dari `response.requestOptions.extra`, menghentikan stopwatch, memproses payload melalui `BoyaPayload` & `BoyaRedactor`, lalu memanggil `controller.updateHttp(...)`.
* **`onError`:** Menangkap `DioException`, mencatat status code (jika ada), pesan error, dan response body error, lalu memperbarui `HttpBoyaEvent` dengan level `BoyaEventLevel.error`.

### 5.2. `boya_bloc` (`BoyaBlocObserver`)

* Meng-extend `BlocObserver` dari package `bloc`.
* Menerima opsi `delegate` (`BlocObserver?`) agar tidak menimpa observer lain yang mungkin sudah dipakai developer.
* Mencatat `onCreate`, `onEvent`, `onChange`, `onTransition`, `onError`, dan `onClose` sebagai `StateBoyaEvent` dengan konfigurasi *toggle* granular (misalnya developer bisa mematikan log `onCreate`/`onClose` jika terlalu ramai).

---

## 6. Strategi Testing, CI/CD & Quality Gates

### 6.1. Target Pengujian

* **`boya_core`:** Minimal **85% unit test coverage** mencakup:
  * Overflow dan urutan $O(1)$ pada `InMemoryRingBufferStorage`.
  * Akurasi `BoyaRedactor` pada nested JSON, header *case-insensitive*, dan regex kustom.
  * Truncation & binary bypass pada `BoyaPayload`.
  * Verifikasi `NoOpBoyaController` tidak melakukan alokasi/mutasi state.
* **`boya_dio` & `boya_bloc`:** Unit test menggunakan mock adapter (`HttpClientAdapter` untuk Dio, `Cubit`/`Bloc` sederhana untuk BLoC).
* **`boya_flutter`:** Widget test untuk `BoyaOverlay`, filter `UnifiedTimeline`, dan rendering `JsonTreeViewer`.

### 6.2. CI/CD Pipeline (GitHub Actions + Melos)

Setiap *Pull Request* wajib lolos *workflow* berikut:

1. `melos run format:check` (`dart format --output=none --set-exit-if-changed .`)
2. `melos run analyze` (`dart analyze --fatal-infos`)
3. `melos run test` (seluruh package + upload coverage)
4. `dart pub publish --dry-run` (verifikasi kesiapan skor **160/160 pub points** dan kelengkapan dokumentasi).

---

## 7. Checklist Eksekusi MVP (`v0.1.0`)

1. **Sprint 1 (Fondasi):** Setup monorepo Pub Workspaces + Melos, implementasi `boya_core` (`BoyaEvent`, `InMemoryRingBufferStorage`, `BoyaRedactor`, `BoyaController`), dan unit test.
2. **Sprint 2 (Adapter):** Implementasi `boya_dio` (`BoyaDioInterceptor`) dan `boya_bloc` (`BoyaBlocObserver`) beserta unit test.
3. **Sprint 3 (UI & Observers):** Implementasi `boya_flutter` (`BoyaOverlay`, `UnifiedTimeline`, `HttpDetailScreen`, `JsonTreeViewer`, `Copy as cURL`, `BoyaRouteObserver`, `BoyaErrorHandler`).
4. **Sprint 4 (Example & Polish):** Buat aplikasi demo `boya_example`, uji performa dengan payload JSON 500 KB, lengkapi `README.md`, dan siapkan rilis `v0.1.0`.