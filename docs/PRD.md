# Product Requirements Document (PRD)

**Nama Produk:** Boya\
**Kategori:** Flutter Package / In-App Observability & Debugging Suite\
**Status:** Draft v1.0

---

## 1. Ringkasan Eksekutif & Visi

**Boya** adalah paket *in-app observability* dan *debugging* untuk Flutter yang menggabungkan kedalaman **HTTP Inspector** (setara `alice`) dengan **Unified Event Logger** untuk memantau *crash*, *exception*, navigasi (*route observer*), dan perubahan *state* BLoC/Riverpod (setara `talker_flutter`).

**Visi Produk:**\
Menjadi *single source of truth* untuk *debugging* di dalam aplikasi Flutter melalui satu **Unified Timeline** yang saling terhubung, tanpa membebani performa UI (*frame drop*) maupun *dependency tree* proyek.

---

## 2. Latar Belakang & Masalah (Problem Statement)

Saat ini, tim pengembang Flutter menghadapi tiga kendala utama saat melakukan *debugging* di perangkat fisik atau build QA/Staging:

1. **Fragmentasi Tool:** Menggunakan `alice` untuk HTTP dan `talker` untuk log/state menghasilkan dua *floating button*, dua layar inspeksi terpisah, dan konsumsi memori ganda.
2. **Hilangnya Konteks Kronologis:** Ketika QA melaporkan *"API error 500"* atau *"layar nge-freeze"*, developer kesulitan melacak urutan kejadian sebelumnya (Halaman apa yang dibuka → State apa yang berubah → Request apa yang dikirim → Exception apa yang muncul).
3. **Dependency Bloat:** Banyak package *all-in-one* memaksa proyek mengunduh dependency yang tidak digunakan (misalnya memaksa instal `dio` padahal proyek memakai `http`, atau instal `riverpod` padahal proyek memakai `bloc`).

---

## 3. Target Pengguna (User Personas)

| Persona | Kebutuhan Utama | Pain Point Saat Ini |
| :--- | :--- | :--- |
| **Flutter Developer** | Debug cepat di perangkat fisik tanpa selalu terhubung ke DevTools; setup awal < 5 menit. | Harus bolak-balik terminal IDE dan HP; sulit mengorelasikan *state change* dengan *network call*. |
| **QA Engineer** | Reproduksi bug pada build staging/QA dan mengirim laporan lengkap ke developer. | Sulit mengekspor payload API, perintah `cURL`, dan *stack trace* crash sekaligus dalam satu laporan. |
| **Tech Lead / Architect** | Memastikan tool debug aman (tidak membocorkan token) dan **nol overhead** di build produksi (*release mode*). | Khawatir library debug tertinggal di *release build* atau menyebabkan *jank* saat memproses JSON berukuran besar. |

---

## 4. Strategi Arsitektur Modular (Monorepo)

Untuk mencegah *dependency bloat*, Boya dirancang sebagai ekosistem modular dalam satu monorepo (dikelola dengan Melos):

* **`boya_core`**: Engine penyimpanan log (*Ring Buffer*), sistem *auto-redaction*, kontrak *interface* adapter, dan *event stream*. *Zero third-party dependencies*.
* **`boya_flutter`**: UI In-App Inspector (Floating Bubble, Unified Timeline, JSON Tree Viewer, Route Observer bawaan). *(Shake Detector dipisah ke paket `boya_shake` di Fase 2 / `v0.2.0`.)*
* **`boya_dio`**: Adapter *interceptor* khusus untuk `Dio`.
* **`boya_http`**: Adapter *client wrapper* khusus untuk package `http`.
* **`boya_bloc`**: Adapter `BlocObserver` untuk BLoC dan Cubit.
* **`boya_riverpod`**: Adapter `ProviderObserver` untuk Riverpod.

---

## 5. Ruang Lingkup Fitur (Functional Requirements)

### 5.1. Unified Timeline (Killer Feature)

* **Kronologi Terpadu:** Menampilkan seluruh *event* (HTTP, Crash/Error, State, Route, Custom Log) dalam satu aliran waktu berurutan hingga presisi milidetik.
* **Filter & Pencarian Global:** Filter cepat berdasarkan kategori (`HTTP`, `Error`, `State`, `Route`, `Log`), *status code*, level keparahan, dan pencarian kata kunci di seluruh *event*.
* **Visual Correlation:** Penandaan warna yang konsisten per kategori agar alur kejadian mudah dipindai secara visual.

### 5.2. Advanced HTTP Inspector (Setara `alice`)

* **Inspeksi Detail:** Menampilkan *Method*, *URL*, *Status Code*, *Duration*, *Payload Size*, *Request/Response Headers*, *Query Parameters*, dan *Body*.
* **Smart Body Viewer:** *Collapsible JSON/XML Tree Viewer* dengan *syntax highlighting* dan *raw text fallback*. (*Image preview* opt-in via `captureImages` dijadwalkan pada Fase 2 / `v0.2.0`.)
* **Aksi Developer:**
  * **Copy as cURL:** Menghasilkan perintah `cURL` siap eksekusi di terminal.
  * **Request Replay:** Mengirim ulang request langsung dari UI inspector.
  * **Export HAR / TXT:** Mengekspor satu atau seluruh sesi HTTP untuk dibagikan ke tim backend.
* **Deteksi Anomali Jaringan:** Indikator otomatis untuk request lambat (*configurable threshold*) dan deteksi *duplicate request* (N+1) dalam rentang waktu singkat.

### 5.3. Unified Logger & Observers (Setara `talker`)

* **Crash & Exception Catcher:** Menangkap `FlutterError.onError`, `PlatformDispatcher.instance.onError`, dan blok `try-catch` manual lengkap dengan *stack trace* yang mudah disalin.
* **Navigation / Route Observer:** Mencatat perpindahan halaman (`push`, `pop`, `replace`, `remove`) beserta tipe rute (`page`, `popup`, `other`), nama rute, `navigatorScope` opsional, dan argumen/parameter (teredaksi). Mendukung `Navigator` standar dan `go_router` (termasuk `ShellRoute`/`StatefulShellBranch` dengan satu instance observer per `Navigator`).
* **State Management Observer:**
  * **BLoC/Cubit:** Mencatat `onCreate`, `onEvent`, `onChange`/`onTransition`, dan `onError` beserta perbandingan (*diff*) state sebelum dan sesudah.
  * **Riverpod:** Mencatat `didAddProvider`, `didUpdateProvider`, `didDisposeProvider`, dan `providerDidFail`.
* **Custom App Logger:** API sederhana (`Boya.info()`, `warning()`, `error()`, `debug()`) yang mencetak log rapi ke konsol IDE sekaligus menyimpannya ke UI Inspector.

### 5.4. In-App UI, Trigger & QA Sharing

* **Multi-Trigger:** Dapat dibuka melalui *Floating Draggable Bubble*, pemanggilan manual (`BoyaOverlay.open(context)` / `BoyaOverlayController`), dan — pada Fase 2 (`v0.2.0`, paket terpisah `boya_shake`) — gestur *Shake Device*.
* **One-Tap Bug Report Bundle:** Satu tombol untuk membungkus ringkasan sesi (Info Device/OS/App Version + 50 *event* terakhir + detail Crash/HTTP) ke format Markdown/JSON dan membagikannya lewat *Share Sheet* OS.

---

## 6. Kebutuhan Non-Fungsional (Non-Functional Requirements)

| Aspek | Target Spesifikasi |
| :--- | :--- |
| **Performa & UI Thread** | Parsing/redaksi JSON berukuran besar (`> 50 KiB`) dan *formatting* dijalankan via `BoyaCompute` (`Isolate.run` via *conditional import* `if (dart.library.isolate)` di `boya_core` agar 100% pure Dart & aman untuk Web/Wasm; di browser memakai *cooperative yield* + chunked async karena `jsonDecode` Dart bersifat sinkron). |
| **Manajemen Memori** | Menggunakan FIFO *Ring Buffer* dengan batas hybrid (default: `500` event **dan** `maxTotalBytes = 16 MiB`, batas body `1 MiB` terpisah untuk request & response pada boundary UTF-8 valid, serta batas `32 KiB` per field teks non-HTTP) untuk mencegah *Out of Memory (OOM)*. |
| **Keamanan & Privasi** | *Auto-redaction* *pre-storage* dengan *normalized exact match* untuk header/query/JSON/metadata/`Route.arguments` (`Map`) (`authorization`, `cookie`, `set-cookie`, `x-api-key`, `api-key`, `proxy-authorization`, `password`, `token`, `access-token`, `refresh-token`, `id-token`, `secret`, `client-secret`, `credit-card`, `card-number`, `cvv`, `ssn`), URL *userinfo*, serta fallback regex anti-ReDoS (termasuk format `toString()` Dart/Freezed/Equatable) dan dukungan kustomisasi `BoyaRedactionConfig`. |
| **Release-Mode Inertness** | Flag `enabled: kDebugMode` (default) menjadikan seluruh *interceptor* dan *observer* bersifat *no-op* di mode release sehingga aman dari kebocoran data dan minim *overhead*. |
| **Lintas Platform** | UI responsif (Material 3, Dark & Light Mode) dan berjalan penuh di Android, iOS, macOS, Windows, Linux, serta Web. |

---

## 7. Developer Experience (DX) & Alur Integrasi

Target integrasi awal untuk developer baru adalah **kurang dari 5 menit** dengan API yang deklaratif:

1. Inisialisasi `Boya` di `main.dart` (dengan `enabled: kDebugMode`).
2. Pasang `BoyaDioInterceptor()` pada instance Dio.
3. Pasang `BoyaBlocObserver()` pada `Bloc.observer` (atau `BoyaRiverpodObserver()` pada `ProviderScope`).
4. Pasang `BoyaRouteObserver()` pada `MaterialApp` / `GoRouter` dan bungkus root widget dengan `BoyaOverlay`.

---

## 8. Roadmap Pengembangan (Phased Rollout)

### Fase 1 — MVP (`v0.1.0`)

* Rilis paket inti: `boya_core`, `boya_flutter`, `boya_dio`, `boya_bloc`.
* Fitur: Unified Timeline, JSON Tree Viewer, Copy as cURL, Crash Catcher, Route Observer, Floating Bubble, dan Auto-Redaction.

### Fase 2 — Ekspansi Ekosistem (`v0.2.0`)

* Rilis adapter tambahan: `boya_http`, `boya_riverpod`, `boya_shake`, dan dukungan lanjutan `go_router`.
* Fitur: *Image preview* opt-in (`captureImages`), Request Replay, Export HAR, Shake Detector, dan *One-Tap Bug Report Bundle*.

### Fase 3 — Polish & Stabilitas (`v1.0.0`)

* Fitur lanjutan: Deteksi duplikat request (N+1), *Side-by-side Request Diff*, kustomisasi tema Material 3, dan dokumentasi interaktif lengkap.

---

## 9. Metrik Kesuksesan (Success Metrics)

* **Kualitas Paket:** Mencapai skor **160/160 pub points** di `pub.dev` dengan *unit test coverage* minimal 80% pada `boya_core`.
* **Kecepatan Integrasi:** Developer dapat mengintegrasikan HTTP + State + Route Observer dalam **< 5 menit** hanya mengikuti `README.md`.
* **Performa:** Tidak ada *frame drop* (> 16ms) saat memproses payload JSON 500 KB di perangkat kelas menengah.

---

## 10. Risiko & Mitigasi

* **Risiko:** Payload *streaming* (SSE / download file besar) membuat aplikasi kehabisan memori.\
  **Mitigasi:** Membatasi buffer inspeksi maksimal `1 MiB` per body (dan `16 MiB` total memori storage) serta melewati (*bypass*) inspeksi body untuk `ResponseType.stream`, `Stream<List<int>>`, dan tipe konten biner (termasuk `image/*` di MVP `v0.1.0`) tanpa menahan *stream* asli.
* **Risiko:** Konflik versi dependency antar adapter (`dio`, `bloc`, `riverpod`).\
  **Mitigasi:** Arsitektur monorepo modular dengan *version constraint* yang longgar pada paket adapter dan *CI matrix testing* otomatis di GitHub Actions.