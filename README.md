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
- **Pilih dengan checkbox** — item "Aman" otomatis tercentang. Ada aksi
  "Pilih semua yang aman", "Pilih semua yang terlihat", dan "Batalkan".
- **Auto start** — opsi **Jalankan CleanMac saat login** hanya ada di
  **Pengaturan** (⌘,). App menulis LaunchAgent di
  `~/Library/LaunchAgents/com.bayu.cleanmac.loginitem.plist`.
- **Aman secara default** — item dipindahkan ke **Trash**, bukan dihapus
  permanen. Hapus permanen harus diaktifkan manual di Pengaturan.
- **Lokal sepenuhnya** — tidak ada network request, telemetry, atau upload.

## Tampilan

<p align="center">
  <img src="docs/screenshots/confirm.png" width="820" alt="Konfirmasi pembersihan dengan ringkasan per kategori">
</p>

<p align="center"><em>Ringkasan sebelum item dipindahkan ke Trash.</em></p>

## Build & Jalankan

Butuh Xcode 15+ / Swift 5.9+ (dites di macOS 27 dengan Xcode 27 / Swift 6.4).

```bash
./build.sh run       # build release + bundle .app + buka
./build.sh           # build saja -> build/CleanMac.app
./build.sh install   # salin ke /Applications lalu buka
```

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
4. Klik **Bersihkan …** di toolbar, periksa ringkasan, lalu konfirmasi.
5. Item dipindahkan ke Trash. Status bar menampilkan jumlah item dan ruang yang
   dibebaskan.

## Pengaturan

- Jalankan CleanMac saat login.
- Pindai otomatis saat app dibuka.
- Pilih item "Aman" otomatis.
- Hapus permanen tanpa lewat Trash.
- Sertakan Docker / file besar & lama.
- Kedalaman pemindaian folder proyek (2–8).
- Tambah/hapus folder proyek, atau kembali ke default
  (`~/projects`, `~/Developer`, `~/Documents/Projects`).

## Keamanan

Sebelum menghapus, `Cleaner` memvalidasi setiap path:

- Harus berada di dalam folder home.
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
  Scanner.swift          # orkestrasi scan + cache/Xcode/trash/file besar
  ProjectDiscovery.swift # pencarian artefak di folder proyek
  DockerScanner.swift    # parsing `docker system df`
  Cleaner.swift          # validasi path, Trash, Docker, simctl
  LoginManager.swift     # LaunchAgent auto start
  ContentView.swift      # NavigationSplitView + status bar
  Components.swift       # sidebar, header kolom, baris tabel
  Sheets.swift           # konfirmasi, overlay, banner hasil
  SettingsView.swift     # form pengaturan
  DemoData.swift         # data dummy untuk screenshot (--demo)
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
