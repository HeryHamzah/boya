# DESIGN.md — Boya UI/UX Design Guide (`boya_flutter`)

Dokumen ini adalah panduan desain antarmuka untuk **Boya** (`boya_flutter`). Tujuannya adalah memastikan UI Inspector terasa seperti *developer tool* profesional (setara Chrome DevTools / Charles Proxy / Alice), **bukan** aplikasi konsumen dengan kartu besar dan ruang kosong berlebihan.

---

## 1. Filosofi Desain

1. **High Information Density (Compact First):** Developer perlu memindai puluhan event dalam satu layar. Gunakan *padding* ringkas (`8px`–`12px`), tinggi baris kompak, dan hindari *elevated card* besar yang boros tempat.
2. **Scannability over Decoration:** Gunakan warna semantik, tipografi *monospace* untuk data teknis, dan *badge* status yang kontras agar anomali (error 500, crash, request lambat) langsung terlihat dalam 1 detik.
3. **Material 3 Adaptive (Dark-First):** Mendukung tema **Dark Mode** dan **Light Mode** secara penuh. Default Inspector mengikuti `Theme.of(context).brightness` aplikasi host dengan token warna `BoyaTheme.dark()` / `BoyaTheme.light()` tersendiri (dapat di-override via `themeMode`), dengan optimasi keterbacaan tinggi pada Dark Mode.
4. **Zero Host-App Pollution:** UI Boya berjalan di dalam `Stack` tetap dengan `Navigator`, `ScaffoldMessenger`, dan `FocusScope` terisolasi (`IgnorePointer` & `ExcludeSemantics` pada `child` host saat Inspector terbuka) agar tidak memengaruhi tema, *route stack*, interaksi, maupun performa aplikasi host.

---

## 2. Tipografi & Token Warna

### 2.1. Tipografi

* **UI Labels, Tabs, Buttons:** Font sistem default (`Theme.of(context).textTheme`) dengan skala ringkas (`12sp`–`14sp`).
* **Technical Data (URL, JSON, Headers, Timestamps, Stack Trace, cURL):** Wajib menggunakan font **Monospace** (`fontFamily: 'monospace'`, `fontSize: 12`, `height: 1.4`) dengan fitur *tabular figures* (`FontFeature.tabularFigures()`) agar angka milidetik dan status code sejajar rapi secara vertikal.

### 2.2. Token Warna Semantik

#### Status HTTP

| Kategori | Status Code | Dark Mode Token | Light Mode Token |
| :--- | :--- | :--- | :--- |
| **Success** | `200`–`299` | `#4ADE80` (Green 400) | `#15803D` (Green 700) |
| **Redirect** | `300`–`399` | `#60A5FA` (Blue 400) | `#1D4ED8` (Blue 700) |
| **Client Error** | `400`–`499` | `#FBBF24` (Amber 400) | `#B45309` (Amber 700) |
| **Server / Net Error** | `500`–`599`, Timeout | `#F87171` (Red 400) | `#B91C1C` (Red 700) |
| **Pending** | In-Flight | `#94A3B8` (Slate 400) | `#475569` (Slate 600) |

#### Kategori Event (Unified Timeline)

| Kategori | Aksen Warna | Ikon (Material Symbols) |
| :--- | :--- | :--- |
| **HTTP** | Cyan / Blue (`#38BDF8`) | `http` / `swap_vert` |
| **Error / Crash** | Red (`#F87171`) | `bug_report` / `error_outline` |
| **State (BLoC/Riverpod)** | Purple (`#C084FC`) | `bolt` / `account_tree` |
| **Route / Navigation** | Teal (`#2DD4BF`) | `alt_route` / `navigation` |
| **Custom Log** | Slate / Amber (`#94A3B8`) | `terminal` / `notes` |

---

## 3. Spesifikasi Komponen Utama

### 3.1. Floating Draggable Bubble (`BoyaOverlay`)

* **Ukuran & Bentuk:** Lingkaran kompak `48x48dp` dengan sudut membulat penuh, bayangan halus, dan latar belakang semi-transparan (`opacity: 0.85`) saat *idle* agar tidak menghalangi UI aplikasi host.
* **Interaksi:**
  * *Drag & Drop:* Bebas digeser ke seluruh layar dengan *snap-to-edge* otomatis ke sisi kiri atau kanan terdekat saat dilepas.
  * *Safe Area:* Selalu menghormati `MediaQuery.padding` (notch, status bar, home indicator).
  * *Tap:* Membuka layar Inspector di dalam *dedicated `Navigator`* (bubble disembunyikan otomatis selama Inspector terbuka agar tidak menutupi *top bar*).
* **Indikator Notifikasi:** Tampilkan *mini badge* merah di sudut kanan atas bubble jika terdapat `ErrorBoyaEvent` atau HTTP `5xx` yang belum dilihat.
* **Keyboard & Insets:** `MediaQuery` host (`padding` dan `viewInsets`) diteruskan ke *dedicated `Navigator`* agar search bar tidak tertutup keyboard.

### 3.2. Layar Unified Timeline (Beranda Inspector)

Struktur layout dari atas ke bawah:

1. **Top App Bar (Compact, `48dp`):**
   * Judul `Boya` + indikator jumlah event (misal `142/500`).
   * Aksi cepat: **Search Toggle**, **Copy Summary** (via `Clipboard.setData`; *OS Share Sheet* / *Bug Report Bundle* ditunda ke `v0.2.0`), **Clear All** (dengan dialog konfirmasi singkat), dan **Close (`X`)**.
2. **Search & Filter Bar (Sticky):**
   * *Search field* inline (muncul saat toggle aktif) dengan *debounce* `150ms`.
   * *Horizontal Filter Chips* yang bisa di-scroll: `All`, `HTTP`, `Error`, `State`, `Route`, `Log`. Chip aktif memiliki latar belakang kontras dengan jumlah item di dalamnya.
3. **Event List (`ListView.builder`):**
   * **Garis Aksen Kiri (`3dp`):** Mewakili warna kategori event.
   * **Layout 2 Baris Padat per Item:**
     * *Baris 1:* `[Badge Kategori / Method + Status]` + `[Judul/Path URL/Nama BLoC]` (ellipsis jika panjang).
     * *Baris 2:* `[Timestamp HH:mm:ss.SSS]` • `[Durasi ms]` • `[Ukuran Payload]` atau ringkasan singkat (misal `CounterInitial → CounterLoaded`).
   * **Penanda Anomali:** Request lambat (> threshold) diberi ikon jam kecil berwarna amber; request pending menampilkan indikator *loading* mini.

### 3.3. Layar Detail HTTP (`HttpDetailScreen`)

* **Header Ringkasan (Sticky):**
  * Badge `METHOD` + `Status Code` + `Duration` + `Payload Size`.
  * URL lengkap dalam teks *selectable monospace* (maksimal 2 baris, tap untuk expand/copy).
* **Quick Action Bar:**
  * Tombol kompak: **Copy cURL**, **Copy URL**, **Copy Summary** (via `Clipboard.setData`).
  * Perilaku **Copy cURL** (selalu dari event teredaksi): jika `requestBody` berstatus `pending`, `skippedBinary`, atau `failed`, **jangan** sertakan flag `-d` palsu (sisipkan komentar `# NOTE: ...` dan tampilkan snackbar peringatan untuk `pending`); jika `isTruncated == true`, sisipkan komentar `# WARNING: ...` di atas perintah sebelum potongan body.
* **Tab Bar (3 Tab):**
  1. **`Overview`:** Metadata lengkap (URL, Method, Status, Waktu mulai/selesai, Durasi, Ukuran Request/Response, Error Message jika gagal).
  2. **`Request`:** Bagian lipat (*collapsible*) untuk *Query Parameters* (diturunkan dari `url.queryParametersAll` dengan nilai `[REDACTED]` sudah di-decode agar tidak tampil `%5BREDACTED%5D`), *Headers* (dengan highlight `[REDACTED]` berwarna abu-abu miring), dan *Body*.
  3. **`Response`:** Bagian lipat untuk *Headers* dan *Body*.

### 3.4. Collapsible JSON Tree Viewer (`BoyaJsonViewer`)

* **Mode Tampilan:** Sediakan toggle cepat antara **Tree View** (default) dan **Raw Text**.
* **Syntax Highlighting:**
  * *Keys:* Biru/Cyan terang.
  * *Strings:* Hijau.
  * *Numbers:* Oranye/Amber.
  * *Booleans / Null:* Ungu/Miring.
* **Interaksi:**
  * Tap pada node Object `{...}` atau Array `[...]` untuk *expand/collapse* dengan indikator jumlah properti/item (misal `{ 12 keys }`, `[ 25 items ]`).
  * *Long-press* atau ikon copy kecil pada node untuk menyalin nilai node tersebut ke clipboard.
* **Edge Case Banners (`BoyaBodyStatus`):**
  * Jika `status == pending`: Tampilkan indikator progres ringkas *"Redacting payload..."* (tidak menampilkan *"No body"*).
  * Jika `status == failed`: Tampilkan banner error ringkas beserta alasan kegagalan normalisasi/pemrosesan tanpa crash.
  * Jika `isTruncated == true`: Tampilkan *warning banner* kuning di atas body: *"Payload terpotong (menampilkan 1 MiB dari total X MiB)"*.
  * Jika `status == skippedBinary`: Tampilkan placeholder informatif dengan tipe MIME dan ukuran `Content-Length` (jika tersedia) tanpa merender data biner mentah. (*Image preview* opt-in untuk `image/*` dijadwalkan pada `v0.2.0`.)

### 3.5. Layar Detail Non-HTTP

* **Error / Crash Detail:** Ringkasan pesan error di bagian atas, tag sumber (`FlutterError`, `PlatformDispatcher`, `Manual`), diikuti blok *Stack Trace* dalam `SelectionArea` monospace dengan scroll horizontal/vertikal dan tombol **Copy Stack Trace**.
* **State Detail (BLoC / Riverpod):** Menampilkan nama Target (`AuthBloc`), nama Event pemicu (jika ada), serta dua blok bertumpuk (atau berdampingan di layar lebar) untuk **Previous State** dan **Next State**.
* **Route Detail:** Menampilkan aksi (`PUSH`, `POP`, `REPLACE`, `REMOVE`), badge `routeType` (`PAGE`, `POPUP`, `OTHER`), `navigatorScope` (jika diisi, misalnya pada `StatefulShellBranch`), transisi visual `PreviousRoute → CurrentRoute`, serta *arguments* teredaksi (batas `32 KiB`) jika tersedia.

---

## 4. Responsivitas Lintas Platform

| Breakpoint | Layout Strategy |
| :--- | :--- |
| **Mobile (`< 720dp`)** | *Single-pane*: Layar Unified Timeline penuh; tap item melakukan push ke layar Detail di dalam *dedicated Navigator*. |
| **Tablet / Desktop / Web (`>= 720dp`)** | *Master-Detail Split View*: Panel kiri (`380dp`–`420dp`) menampilkan Unified Timeline, panel kanan menampilkan Detail Event yang dipilih secara *real-time*. |

---

## 5. Guardrails Performa & Aksesibilitas UI

* **Throttling Stream:** Pembaruan daftar pada Unified Timeline wajib di-*throttle* (`~100ms`) agar ledakan event tidak menyebabkan *jank*.
* **Lazy Rendering:** Seluruh daftar event dan node JSON yang panjang wajib menggunakan *lazy builder* (`ListView.builder` / `SliverList`) — dilarang merender ratusan node JSON sekaligus di dalam `Column` biasa.
* **Selectable Text:** Seluruh data teknis (URL, Headers, Raw Body, Stack Trace) wajib dibungkus `SelectionArea` agar developer dapat menyalin teks sebagian dengan mudah di Mobile maupun Desktop/Web.
* **Isolate Parsing:** Parsing/redaksi string JSON ke struktur tree untuk `BoyaJsonViewer` pada payload `> 50 KiB` wajib melalui `BoyaCompute` (`boya_core`, menggunakan *conditional import* `if (dart.library.isolate)` — `Isolate.run` di Mobile/Desktop dan *cooperative yield* + chunked async di Web/Wasm).