# DriveSpace iOS

Source code aplikasi native iPhone (SwiftUI) tersedia dalam arsip **[DriveSpace_iOS_Source.zip](./DriveSpace_iOS_Source.zip)**.

## Build IPA dari Windows

Repository ini berisi workflow GitHub Actions yang membuka arsip source, menjalankan XcodeGen dan Xcode pada runner macOS, lalu mengunggah hasil `DriveSpace.ipa` sebagai artifact unsigned untuk Sideloadly.

1. Buka tab **Actions**.
2. Pilih **Build DriveSpace IPA (unsigned for Sideloadly)**.
3. Tekan **Run workflow** pada branch `main` atau lakukan push baru.
4. Setelah proses sukses, download artifact **DriveSpace-unsigned-IPA**.
5. Ekstrak artifact dan ambil `DriveSpace.ipa`.
6. Instal dan sign dengan Sideloadly di Windows.

## Konfigurasi Google sebelum login

Source di dalam ZIP masih memakai placeholder OAuth. Buat project di [Google Cloud Console](https://console.cloud.google.com/), aktifkan Google Drive API, buat OAuth Client ID tipe iOS untuk bundle ID `com.rubawaluyoj.drivespace`, lalu ikuti panduan rinci pada `DriveSpace_iOS/README_ID.md` setelah ZIP diekstrak.

Jangan pernah memasukkan password Google atau Apple ID ke repository. Jangan menghapus foto asli sebelum memastikan backup berhasil dan file dapat dibuka dari Google Drive.

## Batasan iOS

Google Drive menjadi penyimpanan cloud sungguhan untuk foto, video, dan dokumen. Namun aplikasi iOS yang terpasang serta data internalnya tetap menggunakan sebagian penyimpanan iPhone; iOS tidak mendukung menjalankan aplikasi native langsung dari Google Drive.
