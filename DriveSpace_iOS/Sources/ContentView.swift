import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = DriveSpaceViewModel()
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showSignOutConfirmation = false

    var body: some View {
        NavigationStack {
            Group {
                if model.isSignedIn {
                    dashboard
                } else {
                    signInScreen
                }
            }
            .background(Color(red: 0.035, green: 0.055, blue: 0.10).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Segarkan penyimpanan", systemImage: "arrow.clockwise") {
                                Task { await model.refreshDriveData() }
                            }
                            Button("Keluar dari akun", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                                showSignOutConfirmation = true
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
        }
        .task { await model.restoreSignIn() }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoLibraryPicker { picked in
                Task { await model.uploadMedia(picked) }
            } onCancel: {}
            .ignoresSafeArea()
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task { await model.uploadDocuments(urls) }
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .alert("Hapus foto/video asli?", isPresented: $model.showDeleteConfirmation) {
            Button("Jangan hapus", role: .cancel) { model.cancelPhotoDeletion() }
            Button("Hapus yang sudah dibackup", role: .destructive) {
                Task { await model.deleteBackedUpOriginalPhotos() }
            }
        } message: {
            Text("Ada \(model.pendingPhotoDeletionCount) foto/video yang upload dan ukuran filenya sudah diverifikasi di Google Drive. Hanya item tersebut yang akan dihapus dari Perpustakaan Foto. Pastikan Anda memang ingin melanjutkan.")
        }
        .alert("DriveSpace", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "Terjadi kesalahan.")
        }
        .confirmationDialog("Keluar dari akun Google?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
            Button("Keluar", role: .destructive) { model.signOut() }
            Button("Batal", role: .cancel) {}
        }
    }

    private var signInScreen: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 52)
                ZStack {
                    RoundedRectangle(cornerRadius: 30)
                        .fill(LinearGradient(colors: [Color.blue.opacity(0.95), Color.cyan.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 112, height: 112)
                        .shadow(color: .cyan.opacity(0.22), radius: 25, y: 10)
                    Image(systemName: "externaldrive.connected.to.line.below")
                        .font(.system(size: 48, weight: .medium))
                        .foregroundStyle(.white)
                }
                VStack(spacing: 8) {
                    Text("DriveSpace")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Penyimpanan cloud nyata dari Google Drive")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 14) {
                    featureRow("cloud", title: "Simpan ke Google Drive", detail: "File asli dikirim ke akun Drive Anda.")
                    featureRow("photo.on.rectangle.angled", title: "Backup foto dan video", detail: "Pilih item yang ingin dicadangkan.")
                    featureRow("arrow.down.doc", title: "Unduh kembali", detail: "Ambil file cloud kapan saja.")
                    featureRow("checkmark.shield", title: "Penghapusan aman", detail: "Asli tidak dihapus sebelum upload diverifikasi dan Anda menyetujui.")
                }
                .padding(18)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
                Button {
                    Task { await model.signIn() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "g.circle.fill")
                            .font(.title2)
                        Text("Masuk dengan Google")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 17)
                    .background(Color.blue, in: RoundedRectangle(cornerRadius: 16))
                }
                .disabled(model.isWorking)
                if model.isWorking { ProgressView().tint(.white) }
                Text("DriveSpace tidak menambah kapasitas chip iPhone. Aplikasi ini mengosongkan ruang dengan menyimpan salinan file di Google Drive.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                Spacer(minLength: 30)
            }
            .padding(24)
        }
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Penyimpanan Anda")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(model.accountEmail ?? "Akun Google terhubung")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.58))
                }
                quotaCard
                VStack(alignment: .leading, spacing: 12) {
                    Text("Pindahkan ke cloud")
                        .font(.headline)
                        .foregroundStyle(.white)
                    HStack(spacing: 12) {
                        actionTile(icon: "photo.stack", title: "Foto & Video", subtitle: "Pilih dari Foto", tint: .cyan) {
                            showPhotoPicker = true
                        }
                        actionTile(icon: "doc.badge.plus", title: "File", subtitle: "Pilih dokumen", tint: .purple) {
                            showFileImporter = true
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("DriveSpace Backup")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await model.refreshDriveData() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        .disabled(model.isWorking)
                    }
                    if model.files.isEmpty {
                        emptyFilesCard
                    } else {
                        VStack(spacing: 0) {
                            ForEach(model.files) { file in
                                fileRow(file)
                                if file.id != model.files.last?.id {
                                    Divider().overlay(.white.opacity(0.08)).padding(.leading, 58)
                                }
                            }
                        }
                        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                if let url = model.downloadedURL {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("File siap disimpan")
                            .font(.headline)
                            .foregroundStyle(.white)
                        ShareLink(item: url) {
                            Label("Bagikan / Simpan ke Files", systemImage: "square.and.arrow.up")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.green.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(16)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                }
                if model.isWorking || !model.statusMessage.isEmpty {
                    HStack(spacing: 10) {
                        if model.isWorking { ProgressView().tint(.cyan) }
                        Text(model.statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }
                Text("Catatan: iOS tetap menyimpan aplikasi dan sebagian cache secara lokal. DriveSpace tidak bisa memindahkan instalasi aplikasi iOS ke Drive. Foto yang dihapus juga dapat tetap berada di album Baru Dihapus sampai dikosongkan di aplikasi Foto.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.48))
                    .padding(.top, 4)
            }
            .padding(20)
        }
        .refreshable { await model.refreshDriveData() }
    }

    private var quotaCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Google storage terpakai")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.66))
                    Text(model.quota?.usedBytes.driveSpaceFormatted ?? "—")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: "cloud.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.cyan)
            }
            if let quota = model.quota, let limit = quota.limitBytes, limit > 0 {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.12))
                        Capsule().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geometry.size.width * min(1, CGFloat(quota.usedBytes) / CGFloat(limit)))
                    }
                }
                .frame(height: 9)
                HStack {
                    Text("Total paket: \(limit.driveSpaceFormatted)")
                    Spacer()
                    Text("Sisa: \(max(0, limit - quota.usedBytes).driveSpaceFormatted)")
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))
                Text("Penggunaan total Google (Drive, Gmail, dan layanan Google lain).")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                Text("Kuota paket tidak tersedia dari Google API untuk akun ini.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(20)
        .background(LinearGradient(colors: [Color(red: 0.09, green: 0.27, blue: 0.42), Color(red: 0.08, green: 0.13, blue: 0.27)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.10), lineWidth: 1))
    }

    private var emptyFilesCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray")
                .font(.system(size: 30))
                .foregroundStyle(.white.opacity(0.42))
            Text("Belum ada file backup")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Pilih Foto & Video atau File untuk mulai menyimpan ke Google Drive.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.48))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
    }

    private func fileRow(_ file: DriveFile) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 11)
                .fill(.white.opacity(0.08))
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: iconFor(mimeType: file.mimeType))
                        .font(.title3)
                        .foregroundStyle(.cyan)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(file.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(file.byteCount.driveSpaceFormatted)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.48))
            }
            Spacer(minLength: 4)
            Button {
                Task { await model.download(file) }
            } label: {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.cyan)
            }
            .disabled(model.isWorking || file.isGoogleDocument)
            .opacity(file.isGoogleDocument ? 0.35 : 1)
        }
        .padding(13)
    }

    private func actionTile(icon: String, title: String, subtitle: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.52))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.07), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }

    private func featureRow(_ icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.cyan)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(detail).font(.caption).foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
        }
    }

    private func iconFor(mimeType: String?) -> String {
        guard let mimeType else { return "doc" }
        if mimeType.hasPrefix("image/") { return "photo" }
        if mimeType.hasPrefix("video/") { return "video" }
        if mimeType.hasPrefix("audio/") { return "waveform" }
        if mimeType.contains("pdf") { return "doc.richtext" }
        return "doc"
    }
}
