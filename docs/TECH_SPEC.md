# Technical Specification (TECH_SPEC)

**Nama Produk:** Boya\
**Versi Dokumen:** 1.1 (MVP Final Baseline)\
**Target SDK:** Dart `>=3.6.0 <4.0.0`, Flutter `>=3.27.0`\
**Arsitektur:** Modular Monorepo (Dart Pub Workspaces + Melos)

---

## 1. Tujuan & Prinsip Arsitektur

Dokumen ini merinci desain teknis untuk **Boya**, sebuah *in-app HTTP Inspector* dan *Unified Event Logger* untuk Flutter. Seluruh keputusan teknis di bawah ini tunduk pada lima prinsip utama:

1. **Zero Dependency Bloat:** `boya_core` adalah pure Dart tanpa *third-party dependencies*. `boya_flutter` tidak bergantung pada library *state management* eksternal (`bloc`, `riverpod`, `provider`).
2. **Release-Mode Inertness:** Saat `enabled: false` (default di *release mode*), seluruh pemanggilan API melakukan *short-circuit* (*no-op*) tanpa alokasi payload.
3. **UI Thread Safety:** Pemrosesan payload berat (`> 50 KiB`) dipindahkan ke *Isolate* via `BoyaCompute` menggunakan *conditional import* `if (dart.library.isolate)` agar `boya_core` tetap 100% pure Dart dan aman saat kompilasi ke Flutter Web / Wasm.
4. **Memory Bounded:** Penggunaan RAM selalu terkendali melalui *Ring Buffer* dan batas ukuran *capture* body.
5. **DI-Friendly & Ergonomic:** Inti sistem berbasis instance (`BoyaController`) agar mudah diuji dan diinjeksikan, dilengkapi *convenience singleton* opsional (`Boya.instance`).

---

## 2. Struktur Monorepo & Grafik Dependensi

Boya menggunakan **Dart Pub Workspaces** (fitur native Dart 3.6+) yang dipadukan dengan **Melos** untuk otomasi testing, analisis statis, dan publikasi ke `pub.dev`.

### 2.1. Struktur Direktori

```text
boya/
├── pubspec.yaml                  # Root workspace manifest + melos: scripts (format, test, analyze)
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

### 3.0. Konstanta & Batas Tunggal MVP

| Konstanta | Nilai Default | Keterangan |
| :--- | :--- | :--- |
| `maxCapacity` | `500` event | Batas maksimum jumlah event di `InMemoryRingBufferStorage`. |
| `maxTotalBytes` | `16 MiB` (`16 * 1024 * 1024`) | Budget memori global berdasarkan estimasi ukuran event. |
| `maxBodyBytes` | `1 MiB` (`1024 * 1024`) | Batas *capture* **terpisah** untuk `requestBody` dan `responseBody`. |
| `isolateThresholdBytes` | `50 KiB` (`50 * 1024`) | Ambang offload pemrosesan/redaksi ke `BoyaCompute`. |
| `maxJsonParseCeilingBytes` | `5 MiB` (`5 * 1024 * 1024`) | Batas maksimum `jsonDecode` sebelum turun ke truncate + fallback regex. |
| `maxNonHttpTextBytes` | `32 KiB` (`32 * 1024`) | Batas panjang teks pada field non-HTTP (`Log`, `State`, `Error`, `Route.arguments`). |
| `maxRedactionDepth` | `20` | Batas kedalaman rekursi objek; di luar batas diganti `[MAX_DEPTH_REDACTED]`. |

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
   * `method` (`String`), `url` (`Uri` — sudah disanitasi userinfo & query params), `statusCode` (`int?`), `durationMs` (`int?`)
   * Getter `Map<String, List<String>> get queryParameters => url.queryParametersAll` (tanpa field duplikat; tampilan UI dan `cURL` men-decode `%5BREDACTED%5D` menjadi `[REDACTED]`)
   * `requestHeaders`, `responseHeaders` (`Map<String, dynamic>`)
   * `requestBody`, `responseBody` (`BoyaPayload?` — `null` adalah satu-satunya representasi *tanpa body*)
   * `isCompleted` (`bool`), `errorMessage` (`String?`)
2. **`ErrorBoyaEvent`**:
   * `error` (`String`, cap `32 KiB`), `stackTrace` (`String?`, cap `32 KiB`), `source` (`flutterError`, `platformDispatcher`, `manual`, `zone`)
3. **`RouteBoyaEvent`**:
   * `enum BoyaRouteType { page, popup, other }`
   * `action` (`push`, `pop`, `replace`, `remove`), `routeType` (`BoyaRouteType`), `navigatorScope` (`String?`)
   * `routeName` (`String?`), `previousRouteName` (`String?`), `arguments` (`String?`, cap `32 KiB` — controller menerima raw `Object? arguments` dan meredaksinya sebelum konversi ke string)
4. **`StateBoyaEvent`**:
   * `observerType` (`bloc`, `cubit`, `riverpod`), `targetName` (`String`), `eventName` (`String?`), `previousState` (`String?`, cap `32 KiB`), `nextState` (`String?`, cap `32 KiB`)
5. **`LogBoyaEvent`**:
   * `message` (`String`, cap `32 KiB`), `tag` (`String?`), `metadata` (`Map<String, dynamic>?`)

### 3.2. Proteksi Payload (`BoyaPayload`)

Untuk mencegah *Out of Memory (OOM)* saat aplikasi mengunduh file besar atau menerima *stream* (SSE):

```dart
enum BoyaBodyStatus { pending, captured, skippedBinary, failed }
```

* `null` pada `HttpBoyaEvent.requestBody` / `responseBody` berarti benar-benar **tanpa body** (tidak ada nilai `none` di `BoyaBodyStatus`).
* **`BoyaBodyStatus.pending`:** metadata shell sudah tersimpan sinkron sementara body `> 50 KiB` sedang diproses/diredaksi oleh `BoyaCompute`.
* **`BoyaBodyStatus.captured`:** body berhasil ditangkap dan diredaksi (`data`, `capturedByteLength`, `originalByteLength`, `isTruncated`).
* **`BoyaBodyStatus.skippedBinary`:** konten biner/stream dilewati tanpa menahan atau menyalin *stream* asli (`contentType`, `originalByteLength` opsional dari `Content-Length`).
* **`BoyaBodyStatus.failed`:** payload gagal dinormalisasi/diserialisasi ke isolate atau gagal diproses (`errorReason` ringkas) tanpa memicu exception ke host app.
* **`maxBodyBytes`**: Default `1024 * 1024` (`1 MiB`), berlaku **terpisah** untuk `requestBody` dan `responseBody`. Pemotongan string dilakukan pada **boundary karakter UTF-8 valid** (tidak membelah code point multi-byte), dengan `isTruncated = true` dan `originalByteLength` tercatat.
* **Bypass MVP (`v0.1.0`):** `application/octet-stream`, `video/*`, `audio/*`, `image/*`, `application/pdf`, `application/zip`, `font/*`, dan `text/event-stream` otomatis ditandai `BoyaBodyStatus.skippedBinary` (*image preview* ditunda ke `v0.2.0` lewat opt-in `captureImages`).

### 3.3. Abstraksi Storage & Ring Buffer (`BoyaStorage`)

Kontrak penyimpanan bersifat **sinkron** dan *single-isolate* di MVP `v0.1.0` agar `NoOpBoyaController` nol alokasi/microtask dan UI membaca tanpa *loading state*. *Disk persistence* (JSONL/SQLite) di `v0.2.0` ditambahkan sebagai *write-behind async decorator* + hydration saat `init` tanpa *breaking change*.

```dart
sealed class BoyaStorageUpdate {
  const BoyaStorageUpdate({this.evictedCount = 0});
  final int evictedCount;
}

final class BoyaStorageAdded extends BoyaStorageUpdate {
  const BoyaStorageAdded(this.event, {super.evictedCount});
  final BoyaEvent event;
}

final class BoyaStorageUpdated extends BoyaStorageUpdate {
  const BoyaStorageUpdated(this.event, {super.evictedCount});
  final BoyaEvent event;
}

final class BoyaStorageCleared extends BoyaStorageUpdate {
  const BoyaStorageCleared({super.evictedCount});
}

abstract interface class BoyaStorage {
  void add(BoyaEvent event);
  bool update(String id, BoyaEvent updatedEvent);
  bool updateWith(String id, BoyaEvent Function(BoyaEvent current) updater);
  List<BoyaEvent> getAll(); // Snapshot unmodifiable, oldest-first (sequenceNumber naik)
  BoyaEvent? getById(String id);
  void clear();
  void dispose();
  Stream<BoyaStorageUpdate> get updates;
}
```

**Implementasi Default MVP (`InMemoryRingBufferStorage`):**

* Menggunakan `LinkedHashMap<String, _StoredEntry>` (bawaan `dart:collection`, pure Dart, *insertion-ordered*) sehingga `add`, `getById`, `update` / `updateWith` *in-place*, dan evict tertua berjalan dalam $O(1)$ tanpa *hole/tombstone*.
* **Hybrid Memory Cap & Proteksi Self-Eviction:** membatasi `maxCapacity = 500` **dan** `maxTotalBytes = 16 MiB`. Saat `add` melewati batas, lakukan FIFO eviction pada event tertua. Saat `update` / `updateWith` membuat ukuran event membesar, hitung delta `currentTotalBytes` dan lakukan FIFO eviction pada **event lain** yang paling tua — event target `id` yang sedang di-update **tidak boleh ikut ter-evict** (izinkan minimal 1 event melampaui `maxTotalBytes`).
* **Estimasi Ukuran Murah:** `estimatedBytes` dihitung dari `payload.capturedByteLength` + panjang string metadata/header (`length * 2`), tanpa *re-encode* JSON di main thread.
* **Integritas Update:** jika `id` sudah ter-evict saat `update` / `updateWith` dipanggil, drop pembaruan dan kembalikan `false` (tidak menghidupkan kembali event yang sudah tergeser). Jika masih ada, pertahankan `id`, `sequenceNumber`, dan `timestampUtc` asli (lempar `ArgumentError` jika `updatedEvent.id != id`).
* **`getAll()`:** mengembalikan `List.unmodifiable(...)` berurutan **oldest-first** (`sequenceNumber` naik; UI Timeline mengakses indeks terbalik secara $O(1)$).
* **Stream Asinkron:** `updates` menggunakan `StreamController.broadcast(sync: false)` untuk mencegah *re-entrancy stack overflow* jika listener memanggil `add`/`clear`.
* **Keamanan `dispose()`:** setelah `dispose()` dipanggil, `StreamController` ditutup; pemanggilan `add`/`clear` menjadi *no-op*, `update`/`updateWith` mengembalikan `false`, dan `getAll()` mengembalikan list kosong *unmodifiable* (mencegah `StateError` saat hasil `BoyaCompute` selesai pasca hot restart atau teardown test).

### 3.4. Pre-Storage Redaction Pipeline (`BoyaRedactor`)

Redaksi dijalankan **sebelum** payload masuk ke `BoyaStorage`, sehingga data sensitif mentah tidak pernah menetap di memori inspector. Payload `≤ 50 KiB` dan metadata ringan diredaksi **sinkron**; payload `> 50 KiB` diredaksi **asinkron** lewat `BoyaCompute` sebelum disimpan (menggunakan shell `BoyaBodyStatus.pending` agar tidak menghambat `handler.next` maupun memicu *frame drop*).

* **Normalized Exact Match:** key dicocokkan setelah diubah ke lowercase dan menghapus `-` serta `_` (sehingga `x-api-key`, `X_API_KEY`, dan `xApiKey` cocok tanpa *false positive* seperti `tokenizer` atau `secretary`).
* **Default Redacted Keys:** `authorization`, `cookie`, `set-cookie`, `x-api-key`, `api-key`, `proxy-authorization`, `password`, `token`, `access-token`, `refresh-token`, `id-token`, `secret`, `client-secret`, `credit-card`, `card-number`, `cvv`, `ssn`.
* **Nilai & Struktur:** nilai sensitif diganti penuh dengan `[REDACTED]`. Header multi-value (`List<String>`, misalnya `set-cookie`) diganti menjadi `['[REDACTED]']` untuk menjaga bentuk struktural.
* **Cakupan Struktural:** HTTP request/response headers, URL *userinfo* (`user:pass@host`), URL query params, nested JSON keys, `FormData.fields`, `LogBoyaEvent.metadata`, dan `RouteBoyaEvent.arguments` (jika bertipe `Map`, diredaksi rekursif sebelum dikonversi menjadi `String?`).
* **Urutan Redaksi vs Truncation:**
  * Payload JSON valid dengan ukuran `≤ 5 MiB` (`maxJsonParseCeilingBytes`): redact pada struktur JSON lebih dulu, lalu truncate ke `1 MiB` (boundary UTF-8 valid) bila melebihi batas.
  * Payload `> 5 MiB`, JSON gagal di-parse (termasuk JSON terpotong), `application/x-www-form-urlencoded`, atau raw text: truncate ke `1 MiB` (+ *overlap buffer* kecil di tepi potongan), lalu jalankan **fallback regex redaction**.
* **Fallback Regex (Linear / Anti-ReDoS):** tidak memakai *nested quantifier* / *backtracking* berisiko tinggi agar aman pada teks hingga `32 KiB` maupun `1 MiB`. Mencakup pola `"key": "value"`, `key=value`, `Authorization: Bearer ...`, serta unquoted `key: value` khusus key sensitif untuk format `toString()` Dart/Freezed/Equatable (misal `AuthState(accessToken: ..., password: ...)`). Diterapkan pula pada field teks non-HTTP (`Log.message`, `State.previousState`/`nextState`, `Error.error`/`stackTrace`, dan `Route.arguments` non-`Map`).
* **Guard Rekursi & Konfigurasi (`BoyaRedactionConfig`):**
  * `Set<Object>.identity()` memutus *circular reference* → `[CIRCULAR_REDACTED]`.
  * `maxDepth = 20` membatasi kedalaman nesting → `[MAX_DEPTH_REDACTED]` (tidak membocorkan data mentah di dalam batas).
  * Konfigurasi terpisah: `includeDefaults` (default `true`), `additionalKeys` (`Set<String>`, otomatis dinormalisasi), `regexRules` (`List<BoyaRegexRule>` dengan replacement default `[REDACTED]`), dan `valueTransform` opsional yang dibungkus `try/catch` agar rule kustom yang throw tidak menjatuhkan host app.

### 3.5. Controller, Dual API Design, & `BoyaCompute`

* **`BoyaController` (Interface):** Menangani pencatatan event (`record`, `recordRoute` dengan raw `Object? arguments`, `updateHttp`, `updateHttpWith`, `info`, `warning`, `error`), konfigurasi, akses ke `BoyaStorage`, dan `dispose()` (mendelegasikan ke `storage.dispose()`).
* **`ActiveBoyaController`:** Implementasi aktif yang menjalankan pipeline redaksi dan menulis ke storage.
* **`NoOpBoyaController`:** Implementasi kosong untuk *release mode* (`enabled: false`). Seluruh method langsung `return` tanpa alokasi memori (termasuk `dispose()` no-op).
* **`Boya` (Convenience Singleton):**
  * `Boya.instance` default ke `NoOpBoyaController` sebelum `Boya.init()` dipanggil (aman di unit test & release tanpa `StateError`).
  * `Boya.reset()` memanggil `dispose()` pada controller aktif sebelumnya lalu mengembalikan `Boya.instance` ke `NoOpBoyaController`.

  ```dart
  // Opsi 1: Singleton cepat
  Boya.init(config: BoyaConfig(enabled: kDebugMode));
  Boya.instance.info('App started');
  
  // Opsi 2: Dependency Injection (GetIt / Provider / Riverpod)
  final boya = BoyaController.create(config: BoyaConfig(enabled: kDebugMode));
  ```

* **`BoyaCompute` (di `boya_core`, 100% Pure Dart & Web/Wasm Safe):**
  * Menjalankan redaksi/parsing JSON besar (`> 50 KiB`), pencarian *full-text*, pembentukan tree, serta generasi `cURL` / *Bug Report*.
  * **DILARANG** mengimpor `kIsWeb` dari Flutter SDK di `boya_core`. Gunakan **conditional import** Dart:
    * `if (dart.library.isolate)` → implementasi `Isolate.run(...)` (Mobile & Desktop VM).
    * Default/stub Web & Wasm → *cooperative yield* (`Future<void>.delayed(Duration.zero)`) sebelum/sesudah `jsonDecode` ditambah eksekusi **chunked async** pada traversal JSON tree, pencarian, dan formatter.
  * *Catatan jujur Web/Wasm:* `jsonDecode()` bawaan Dart bersifat sinkron dan tidak dapat dipecah per chunk di browser; `cooperative yield` hanya memberi jeda sebelum/sesudah parse, bukan *parallel offload* penuh.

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
* Saat `!controller.isEnabled`, `BoyaOverlay` langsung mengembalikan `child` tanpa wrapper `Stack`, `Navigator`, maupun `WidgetsBindingObserver`.
* Saat aktif, `BoyaOverlay` merender `Stack` dengan slot `child` **tetap** (tidak pernah di-reparent saat Inspector buka/tutup agar state host & `GoRouter` tidak ter-reset), plus debug `assert` bila terdeteksi `BoyaOverlay` bersarang.
* Saat Inspector dibuka (via tap bubble, `BoyaOverlay.open(context)`, atau `BoyaOverlayController` opsional milik `boya_flutter`), Inspector dirender dalam **dedicated `Navigator`** yang dibungkus `ScaffoldMessenger` (toast/snackbar copy terisolasi), `Theme` (`BoyaTheme.dark()` / `BoyaTheme.light()` mengikuti brightness host dengan override opsional `themeMode`), dan `FocusScope`.
* `child` aplikasi host dibungkus `IgnorePointer` & `ExcludeSemantics` saat Inspector terbuka agar gestur, Tab, dan screen reader tidak tembus ke `ShellRoute` di belakang. `MediaQuery` host (`padding` & `viewInsets`) diteruskan ke `Navigator` terisolasi, sedangkan Floating Bubble disembunyikan selama Inspector terbuka.
* **Android Back & `go_router`:** `BoyaOverlayState` mendaftarkan `WidgetsBindingObserver` sekali di `initState` (sebelum subtree `Router` mount), *short-circuit* `return false` saat Inspector tertutup, dan saat terbuka memanggil `maybePop()` pada Navigator Boya (atau menutup Inspector bila sudah di root Timeline) sambil mengembalikan `true`. Wajib diverifikasi dengan integration test bersama `go_router` + `StatefulShellRoute`; `BoyaBackButtonDispatcher` opsional disiapkan hanya jika Android 14+ predictive back kelak membutuhkannya.
* **Keuntungan:** *Route stack* aplikasi utama tidak terganggu, dan `BoyaRouteObserver` tidak akan mencatat perpindahan layar internal milik Boya.

### 4.2. Manajemen State Internal UI

* Menggunakan `ValueNotifier` dan `ListenableBuilder` / `StreamBuilder` bawaan Flutter.
* **Throttling UI Updates:** Jika terjadi ledakan event (misalnya 50 event dalam 100 ms), stream UI di-*debounce/throttle* setiap `100ms` agar `ListView.builder` tidak melakukan *rebuild* berlebihan.

### 4.3. Penggunaan `BoyaCompute` di UI

`boya_flutter` memakai kembali utilitas `BoyaCompute` dari `boya_core` (lihat Bagian 3.5 — *conditional import* `if (dart.library.isolate)` dengan *cooperative yield* + chunked async untuk Web/Wasm, tanpa perlu logika `kIsWeb` di `boya_core`) untuk:

* *Pretty-print* dan parsing JSON tree besar (`> 50 KiB`).
* Pencarian *full-text* pada payload.
* Pembentukan string `cURL` dan *Bug Report*.

### 4.4. Fitur Bawaan di `boya_flutter`

1. **Unified Timeline Screen:**
   * Filter chip horizontal: `All`, `HTTP`, `Error`, `State`, `Route`, `Log`.
   * Search bar global dengan highlight kata kunci.
   * Badge warna per kategori dan indikator status HTTP (2xx hijau, 3xx biru, 4xx oranye, 5xx merah).
2. **HTTP Detail Screen:**
   * Tab `Overview`, `Request` (*Query Parameters* menampilkan `[REDACTED]` hasil decode dari `url.queryParametersAll`), `Response`.
   * *Collapsible JSON Tree Viewer* dengan tombol *Copy Node* dan *Copy All*, serta tampilan eksplisit untuk `BoyaBodyStatus` (`pending`: *"Redacting payload..."*, `skippedBinary`: MIME + `Content-Length` tanpa *image preview* di MVP, `failed`: pesan ringkas, `isTruncated`: banner peringatan `1 MiB`).
   * Tombol aksi cepat: **Copy as cURL** (selalu dari event teredaksi; tanpa flag `-d` palsu dan disertai komentar `# NOTE: ...` untuk `skippedBinary`/`pending`/`failed`, plus snackbar peringatan saat `pending` dan `# WARNING: ...` di atas payload terpotong) dan **Copy Summary** (via `Clipboard.setData` di MVP `v0.1.0`; *OS Share Sheet* / *Bug Report Bundle* ditunda ke `v0.2.0`).
3. **Built-in `BoyaRouteObserver`:**
   * Turunan `NavigatorObserver` standar Flutter dengan parameter opsional `navigatorScope` (`String?`) dan `trackPopupRoutes` (default `true`, mencatat `PageRoute` & `PopupRoute` dengan `BoyaRouteType`).
   * **Satu instance per `Navigator`:** untuk `go_router` dengan `ShellRoute` / `StatefulShellRoute`, pasang instance `BoyaRouteObserver` terpisah pada root `GoRouter` maupun tiap shell/branch (Flutter melarang satu instance `NavigatorObserver` dipasang ke lebih dari satu `Navigator`).
4. **Built-in Crash & Error Catcher (`BoyaErrorHandler`):**
   * `install(controller)` bersifat **idempoten** (mencegah *double-wrap* saat hot restart/rebuild) dan meneruskan (*chain*) error ke handler sebelumnya (Firebase Crashlytics, Sentry, dll.).
   * `detach()` hanya memulihkan `FlutterError.onError` / `PlatformDispatcher.instance.onError` ke handler sebelumnya jika handler aktif saat ini masih `identical` dengan wrapper Boya; jika sudah dibungkus ulang SDK lain setelah `install()`, wrapper Boya diubah menjadi *pass-through* (dapat diaktifkan kembali saat `install()` dipanggil ulang) tanpa memutus rantai handler lain.

---

## 5. Desain Adapter MVP

### 5.1. `boya_dio` (`BoyaDioInterceptor`)

* Meng-extend `Interceptor` dari package `dio`. Direkomendasikan dipasang **paling akhir** di `dio.interceptors` (setelah interceptor Auth/Retry).
* **Retry & Tracking Durasi:** setiap panggilan `onRequest` selalu membuat `eventId` baru (tidak pernah me-reuse `_boya_id` lama saat retry agar `401 → refresh → 200` tercatat sebagai event terpisah). `options.extra` hanya menyimpan primitif (`'_boya_id'`); `Stopwatch` disimpan lewat `Expando<Stopwatch>` yang dikunci langsung pada instance `RequestOptions` (fallback `max(0, now - shell.timestampUtc)` bila `RequestOptions` di-clone).
* **Klasifikasi Bypass & `FormData`:**
  * `ResponseType.stream` dan request `Stream<List<int>>` → **selalu bypass** (`BoyaBodyStatus.skippedBinary`), jangan pernah subscribe atau *tee* stream asli.
  * `ResponseType.bytes` → `skippedBinary`, *kecuali* `Content-Type` (lowercase, parameter setelah `;` di-strip) eksplisit berbasis teks (`text/*` selain `text/event-stream`, `application/json`, `*+json`, `application/xml`, `*+xml`, `application/x-www-form-urlencoded`).
  * `ResponseType.json` / `ResponseType.plain` → denylist biner (`application/octet-stream`, `video/*`, `audio/*`, `image/*`, `application/pdf`, `application/zip`, `font/*`, `text/event-stream`); header `Content-Type` kosong tetap dicapture sebagai teks/JSON (cap `1 MiB`).
  * `FormData` → metadata saja (`fields` yang sudah diredaksi + daftar `files`: field name, filename, contentType, length) tanpa membaca stream file.
* **Normalisasi Sendable sebelum `Isolate.run`:** sebelum payload `> 50 KiB` dikirim ke `BoyaCompute`, konversi ke primitif / `String` / `Uint8List`. Objek custom yang memiliki method `toJson()` dipanggil secara rekursif (dengan `try/catch`, cycle guard, dan `maxDepth`) mengikuti perilaku `jsonEncode` Dio. Jika tetap tidak *sendable* atau gagal diproses, tandai `BoyaBodyStatus.failed` tanpa memicu crash pada host app.
* **Race Safety Shell `pending` (Simetris `onRequest`, `onResponse`, `onError`):**
  * **`onRequest`:** jika `!controller.isEnabled`, langsung `handler.next(options)`. Jika aktif, panggil `storage.add` secara sinkron (mengunci `sequenceNumber` & `timestampUtc`). Bila request body `> 50 KiB`, simpan shell dengan `requestBody: BoyaPayload.pending()`, jalankan `BoyaCompute`, lalu patch **hanya** `requestBody` via `updateWith` (tanpa menimpa field response jika `onResponse`/`onError` sudah tiba lebih dulu).
  * **`onResponse`:** perbarui ulang `requestHeaders` (teredaksi) dari `response.requestOptions.headers`. Jika `_boya_id` tidak ditemukan (response yatim), buat event baru langsung berstatus completed (`durationMs: null`). Bila response body `> 50 KiB`, lakukan `updateWith` secara sinkron terlebih dahulu untuk mengunci `isCompleted: true`, `statusCode`, `durationMs`, `requestHeaders`, `responseHeaders`, dan `responseBody: BoyaPayload.pending()`, lalu patch **hanya** `responseBody` ke `captured`/`failed` setelah `BoyaCompute` selesai (durasi tetap akurat dan timeline tidak menggantung di *in-flight*).
  * **`onError`:** sama seperti `onResponse` — perbarui ulang `requestHeaders` (teredaksi), tangani event yatim, catat `statusCode`, `errorMessage`, `level: BoyaEventLevel.error`, dan bila error response body `> 50 KiB`, kunci shell `isCompleted: true` + `responseBody: BoyaPayload.pending()` terlebih dahulu lalu patch `responseBody` via `updateWith` setelah `BoyaCompute` selesai.

### 5.2. `boya_bloc` (`BoyaBlocObserver`)

* Meng-extend `BlocObserver` dari package `bloc`.
* Menerima opsi `delegate` (`BlocObserver?`) agar tidak menimpa observer lain yang mungkin sudah dipakai developer.
* Mencatat `onCreate`, `onEvent`, `onChange`, `onTransition`, `onError`, dan `onClose` sebagai `StateBoyaEvent` dengan konfigurasi *toggle* granular (misalnya developer bisa mematikan log `onCreate`/`onClose` jika terlalu ramai).

---

## 6. Strategi Testing, CI/CD & Quality Gates

### 6.1. Target Pengujian

* **`boya_core`:** Minimal **85% unit test coverage** mencakup:
  * Overflow `maxCapacity`, delta `maxTotalBytes` dengan proteksi `protectedId`, urutan oldest-first, `update`/`updateWith` pasca-evict, serta keamanan `dispose()` pada `InMemoryRingBufferStorage`.
  * Akurasi `BoyaRedactor` pada nested JSON, header *case-insensitive*/normalized, URL userinfo & query params, `RouteBoyaEvent.arguments` (`Map` & non-`Map`), urutan redaksi vs truncation (`5 MiB` ceiling), `maxDepth`/cycle guard, dan fallback regex anti-ReDoS termasuk format `toString()` Dart/Freezed/Equatable.
  * `BoyaBodyStatus` (`pending`/`captured`/`skippedBinary`/`failed`), truncation boundary UTF-8 `1 MiB`, dan binary bypass pada `BoyaPayload`.
  * `BoyaCompute` (jalur `dart.library.isolate` dan stub fallback) serta `NoOpBoyaController` / `Boya.reset()`.
* **`boya_dio` & `boya_bloc`:** Unit test menggunakan mock adapter (`HttpClientAdapter` untuk Dio, `Cubit`/`Bloc` sederhana untuk BLoC), termasuk race safety shell `pending` pada `onRequest`/`onResponse`/`onError` `> 50 KiB`, normalisasi `toJson()`, retry dengan `eventId` baru, `Expando<Stopwatch>` & cloned `RequestOptions`, orphan response/error, `FormData` metadata, serta bypass `ResponseType.stream`/`bytes`/binary.
* **`boya_flutter`:** Widget & integration test untuk `BoyaOverlay` (termasuk tombol Back bersama `go_router` + `StatefulShellRoute`), `BoyaRouteObserver` (`navigatorScope` & `PopupRoute`), `BoyaErrorHandler` (idempoten & safe `detach()` chaining), filter `UnifiedTimeline`, `Copy as cURL` (body pending/truncated/skipped), dan rendering `JsonTreeViewer`.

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