import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = DriveSpaceViewModel()
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showSignOutConfirmation = false
    @State private var pendingGoogleDelete: DriveFile?
    @State private var pendingICloudDelete: ICloudDriveFile?
    @State private var isSelectingFiles = false
    @State private var selectedGoogleFileIDs = Set<String>()
    @State private var selectedICloudFileIDs = Set<String>()
    @State private var showCreateFolderPrompt = false
    @State private var newFolderName = ""
    @State private var showMovePicker = false

    var body: some View {
        NavigationStack {
            Group {
                if model.isSignedIn || model.iCloudIsAvailable {
                    dashboard
                } else {
                    signInScreen
                }
            }
            .background(Color(red: 0.035, green: 0.055, blue: 0.10).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.isSignedIn || model.iCloudIsAvailable {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Segarkan penyimpanan", systemImage: "arrow.clockwise") {
                                Task { await model.refreshSelectedStorage() }
                            }
                            if model.isSignedIn {
                                Button("Keluar dari akun Google", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                                    showSignOutConfirmation = true
                                }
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
        .task {
            await model.restoreSignIn()
            await model.refreshICloudData()
        }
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
        .confirmationDialog(
            "Hapus file backup Google Drive?",
            isPresented: Binding(
                get: { pendingGoogleDelete != nil },
                set: { if !$0 { pendingGoogleDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Hapus permanen dari Google Drive", role: .destructive) {
                if let file = pendingGoogleDelete {
                    Task { await model.deleteGoogleBackupFile(file) }
                }
                pendingGoogleDelete = nil
            }
            Button("Batal", role: .cancel) { pendingGoogleDelete = nil }
        } message: {
            Text("File ini akan dihapus dari akun Google Drive Anda, bukan hanya dari daftar DriveSpace.")
        }
        .confirmationDialog(
            "Pindahkan file ke folder tujuan",
            isPresented: $showMovePicker,
            titleVisibility: .visible
        ) {
            if model.selectedDestination == .googleDrive {
                Button("Folder utama · DriveSpace Backup") {
                    moveSelectedGoogleFiles(to: nil)
                }
                ForEach(model.files.filter { $0.isFolder }) { folder in
                    Button(folder.name) {
                        moveSelectedGoogleFiles(to: folder.id)
                    }
                }
            } else {
                Button("Folder utama · DriveSpace Backup") {
                    moveSelectedICloudFiles(to: nil)
                }
                ForEach(model.iCloudFiles.filter { $0.isDirectory }) { folder in
                    Button(folder.name) {
                        moveSelectedICloudFiles(to: folder.url)
                    }
                }
            }
            Button("Batal", role: .cancel) {}
        } message: {
            Text("Pilih folder tujuan. Pemindahan berlaku di akun cloud Anda.")
        }
        .confirmationDialog(
            "Hapus file backup iCloud?",
            isPresented: Binding(
                get: { pendingICloudDelete != nil },
                set: { if !$0 { pendingICloudDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Hapus permanen dari iCloud Drive", role: .destructive) {
                if let file = pendingICloudDelete {
                    Task { await model.deleteICloudBackupFile(file) }
                }
                pendingICloudDelete = nil
            }
            Button("Batal", role: .cancel) { pendingICloudDelete = nil }
        } message: {
            Text("File akan dihapus dari folder DriveSpace Backup di iCloud Drive dan tersinkron ke perangkat Apple lain.")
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
                    Text("Penyimpanan cloud Google Drive dan iCloud Drive")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 14) {
                    featureRow("cloud", title: "Simpan ke Google Drive", detail: "File dicadangkan ke akun Google Anda.")
                    featureRow("icloud", title: "Simpan ke iCloud Drive", detail: "File disinkronkan ke perangkat Apple lain melalui akun iCloud.")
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
                Button {
                    Task {
                        await model.refreshICloudData()
                        if !model.iCloudIsAvailable {
                            model.errorMessage = model.iCloudStatusMessage
                        }
                    }
                } label: {
                    Label("Coba buka iCloud Drive", systemImage: "icloud")
                        .fontWeight(.semibold)
                        .foregroundStyle(.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }
                .disabled(model.isWorking)
                if model.isWorking { ProgressView().tint(.white) }
                Text("DriveSpace tidak menambah kapasitas chip iPhone. Aplikasi ini menyimpan salinan foto, video, dan dokumen ke layanan cloud yang Anda pilih.")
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
                    Text(model.accountEmail ?? (model.isSignedIn ? "Akun Google terhubung" : "iCloud Drive terhubung"))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.58))
                }
                destinationPicker
                if model.selectedDestination == .googleDrive {
                    quotaCard
                } else {
                    iCloudStatusCard
                }
                fileManagementControls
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
                        Text(model.selectedDestination == .googleDrive ? "Google Drive Backup" : "iCloud Drive Backup")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await model.refreshSelectedStorage() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        .disabled(model.isWorking)
                    }
                    if model.selectedDestination == .googleDrive {
                        if model.files.isEmpty {
                            emptyFilesCard
                        } else {
                            LazyVGrid(columns: compactGridColumns, alignment: .leading, spacing: 9) {
                                ForEach(model.files) { file in
                                    googleFileTile(file)
                                }
                            }
                            .padding(9)
                            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
                        }
                    } else {
                        if model.iCloudFiles.isEmpty {
                            iCloudEmptyFilesCard
                        } else {
                            VStack(spacing: 0) {
                                ForEach(model.iCloudFiles) { file in
                                    iCloudFileRow(file)
                                    if file.id != model.iCloudFiles.last?.id {
                                        Divider().overlay(.white.opacity(0.08)).padding(.leading, 58)
                                    }
                                }
                            }
                            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
                        }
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
                Text("Catatan: aplikasi dan sebagian cache tetap berada di iPhone. Salinan iCloud disinkronkan oleh iCloud saat perangkat terhubung dan ruang akun mencukupi. Menyimpan ke iCloud tidak menghapus foto asli.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.48))
                    .padding(.top, 4)
            }
            .padding(20)
        }
        .refreshable { await model.refreshSelectedStorage() }
        .onChange(of: model.selectedDestination) { _, newValue in
            isSelectingFiles = false
            selectedGoogleFileIDs.removeAll()
            selectedICloudFileIDs.removeAll()
            if newValue == .iCloudDrive {
                Task { await model.refreshICloudData() }
            }
        }
    }

    private var compactGridColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: 10, alignment: .top),
            count: 3
        )
    }

    private func googleFileTile(_ file: DriveFile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // GeometryReader constrains every thumbnail to its own grid cell.
            // This prevents wide source images from expanding over neighbouring cards.
            GeometryReader { geometry in
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let thumbnail = model.fileThumbnails[file.id] {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .scaledToFill()
                                .frame(
                                    width: geometry.size.width,
                                    height: geometry.size.height
                                )
                                .clipped()
                        } else {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(.white.opacity(0.075))
                                .overlay {
                                    Image(systemName: iconFor(mimeType: file.mimeType))
                                        .font(.system(size: 27, weight: .medium))
                                        .foregroundStyle(.cyan)
                                }
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    VStack {
                        HStack {
                            if isSelectingFiles, !file.isFolder {
                                Button {
                                    toggleGoogleFileSelection(file)
                                } label: {
                                    Image(systemName: selectedGoogleFileIDs.contains(file.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 23))
                                        .foregroundStyle(selectedGoogleFileIDs.contains(file.id) ? .cyan : .white)
                                        .background(.black.opacity(0.45), in: Circle())
                                }
                            } else if file.isFolder && !isSelectingFiles {
                                Button {
                                    Task { await model.openGoogleFolder(file) }
                                } label: {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(.white)
                                        .padding(4)
                                        .background(.black.opacity(0.52), in: Circle())
                                }
                                .disabled(model.isWorking)
                            }
                            Spacer()
                        }
                        Spacer()
                        HStack(spacing: 7) {
                            Spacer()
                            if !file.isFolder {
                                Button {
                                    Task { await model.download(file) }
                                } label: {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.system(size: 23))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .cyan)
                                        .background(.black.opacity(0.52), in: Circle())
                                }
                                .disabled(model.isWorking || file.isGoogleDocument)

                                Button {
                                    pendingGoogleDelete = file
                                } label: {
                                    Image(systemName: "trash.circle.fill")
                                        .font(.system(size: 23))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .red)
                                        .background(.black.opacity(0.52), in: Circle())
                                }
                                .disabled(model.isWorking)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(5)
                }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)

            Text(file.name)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .topLeading)

            Text(file.isFolder ? "Folder" : file.byteCount.driveSpaceFormatted)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.52))
                .lineLimit(1)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .stroke(selectedGoogleFileIDs.contains(file.id) ? Color.cyan : Color.clear, lineWidth: 1.5)
        )
        .task {
            if !file.isFolder {
                await model.loadThumbnail(for: file)
            }
        }
    }

    private var destinationPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lokasi backup")
                .font(.headline)
                .foregroundStyle(.white)
            Picker("Lokasi backup", selection: $model.selectedDestination) {
                Text("Google Drive").tag(BackupDestination.googleDrive)
                    .disabled(!model.isSignedIn)
                Text("iCloud Drive").tag(BackupDestination.iCloudDrive)
            }
            .pickerStyle(.segmented)
            .tint(.cyan)
        }
    }

    private var iCloudStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "icloud.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 3) {
                    Text("iCloud Drive")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(model.iCloudIsAvailable ? "Tersedia di akun Apple Anda" : "Belum tersedia")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
            }
            Text(model.iCloudStatusMessage)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
            Text("Folder: iCloud Drive/DriveSpace/DriveSpace Backup")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.48))
            Text("File memakai kuota iCloud utama Apple Account Anda. Cek pemakaian di Pengaturan iPhone → nama Anda → iCloud → Kelola Penyimpanan.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.48))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.13, green: 0.22, blue: 0.39), Color(red: 0.08, green: 0.13, blue: 0.27)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.10), lineWidth: 1))
    }

    private var selectedFileCount: Int {
        model.selectedDestination == .googleDrive
            ? selectedGoogleFileIDs.count
            : selectedICloudFileIDs.count
    }

    private var fileManagementControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            folderLocationBar
            HStack(spacing: 10) {
                Button {
                    isSelectingFiles.toggle()
                    selectedGoogleFileIDs.removeAll()
                    selectedICloudFileIDs.removeAll()
                } label: {
                    Label(isSelectingFiles ? "Selesai" : "Pilih file", systemImage: isSelectingFiles ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.cyan)

                Button {
                    newFolderName = ""
                    showCreateFolderPrompt = true
                } label: {
                    Label("Folder baru", systemImage: "folder.badge.plus")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.cyan)

                Spacer(minLength: 4)

                if selectedFileCount > 0 {
                    Button {
                        showMovePicker = true
                    } label: {
                        Label("Pindahkan (\(selectedFileCount))", systemImage: "folder")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.blue.opacity(0.85), in: Capsule())
                }
            }

            if isSelectingFiles {
                Text("Tandai file dengan ikon centang, lalu pilih folder tujuan. Folder tidak ikut dipilih.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
            }

            if showCreateFolderPrompt {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Nama folder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                    TextField("Masukkan nama folder", text: $newFolderName)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.sentences)
                        .autocorrectionDisabled()
                    HStack {
                        Spacer()
                        Button("Batal") {
                            showCreateFolderPrompt = false
                            newFolderName = ""
                        }
                        .foregroundStyle(.white.opacity(0.7))
                        Button("Buat") {
                            let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                            showCreateFolderPrompt = false
                            newFolderName = ""
                            Task { await model.createFolder(named: name) }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(.cyan)
                        .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isWorking)
                    }
                }
                .padding(13)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(14)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
    }

    private var folderLocationBar: some View {
        HStack(spacing: 8) {
            Button {
                Task {
                    if model.selectedDestination == .googleDrive {
                        await model.goToGoogleRootFolder()
                    } else {
                        await model.goToICloudRootFolder()
                    }
                }
            } label: {
                Label("DriveSpace Backup", systemImage: "house.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .disabled(model.isWorking)

            if model.selectedDestination == .googleDrive, let current = model.googleFolderStack.last {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                Text(current.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    Task { await model.goToGoogleParentFolder() }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .foregroundStyle(.cyan)
                }
                .disabled(model.isWorking)
            } else if model.selectedDestination == .iCloudDrive, let current = model.iCloudFolderStack.last {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                Text(current.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    Task { await model.goToICloudParentFolder() }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .foregroundStyle(.cyan)
                }
                .disabled(model.isWorking)
            }
        }
    }

    private func moveSelectedGoogleFiles(to folderID: String?) {
        let ids = Array(selectedGoogleFileIDs)
        Task {
            await model.moveGoogleFiles(ids, to: folderID)
            selectedGoogleFileIDs.removeAll()
            isSelectingFiles = false
        }
    }

    private func moveSelectedICloudFiles(to folderURL: URL?) {
        let ids = Array(selectedICloudFileIDs)
        Task {
            await model.moveICloudFiles(ids, to: folderURL)
            selectedICloudFileIDs.removeAll()
            isSelectingFiles = false
        }
    }

    private func toggleGoogleFileSelection(_ file: DriveFile) {
        guard !file.isFolder else { return }
        if selectedGoogleFileIDs.contains(file.id) {
            selectedGoogleFileIDs.remove(file.id)
        } else {
            selectedGoogleFileIDs.insert(file.id)
        }
    }

    private func toggleICloudFileSelection(_ file: ICloudDriveFile) {
        guard !file.isDirectory else { return }
        if selectedICloudFileIDs.contains(file.id) {
            selectedICloudFileIDs.remove(file.id)
        } else {
            selectedICloudFileIDs.insert(file.id)
        }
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

    private var iCloudEmptyFilesCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "icloud")
                .font(.system(size: 30))
                .foregroundStyle(.white.opacity(0.42))
            Text("Belum ada file di iCloud Drive")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Pilih Foto & Video atau File untuk menyimpan salinan ke iCloud.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.48))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
    }

    private func iCloudFileRow(_ file: ICloudDriveFile) -> some View {
        HStack(spacing: 12) {
            if isSelectingFiles && !file.isDirectory {
                Button {
                    toggleICloudFileSelection(file)
                } label: {
                    Image(systemName: selectedICloudFileIDs.contains(file.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(selectedICloudFileIDs.contains(file.id) ? .cyan : .white.opacity(0.65))
                }
            }
            Button {
                if file.isDirectory && !isSelectingFiles {
                    Task { await model.openICloudFolder(file) }
                } else if !file.isDirectory && isSelectingFiles {
                    toggleICloudFileSelection(file)
                }
            } label: {
                RoundedRectangle(cornerRadius: 11)
                    .fill(.white.opacity(0.08))
                    .frame(width: 42, height: 42)
                    .overlay {
                        Image(systemName: file.isDirectory ? "folder.fill" : iconFor(mimeType: mimeType(for: file.name)))
                            .font(.title3)
                            .foregroundStyle(.cyan)
                    }
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 4) {
                Text(file.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(file.isDirectory ? "Folder" : file.byteCount.driveSpaceFormatted)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.48))
                if !file.isDirectory {
                    Text(file.isUploaded ? "Tersinkron ke iCloud" : "Menunggu sinkronisasi iCloud")
                        .font(.caption2)
                        .foregroundStyle(file.isUploaded ? .green : .orange)
                } else {
                    Text("Folder")
                        .font(.caption2)
                        .foregroundStyle(.cyan)
                }
            }
            Spacer(minLength: 4)
            if !file.isDirectory {
                HStack(spacing: 12) {
                    Button {
                        Task { await model.downloadICloudFile(file) }
                    } label: {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.cyan)
                    }
                    .disabled(model.isWorking || !file.isUploaded)
                    .opacity(file.isUploaded ? 1 : 0.35)

                    Button {
                        pendingICloudDelete = file
                    } label: {
                        Image(systemName: "trash")
                            .font(.title3)
                            .foregroundStyle(.red)
                    }
                    .disabled(model.isWorking)
                }
            }
        }
        .padding(13)
        .background(selectedICloudFileIDs.contains(file.id) ? Color.cyan.opacity(0.10) : Color.clear)
    }

    private func mimeType(for fileName: String) -> String? {
        let ext = URL(fileURLWithPath: fileName).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return nil }
        return type.preferredMIMEType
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
        if mimeType == "application/vnd.google-apps.folder" { return "folder.fill" }
        if mimeType.hasPrefix("image/") { return "photo" }
        if mimeType.hasPrefix("video/") { return "video" }
        if mimeType.hasPrefix("audio/") { return "waveform" }
        if mimeType.contains("pdf") { return "doc.richtext" }
        return "doc"
    }
}
