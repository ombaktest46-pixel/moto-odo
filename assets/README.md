# MOTO ODO 2.1 — assets
Paket aset modular untuk Kotlin + Jetpack Compose. Baca AUDIT.md untuk batasan.
1. Salin isi android/res/ ke app/src/main/res/ (review collision dahulu).
2. Gunakan painterResource untuk vector/XML dan WebP. SVG sumber tidak bisa langsung dibaca painterResource.
3. Salin OdoTokens.kt dan source animations ke package project; sesuaikan package.
4. Gunakan illustrations untuk artwork saja. UI, angka, chart dan teks harus native Compose.
5. Tambahkan font Inter/Manrope resmi sesuai typography/font-specification.md.
6. Ikuti references/layout-specification.md, termasuk widget 4×2 dan fallback font besar.
7. map-style hanya route overlay ringan; peta jalan lengkap membutuhkan provider terpisah.
8. Set manifest android:icon ke @mipmap/ic_launcher jika sesuai target API, dan sediakan legacy icon untuk API<26.
Jangan salin references/ ke APK. Paket bukan APK dan belum terintegrasi ke repo target.
