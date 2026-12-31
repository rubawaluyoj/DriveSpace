# DriveSpace iOS

> Added iCloud Drive backup destination. It requires the iCloud Documents capability and a correctly signed provisioning profile; the current unsigned IPA alone cannot activate iCloud sync.

Source code aplikasi native iPhone (SwiftUI) aktif berada di folder **[DriveSpace_iOS/](./DriveSpace_iOS/)**. Arsip **[DriveSpace_iOS_Source.zip](./DriveSpace_iOS_Source.zip)** adalah arsip lama dan tidak dipakai oleh proses build.

## Build IPA dari Windows dengan Codemagic

Repository ini sudah dilengkapi file `codemagic.yaml` di root. Codemagic akan memakai Mac cloud untuk menjalankan XcodeGen dan Xcode, lalu menghasilkan **unsigned `DriveSpace.ipa`** yang siap ditandatangani melalui Sideloadly.

1. Buka aplikasi DriveSpace yang sudah pernah ditambahkan di akun Codemagic.
2. Pastikan repository GitHub `rubawaluyoj/DriveSpace` dan branch `main` yang terhubung.
3. Pilih **Start new build**, workflow **DriveSpace iOS - Google OAuth IPA**, lalu branch `main`.
4. Setelah build berhasil, buka bagian **Artifacts** dan unduh `DriveSpace.ipa`.
5. Di Windows, buka Sideloadly, pilih IPA tersebut, lalu sign/install ke iPhone.

Workflow juga sudah dikonfigurasi untuk memulai build pada push ke branch `main`, asalkan webhook Codemagic untuk repository ini aktif. Jika build otomatis tidak muncul, jalankan langkah manual melalui **Start new build**.

GitHub Actions otomatis pada push dinonaktifkan agar commit tidak terus memicu runner macOS GitHub yang sebelumnya gagal dialokasikan. Workflow GitHub tetap tersedia untuk pemanggilan manual saja.

## Konfigurasi Google sebelum login

Folder source `DriveSpace_iOS/` telah berisi konfigurasi Client ID yang dipakai saat ini. Buat/kelola OAuth client tipe iOS di [Google Cloud Console](https://console.cloud.google.com/) untuk bundle ID `com.rubawaluyoj.drivespace`. Ikuti panduan `DriveSpace_iOS/README_ID.md`. Nilai OAuth harus diubah pada `DriveSpace_iOS/project.yml`; XcodeGen akan menghasilkan Info.plist dari file itu. Build Codemagic sekarang memakai folder source tersebut secara langsung dan tidak mengekstrak ZIP lama.

Jangan pernah memasukkan password Google atau Apple ID ke repository. Jangan menghapus foto asli sebelum memastikan backup berhasil dan file dapat dibuka dari Google Drive.

## Batasan iOS

Google Drive menjadi penyimpanan cloud untuk foto, video, dan dokumen. Namun aplikasi iOS yang terpasang serta data internalnya tetap menggunakan sebagian penyimpanan iPhone; iOS tidak mendukung menjalankan aplikasi native langsung dari Google Drive.
