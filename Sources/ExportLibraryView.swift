import SwiftUI
import QuickLook
import QuickLookThumbnailing

struct ExportLibraryView: View {
    @ObservedObject var library: Library
    @State private var files: [ExportedFile]?
    @State private var failed = false
    @State private var revision = 0
    @State private var preview: URL?
    @State private var pending: [ExportedFile] = []
    @State private var type = ""

    private var query: String { library.query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func play(_ file: ExportedFile) {
        guard ExportLibrary.contains(file) else {
            revision += 1
            library.showToast(L10n.tr("exports.unavailable"))
            return
        }
        preview = file.url
    }

    private func cleanup(_ days: Int?) {
        let cutoff = days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }
        pending = ExportLibrary.cleanupTargets(files ?? [], before: cutoff)
        if pending.isEmpty { library.showToast(L10n.tr("library.toast.nothing_to_delete")) }
    }

    var body: some View {
        VStack(spacing: 0) {
            let listed = library.showsList
            let hasFiles = files?.isEmpty == false
            LibraryHeader(library: library, exportType: $type, cleanupExports: cleanup, hasExports: hasFiles)
                .frame(height: LibraryHeader.printsHeight + (listed && hasFiles ? LibraryHeader.tableHeaderHeight : 0))
            if let files, !files.isEmpty {
                GeometryReader { proxy in
                    let size = GridScrollView.cardSize(available: proxy.size.width - 38, spacing: 10)
                    ScrollView {
                        LazyVGrid(columns: [listed ? GridItem(.flexible()) : GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: listed ? 0 : 10) {
                            ForEach(files) { file in
                                ExportRow(file: file, listed: listed, last: file.id == files.last?.id,
                                          play: { play(file) }, remove: { pending = [file] })
                                    .frame(height: listed ? 50 : size.height)
                            }
                        }
                        .padding(.horizontal, 19)
                        .padding(.bottom, 76)
                    }
                }
            } else if failed || files != nil {
                VStack(spacing: 10) {
                    Image(systemName: failed ? "exclamationmark.triangle" : "film")
                        .font(.system(size: 28))
                        .foregroundStyle(Theme.secondaryText)
                    Text(L10n.tr(failed ? "exports.failed" : query.isEmpty && type.isEmpty ? "exports.empty" : "library.empty.no_results"))
                        .font(.system(size: 15, weight: .semibold))
                    Text(L10n.tr(failed ? "exports.retry" : query.isEmpty && type.isEmpty ? "exports.hint" : "exports.search_hint"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(Theme.primaryText)
        .quickLookPreview($preview)
        .alert(pending.count > 1 ? L10n.tr("exports.confirm_many", pending.count) : L10n.tr("exports.confirm"), isPresented: Binding(
            get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }
        ), presenting: pending) { targets in
            Button(L10n.tr("dialog.trash.confirm"), role: .destructive) {
                library.trashExports(targets)
            }
            Button(L10n.tr("common.cancel"), role: .cancel) {}
        } message: { targets in
            Text(targets.count == 1 ? L10n.tr("exports.detail", targets[0].url.lastPathComponent) : L10n.tr("exports.detail_many"))
        }
        .onReceive(NotificationCenter.default.publisher(for: ExportLibrary.changed)) { _ in revision += 1 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in revision += 1 }
        .task(id: "\(revision):\(library.sort.rawValue):\(type):\(query)") {
            let sort = library.sort
            let format = type
            let search = query
            if !search.isEmpty {
                do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            }
            let result = await Task.detached(priority: .userInitiated) { try? ExportLibrary.scan(query: search, type: format, sort: sort) }.value
            guard !Task.isCancelled else { return }
            failed = result == nil
            files = result
        }
    }
}

private struct ExportRow: View {
    let file: ExportedFile
    let listed: Bool
    let last: Bool
    let play: () -> Void
    let remove: () -> Void
    @Environment(\.displayScale) private var scale
    @State private var thumbnail: CGImage?
    @State private var hovered = false

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    var body: some View {
        Button(action: play) {
            Group {
                if listed {
                    ExportListCell(file: file, image: thumbnail, last: last)
                } else {
                    ExportGridCell(file: file, image: thumbnail)
                }
            }
            .allowsHitTesting(false)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickableButtonStyle())
        .help(file.url.path)
        .accessibilityLabel(L10n.tr("exports.play", file.url.lastPathComponent))
        .overlay(alignment: listed ? .trailing : .topTrailing) {
            if hovered {
                HStack(spacing: 2) {
                    Button(action: reveal) { Image(systemName: "folder") }
                        .help(L10n.tr("library.action.show_in_finder"))
                    Button(action: remove) { Image(systemName: "trash") }
                        .help(L10n.tr("dialog.trash.confirm"))
                }
                .buttonStyle(GhostIconButtonStyle(size: 27))
                .padding(2)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: Radius.md))
                .padding(9)
            }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button(L10n.tr("exports.preview"), action: play)
            Button(L10n.tr("library.action.show_in_finder"), action: reveal)
            Divider()
            Button(L10n.tr("dialog.trash.confirm"), role: .destructive, action: remove)
        }
        .task(id: file) {
            thumbnail = nil
            let request = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: 320, height: 220), scale: scale, representationTypes: .thumbnail)
            let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            if !Task.isCancelled { thumbnail = result?.cgImage }
        }
    }
}

private struct ExportGridCell: NSViewRepresentable {
    let file: ExportedFile
    let image: CGImage?

    func makeNSView(context: Context) -> CaptureCellView { CaptureCellView(frame: .zero) }

    func updateNSView(_ view: CaptureCellView, context: Context) {
        view.setTexts(title: Format.date(file.modified), detail: Format.bytes(file.bytes), duration: file.url.pathExtension.uppercased())
        view.setImage(image, animated: false)
    }
}

private struct ExportListCell: NSViewRepresentable {
    let file: ExportedFile
    let image: CGImage?
    let last: Bool

    func makeNSView(context: Context) -> CaptureRowView { CaptureRowView(frame: .zero) }

    func updateNSView(_ view: CaptureRowView, context: Context) {
        view.configure(CaptureItem(url: file.url, folder: nil, createdAt: file.modified, bytes: file.bytes,
                                   revision: file.modified.timeIntervalSince1970, appName: file.url.pathExtension.uppercased()), isLast: last)
        view.setImage(image, animated: false)
    }
}
