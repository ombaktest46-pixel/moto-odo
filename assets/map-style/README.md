# Peta ringan
Style JSON adalah route-only MapLibre valid, tanpa tile jaringan, bukan basemap jalan lengkap. Isi source route dengan GeoJSON LineString GPS nyata.
Dashboard/widget: render polyline dengan Canvas atau bitmap cache; update ketika trip berubah, bukan tiap frame. Padding 16dp, garis biru 3dp, titik awal hijau, akhir biru, tanpa glow.
Riwayat: pasang basemap dari provider berlisensi jika diperlukan; sesuaikan source-layer dengan provider dan tampilkan attribution. Tidak ada API key atau layanan tile dalam paket ini.
Widget 4×2 memakai snapshot, bukan map interaktif. Jangan gunakan koordinat demo sebagai lokasi pengguna.
