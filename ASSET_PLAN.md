# ASSET_PLAN.md — Audit Menyeluruh & Arsitektur Integrasi Aset MOTO ODO v2.2

Dokumen ini memetakan **100% isi folder `assets/` (total 202 file)** ke arsitektur **Flutter (`lib/`)** dan **Android Native/Kotlin (`android/`)** berdasarkan kontrak desain `tokens.json`, `colors.json`, `layout-specification.md`, dan papan referensi visual (`reference-board.png`), tanpa menyisakan satu pun aset fungsional yang terbuang maupun duplikasi biner di dalam APK.

---

## 1. Ringkasan Eksekutif Audit Aset

| Kategori Folder | Total File | Fungsional (Runtime / Porting) | Dokumentasi / Referensi / Duplikat (Exclude APK) | Target Integrasi Utama |
| :--- | :---: | :---: | :---: | :--- |
| `assets/illustrations/` | 6 | 5 WebP | 1 (`README.md`) | Flutter Splash & Full-Bleed Header 4 Tab |
| `assets/branding/` | 7 | 6 SVG | 1 (`README.md`) | Flutter Splash, Header, Tentang, & Master Launcher Icon |
| `assets/animations/` | 11 | 10 (2 Lottie + 8 Motion Spec `.kt`) | 1 (`README.md`) | Flutter Lottie + Porting 1:1 ke Widget Animasi Dart |
| `assets/icons/` | 64 | 64 (63 SVG + `index.json`) | 0 | Flutter Navigasi, Dashboard, Riwayat, Statistik, Pengaturan, Cockpit, BBM, Servis |
| `assets/empty-states/` | 7 | 7 (6 SVG + `copy-id.json`) | 0 | Flutter Empty/Offline/Permission State + Copy Bahasa Indonesia |
| `assets/typography/` | 6 | 4 (2 TTF + 2 Lisensi OFL) | 2 (`download-fonts.sh`, `font-specification.md`) | Bundling Font `Inter` & `Manrope` (`tnum`) + Dialog Lisensi |
| `assets/map-style/` | 3 | 2 (`maplibre-route-overlay.json`, `route-preview.svg`) | 1 (`README.md`) | Custom Route Canvas Renderer & Placeholder Sparkline |
| `assets/design-tokens/` | 4 | 4 (`colors.json`, `tokens.json`, `OdoTokens.kt`, `OdoTypography.kt`) | 0 | Single Source of Truth untuk `lib/theme/app_theme.dart` & Native Widget |
| Root `assets/` | 5 | 1 (`manifest.json`) | 4 (`AUDIT.md`, `CHANGELOG-v2.2.md`, `LICENSE`, `README.md`) | Verifikasi Versi Paket Aset di Halaman Tentang |
| `assets/android/res/` | 81 | 76 XML Native Resource | 5 (`drawable-nodpi/odo_*.webp` duplikat 604 KB) | Android Splash API 12+, Adaptive Icon, Notification, & AppWidget 2x2 / 4x2 |
| `assets/references/` | 8 | 0 | 8 (Mockup PNG/JPG, Spec, Prompts) | Referensi Desain Internal (100% Dikecualikan dari Build) |
| **TOTAL** | **202** | **179 Aset Fungsional (0 Terlewat)** | **23 File Non-Runtime / Duplikat** | **APK Ramping, Zero Asset Waste** |

> **Temuan Penting Audit Kode Saat Ini:**
> 1. `manifest.json` masih mencatat skema v2.1 (53 ikon), sedangkan paket aktual di repositori sudah berada pada **v2.2 (63 ikon SVG, 6 empty states, 2 Lottie JSON + 8 spesifikasi animasi Kotlin, serta variable font TTF)**. Seluruh aset tambahan v2.2 wajib ikut dipetakan.
> 2. `pubspec.yaml` saat ini mendaftarkan folder `assets/animations/fuel/` s.d. `transitions/` yang hanya berisi file sumber `.kt`, serta mendaftarkan seluruh direktori `assets/typography/` dan `assets/illustrations/` termasuk `README.md` dan `download-fonts.sh`. Pendaftaran di `pubspec.yaml` akan dirapikan agar hanya membundel file runtime Flutter.
> 3. Folder `android/app/src/main/res/drawable-nodpi/` saat ini menyimpan salinan 5 file `odo_*.webp` (~604 KB) yang identik secara SHA-256 dengan `assets/illustrations/*.webp`. Kelima file duplikat di `drawable-nodpi/` tersebut harus dihapus karena ilustrasi dirender di sisi Flutter, sementara native splash menggunakan vector `@drawable/odo_splash_logo`.

---

## 2. Inventaris & Pemetaan 100% Aset

### 2.1 Ilustrasi (`assets/illustrations/` — 5 Fungsional + 1 Dok)
| File Aset | Resolusi / Format | Target Halaman / Komponen (`lib/`) | Peran Spesifik UI |
| :--- | :--- | :--- | :--- |
| `assets/illustrations/splash.webp` | 1024x1536 WebP | `lib/screens/splash_screen.dart` | Artwork latar belakang portrait full-bleed saat transisi pembuka aplikasi (650ms). |
| `assets/illustrations/dashboard.webp` | 1536x1024 WebP | `lib/screens/dashboard_tab.dart` (`OdoIllustrationHeader`) | Ilustrasi full-bleed header Tab 1 (Dashboard — "Selamat Pagi") dari tepi atas layar + gradasi gelap ke `#0B1112`. |
| `assets/illustrations/history.webp` | 1536x1024 WebP | `lib/screens/history_tab.dart` (`OdoIllustrationHeader`) | Ilustrasi full-bleed header Tab 2 (Riwayat — jalan berkelok pegunungan) dengan gradasi gelap halus. |
| `assets/illustrations/statistics.webp` | 1536x1024 WebP | `lib/screens/statistics_tab.dart` (`OdoIllustrationHeader`) | Ilustrasi full-bleed header Tab 3 (Statistik — siluet pegunungan & performa) dengan gradasi gelap halus. |
| `assets/illustrations/settings.webp` | 1536x1024 WebP | `lib/screens/settings_tab.dart` (`OdoIllustrationHeader`) | Ilustrasi full-bleed header Tab 4 (Pengaturan — nuansa senja tenang) dengan gradasi gelap halus. |
| `assets/illustrations/README.md` | Markdown | *Dikecualikan dari `pubspec.yaml`* | Dokumentasi teknis resolusi dan aturan crop ilustrasi. |

### 2.2 Branding (`assets/branding/` — 6 Fungsional + 1 Dok)
| File Aset | Target Halaman / Komponen (`lib/` & `android/`) | Peran Spesifik UI |
| :--- | :--- | :--- |
| `assets/branding/logo.svg` | `lib/screens/splash_screen.dart` & `lib/widgets/odo_wordmark.dart` | Simbol gunung + jalan dua warna (`#F1F5F4` & `#F0C285`) di atas langit Splash Screen dan header widget mini. |
| `assets/branding/logo_monochrome.svg` | `lib/screens/settings/appearance_sheet.dart` & watermark ekspor kartu trip | Variasi simbol satu warna (`#F1F5F4`) pada pratinjau tema/ikon monokrom di menu **Pengaturan > Tampilan** & kartu bagikan rute. |
| `assets/branding/wordmark_horizontal.svg` | `lib/screens/settings/about_sheet.dart` | Lockup horizontal resmi ikon + teks `MOTO ODO` pada bagian atas dialog/lembar **Pengaturan > Tentang**. |
| `assets/branding/app_icon.svg` | `lib/screens/settings/appearance_sheet.dart` & master generator PNG legacy | Pratinjau ikon aplikasi penuh (latar `#0F1A1A` + matahari `#F59E52` + gunung) di menu **Tampilan** & sumber raster `mipmap-*dpi/ic_launcher.png` (API 24–25). |
| `assets/branding/adaptive_foreground.svg` | Master sumber `android/.../drawable/odo_launcher_foreground.xml` & pratinjau ikon adaptif | Layer depan adaptive icon (safe-zone 66.67%) dan pratinjau layer ikon di **Pengaturan > Tampilan**. |
| `assets/branding/adaptive_background.svg` | Master sumber `@color/odo_surface` (`#0F1A1A`) & pratinjau ikon adaptif | Layer latar belakang adaptive icon di Android API 26+ dan komponen pratinjau adaptive icon di **Pengaturan > Tampilan**. |
| `assets/branding/README.md` | *Dikecualikan dari `pubspec.yaml`* | Panduan penggunaan logo dan safe zone adaptive icon. |

### 2.3 Animasi (`assets/animations/` — 10 Fungsional + 1 Dok)
Dua file Lottie dipakai langsung via paket `lottie`, sedangkan delapan file `.kt` berfungsi sebagai spesifikasi parameter gerak resmi (durasi, kurva easing, warna ambang batas, dan kepatuhan `MediaQuery.disableAnimationsOf(context)` / preferensi `reduceMotion`) yang di-porting 1:1 ke `lib/widgets/animations/`:

| File Aset | Tipe | Target Komponen Flutter (`lib/widgets/animations/`) | Peran Spesifik UI |
| :--- | :--- | :--- | :--- |
| `assets/animations/splash_pulse.json` | Lottie JSON | `lib/screens/splash_screen.dart` | Efek cincin denyut halus (`#49CDA5`, 90 frame) di belakang logo saat pembuka aplikasi (aktif bila `!reduceMotion`). |
| `assets/animations/cockpit_radar.json` | Lottie JSON | `lib/screens/dashboard_tab.dart` & `lib/screens/cockpit_sheet.dart` | Animasi titik radar aktif (`#49CDA5`, 72 frame) saat pelacakan GPS sedang merekam perjalanan secara langsung. |
| `assets/animations/splash/SplashReveal.kt` | Spec -> Dart Widget | `SplashReveal` (`lib/widgets/animations/splash_reveal.dart`) | Animasi fade + scale `0.98 -> 1.0` berdurasi `650ms` untuk kontainer Splash Screen. |
| `assets/animations/splash/SplashLogoSequence.kt` | Spec -> Dart Widget | `SplashLogoSequence` (`lib/widgets/animations/splash_logo_sequence.dart`) | Sekuens kemunculan bertahap logo (`420ms` FastOutSlowIn) diikuti jeda `80ms` dan wordmark (`300ms` slide-up 12px). |
| `assets/animations/odometer/OdometerRollAnim.kt` | Spec -> Dart Widget | `OdometerRollAnim` (`lib/widgets/animations/odometer_roll_anim.dart`) | Transisi angka kilometer halus (`450ms`) berformat lokal `id_ID` (`510,3 km`) dengan `Manrope` tabular numerals (`tnum`). |
| `assets/animations/speed/SpeedGaugeAnim.kt` | Spec -> Dart Widget | `SpeedGaugeAnim` (`lib/widgets/animations/speed_gauge_anim.dart`) | Busur speedometer 240 derajat (`startAngle 150°`, durasi `280ms`, stroke bulat `10dp`, otomatis berubah ke `#F59E52` / `#EF5350` di kecepatan tinggi) pada mode **Live Cockpit**. |
| `assets/animations/fuel/FuelLevelAnim.kt` | Spec -> Dart Widget | `FuelLevelAnim` (`lib/widgets/animations/fuel_level_anim.dart`) | Bar indikator level/estimasi sisa tangki BBM (`400ms`, radius `8dp`; `<=20%` `#EF5350`, `<=40%` `#F59E52`, selebihnya `#49CDA5`) di modul **Bensin & Konsumsi** serta ringkasan Dashboard/Statistik. |
| `assets/animations/maintenance/ServiceAlertPulse.kt` | Spec -> Dart Widget | `ServiceAlertPulse` (`lib/widgets/animations/service_alert_pulse.dart`) | Indikator titik berdenyut (`900ms` reverse alpha `0.35 -> 1.0`, warna `#E6A23C` mendekati jadwal / `#EF5350` lewat jadwal) pada ubin **Perawatan Motor** (Rem/Servis). |
| `assets/animations/tracking/TrackingIndicator.kt` | Spec -> Dart Widget | `TrackingIndicator` (`lib/widgets/animations/tracking_indicator.dart`) | Titik status `8dp` (`1200ms` reverse alpha `0.45 -> 1.0` `#49CDA5` saat aktif, `#708781` saat nonaktif) di baris **GPS Terhubung** pada kartu Odometer Dashboard. |
| `assets/animations/transitions/PageTransition.kt` | Spec -> Dart Widget | `OdoPageTransition` (`lib/widgets/animations/page_transition.dart`) | Transisi `AnimatedSwitcher` / crossfade `220ms` antar 4 tab utama (`0ms` bila `reduceMotion` aktif). |
| `assets/animations/README.md` | Markdown | *Dikecualikan dari `pubspec.yaml`* | Dokumentasi aturan `reduceMotion` dan siklus hidup komposisi animasi. |

### 2.4 Ikon Vektor (`assets/icons/` — 63 SVG Unik + 1 `index.json` = 64 File)

#### A. Kategori `navigation` (6 file)
| File SVG | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- |
| `assets/icons/navigation/home.svg` | `OdoBottomNav` (Tab 0) | Ikon tab utama **Dashboard**. |
| `assets/icons/navigation/history.svg` | `OdoBottomNav` (Tab 1) | Ikon tab utama **Riwayat**. |
| `assets/icons/navigation/statistics.svg` | `OdoBottomNav` (Tab 2) | Ikon tab utama **Statistik**. |
| `assets/icons/navigation/settings.svg` | `OdoBottomNav` (Tab 3) | Ikon tab utama **Pengaturan**. |
| `assets/icons/navigation/grid.svg` | Dashboard Maintenance Section & Garasi | Tombol pembuka daftar lengkap 12 komponen perawatan motor (**Semua Servis**). |
| `assets/icons/navigation/back.svg` | Header Sub-halaman / Fullscreen Sheet | Tombol kembali konsisten pada lembar detail perjalanan, Cockpit penuh, dan sub-menu Pengaturan. |

#### B. Kategori `maintenance` (12 file)
| File SVG | Warna Semantik Default | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- | :--- |
| `assets/icons/maintenance/oil.svg` | `#49CDA5` (Mint/Aman) | Grid 4 Perawatan Dashboard (Tile 1) & Sheet Perawatan | Status & pengingat **Oli Mesin**. |
| `assets/icons/maintenance/brake.svg` | `#E6A23C` (Warning) | Grid 4 Perawatan Dashboard (Tile 2) & Sheet Perawatan | Status & pengingat **Kampas / Minyak Rem**. |
| `assets/icons/maintenance/wheel.svg` | `#4C9EFF` (Info) | Grid 4 Perawatan Dashboard (Tile 3) & Sheet Perawatan | Status & umur pakai **Ban Depan/Belakang**. |
| `assets/icons/maintenance/service.svg` | `#EF5350` (Danger) | Grid 4 Perawatan Dashboard (Tile 4) & Pengaturan Row 3 | Status **Servis Berkala** & ikon baris menu **Pengaturan > Perawatan**. |
| `assets/icons/maintenance/battery.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Pemantauan umur **Aki / Tegangan Baterai**. |
| `assets/icons/maintenance/engine.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Jadwal **Tune-Up / Celah Klep Mesin**. |
| `assets/icons/maintenance/chain.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Jadwal pelumasan & penyetelan **Rantai & Gear**. |
| `assets/icons/maintenance/coolant.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Jadwal pengurasan **Air Radiator / Coolant**. |
| `assets/icons/maintenance/tire_pressure.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Pengingat cek berkala **Tekanan Angin Ban (PSI)**. |
| `assets/icons/maintenance/spark_plug.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Interval penggantian **Busi**. |
| `assets/icons/maintenance/cvt_belt.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap (`maintenance_sheet.dart`) | Interval servis **V-Belt & Roller CVT** (motor matik). |
| `assets/icons/maintenance/helmet.svg` | `#F1F5F4` / Status | Sheet Perawatan Lengkap & Profil Riding Gear | Pengingat perawatan **Helm / Visor & Riding Gear**. |

#### C. Kategori `tracking` (10 file)
| File SVG | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- |
| `assets/icons/tracking/odometer.svg` | Kartu Odometer Dashboard & Pengaturan > Pelacakan | Ikon label **Odometer** di atas angka `510,3 km` & menu kalibrasi odometer. |
| `assets/icons/tracking/gps.svg` | Kartu Odometer Dashboard & Pengaturan Row 2 | Ikon baris **Auto Tracking** di Dashboard & ikon utama **Pengaturan > Pelacakan & GPS**. |
| `assets/icons/tracking/gps_off.svg` | Kartu Odometer Dashboard & Banner Izin GPS | Indikator saat sinyal GPS hilang atau izin lokasi belum diberikan. |
| `assets/icons/tracking/route.svg` | Daftar Perjalanan Terbaru di Tab Riwayat | Ikon penanda setiap item riwayat perjalanan (kiri tanggal & jam). |
| `assets/icons/tracking/pin.svg` | Kartu Peta Riwayat & Detail Perjalanan | Penanda titik awal/akhir koordinat perjalanan. |
| `assets/icons/tracking/navigate.svg` | Kartu Mini-Map Dashboard & Live Cockpit | Tombol pemusat arah/orientasi berkendara & pembuka mode Live Cockpit. |
| `assets/icons/tracking/play.svg` | Kontrol Perjalanan Manual & Cockpit Sheet | Tombol **Mulai Perjalanan** secara manual. |
| `assets/icons/tracking/pause.svg` | Kontrol Perjalanan Live Cockpit | Tombol **Jeda Sementara** perekaman perjalanan. |
| `assets/icons/tracking/stop.svg` | Kontrol Perjalanan Live Cockpit & Dashboard | Tombol **Selesai & Simpan** perjalanan aktif. |
| `assets/icons/tracking/weather.svg` | Header Dashboard ("Selamat Pagi") & Live Cockpit | Badge kondisi berkendara / estimasi cuaca & visibilitas perjalanan. |

#### D. Kategori `map` (7 file)
| File SVG | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- |
| `assets/icons/map/map.svg` | Kartu Peta Tab Riwayat & Detail Rute | Toggle tampilan kanvas rute penuh / pratinjau peta perjalanan. |
| `assets/icons/map/layers.svg` | Kontrol Peta Tab Riwayat | Pilihan layer visual kanvas rute (Grid Takometer vs Minimalis vs Kontras Tinggi). |
| `assets/icons/map/zoom_in.svg` | Kontrol Peta Tab Riwayat & Detail Rute | Perbesar skala tampilan rute GPS pada kanvas interaktif. |
| `assets/icons/map/zoom_out.svg` | Kontrol Peta Tab Riwayat & Detail Rute | Perkecil skala tampilan rute GPS pada kanvas interaktif. |
| `assets/icons/map/compass.svg` | Kontrol Peta Tab Riwayat & Live Cockpit | Reset orientasi utara / indikator arah kompas berkendara. |
| `assets/icons/map/flag.svg` | Kanvas Peta Riwayat & Ringkasan Trip | Penanda titik finis / rekor perjalanan terjauh. |
| `assets/icons/map/gpx.svg` | Header Tab Riwayat & Detail Perjalanan | Ekspor rute perjalanan terpilih ke format standar `.gpx` / GeoJSON. |

#### E. Kategori `fuel` (6 file)
| File SVG | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- |
| `assets/icons/fuel/pump.svg` | Pengaturan Row 4 (**Bensin & Konsumsi**) & Kartu BBM | Ikon utama menu **Bensin & Konsumsi** serta tombol catat isi BBM. |
| `assets/icons/fuel/drop.svg` | Sheet Catatan BBM & Kartu Statistik BBM | Indikator volume liter pengisian bensin (`L`). |
| `assets/icons/fuel/efficiency.svg` | Kartu Efisiensi di Tab Statistik & Sheet BBM | Indikator rata-rata konsumsi bahan bakar (`km/L`). |
| `assets/icons/fuel/wallet.svg` | Sheet Catatan BBM & Ringkasan Biaya Statistik | Total pengeluaran biaya bensin (`Rp`) per periode. |
| `assets/icons/fuel/receipt.svg` | Riwayat Log Pengisian BBM (`fuel_sheet.dart`) | Ikon item riwayat struk/catatan pengisian BBM. |
| `assets/icons/fuel/calculator.svg` | Kalkulator Estimasi Jarak & Biaya BBM (`fuel_sheet.dart`) | Fitur kalkulator estimasi kebutuhan bensin dan biaya sebelum touring. |

#### F. Kategori `statistics` (6 file)
| File SVG | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- |
| `assets/icons/statistics/distance.svg` | Kartu Hero **Total Jarak** di Tab Statistik | Ikon pendamping metrik utama akumulasi jarak (`km`). |
| `assets/icons/statistics/trend.svg` | Kartu **Jarak 7 Hari** Dashboard & Area Chart Statistik | Indikator persentase tren perubahan jarak dibanding periode sebelumnya. |
| `assets/icons/statistics/clock.svg` | Kartu Metrik Kompak 1 (**Durasi**) di Tab Statistik | Ikon metrik total durasi berkendara (`08:18:12`). |
| `assets/icons/statistics/speed.svg` | Kartu Metrik Kompak 2 (**Rata-rata**) di Tab Statistik | Ikon metrik kecepatan rata-rata (`31,1 km/j`). |
| `assets/icons/statistics/pie.svg` | Kartu Metrik Kompak 3 (**Maksimum / Distribusi**) di Tab Statistik | Ikon metrik kecepatan puncak / distribusi perjalanan. |
| `assets/icons/statistics/calendar.svg` | Baris Filter Tab Riwayat (`Semua | 7 Hari | 30 Hari | [Kalender]`) | Tombol pemilih rentang tanggal kustom sesuai mockup Tab Riwayat. |

#### G. Kategori `general` (16 file) & Indeks Metadata (1 file)
| File Aset | Halaman / Komponen Tujuan | Fungsi Spesifik |
| :--- | :--- | :--- |
| `assets/icons/general/chevron.svg` | Seluruh 6 Baris Menu di Tab Pengaturan & List Servis | Indikator navigasi kanan (`>`) pada setiap baris kartu Pengaturan. |
| `assets/icons/general/moon.svg` | Pengaturan Row 1 (**Tampilan**) | Ikon utama baris **Tampilan** (mode gelap khas MOTO ODO). |
| `assets/icons/general/sun.svg` | Sheet **Pengaturan > Tampilan** | Pengaturan kontras siang hari / kecerahan layar berkendara luar ruang. |
| `assets/icons/general/backup.svg` | Pengaturan Row 5 (**Data & Backup**) | Ikon utama baris **Data & Backup**. |
| `assets/icons/general/info.svg` | Pengaturan Row 6 (**Tentang**) | Ikon utama baris **Tentang** (versi aplikasi, aset, dan lisensi). |
| `assets/icons/general/notification.svg` | Sheet **Pengaturan > Perawatan & Pelacakan** | Toggle pengingat notifikasi servis & status pelacakan latar belakang. |
| `assets/icons/general/search.svg` | Bar Pencarian Tab Riwayat | Pencarian cepat perjalanan berdasarkan tanggal, catatan, atau jarak. |
| `assets/icons/general/add.svg` | Sheet Perawatan, Sheet BBM, & Tambah Trip Manual | Tombol aksi tambah catatan baru (log servis / log isi BBM). |
| `assets/icons/general/edit.svg` | Detail Perjalanan, Kalibrasi Odometer, & Item Servis | Tombol ubah nama/catatan perjalanan, interval servis, atau kalibrasi km. |
| `assets/icons/general/delete.svg` | Detail Perjalanan & **Pengaturan > Data & Backup** | Hapus satu riwayat perjalanan atau reset data aplikasi dengan konfirmasi. |
| `assets/icons/general/download.svg` | Sheet **Pengaturan > Data & Backup** | Simpan cadangan lokal JSON ke penyimpanan perangkat. |
| `assets/icons/general/upload.svg` | Sheet **Pengaturan > Data & Backup** | Pulihkan (impor) data perjalanan, servis, dan BBM dari file cadangan JSON. |
| `assets/icons/general/export.svg` | Sheet **Pengaturan > Data & Backup** & Tab Riwayat | Ekspor laporan ringkasan CSV / GPX perjalanan. |
| `assets/icons/general/share.svg` | Detail Perjalanan & Kartu Ringkasan Statistik | Bagikan ringkasan perjalanan atau pencapaian jarak. |
| `assets/icons/general/check.svg` | Dialog Konfirmasi, Simpan Servis, & Snackbar Sukses | Ikon konfirmasi berhasil / tandai servis sudah dikerjakan. |
| `assets/icons/general/close.svg` | Header Bottom Sheet, Banner Error, & Mode Pencarian | Tombol tutup modal bottom sheet atau bersihkan input filter. |
| `assets/icons/index.json` | `lib/core/asset_registry.dart` & Galeri Ikon di **Tampilan** | Katalog terstruktur 63 ikon (nama, kategori, warna semantik) untuk validasi registri dan pratinjau set ikon di menu **Tampilan**. |

### 2.5 Empty States & Lokalisasi Copy (`assets/empty-states/` — 7 File Fungsional)
| File Aset | Kunci di `copy-id.json` | Halaman / Komponen Tujuan | Kondisi Kemunculan |
| :--- | :--- | :--- | :--- |
| `assets/empty-states/no_trips.svg` | `no_trips` | Tab Riwayat (`history_tab.dart`) | Saat daftar perjalanan kosong atau filter periode belum memiliki rekaman rute. |
| `assets/empty-states/no_statistics.svg` | `no_statistics` | Tab Statistik (`statistics_tab.dart`) | Saat belum ada perjalanan tersimpan untuk menggambar kurva area chart. |
| `assets/empty-states/gps_unavailable.svg` | `gps_unavailable` | Dashboard / Live Cockpit Permission Sheet | Saat izin lokasi ditolak atau layanan GPS sistem dimatikan pengguna. |
| `assets/empty-states/no_fuel_logs.svg` | `no_fuel_logs` | Sheet **Bensin & Konsumsi** (`fuel_sheet.dart`) | Saat pengguna belum pernah mencatat pengisian BBM. |
| `assets/empty-states/no_maintenance.svg` | `no_maintenance` | Sheet **Perawatan Motor** (`maintenance_sheet.dart`) | Saat daftar pengingat servis kustom dikosongkan / belum ada riwayat servis tercatat. |
| `assets/empty-states/offline_map.svg` | `offline_map` | Kartu Peta Tab Riwayat (`route_map_card.dart`) | Saat mode basemap eksternal tidak tersedia atau perjalanan direkam tanpa titik koordinat rute. |
| `assets/empty-states/copy-id.json` | Semua 6 kunci di atas | `lib/widgets/odo_empty_state.dart` | Memuat otomatis teks `title`, `body`, dan label tombol `action` berbahasa Indonesia resmi. |

### 2.6 Tipografi (`assets/typography/` — 4 Fungsional + 2 Dev/Spec)
| File Aset | Status Build | Target Integrasi | Peran Spesifik |
| :--- | :--- | :--- | :--- |
| `assets/typography/Inter.ttf` | Dibundel (`pubspec.yaml` fonts) | `AppTypography.uiFontFamily` (`Inter`) | Variable font UI utama (bobot 400, 500, 600, 700) untuk judul, label, daftar, dan navigasi. |
| `assets/typography/Manrope.ttf` | Dibundel (`pubspec.yaml` fonts) | `AppTypography.numericFontFamily` (`Manrope`) | Variable font khusus angka odometer, statistik, kecepatan, dan jarak dengan fitur `FontFeature.tabularFigures()` (`tnum`). |
| `assets/typography/OFL-Inter.txt` | Dibundel (`pubspec.yaml` assets) | **Pengaturan > Tentang > Lisensi Font** | Teks lisensi resmi SIL Open Font License untuk distribusi offline font Inter. |
| `assets/typography/OFL-Manrope.txt` | Dibundel (`pubspec.yaml` assets) | **Pengaturan > Tentang > Lisensi Font** | Teks lisensi resmi SIL Open Font License untuk distribusi offline font Manrope. |
| `assets/typography/font-specification.md` | *Dikecualikan dari APK* | Referensi `lib/theme/app_theme.dart` | Kontrak ukuran huruf (`36/40sp`, `28/34sp`, `22/28sp`, `14/20sp`, `12/16sp`, `11/16sp`) dan dukungan `fontScale` aksesibilitas. |
| `assets/typography/download-fonts.sh` | *Dikecualikan dari APK* | Skrip utilitas pengembang | Skrip pengunduh variable TTF untuk `android/app/src/main/res/font/`. |

### 2.7 Gaya Peta (`assets/map-style/` — 2 Fungsional + 1 Dok)
| File Aset | Status Build | Target Integrasi | Peran Spesifik |
| :--- | :--- | :--- | :--- |
| `assets/map-style/maplibre-route-overlay.json` | Dibundel (`pubspec.yaml` assets) | `lib/widgets/route_canvas.dart` | Sumber konfigurasi warna latar (`#0F1A1A`), warna garis rute (`#4C9EFF`), dan ketebalan garis (`3dp`) pada renderer rute offline. |
| `assets/map-style/route-preview.svg` | Dibundel (`pubspec.yaml` assets) | Kartu Sparkline Dashboard & Pratinjau Gaya Peta di **Tampilan** | Visual grid kanvas + contoh polyline saat pratinjau gaya peta atau fallback visual sebelum GPS memperoleh jalur aktif. |
| `assets/map-style/README.md` | *Dikecualikan dari APK* | Panduan implementasi `RoutePainter` | Kontrak padding `16dp`, titik awal `#49CDA5`, titik akhir `#4C9EFF`, tanpa efek neon/glow berlebihan, dan caching saat data berubah. |

### 2.8 Design Tokens & Manifest (`assets/design-tokens/` & Root `assets/` — 5 Spesifikasi/Metadata + 4 Dok)
| File Aset | Status Build | Target Integrasi | Peran Spesifik |
| :--- | :--- | :--- | :--- |
| `assets/design-tokens/colors.json` | Dibundel (`pubspec.yaml` assets) | `lib/theme/app_theme.dart` & Inspektor Palet di **Tampilan** | Definisi 13 warna resmi sistem (`#2E7D64`, `#49CDA5`, `#0F1A1A`, `#1E2728`, `#0B1112`, `#F59E52`, `#4C9EFF`, `#34C759`, `#E6A23C`, `#EF5350`, `#F1F5F4`, `#B2C2BE`, `#708781`). |
| `assets/design-tokens/tokens.json` | Dibundel (`pubspec.yaml` assets) | `lib/theme/app_theme.dart` & `OdoTokenLoader` | Kontrak spacing (`4..32dp`), radius (`10/14/18/99dp`), stroke (`1.8dp`), touch target (`48dp`), motion (`120/220/650ms`), dan dimensi layout. |
| `assets/design-tokens/OdoTokens.kt` | *Dikecualikan dari Flutter APK* | Referensi nilai warna/dimensi di Kotlin Native (`AppWidget`) | Konstanta token warna & ukuran untuk rendering bitmap rute pada widget Android native. |
| `assets/design-tokens/OdoTypography.kt` | *Dikecualikan dari Flutter APK* | Referensi skala tipografi `AppTypography` | Acuan padanan `displayMedium`, `headlineMedium`, `titleLarge`, `bodyMedium`, `labelMedium`, `labelSmall`. |
| `assets/manifest.json` | Dibundel (`pubspec.yaml` assets) | **Pengaturan > Tentang** (`about_sheet.dart`) | Menampilkan metadata paket aset dan integritas rilis di halaman Tentang aplikasi. |
| `assets/README.md`, `AUDIT.md`, `CHANGELOG-v2.2.md`, `LICENSE` | *Dikecualikan dari APK* | Dokumentasi repositori | Catatan rilis v2.2, batasan audit, dan lisensi paket aset. |

### 2.9 Resource Native Android (`assets/android/res/` — 81 File Sumber)
Seluruh folder `assets/android/` **TIDAK** didaftarkan di `pubspec.yaml`. Hanya resource native yang dibutuhkan sisi Android/Kotlin yang dipertahankan di `android/app/src/main/res/`:

| Subfolder `assets/android/res/` | Jumlah | Keputusan untuk `android/app/src/main/res/` | Pemakaian di Sisi Native Android / Kotlin |
| :--- | :---: | :--- | :--- |
| `values/odo_colors.xml` | 1 | **Salin / Pertahankan** | Warna tema native window, latar adaptive icon (`@color/odo_surface`), splash (`@color/odo_background`), dan RemoteViews AppWidget. |
| `values/odo_splash_theme.xml` | 1 | **Salin / Selaraskan dengan `styles.xml`** | Konfigurasi Android 12+ `Theme.SplashScreen` (`windowSplashScreenAnimatedIcon`, durasi `650ms`). |
| `mipmap-anydpi-v26/ic_launcher.xml` | 1 | **Salin / Pertahankan** | Definisi Adaptive Launcher Icon API 26+ (`@color/odo_surface` + `@drawable/odo_launcher_foreground`). |
| `drawable/odo_launcher_foreground.xml` | 1 | **Salin / Pertahankan** | Vector foreground ikon peluncur aplikasi (gunung + jalan dalam safe zone). |
| `drawable/odo_splash_logo.xml` | 1 | **Salin / Pertahankan** | Vector logo resmi pada Android 12+ SplashScreen API & header AppWidget 4x2. |
| `drawable/odo_*.xml` (Ikon Vektor) | 63 | **Pertahankan untuk Notifikasi & AppWidget + aktifkan `isShrinkResources = true` pada rilis** | Dipakai langsung oleh `TelemetryService.kt` (`odo_tracking_gps`), `OdoWidgetSmallProvider` & `OdoWidgetLargeProvider` (`odo_maintenance_oil`, `odo_maintenance_brake`, `odo_maintenance_wheel`, `odo_maintenance_service`, `odo_tracking_pin`). |
| `font/inter_*.xml` & `manrope_*.xml` | 8 | **Pertahankan bersama `inter_variable.ttf` & `manrope_variable.ttf`** | Tipografi native Android untuk tampilan RemoteViews AppWidget 2x2 dan 4x2. |
| `drawable-nodpi/odo_*.webp` | 5 | **DIKECUALIKAN & DIHAPUS dari `android/app/src/main/res/drawable-nodpi/`** | Duplikat identik 100% dari `assets/illustrations/*.webp` (menghemat **604.114 bytes / ~604 KB** ukuran APK). |

---

## 3. Pengecualian Build (`pubspec.yaml` & Gradle) agar APK Ramping

1. **Pengecualian Direktori di `pubspec.yaml`**:
   - **JANGAN** daftarkan `assets/references/` (menghemat ~408 KB gambar referensi `reference-board.png`, `illustration-preview.jpg`, dan prompt teks).
   - **JANGAN** daftarkan `assets/android/` (mencegah 81 file XML/WebP Android ikut masuk ke bundle `flutter_assets`).
   - **JANGAN** daftarkan subfolder `assets/animations/fuel/`, `maintenance/`, `odometer/`, `speed/`, `splash/`, `tracking/`, `transitions/` karena seluruh isinya adalah kode sumber `.kt` (sudah di-port menjadi kode Dart terkompilasi di `lib/widgets/animations/`). Hanya daftarkan file Lottie runtime:
     - `assets/animations/cockpit_radar.json`
     - `assets/animations/splash_pulse.json`
   - **JANGAN** membundel file `.md`, `.sh`, atau `.kt` di dalam `assets/design-tokens/`, `assets/illustrations/`, `assets/branding/`, `assets/map-style/`, maupun `assets/typography/` — daftarkan eksplisit path file fungsional atau subfolder ikon murni SVG (`assets/icons/fuel/` s.d. `tracking/`, `assets/empty-states/`).
2. **Pembersihan Duplikat di `android/app/src/main/res/`**:
   - Hapus 5 file `android/app/src/main/res/drawable-nodpi/odo_*.webp` (~604 KB) yang saat ini terduplikasi dengan `assets/illustrations/*.webp`.
   - Pastikan `mipmap-mdpi` s.d. `mipmap-xxxhdpi/ic_launcher.png` diregenerasi dari `assets/branding/app_icon.svg` agar perangkat Android API 24–25 menampilkan ikon MOTO ODO yang konsisten dengan adaptive icon API 26+.

---

## 4. Arsitektur UI Sesuai Mockup (`reference-board.png` & `layout-specification.md`)

Seluruh layar menggunakan latar utama `#0B1112`, kartu permukaan `#0F1A1A` / glass permukaan atas `#EB0F1A1A` (solid translucent alpha 92% tanpa runtime blur demi performa 60/120fps), border tipis `1dp` `#1AF1F5F4`, gutter horizontal `16dp`, dan gap antar kartu `8dp`–`12dp`. Layout responsif terhadap ukuran layar dan `MediaQuery.textScalerOf(context)` besar (otomatis berubah dari baris 60:40 menjadi kolom vertikal tanpa overflow).

### Struktur Direktori Target `lib/`
```text
lib/
├── main.dart                          # Bootstrap aplikasi, Splash -> MainShell
├── core/
│   ├── asset_registry.dart            # Konstanta path 100% aset + loader index.json & copy-id.json
│   ├── app_state.dart                 # State terpusat: Telemetry, Riwayat, Servis, BBM, Preferensi
│   └── formatters.dart                # Formatter angka lokal id_ID ("510,3 km", "31,1 km/j", durasi)
├── theme/
│   └── app_theme.dart                 # Sinkron 100% dengan colors.json, tokens.json, & font-specification.md
├── widgets/
│   ├── odo_illustration_header.dart   # Header ilustrasi full-bleed dari top screen + gradasi gelap halus
│   ├── odo_bottom_nav.dart            # Bottom bar 4 tab (64dp) dengan pill hijau #2E7D64 pada tab aktif
│   ├── odo_svg_icon.dart              # Pembungkus SvgPicture 24dp dengan tint semantik & aksesibilitas
│   ├── odo_empty_state.dart           # Komponen empty state SVG + teks otomatis dari copy-id.json
│   ├── route_canvas.dart              # CustomPainter rute GeoJSON berdasar maplibre-route-overlay.json
│   └── animations/                    # Porting 1:1 seluruh 8 animasi Kotlin + integrasi 2 Lottie JSON
└── screens/
    ├── splash_screen.dart             # Full-bleed splash.webp + SplashReveal + SplashLogoSequence + Lottie pulse
    ├── dashboard_tab.dart             # Tab 1: Header, Kartu Odometer + Mini-Map 60:40, 4 Grid Servis, Jarak 7 Hari
    ├── history_tab.dart               # Tab 2: Header, Filter Pill + Kalender, Peta Rute Interaktif, List Trip
    ├── statistics_tab.dart            # Tab 3: Header, Segmented Minggu/Bulan/Tahun, Total Jarak, 3 Metrik, Area Chart
    ├── settings_tab.dart              # Tab 4: Header, Kartu 6 Baris Menu Pengaturan Terstruktur
    └── sheets/
        ├── cockpit_sheet.dart         # Live Speedometer (SpeedGaugeAnim), Lean Angle & G-Force, Trip A/B
        ├── maintenance_sheet.dart     # Manajemen penuh 12 item perawatan motor & interval pengingat
        ├── fuel_sheet.dart            # Catatan isi BBM, FuelLevelAnim, efisiensi km/L, & kalkulator touring
        ├── trip_detail_sheet.dart     # Detail perjalanan, edit/hapus, bagikan, & ekspor GPX
        └── settings_sheets.dart       # Sub-sheet Tampilan, Pelacakan & GPS, Data & Backup, serta Tentang
```

### Detail Komponen Utama per Layar
1. **Header Ilustrasi Full-Bleed (`OdoIllustrationHeader`)**:
   - Menggambar `Image.asset('assets/illustrations/<screen>.webp', fit: BoxFit.cover, alignment: Alignment.topCenter)` menyatu penuh hingga ke belakang status bar (`paddingTop + 144dp` untuk Dashboard, `paddingTop + 120dp` untuk Riwayat/Statistik/Pengaturan).
   - Dilapisi `DecoratedBox` gradasi vertikal 3-hentian: atas `Color(0x590B1112)` (keterbacaan jam/ikon status bar) -> tengah `Color(0x260B1112)` -> bawah `Color(0xFF0B1112)` yang melebur mulus tanpa garis potong kasar ke latar halaman.
2. **Tab 1 — Dashboard**:
   - **Header**: Sapaan kontekstual waktu (*"Selamat Pagi"* / *"Selamat Siang"* / *"Selamat Sore"* / *"Selamat Malam"*), subjudul *"Perjalananmu hari ini"*, serta tombol cepat **Live Cockpit** (`navigate.svg` + `weather.svg`).
   - **Baris Utama 60:40 (tinggi minimum `152dp`)**:
     - **Kiri (60%) — Kartu Odometer**: Ikon `odometer.svg` + label *"Odometer"*, pembacaan utama `OdometerRollAnim` (`510,3 km`), baris kontrol **Auto Tracking** (`gps.svg` + switch `#49CDA5`/`#2E7D64`), dan baris indikator status `TrackingIndicator` (`8dp` dot) + *"GPS Terhubung"* (atau tombol mulai cepat).
     - **Kanan (40%) — Kartu Sparkline Rute**: Kanvas rute perjalanan terakhir/aktif di atas permukaan `#0F1A1A` dengan garis grid tipis `#1E3234`, polyline `#4C9EFF` `3dp`, titik awal `#49CDA5`, dan titik akhir `#4C9EFF` (ketuk untuk membuka **Live Cockpit** atau **Riwayat**).
   - **Grid 4 Perawatan Motor**: 4 ubin sejajar tinggi `>=64dp` sesuai mockup: **Oli** (`oil.svg` `#49CDA5`), **Rem** (`brake.svg` `#E6A23C` + `ServiceAlertPulse`), **Ban** (`wheel.svg` `#4C9EFF`), **Servis** (`service.svg` `#EF5350` + `ServiceAlertPulse`). Ketuk salah satu ubin atau ikon `grid.svg` untuk membuka 12 item lengkap.
   - **Kartu Jarak 7 Hari**: Menampilkan akumulasi jarak 7 hari terakhir (`64,4 km`) di sisi kiri dan grafik mini 7 batang vertikal (`#2E7D64` & `#49CDA5`) di sisi kanan, dilengkapi chip ringkas efisiensi BBM.
3. **Tab 2 — Riwayat**:
   - **Header**: Judul *"Riwayat"* dan ringkasan dinamis `"<N> perjalanan • <Total> km"`, tombol cari (`search.svg`) & ekspor GPX (`gpx.svg`).
   - **Filter Bar**: Pill `Semua` (aktif `#2E7D64`), `7 Hari`, `30 Hari`, dan tombol pemilih tanggal `calendar.svg`.
   - **Kartu Peta Rute (`144dp+`)**: Menampilkan rute dari perjalanan yang dipilih lengkap dengan kontrol zoom/layer/kompas dan penanda awal-akhir.
   - **Daftar "Terbaru"**: Setiap baris (`>=64dp`) menampilkan ikon `route.svg`, hari & tanggal lokal Bahasa Indonesia (`Kam, 26 Nov 2026`), rentang jam (`15:57 – 16:09`), serta jarak di sisi kanan (`5,11 km`).
4. **Tab 3 — Statistik**:
   - **Header**: Judul *"Statistik"*, subjudul *"Ringkasan performa perjalanan"*.
   - **Segmented Control**: `Minggu` | `Bulan` | `Tahun` dalam kapsul `#0F1A1A` dengan seleksi `#2E7D64`.
   - **Kartu Total Jarak**: Angka besar `Manrope` (`64,4 km`) di kiri + indikator bar bertingkat `#49CDA5` di kanan.
   - **3 Kartu Metrik Kompak Sejajar**: `Durasi` (`HH:mm:ss`), `Rata-rata` (`km/j`), dan `Maksimum` (`km/j`).
   - **Kartu Area Chart (`144dp+`)**: Kurva spline mulus dengan garis `#49CDA5` dan arsiran gradasi vertikal `#5949CDA5 -> #000F1A1A` yang dihitung murni dari data perjalanan nyata, ditambah kartu ringkas konsumsi BBM (`km/L` & `FuelLevelAnim`).
5. **Tab 4 — Pengaturan**:
   - **Header**: Judul *"Pengaturan"*, subjudul *"Kelola aplikasi"*.
   - **Kartu Menu Terstruktur**: Satu panel `#0F1A1A` ber-radius `18dp` dengan pemisah tipis `#1AF1F5F4` berisi tepat 6 baris sesuai mockup (`minHeight: 60dp`, ikon `24dp` kiri, judul + subjudul dua baris, dan `chevron.svg` kanan):
     1. **Tampilan** — *Tema, ikon, dan ilustrasi*
     2. **Pelacakan & GPS** — *Auto tracking dan akurasi*
     3. **Perawatan** — *Interval servis dan pengingat*
     4. **Bensin & Konsumsi** — *Harga, efisiensi, dan estimasi*
     5. **Data & Backup** — *Ekspor, impor, dan reset*
     6. **Tentang** — *Versi aplikasi dan kredit*

---

## 5. Integrasi Flutter + Kotlin Native (`android/`)

 Pembagian tanggung jawab antara Flutter UI dan layanan/komponen Android Native di `android/app/src/main/`:

1. **Android 12+ Native Splash & Seamless Handoff (`MainActivity.kt` + `odo_splash_theme.xml` + `styles.xml`)**:
   - Memanggil `installSplashScreen()` dari `androidx.core:core-splashscreen:1.0.1` di `MainActivity.onCreate` dengan latar `@color/odo_background` (`#0B1112`) dan ikon `@drawable/odo_splash_logo`, lalu langsung menyerahkan frame pertama ke layar Splash full-bleed Flutter tanpa kedipan putih/hitam.
2. **Adaptive Launcher Icon API 26+ & Legacy Icon API 24–25**:
   - `mipmap-anydpi-v26/ic_launcher.xml` memadukan `@color/odo_surface` dan `@drawable/odo_launcher_foreground`.
   - `mipmap-mdpi` s.d. `mipmap-xxxhdpi/ic_launcher.png` diperbarui dari `assets/branding/app_icon.svg` untuk kompatibilitas `minSdk = 24`.
3. **Foreground Telemetry & Auto-Tracking Service (`TelemetryService.kt` + Channel `com.motoodo.app/telemetry`)**:
   - Perekaman lokasi presisi tinggi (`FusedLocationProviderClient`), fusi sensor `Accelerometer` + `Gyroscope` untuk kemiringan motor (*lean angle*) & *G-force*, penyimpanan tahan-mati (*checkpoint*) ke `SharedPreferences("odo")`, dan notifikasi persisten berikon `@drawable/odo_tracking_gps`.
   - Perluasan method channel untuk sinkronisasi state **Auto Tracking**, pembaruan ringkasan status perawatan/odometer ke AppWidget, serta impor/reset riwayat perjalanan agar penyimpanan Kotlin dan Flutter selalu konsisten satu pintu.
4. **Native Home Screen AppWidget 2x2 & 4x2 (`OdoWidgetSmallProvider.kt` & `OdoWidgetLargeProvider.kt`)**:
   - Mengimplementasikan desain **Widget 2 x 2** (*Odometer + kontrol cepat + 4 indikator servis*) dan **Widget 4 x 2** (*Wordmark kecil, angka Odometer Manrope, status GPS, 4 ikon servis, dan bitmap snapshot rute di sisi kanan 45%*) sesuai `reference-board.png` dan `layout-specification.md`.
   - Memanfaatkan langsung `odo_colors.xml`, font `inter_*` / `manrope_*`, dan vector drawable `odo_maintenance_*` / `odo_splash_logo` di `android/app/src/main/res/`. Ketuk area odometer membuka Dashboard; ketuk area peta membuka tab Riwayat; ketuk toggle mengubah status pelacakan.

---

## 6. Checklist Eksekusi Bertahap (Phase 1 s/d Phase 5)

Checklist ini dirancang modular agar pengerjaan dapat dieksekusi, diverifikasi, dan dilanjutkan per fase kapan saja:

### Phase 1 — Hygiene Build, `pubspec.yaml`, & Resource Native Android
- [ ] Rapikan daftar `assets:` di `pubspec.yaml`: kecualikan `assets/references/`, `assets/android/`, seluruh subfolder `.kt` di `assets/animations/*/`, serta file `.md` dan `.sh`.
- [ ] Pastikan seluruh aset fungsional Flutter terdaftar eksplisit (5 ilustrasi WebP, 6 branding SVG, 2 Lottie JSON, 63 ikon SVG + `index.json`, 6 empty-state SVG + `copy-id.json`, 2 font TTF + 2 lisensi OFL, `maplibre-route-overlay.json` + `route-preview.svg`, `colors.json`, `tokens.json`, `manifest.json`).
- [ ] Hapus 5 file duplikat `android/app/src/main/res/drawable-nodpi/odo_*.webp` (~604 KB) agar tidak membengkakkan ukuran APK.
- [ ] Regenerasi `mipmap-*dpi/ic_launcher.png` dari `assets/branding/app_icon.svg` dan selaraskan `odo_splash_theme.xml` + `styles.xml` + `MainActivity.kt` (`installSplashScreen()`).
- [ ] Buat `lib/core/asset_registry.dart` yang memetakan konstanta seluruh aset fungsional (0 aset yatim/terlewat).

### Phase 2 — Design System, Animasi Porting 1:1, & Komponen Fondasi UI
- [ ] Selaraskan `lib/theme/app_theme.dart` dan `lib/core/formatters.dart` (format angka `id_ID` koma desimal `510,3 km`, tabular numerals `tnum`, responsif terhadap `textScaler`).
- [ ] Implementasikan ke-8 widget animasi hasil porting `.kt` (`SplashReveal`, `SplashLogoSequence`, `OdometerRollAnim`, `SpeedGaugeAnim`, `FuelLevelAnim`, `ServiceAlertPulse`, `TrackingIndicator`, `OdoPageTransition`) + integrasi 2 Lottie (`splash_pulse.json`, `cockpit_radar.json`) dengan dukungan penuh `reduceMotion`.
- [ ] Bangun komponen bersama: `OdoIllustrationHeader` (full-bleed dari atas layar + gradasi gelap halus), `OdoBottomNav` (4 tab pill hijau), `OdoSvgIcon`, `OdoEmptyState` (terhubung ke `copy-id.json`), dan `RouteCanvas` (berbasis `maplibre-route-overlay.json` + `route-preview.svg`).

### Phase 3 — Implementasi Splash Screen, Dashboard (Tab 1), & Live Cockpit
- [ ] Bangun `SplashScreen` sesuai mockup (`splash.webp` full-bleed, `logo.svg` + wordmark di area langit aman, `SplashReveal` + `SplashLogoSequence` + `splash_pulse.json`, indikator bawah).
- [ ] Bangun state manajemen aplikasi (`lib/core/app_state.dart`) untuk menghubungkan stream telemetri native, data 12 komponen perawatan motor, dan log konsumsi BBM.
- [ ] Bangun `DashboardTab` sesuai mockup: header `dashboard.webp` (*"Selamat Pagi / Perjalananmu hari ini"*), kartu Odometer + toggle Auto Tracking + status GPS berdampingan 60:40 dengan kartu Sparkline Rute, grid 4 perawatan motor (`Oli`, `Rem`, `Ban`, `Servis` + `ServiceAlertPulse`), dan kartu *Jarak 7 Hari* beserta mini bar chart.
- [ ] Bangun `CockpitSheet` (Speedometer busur `SpeedGaugeAnim`, indikator `cockpit_radar.json`, kemiringan motor *lean angle* & *G-force*, Trip A/B, kompas, dan kontrol Play/Pause/Stop).

### Phase 4 — Implementasi Riwayat (Tab 2), Statistik (Tab 3), Pengaturan (Tab 4), & Sub-Sheets
- [ ] Bangun `HistoryTab`: header `history.webp`, ringkasan total perjalanan & km, filter pill `Semua` / `7 Hari` / `30 Hari` + `calendar.svg`, pencarian `search.svg`, kartu peta rute interaktif (zoom, layer, kompas, flag, offline fallback), daftar perjalanan *Terbaru*, serta `TripDetailSheet` (edit, hapus, bagikan, ekspor GPX).
- [ ] Bangun `StatisticsTab`: header `statistics.webp`, segmented `Minggu` / `Bulan` / `Tahun`, kartu *Total Jarak*, 3 kartu metrik kompak (*Durasi*, *Rata-rata*, *Maksimum*), kartu kurva **Area Chart** mulus dari data asli, dan ringkasan efisiensi BBM.
- [ ] Bangun `SettingsTab` dengan kartu 6 baris menu persis mockup (*Tampilan*, *Pelacakan & GPS*, *Perawatan*, *Bensin & Konsumsi*, *Data & Backup*, *Tentang*) beserta seluruh sub-sheet fungsionalnya (`MaintenanceSheet` 12 ikon servis, `FuelSheet` 6 ikon BBM + kalkulator + `FuelLevelAnim`, `AppearanceSheet` pratinjau branding/ikon/ilustrasi, `BackupSheet` ekspor/impor JSON & CSV, dan `AboutSheet` `wordmark_horizontal.svg` + lisensi OFL + `manifest.json`).

### Phase 5 — Android Home Screen Widget (2x2 & 4x2), Sinkronisasi Kotlin, & Verifikasi Akhir
- [ ] Perluas `MainActivity.kt` & `TelemetryService.kt` untuk sinkronisasi Auto Tracking, ekspor/impor riwayat, serta broadcast pembaruan AppWidget.
- [ ] Implementasikan `OdoWidgetSmallProvider.kt` (2x2) dan `OdoWidgetLargeProvider.kt` (4x2 dengan snapshot rute Canvas di sisi kanan) beserta layout XML dan metadata `appwidget-provider` di `AndroidManifest.xml`.
- [ ] Jalankan verifikasi menyeluruh: audit pemakaian 100% aset fungsional di kode, `flutter analyze`, `flutter test`, dan build APK untuk memastikan 0 error kompilasi dan ukuran APK tetap ramping.
