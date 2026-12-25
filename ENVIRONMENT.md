# Status Environment — Spotube di Sandbox Arena

Audit penerapan repository `aktamamuska2-arch/spotube` (branch
`arena/04364bcb-spotube`, dari commit `8fbb86e` di `master`) ke environment ini,
dilakukan 2026-12-25.

## Kesimpulan

**Spotube tidak bisa di-build atau dijalankan di sandbox ini** — bukan karena
masalah kode repository, tapi karena dua blocker lingkungan:

1. **Jaringan dibatasi allowlist** — hanya `github.com`, `codeload.github.com`,
   `api.github.com`, `registry.npmjs.org`, `pypi.org`, dan
   `files.pythonhosted.org` yang bisa diakses. Semua host yang dibutuhkan
   untuk build (Gradle, Maven Central, Google Maven, apt, rustup) tertutup.
2. **Sumber daya tidak cukup** — sandbox punya 2 CPU dan RAM 3.8 GB, sedangkan
   build native Spotube butuh ~15 GB RAM puncak (README) dan
   `gradle.properties` saja meminta heap Gradle `-Xmx6g`.

Yang sudah diterapkan: checkout repository utuh & bersih, audit toolchain dan
jaringan, script setup `tools/setup-dev-environment.sh`, dan laporan ini.

## Kebutuhan vs kondisi sandbox

| Kebutuhan (dari README / CI) | Versi/syarat | Kondisi sandbox | Status |
|---|---|---|---|
| OS Linux | Debian/Ubuntu (paket `.deb`) | Debian 12 (bookworm) | ✅ cocok |
| JDK 21 | Temurin 21 (CI: `setup-java`) | tidak ada Java sama sekali | ❌ |
| Gradle wrapper | 9.9.3 (`gradle/wrapper`) | `./gradlew --version` → `JAVA_HOME is not set...` | ❌ |
| Rust | 1.99.1, dipin karena Gobley 0.3.7 (workflow release) | tidak ada `cargo`/`rustc` | ❌ |
| Android SDK | compileSdk 37, minSdk 28 | tidak ada `sdkmanager`/`adb` | ❌ |
| Runtime Linux | VLC, WebKitGTK 4.1, GTK3, ALSA, X11 | tidak ada; tidak ada `Xvfb`/DISPLAY (headless) | ❌ |
| RAM build native (GraalVM) | ~15 GB puncak | 3.8 GB total | ❌ |
| Disk | build desktop/Android besar (puluhan GB) | 20 GB kosong | ⚠️ mepet |

## Hasil probe jaringan (2026-12-25)

| Host | Dipakai untuk | Hasil |
|---|---|---|
| `github.com`, `api.github.com`, `codeload.github.com` | source repo | ✅ 200 |
| `registry.npmjs.org`, `pypi.org` | paket JS/Python | ✅ |
| `services.gradle.org` | distribusi Gradle 9.9.3 | ❌ `000` (koneksi gagal) |
| `plugins.gradle.org` | plugin Gradle | ❌ `000` |
| `repo.maven.apache.org` | Maven Central (semua dependensi Kotlin/Android) | ❌ `000` |
| `dl.google.com` | Android SDK & Google Maven | ❌ `000` |
| `jitpack.io` | dependensi via JitPack | ❌ `000` |
| `deb.debian.org` | `apt-get install` JDK/VLC/dll | ❌ `apt-get update` gagal fetch semua repo |
| `sh.rustup.rs` | instalasi Rust | ❌ `000` |
| `release-assets.githubusercontent.com` | aset GitHub Releases (tarball JDK, **binary resmi Spotube**) | ❌ SSL error 35 saat redirect |

Artinya semua jalur tertutup bertumpuk: tidak bisa install JDK (apt & aset
GitHub sama-sama tertutup), kalaupun JDK ada, Gradle-nya tidak bisa diunduh,
dan kalaupun Gradle ada, dependensi Maven/Google/JitPack serta toolchain Rust
tetap tidak bisa diambil. Binary prebuilt dari GitHub Releases upstream
(`team-spotube/spotube` v6.2.0) juga tidak bisa diunduh karena host asetnya
tertutup — dan itupun masih butuh server X untuk jendela desktopnya.

Catatan: step README lama soal clone ComposeNativeWebview +
`publishToMavenLocal` sudah tidak dipakai di workflow saat ini — webview
sekarang datang dari Maven sebagai `dev.nucleusframework:nucleus-webview`
3.0.1 (`gradle/libs.versions.toml`, `libs.nucleus.webview` di `composeApp`).

## Cara menerapkan di mesin yang benar

Di mesin Debian/Ubuntu dengan internet terbuka (atau VPS):

```bash
git clone https://github.com/aktamamuska2-arch/spotube.git
cd spotube
./tools/setup-dev-environment.sh            # apt + JDK 21 + Rust 1.99.1
./tools/setup-dev-environment.sh --android  # + Android SDK 37 (opsional)
export JAVA_HOME=...                        # dicetak script di akhir
./gradlew :composeApp:run                   # desktop dev run (butuh display)
./gradlew :composeApp:assembleStableDebug   # APK debug Android
```

Script setup mencerminkan CI (`.github/workflows/spotube-release-binary.yml`):
paket `rpm fuse build-essential zlib1g-dev patchelf zstd`, JDK 21 Temurin,
Rust 1.99.1.

Alternatif tanpa mesin lokal sama sekali: jalankan workflow
`spotube-release-binary.yml` lewat `workflow_dispatch` di GitHub Actions —
build Android/Linux/Windows/macOS/iOS berjalan di runner GitHub dan hasilnya
diambil sebagai artifact/release.

## Agar bisa lanjut dibangun di sandbox Arena

Perlu dibuka dari sisi platform (di luar kendali repository):

- Host: `services.gradle.org`, `plugins.gradle.org`, `repo.maven.apache.org`,
  `dl.google.com`, `jitpack.io`, `deb.debian.org`, `security.debian.org`,
  `sh.rustup.rs`, `static.rust-lang.org`, `release-assets.githubusercontent.com`
- RAM ≥ 16 GB untuk build native (~10 menit di semua core), atau ≥ 8 GB bila
  hanya `:composeApp:run` (JVM) yang ingin dicoba — itu pun tetap butuh
  display virtual (`xvfb`) agar jendela Compose bisa digambar.

Selama dua hal itu belum tersedia, repository berada dalam keadaan
**siap-build**: checkout lengkap di branch ini, tinggal `./gradlew` di
environment yang memenuhi syarat di atas.
