# MOTO ODO 2.1 layout contract
Semua ukuran dp kecuali tipografi sp; referensi layar 360dp. Tidak ada horizontal scrolling utama.
Splash: gambar portrait full bleed, wordmark native terpisah pada safe area langit, reveal 650ms. Bukan screenshot background.
Dashboard: header landscape 144 tinggi; row odometer + map lebar 60:40, tinggi 152; 4 tile maintenance 64 tinggi; ringkasan tujuh hari 104 tinggi; bottom nav 64. Gutter 16, gap 8. Jika font besar, row menjadi kolom dan halaman scroll vertikal.
Riwayat: header 120; filter Semua / 7 hari / 30 hari; peta 144; daftar perjalanan row minimum 64, jarak kanan, tanggal + durasi kiri.
Statistik: header 120; segmented Minggu/Bulan/Tahun; total jarak 80; 3 metrik compact; chart area 144. Chart harus dari data asli, bukan ilustrasi atau gambar statis.
Pengaturan: header 120, row minimum 60, ikon 24, judul + subtitle, chevron; Tampilan, Pelacakan & GPS, Perawatan, Bensin & Konsumsi, Data & Backup, Tentang.
Bottom nav: dashboard, riwayat, statistik, pengaturan. Selected: pill hijau gelap + ikon mint; inactive: abu kehijauan. Jangan memberi semua ikon glow.
Widget 4×2: tinggi/lebar aktual mengikuti launcher, reference 320×144dp. Kiri 55%: wordmark kecil, odometer 28sp, GPS 12sp, empat ikon maintenance 24dp. Kanan 45%: snapshot route. Padding 12, radius 20. Klik angka membuka dashboard; map membuka trip. Tidak ada animasi berulang widget. Interaksi minimum target 48dp; ikon maintenance bersifat indikator bila ruang tidak mencukupi.
Widget 2×2 opsional: angka + status GPS, klik membuka dashboard. Jangan memaksa 4 tombol kecil.
Glass: fill surface alpha 92% di atas header; tanpa blur runtime. Border hanya pembatas seperlunya 1dp 10% putih.
Status maintenance lewat warna + label/semantik; warna tidak menjadi satu-satunya informasi.
