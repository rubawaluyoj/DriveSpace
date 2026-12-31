# DriveSpace — Aplikasi iOS native untuk Google Drive

DriveSpace adalah aplikasi SwiftUI native (bukan PWA) yang memakai Google Drive sebagai tempat penyimpanan cloud. Aplikasi ini dibuat agar bisa dikembangkan dari Windows dan dibuild menjadi IPA melalui GitHub Actions (runner macOS), lalu dipasang ke iPhone memakai Sideloadly.

## Fitur versi awal

- Login Google.
- Menampilkan pemakaian kuota Google dan kapasitas paket dari endpoint `about.get`.
- Membuat folder `DriveSpace Backup` di Google Drive.
- Memilih foto/video melalui pemilih foto iOS.
- Memilih dokumen dari aplikasi Files.
- Upload bertahap/resumable ke Google Drive dengan chunk 8 MiB dan pemeriksaan ukuran file setelah upload.
- Menampilkan file yang disimpan di folder DriveSpace Backup.
- Mengunduh kembali file non-Google-Docs dan membagikan/menyimpannya ke Files.
- Menghapus foto/video asli dari Photos hanya setelah upload terverifikasi dan setelah pengguna menyetujui dialog konfirmasi.

## Batasan iOS yang perlu diketahui

- Aplikasi iOS dan data internal aplikasi tetap berjalan dari penyimpanan iPhone. iOS tidak mengizinkan aplikasi yang terpasang dipindahkan dan dijalankan langsung dari Google Drive.
- DriveSpace mengosongkan ruang terutama dengan backup foto/video/dokumen ke Drive lalu, atas persetujuan pengguna, menghapus item foto/video asli dari Perpustakaan Foto.
- Item yang dihapus dari Photos mungkin masih berada di album **Baru Dihapus** selama masa retensi Apple. Untuk mengosongkan ruang sepenuhnya, pengguna harus mengosongkan album tersebut secara manual.
- Penghapusan hanya tersedia untuk foto/video yang dipilih lewat pemilih foto iOS dan mempunyai asset identifier. File biasa dari aplikasi Files tidak dihapus dari lokasi sumber.
- Versi awal tidak melakukan backup otomatis di latar belakang. Saat upload berjalan, biarkan DriveSpace terbuka sampai selesai.
- File Google Docs/Sheets/Slides dapat terlihat sebagai file cloud tetapi ekspor/unduh formatnya belum disertakan pada versi awal.
- Google Drive tetap mempunyai batas kuota akun. File yang diunggah memakai kapasitas Google yang tersedia.

## 1. Siapkan Google Drive API dan OAuth

Lakukan langkah ini sekali untuk aplikasi pribadi:

1. Buka [Google Cloud Console](https://console.cloud.google.com/).
2. Buat project baru, misalnya `DriveSpace iPhone`.
3. Buka **APIs & Services → Library**, cari **Google Drive API**, lalu tekan **Enable**.
4. Buka **Google Auth Platform** atau **APIs & Services → OAuth consent screen**. Pilih tipe **External** untuk akun Google pribadi, isi nama aplikasi `DriveSpace`, email dukungan, dan email developer.
5. Saat status masih **Testing**, masukkan akun Gmail yang akan dipakai pada daftar **Test users**.
6. Buka **Clients / Credentials → Create OAuth client**. Pilih tipe aplikasi **iOS**.
7. Isi Bundle ID persis: `com.rubawaluyoj.drivespace`.
8. Buat client dan salin **iOS client ID**. Salin juga **iOS URL scheme / reversed client ID** yang diberikan Google.
9. Di bagian Data Access / Scopes, pastikan scope `https://www.googleapis.com/auth/drive.file` diizinkan. Scope ini membatasi akses aplikasi ke file yang dibuat atau dibuka/dibagikan secara khusus kepada aplikasi; DriveSpace mengelola folder backup miliknya sendiri.

Catatan: Google Sign-In SDK memerlukan iOS OAuth Client ID serta URL scheme yang dibalik. Jangan mengirim Client ID rahasia atau token akses ke orang lain. Client ID iOS sendiri adalah identifier publik aplikasi, bukan password.

## 2. Masukkan Client ID ke source

Buka folder `Sources`.

### File `AppConfig.swift`

Ganti:

```swift
static let googleClientID = "REPLACE_WITH_IOS_OAUTH_CLIENT_ID"
```

menjadi Client ID iOS milik bos, misalnya formatnya:

```swift
static let googleClientID = "1234567890-abcde.apps.googleusercontent.com"
```

### File `Info.plist`

Ganti isi `GIDClientID` dengan Client ID yang sama.

Ganti scheme di `CFBundleURLSchemes` dengan reversed client ID persis dari Google Cloud Console. Format biasanya seperti:

```text
com.googleusercontent.apps.1234567890-abcde
```

Jangan menggunakan contoh di atas sebagai kredensial; gunakan nilai dari project Google milik sendiri.

## 3. Build dari Windows melalui GitHub Actions

Windows tidak memiliki Xcode. Toolchain resmi Apple untuk mengompilasi aplikasi iOS adalah Xcode yang berjalan di macOS. Agar bos tetap bisa bekerja dari Windows, repository ini sudah disertai workflow GitHub yang memakai runner macOS untuk membuat IPA tanpa tanda tangan. Sideloadly akan menandatangani IPA saat instalasi.

1. Buat repository GitHub baru, misalnya `DriveSpace-iOS`.
2. Upload seluruh isi folder proyek ini ke repository tersebut, termasuk folder tersembunyi `.github/workflows`.
3. Pastikan file `.github/workflows/build-ipa.yml` ikut terunggah. Di GitHub, aktifkan Actions bila diminta.
4. Setiap push ke branch `main` atau `master` akan menjalankan build. Bos juga bisa membuka tab **Actions → Build DriveSpace IPA (unsigned for Sideloadly) → Run workflow**.
5. Tunggu sampai workflow selesai dengan status hijau.
6. Buka hasil workflow, bagian **Artifacts**, lalu download `DriveSpace-unsigned-IPA`.
7. Ekstrak ZIP artifact. Di dalamnya terdapat `DriveSpace.ipa`.


### Cara mengirim source dari PowerShell (opsional)

Di Windows, ekstrak ZIP proyek, buka PowerShell pada folder `DriveSpace_iOS`, lalu jalankan:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\PUSH_TO_GITHUB.ps1
```

Masukkan URL repository GitHub yang sudah dibuat (format `https://github.com/USERNAME/DriveSpace-iOS.git`). Script ini mengirim semua file, termasuk workflow tersembunyi `.github`. Bila Git belum terpasang, instal [Git for Windows](https://git-scm.com/download/win) terlebih dahulu.

## 4. Install melalui Sideloadly di Windows

1. Pasang Sideloadly dari [situs resminya](https://sideloadly.io/).
2. Pastikan driver Apple yang diperlukan terpasang dan iPhone terdeteksi lewat USB. Tekan **Trust This Computer** di iPhone bila diminta.
3. Jalankan Sideloadly dan masukkan `DriveSpace.ipa`.
4. Masukkan Apple ID milik sendiri di Sideloadly untuk proses signing. Jangan pernah mengirim password Apple ID ke saya atau menaruhnya di repository.
5. Tekan **Start** dan ikuti proses instalasi.
6. Bila iPhone meminta kepercayaan developer, buka **Settings → General → VPN & Device Management**, lalu trust profil developer yang sesuai.
7. Buka DriveSpace dan masuk dengan akun Google yang telah ditambahkan sebagai Test User.

Dengan Apple ID gratis, aplikasi sideload biasanya perlu ditandatangani ulang secara berkala; FAQ Sideloadly menyebut batas masa aktif 7 hari untuk akun developer gratis. Gunakan fitur refresh Sideloadly atau pasang ulang dengan bundle ID dan Apple ID yang sama.

## 5. Tes pertama yang disarankan

Jangan langsung menghapus foto penting. Tes dahulu dengan satu gambar yang tidak penting:

1. Masuk ke DriveSpace.
2. Pilih satu gambar untuk backup.
3. Tunggu pesan upload berhasil dan verifikasi ukuran selesai.
4. Buka Google Drive lewat browser dan cek folder `DriveSpace Backup`.
5. Unduh gambar dari daftar DriveSpace dan pastikan bisa dibuka.
6. Baru uji alur penghapusan foto asli. Jika tidak ingin menghapus, pilih **Jangan hapus**.

## 6. Catatan keamanan dan privasi

- Aplikasi tidak meminta password Google. Login dilakukan lewat Google Sign-In.
- Scope yang diminta adalah `drive.file`, bukan akses penuh ke seluruh isi Drive.
- File asli tidak dihapus sebelum upload berhasil dan ukuran di Drive diverifikasi.
- Penghapusan foto asli memerlukan persetujuan terpisah pada dialog iOS dalam aplikasi.
- Belum ada enkripsi file tambahan di sisi aplikasi; Google Drive menyimpan file menggunakan proteksi penyimpanan Google. Hindari mengunggah dokumen sangat sensitif sebelum menambahkan enkripsi end-to-end.

## Dokumentasi teknis

- [Google Sign-In iOS](https://developers.google.com/identity/sign-in/ios/start-integrating)
- [Akses Google API dari iOS](https://developers.google.com/identity/sign-in/ios/api-access)
- [Drive API scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)
- [Drive resumable uploads](https://developers.google.com/workspace/drive/api/guides/manage-uploads)
- [Apple Xcode](https://developer.apple.com/documentation/xcode)
