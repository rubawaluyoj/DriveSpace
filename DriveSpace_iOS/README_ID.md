# DriveSpace — Aplikasi iOS native untuk Google Drive

DriveSpace adalah aplikasi SwiftUI native (bukan PWA) yang memakai Google Drive sebagai tempat penyimpanan cloud. Source utama berada di folder ini dan dibuild menjadi IPA melalui Codemagic pada runner macOS.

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

## Backup dan sinkronisasi iCloud Drive

DriveSpace sekarang menyediakan dua tujuan penyimpanan: Google Drive dan iCloud Drive. Pilih **iCloud Drive** pada pilihan *Lokasi backup*, lalu pilih foto/video atau dokumen. File disalin ke folder **iCloud Drive/DriveSpace/DriveSpace Backup**. iOS mengunggah dan menyinkronkan file tersebut ke perangkat Apple lain yang memakai Apple Account yang sama.

**Syarat aktivasi iCloud (wajib sebelum fitur dapat berjalan):**

1. Aktifkan **iCloud Drive** pada iPhone dan pastikan perangkat masuk menggunakan Apple Account yang sama.
2. Pada Apple Developer account, daftarkan/aktifkan App ID `com.rubawaluyoj.drivespace` dengan capability **iCloud → iCloud Documents**.
3. Buat atau pilih iCloud container dengan identifier `iCloud.com.rubawaluyoj.drivespace`, lalu hubungkan container tersebut ke App ID.
4. Build aplikasi dengan provisioning profile dan signing certificate yang memuat entitlement iCloud Documents tersebut. Bundle ID dan entitlement container harus cocok dengan konfigurasi di `DriveSpace.entitlements`.

File workflow Codemagic yang ada saat ini menghasilkan **IPA unsigned** untuk proses sideload. IPA unsigned atau proses signing ulang yang tidak membawa entitlement iCloud yang sah tidak dapat mengaktifkan sinkronisasi iCloud. Jadi, meskipun source sudah memiliki implementasi dan entitlement, sinkronisasi baru benar-benar aktif setelah App ID dan build ditandatangani dengan konfigurasi iCloud yang sesuai. Apple menyatakan bahwa integrasi capability seperti iCloud memerlukan keanggotaan Apple Developer Program aktif; Personal Team gratis tidak cukup untuk mengaktifkan capability iCloud. Lihat [persyaratan akun developer Apple](https://developer.apple.com/help/account/membership/program-enrollment/).

DriveSpace tidak membuat ruang iCloud terpisah. File dalam container iCloud Documents menggunakan kuota iCloud yang sama dengan Photos, iCloud Drive, backup perangkat, dan layanan Apple Account lainnya. File aplikasi akan tampak dalam folder iCloud Drive/DriveSpace; pengguna dapat memeriksa total penggunaan melalui Pengaturan iPhone → nama Anda → iCloud → Kelola Penyimpanan. iCloud Documents tidak menggabungkan kuota Google Drive dengan iCloud; kedua penyedia tetap memiliki kuota masing-masing.

DriveSpace tidak menghapus foto asli saat menyimpan ke iCloud. Status file akan ditampilkan sebagai **Menunggu sinkronisasi iCloud** sampai sistem menandai bahwa file sudah diunggah. Aplikasi tidak menampilkan angka total/ruang kosong iCloud karena API iCloud Documents yang digunakan tidak menyediakan pembacaan kuota akun.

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

### File `project.yml` (sumber konfigurasi build)

Isi nilai `GIDClientID` dengan iOS Client ID dari Google Cloud Console.

Isi `CFBundleURLSchemes` dengan iOS URL scheme / reversed client ID yang diberikan Google. Kedua nilai harus berasal dari OAuth client iOS yang sama.

XcodeGen menulis ulang `Sources/Info.plist` setiap kali project dibuat. Karena itu, mengubah `Info.plist` saja tidak cukup; nilai di `project.yml` harus benar.

### File `AppConfig.swift`

File ini membaca `GIDClientID` langsung dari Info.plist aplikasi yang sudah dibangun. Jangan menaruh Client ID kedua di file Swift karena dapat menyebabkan konfigurasi berbeda.

### File `Info.plist`

File ini berisi nilai yang sama untuk build langsung. Saat Codemagic menjalankan XcodeGen, nilainya akan diselaraskan dari `project.yml`.

Gunakan Bundle ID `com.rubawaluyoj.drivespace` pada OAuth client iOS di Google Cloud Console. Jangan menggunakan contoh Client ID atau URL scheme milik project lain.

## 3. Build dari repository melalui Codemagic

Windows tidak memiliki Xcode. Toolchain resmi Apple untuk mengompilasi aplikasi iOS adalah Xcode yang berjalan di macOS. Repository ini menggunakan Codemagic untuk membangun aplikasi.

Folder `DriveSpace_iOS/` adalah source utama yang digunakan Codemagic. File `DriveSpace_iOS_Source.zip` hanya arsip cadangan; perubahan kode harus dilakukan pada folder `DriveSpace_iOS/`, bukan hanya pada ZIP. Workflow Codemagic memvalidasi Client ID dan URL scheme sebelum build, lalu memeriksa kembali konfigurasi pada hasil aplikasi.

1. Pastikan repository `rubawaluyoj/DriveSpace` terhubung ke Codemagic.
2. Pilih branch `main` dan workflow `DriveSpace iOS - Google OAuth IPA`.
3. Setiap push ke branch `main` memicu build otomatis.
4. Setelah sukses, unduh `DriveSpace.ipa` dari bagian **Artifacts** di hasil build Codemagic.


### Cara mengirim source dari PowerShell (opsional)

Di Windows, buka PowerShell pada folder source `DriveSpace_iOS`, lalu jalankan:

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
