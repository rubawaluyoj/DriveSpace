# DriveSpace — Aplikasi iOS native untuk Google Drive

DriveSpace adalah aplikasi SwiftUI native (bukan PWA) yang memakai Google Drive sebagai tempat penyimpanan cloud. Source dapat dikembangkan dari Windows dan dibuild menjadi IPA melalui GitHub Actions (runner macOS), lalu dipasang ke iPhone memakai Sideloadly.

## Fitur versi awal

- Login Google.
- Menampilkan pemakaian kuota Google dan kapasitas paket dari endpoint `about.get`.
- Membuat folder `DriveSpace Backup` di Google Drive.
- Memilih foto/video melalui pemilih foto iOS.
- Memilih dokumen dari aplikasi Files.
- Upload resumable ke Google Drive dengan chunk 8 MiB dan pemeriksaan ukuran file setelah upload.
- Menampilkan file yang disimpan di folder DriveSpace Backup.
- Mengunduh kembali file non-Google-Docs dan membagikan/menyimpannya ke Files.
- Menghapus foto/video asli dari Photos hanya setelah upload terverifikasi dan setelah pengguna menyetujui dialog konfirmasi.

## Batasan iOS

- Aplikasi iOS dan data internal aplikasi tetap menggunakan penyimpanan iPhone. iOS tidak mengizinkan aplikasi yang terpasang dipindahkan dan dijalankan langsung dari Google Drive.
- DriveSpace mengosongkan ruang terutama dengan backup foto/video/dokumen ke Drive lalu, atas persetujuan pengguna, menghapus item foto/video asli dari Perpustakaan Foto.
- Item yang dihapus dari Photos mungkin masih berada di album **Baru Dihapus**. Untuk membebaskan ruang sepenuhnya, pengguna mungkin perlu mengosongkan album tersebut secara manual.
- Versi awal tidak melakukan backup otomatis di latar belakang. Saat upload berjalan, biarkan DriveSpace terbuka sampai selesai.
- File Google Docs/Sheets/Slides belum diekspor ke format unduhan pada versi awal.

## Setup Google Drive API dan OAuth

1. Buka [Google Cloud Console](https://console.cloud.google.com/), buat project, lalu aktifkan **Google Drive API**.
2. Konfigurasikan OAuth consent screen / Google Auth Platform. Untuk pengujian pribadi, tambahkan akun Google sebagai Test User.
3. Buat OAuth Client ID bertipe **iOS** dengan Bundle ID `com.rubawaluyoj.drivespace`.
4. Salin iOS Client ID dan reversed client ID / URL scheme yang diberikan Google.
5. Pastikan scope `https://www.googleapis.com/auth/drive.file` disetujui.

### Konfigurasi source

- Ganti placeholder `REPLACE_WITH_IOS_OAUTH_CLIENT_ID` di `Sources/AppConfig.swift`.
- Isi nilai `GIDClientID` di `Sources/Info.plist` dengan Client ID yang sama.
- Ganti `CFBundleURLSchemes` di `Sources/Info.plist` dengan reversed client ID persis dari Google.

Jangan pernah memasukkan password Google atau Apple ID ke source maupun repository. Client ID iOS adalah identifier aplikasi, bukan password.

## Build dari Windows melalui GitHub Actions

Windows tidak menjalankan Xcode secara lokal. Repository ini menyertakan workflow `.github/workflows/build-ipa.yml` yang memakai runner macOS GitHub untuk membuat IPA unsigned.

1. Push source ke branch `main`.
2. Buka tab **Actions** pada repository dan jalankan workflow **Build DriveSpace IPA (unsigned for Sideloadly)**, atau tunggu trigger otomatis setelah push.
3. Setelah workflow selesai, buka hasil run dan unduh artifact `DriveSpace-unsigned-IPA`.
4. Ekstrak artifact untuk memperoleh `DriveSpace.ipa`.

## Instalasi melalui Sideloadly

1. Instal Sideloadly dari [situs resminya](https://sideloadly.io/).
2. Hubungkan iPhone melalui USB dan pilih **Trust This Computer** bila diminta.
3. Masukkan `DriveSpace.ipa` ke Sideloadly dan lakukan signing menggunakan Apple ID milik sendiri.
4. Setelah instalasi, ikuti petunjuk kepercayaan developer pada iPhone bila diperlukan.
5. Buka DriveSpace dan login menggunakan akun Google yang sudah ditambahkan sebagai Test User.

## Tes aman

Sebelum menghapus foto penting, uji menggunakan satu gambar yang tidak penting:

1. Login ke DriveSpace.
2. Pilih satu gambar untuk backup.
3. Tunggu upload selesai dan ukuran file terverifikasi.
4. Periksa folder `DriveSpace Backup` melalui Google Drive.
5. Unduh kembali file dan pastikan dapat dibuka.
6. Baru uji alur penghapusan foto asli; penghapusan selalu memerlukan persetujuan.

## Privasi dan keamanan

- Aplikasi tidak meminta password Google; autentikasi dilakukan melalui Google Sign-In.
- Scope `drive.file` membatasi akses aplikasi ke file yang dibuat atau dibuka/dibagikan kepada aplikasi, bukan akses penuh ke seluruh Drive.
- File asli tidak dihapus sebelum upload sukses dan ukuran di Drive diverifikasi.
- Penghapusan foto memerlukan persetujuan pengguna.
- Versi awal belum menyediakan enkripsi end-to-end tambahan di sisi aplikasi.

## Dokumentasi

- [Google Sign-In iOS](https://developers.google.com/identity/sign-in/ios/start-integrating)
- [Google API access on iOS](https://developers.google.com/identity/sign-in/ios/api-access)
- [Drive API scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)
- [Drive resumable uploads](https://developers.google.com/workspace/drive/api/guides/manage-uploads)
- [Apple Xcode](https://developer.apple.com/documentation/xcode)
