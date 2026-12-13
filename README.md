# CleanMac

Aplikasi macOS (SwiftUI) untuk mendeteksi cache dan file proyek yang sudah tidak
dipakai, lalu membersihkannya dengan aman. Tampilan dibuat mirip Finder: sidebar
kategori, tabel dengan kolom yang bisa diklik untuk sorting, toolbar, dan status
bar di bawah.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) ![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange) ![Lisensi](https://img.shields.io/badge/lisensi-MIT-green)

<p align="center">
  <img src="docs/screenshots/main.png" width="900" alt="Daftar rekomendasi CleanMac dengan sidebar kategori dan tabel yang bisa diurutkan">
</p>

<p align="center"><em>Semua nama proyek dan file di screenshot adalah data dummy.</em></p>

## Fitur

- **Artefak proyek** — `node_modules`, Flutter `build`, `.dart_tool`, `.next`,
  Rust `target`, SwiftPM `.build`, CocoaPods `Pods`, Composer `vendor`,
  Python `venv`, dan banyak lagi. Akar folder proyek bisa diatur.
- **Xcode & Simulator** — DerivedData per proyek, Archives, iOS DeviceSupport,
  simulator caches, SwiftUI Previews, dan simulator yang sudah tidak tersedia.
- **Cache package manager** — npm, Yarn, pnpm, Bun, pub/Dart, Gradle, CocoaPods,
  SwiftPM, Cargo, Go, Homebrew, dan log aplikasi.
- **Cache aplikasi** — cache besar (>200 MB) di `~/Library/Caches`.
- **Docker** — container berhenti, image tidak terpakai, volume, dan build cache
  (ukuran reclaimable diambil dari `docker system df`).
- **File besar & lama** — file >300 MB yang tidak diubah >45 hari di Desktop,
  Downloads, dan Movies.
- **Trash** — kosongkan Trash langsung dari app.
- **Sorting ala Finder** — klik header **Nama**, **Tanggal Diubah**, atau
  **Ukuran** untuk sorting; klik lagi untuk membalik urutan.
- **Pilih dengan checkbox** — item "Aman" bisa dipilih otomatis lewat
  Pengaturan. Aksi "Pilih semua yang aman", "Pilih semua yang terlihat", dan
  "Batalkan" tersedia, plus keyboard: panah atas/bawah untuk berpindah baris,
  Space untuk memilih, ⌘A untuk memilih semua.
- **Hasil pemindaian di-cache** — daftar terakhir langsung tampil saat app
  dibuka, lalu diperbarui di latar belakang tanpa mengosongkan layar.
- **Pemindaian bisa dihentikan** — tombol ✕ di toolbar atau ⌘. menghentikan
  semua proses `du`/`find` yang sedang berjalan.
- **Auto start** — opsi **Jalankan CleanMac saat login** hanya ada di
  **Pengaturan** (⌘,). App menulis LaunchAgent di
  `~/Library/LaunchAgents/com.bayu.cleanmac.loginitem.plist`.
- **Keluar dengan konfirmasi** — menutup jendela atau menekan ⌘Q menampilkan
  dialog konfirmasi. Setelah dikonfirmasi app benar-benar berhenti: tidak ada
  proses background dan tidak ada ikon di menu bar. Pilih **Batal** untuk tetap
  membuka app.
- **Aman secara default** — item dipindahkan ke **Trash**, bukan dihapus
  permanen. Banner hasil menawarkan **Kosongkan Trash** karena ruang disk baru
  benar-benar bebas setelah Trash dikosongkan.
- **Lokal sepenuhnya** — tidak ada network request, telemetry, atau upload.

## Tampilan

<p align="center">
  <img src="docs/screenshots/confirm.png" width="820" alt="Konfirmasi pembersihan dengan ringkasan per kategori">
</p>

<p align="center"><em>Ringkasan sebelum item dipindahkan ke Trash.</em></p>

## Build & Jalankan

Butuh Xcode 15+ / Swift 5.9+ (dites di macOS 27 dengan Xcode 27 / Swift 6.4).

```bash
./build.sh run       # build release universal + bundle .app + buka
./build.sh           # build saja -> build/CleanMac.app
./build.sh install   # salin ke /Applications lalu buka
swift test           # unit test (path safety, sorting, snapshot, report)

UNIVERSAL=0 ./build.sh                       # arm64 saja, lebih cepat
VERSION=1.2.3 BUILD_NUMBER=7 ./build.sh      # stamp versi bundle
```

Build default menghasilkan binary universal (arm64 + x86_64). Semua build dan
test dijalankan lokal; repo ini tidak memakai GitHub Actions.

Bisa juga langsung dari SwiftPM untuk pengembangan:

```bash
swift run
```

> Catatan: auto start hanya bisa diaktifkan saat app berjalan dari bundle `.app`
> (`./build.sh run` atau `./build.sh install`), karena LaunchAgent membutuhkan
> path bundle yang stabil.

## Cara pakai

1. Buka app — pemindaian berjalan otomatis (bisa dimatikan di Pengaturan).
2. Pilih kategori di sidebar atau lihat **Semua Rekomendasi**.
3. Klik baris (atau checkbox) untuk memilih item. Header **Ukuran** mengurutkan
   dari yang terbesar.
4. Klik **Bersihkan …** di toolbar, periksa ringkasan (termasuk nama item), lalu
   konfirmasi.
5. Item dipindahkan ke Trash. Banner hasil membedakan ukuran yang **benar-benar
   dibebaskan** dari yang sekadar **dipindahkan ke Trash**, dan menyediakan
   tombol **Kosongkan Trash**.

## Pengaturan

- Jalankan CleanMac saat login.
- Pindai otomatis saat app dibuka.
- Pilih item "Aman" otomatis (default mati agar kamu sempat memeriksa daftar).
- Hapus permanen tanpa lewat Trash.
- Sertakan Docker / file besar & lama.
- Kedalaman pemindaian folder proyek (2–8).
- Tambah/hapus folder proyek, atau kembali ke default
  (`~/projects`, `~/Developer`, `~/Documents/Projects`).

## Keamanan

Sebelum menghapus, `Cleaner` memvalidasi setiap path:

- Harus berada di dalam folder home, atau di dalam folder proyek yang
  ditambahkan sendiri (misalnya project di drive eksternal).
- Folder proyek yang terlalu luas (`/`, `/Volumes`, `/Users`, home) ditolak.
- Menolak path kritis seperti `~/Library`, `~/Library/Keychains`,
  `~/Library/Application Support`, `.ssh`, dan folder sistem lain.
- Perintah Docker hanya dijalankan lewat executable `docker` dengan argumen
  tetap (tanpa shell interpolation).
- Simulator dibersihkan lewat `xcrun simctl delete unavailable`.

## Struktur kode

```
Sources/CleanMac/
  CleanMacApp.swift      # @main, WindowGroup, Settings, menu
  Models.swift           # CleanItem, kategori, safety, sort mode
  AppState.swift         # state, scanning, selection, cleaning
  AppSettings.swift      # preferensi UserDefaults
  Scanner.swift          # orkestrasi scan paralel + cache/Xcode/trash/file besar
  ScanSnapshot.swift     # cache hasil scan di Application Support
  ProjectDiscovery.swift # pencarian artefak di folder proyek
  DockerScanner.swift    # parsing `docker system df`
  Cleaner.swift          # validasi path, Trash, Docker, simctl
  LoginManager.swift     # LaunchAgent auto start
  ContentView.swift      # NavigationSplitView + status bar
  Components.swift       # sidebar, header kolom, baris tabel
  Sheets.swift           # konfirmasi, overlay, banner hasil
  SettingsView.swift     # form pengaturan
  DemoData.swift         # data dummy untuk screenshot (--demo)
Tests/CleanMacTests/
  CleanMacTests.swift    # path safety, sorting, snapshot, report
```

### Debug scan

Untuk smoke test tanpa membuka UI:

```bash
./build/CleanMac.app/Contents/MacOS/CleanMac --dump-scan /tmp/cleanmac.json
```

App memindai lalu menulis hasil JSON dan keluar otomatis.

### Mode demo (screenshot)

```bash
./build/CleanMac.app/Contents/MacOS/CleanMac --demo --light
```

Memuat daftar dummy tanpa memindai folder asli, memakai info disk palsu, dan
menonaktifkan pembersihan. Flag `--light` memaksa tampilan terang agar
screenshot konsisten.

## Lisensi

MIT — bebas dipakai dan dimodifikasi.
