---
name: dart-package-standards
description: "Enforces pub.dev 160/160 pub points standards, strict barrel exports, dartdoc coverage, pubspec metadata, and pana verification for every Dart and Flutter package in the Boya monorepo."
---

# Dart Package Standards (Target: 160/160 Pub Points)

Gunakan skill ini setiap kali membuat package baru, memodifikasi public API, atau melakukan audit kesiapan rilis pada package di dalam monorepo **Boya** (`packages/boya_*`).

## 1. Struktur Direktori & Barrel Exports Ketat

Setiap package di `packages/<package_name>/` wajib mematuhi struktur berikut:

```text
packages/<package_name>/
├── lib/
│   ├── <package_name>.dart     # Satu-satunya entry point publik (barrel file)
│   └── src/                    # Seluruh detail implementasi internal
├── test/                       # Unit & widget tests
├── example/                    # Minimal 1 contoh kode yang valid & bisa dianalisis
├── pubspec.yaml
├── README.md
├── CHANGELOG.md
└── LICENSE
```

### Aturan Ekspor

* **DILARANG** meletakkan file implementasi langsung di `lib/` selain barrel file utama `lib/<package_name>.dart`.
* **DILARANG** mengimpor file `package:*/src/*` dari package lain (termasuk antar package di dalam monorepo Boya).
* Gunakan `show` / `hide` pada `export` jika diperlukan agar simbol internal atau helper tidak sengaja bocor ke public API.

## 2. Standar Metadata `pubspec.yaml`

Agar lolos audit `pana` dan mendapatkan skor penuh di `pub.dev`:

1. **`name`**: Lowercase snake_case (`boya_core`, `boya_flutter`, `boya_dio`, `boya_bloc`).
2. **`description`**: Wajib **60–180 karakter**, deskriptif, diawali huruf kapital, diakhiri titik, tanpa kata promosi berlebihan.
3. **`version`**: Mengikuti Semantic Versioning (`0.1.0`).
4. **`resolution: workspace`**: Wajib ada di setiap package monorepo agar terintegrasi dengan Dart Pub Workspaces.
5. **Tautan Wajib**: Sertakan `repository`, `issue_tracker`, dan `homepage` (mengarah ke URL GitHub monorepo yang valid).
6. **`topics`**: Sertakan 3–5 topik relevan (misal: `['flutter', 'http-inspector', 'logger', 'debugging', 'devtools']`).
7. **`environment`**:
   * Pure Dart (`boya_core`): `sdk: ^3.6.0`
   * Flutter (`boya_flutter`): `sdk: ^3.6.0` dan `flutter: '>=3.27.0'`
8. **Disiplin Dependency**:
   * Gunakan *caret syntax* (`^`) dengan batas versi atas yang sehat agar skor *"Support up-to-date dependencies"* penuh.
   * Pastikan tidak ada dependency yang tidak terpakai (*unused dependencies*) atau dependency yang seharusnya masuk `dev_dependencies`.

## 3. Dokumentasi (`dartdoc` & Markdown)

`pana` mensyaratkan minimal 20% elemen publik terdokumentasi untuk poin dasar, tetapi standar Boya adalah **100% public API terdokumentasi**:

* Setiap `class`, `sealed class`, `enum`, `mixin`, `typedef`, `extension`, method publik, dan properti publik wajib memiliki komentar `///`.
* Gunakan backticks (`` ` ``) untuk merujuk simbol kode dan tanda kurung siku (`[BoyaController]`) untuk referensi silang antar simbol Dart yang valid (hindari *broken doc references*).
* **`README.md`**: Wajib memuat ringkasan singkat, daftar fitur, cara instalasi (`pubspec.yaml`), dan potongan kode *Quick Start* yang valid.
* **`CHANGELOG.md`**: Wajib mengikuti format standar `## 0.1.0` diikuti daftar perubahan (bullet points).
* **`LICENSE`**: Wajib berisi teks lisensi OSI-approved lengkap (misal MIT atau BSD-3-Clause), bukan sekadar nama lisensi.
* **`example/`**: Wajib memiliki file contoh (misal `example/main.dart` atau `example/boya_core_example.dart`) yang lolos `dart analyze`.

## 4. Static Analysis, Formatting & Kompatibilitas Platform

* **Shared Lint Rules**: Setiap package wajib menyertakan `analysis_options.yaml` yang meng-`include` aturan ketat dari root workspace (berbasis `package:lints/recommended.yaml` atau `package:flutter_lints/flutter.yaml` + aturan tambahan seperti `public_member_api_docs`, `prefer_const_constructors`, `avoid_print`).
* **Zero Diagnostics**: Tidak boleh ada `error`, `warning`, atau `info` saat menjalankan `dart analyze --fatal-infos`.
* **Formatting**: 100% file `.dart` wajib terformat standar `dart format`.
* **Platform Support (Web & Desktop Safe)**:
  * `boya_core` tidak boleh mengimpor `dart:io` secara langsung di kode lintas platform tanpa *conditional import* agar tetap terdeteksi mendukung **Android, iOS, Linux, macOS, Windows, dan Web** di `pub.dev`.
  * Di `boya_flutter`, setiap penggunaan `Isolate.run` wajib memiliki guard `kIsWeb`.

## 5. Checklist Verifikasi Wajib (Run Before Done)

Setiap kali skill ini aktif, jalankan perintah berikut pada package yang dimodifikasi dan pastikan **semuanya lulus tanpa error**:

```bash
# 1. Cek format kode
dart format --output=none --set-exit-if-changed packages/<package_name>

# 2. Cek static analysis ketat
dart analyze --fatal-infos packages/<package_name>

# 3. Jalankan seluruh test
dart test packages/<package_name>   # atau `flutter test` untuk package Flutter

# 4. Dry-run publikasi ke pub.dev
cd packages/<package_name> && dart pub publish --dry-run

# 5. Audit skor pub points secara lokal dengan pana
pana --project-root . --exit-code-threshold 0 packages/<package_name>
```

### Kriteria Lulus Audit `pana`

* **Follow Dart file conventions:** Penuh (30/30)
* **Provide documentation:** Penuh (20/20)
* **Platform support:** Penuh (20/20) — mendukung 6 platform (termasuk Web)
* **Pass static analysis:** Penuh (50/50)
* **Support up-to-date dependencies:** Penuh (40/40)
* **Total Target:** **160/160 pub points**