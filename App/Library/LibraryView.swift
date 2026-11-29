import SwiftUI
import AVKit
import GrandBladeCore

/// Drafts and finished videos, storage meter and cleanup (D17: a full-screen cover over Camera).
@MainActor
struct LibraryView: View {
    let controller: RecordController

    @State private var tab: LibraryTab
    /// Computed once per reload, off the main actor (E14); the tabs just filter it.
    @State private var snapshot: LibrarySnapshot?
    @State private var reloadGeneration = 0
    @State private var actionsFor: UUID?
    @FocusState private var renameFocused: Bool
    @State private var renameFor: UUID?
    @State private var renameText: String = ""
    @State private var deleteFor: UUID?
    @State private var showCleanup = false
    @State private var playing: UUID?

    init(controller: RecordController) {
        self.controller = controller
        _tab = State(initialValue: controller.libraryTab)
    }

    private var items: [ProjectSummary] {
        return snapshot?.items(status: tab == .drafts ? .draft : .finished) ?? []
    }

    private var freeBytes: Int64 { snapshot?.freeBytes ?? 0 }
    private var usedBytes: Int64 { snapshot?.usedBytes ?? 0 }
    private var reclaimable: Int64 { snapshot?.reclaimableBytes ?? 0 }

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel("Library")
                .accessibilityIdentifier("library.screen")

            VStack(spacing: 14) {
                header
                storageMeter
                tabs
                cleanupRow
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)

            if let text = controller.toast {
                VStack {
                    ToastPill(text: text, identifier: "library.toast")
                        .padding(.top, 60)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if let id = actionsFor, let item = items.first(where: { $0.id == id }) {
                actionsCard(item)
                    .transition(.opacity)
            }

            if let id = renameFor {
                renameCard(id)
                    .transition(.opacity)
            }

            if let id = deleteFor {
                let text = deleteText(for: snapshot?.all.first { $0.id == id })
                ConfirmCard(title: text.title,
                            message: text.message,
                            confirmTitle: "Delete",
                            confirmIdentifier: "delete.confirm",
                            cancelIdentifier: "delete.cancel",
                            onConfirm: { confirmDelete() },
                            onCancel: { deleteFor = nil })
            }

            if showCleanup {
                ConfirmCard(title: "Remove raw clips?",
                            message: "Frees \(Formatting.bytes(reclaimable)). Your finished videos stay and still play.",
                            confirmTitle: "Remove",
                            confirmIdentifier: "cleanup.confirm",
                            cancelIdentifier: "cleanup.cancel",
                            onConfirm: { confirmCleanup() },
                            onCancel: { showCleanup = false })
            }

            if let id = playing {
                VideoScreen(url: controller.projects.exportURL(projectId: id),
                            onClose: { playing = nil })
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .foregroundStyle(Color.white)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.15), value: actionsFor)
        .animation(.easeInOut(duration: 0.15), value: renameFor)
        .animation(.easeInOut(duration: 0.15), value: deleteFor)
        .animation(.easeInOut(duration: 0.15), value: showCleanup)
        .animation(.easeInOut(duration: 0.2), value: playing)
        .onAppear { reload() }
        .onChange(of: controller.dataRevision) { _, _ in reload() }
    }

    /// One walk over the project folders, off the main actor; a newer reload wins.
    private func reload() {
        reloadGeneration += 1
        let generation = reloadGeneration
        let store = controller.projects
        Task {
            let loaded = await store.loadLibrary()
            if generation == reloadGeneration {
                snapshot = loaded
            }
        }
    }

    private func deleteText(for item: ProjectSummary?) -> (title: String, message: String) {
        guard let item = item else {
            return ("Delete this video?", "It and its clips are removed from this iPhone.")
        }
        if item.status == .draft {
            let count = item.segmentCount
            let clips = count == 1 ? "1 clip" : "\(count) clips"
            return ("Delete this draft?",
                    "This draft has \(clips), \(Formatting.duration(ms: item.durationMs)) in all. The clips are deleted from this iPhone and cannot be brought back.")
        }
        var message = "The video and its clips are removed from this iPhone."
        if item.savedToPhotos {
            message += " A copy in Photos stays."
        }
        return ("Delete this video?", message)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: { controller.closeLibrary() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to camera")
            .accessibilityIdentifier("library.close")

            Text("Library")
                .font(.system(size: 22, weight: .bold, design: .rounded))

            Spacer(minLength: 0)

            Button(action: { controller.newVideoFromLibrary() }) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                    Text("New video")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Color.black)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Capsule().fill(AppTheme.accent))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New video")
            .accessibilityIdentifier("library.newVideo")
        }
    }

    // MARK: Storage

    private var storageMeter: some View {
        let status = StoragePolicy.status(freeBytes: freeBytes)
        let total = max(1, usedBytes + freeBytes)
        let fraction = min(1, max(0.02, Double(usedBytes) / Double(total)))
        let color: Color
        let word: String
        switch status {
        case .ok:
            color = Color(red: 0.35, green: 0.82, blue: 0.52)
            word = "Plenty of space"
        case .low:
            color = AppTheme.accent
            word = "Running low"
        case .blocked:
            color = AppTheme.danger
            word = "Almost full"
        }
        let text = "\(Formatting.bytes(freeBytes)) free, Grand Blade uses \(Formatting.bytes(usedBytes))"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Storage")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Text(word)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(color)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(color).frame(width: proxy.size.width * CGFloat(fraction))
                }
            }
            .frame(height: 8)
            Text(text)
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.7))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Storage")
        .accessibilityValue(text)
        .accessibilityIdentifier("library.storage")
    }

    // MARK: Tabs and cleanup

    private var tabs: some View {
        HStack(spacing: 4) {
            tabButton(.drafts, title: "Drafts", identifier: "library.tab.drafts")
            tabButton(.finished, title: "Finished", identifier: "library.tab.finished")
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func tabButton(_ value: LibraryTab, title: String, identifier: String) -> some View {
        let selected = tab == value
        return Button(action: { tab = value }) {
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? Color.black : Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Capsule().fill(selected ? AppTheme.accent : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier(identifier)
    }

    private var cleanupRow: some View {
        let enabled = reclaimable > 0
        return Button(action: { showCleanup = true }) {
            HStack {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                Text("Clean up raw clips")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Text(Formatting.bytes(reclaimable))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel("Clean up raw clips")
        .accessibilityValue(Formatting.bytes(reclaimable))
        .accessibilityIdentifier("library.cleanup")
    }

    // MARK: List

    @ViewBuilder
    private var content: some View {
        if snapshot == nil {
            Spacer()
        } else if items.isEmpty {
            VStack(spacing: 6) {
                Spacer()
                Text(tab == .drafts ? "No drafts" : "No finished videos")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .accessibilityIdentifier("library.empty")
                Text(tab == .drafts ? "Record a clip and it waits here." : "Export a video and it shows up here.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.6))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        row(index: index, item: item)
                    }
                }
                .padding(.bottom, 12)
            }
        }
    }

    private func row(index: Int, item: ProjectSummary) -> some View {
        let folder = controller.projects.folderURL(projectId: item.id)
        let source: URL
        let cache: URL
        if item.status == .finished {
            source = folder.appendingPathComponent(ProjectFiles.exportFileName)
            cache = folder.appendingPathComponent(ProjectFiles.thumbnailFileName)
        } else {
            let name = item.firstSegmentFile ?? "seg_1.mov"
            source = folder.appendingPathComponent(name)
            cache = folder.appendingPathComponent(ThumbnailCache.clipThumbnailName(forSegmentFile: name))
        }
        let value = Formatting.duration(ms: item.durationMs)
        let date = item.createdAt.formatted(date: .abbreviated, time: .shortened)
        return HStack(spacing: 6) {
            Button(action: { open(item) }) {
                HStack(spacing: 12) {
                    ClipThumbnail(source: source, cache: cache,
                                  atMs: item.status == .finished ? 1000 : 200, maxDimension: 300)
                        .frame(width: 56, height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text("\(value) \u{00B7} \(Formatting.bytes(item.sizeBytes))")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.75))
                        Text(date)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.5))
                        badges(item)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityHint(date)
            .accessibilityValue(value)
            .accessibilityIdentifier("library.item.\(index)")

            Button(action: { actionsFor = item.id }) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More actions for \(item.title)")
            .accessibilityIdentifier("library.item.\(index).more")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppTheme.card))
    }

    private func badges(_ item: ProjectSummary) -> some View {
        HStack(spacing: 6) {
            if item.status == .draft {
                badge("Draft", tint: AppTheme.accent)
            }
            if item.savedToPhotos {
                badge("In Photos", tint: Color(red: 0.35, green: 0.82, blue: 0.52))
            }
            if item.status == .finished && item.rawClipsKept {
                badge("Raw clips kept", tint: Color.white.opacity(0.7))
            }
        }
    }

    private func badge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.16)))
    }

    // MARK: Actions

    private func open(_ item: ProjectSummary) {
        actionsFor = nil
        if item.status == .draft {
            controller.openDraftFromLibrary(item.id)
        } else if item.exportExists {
            playing = item.id
        }
    }

    private func actionsCard(_ item: ProjectSummary) -> some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { actionsFor = nil }
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
                    .padding(.bottom, 6)

                actionRow(icon: item.status == .draft ? "arrow.uturn.forward" : "play.fill",
                          title: item.status == .draft ? "Open draft" : "Play",
                          identifier: "item.open") { open(item) }

                actionRow(icon: "pencil", title: "Rename", identifier: "item.rename") {
                    renameText = item.title
                    actionsFor = nil
                    renameFor = item.id
                }

                if item.status == .finished {
                    actionRow(icon: "photo.on.rectangle", title: "Save to Photos", identifier: "item.save",
                              enabled: !controller.savingProjectIds.contains(item.id)) {
                        actionsFor = nil
                        controller.saveProjectToPhotos(item.id)
                    }

                    ShareLink(item: controller.projects.exportURL(projectId: item.id)) {
                        actionLabel(icon: "square.and.arrow.up", title: "Share", destructive: false)
                    }
                    .accessibilityIdentifier("item.share")
                }

                actionRow(icon: "trash", title: "Delete", identifier: "item.delete", destructive: true) {
                    actionsFor = nil
                    deleteFor = item.id
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(AppTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(AppTheme.cardStroke, lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }

    private func actionRow(icon: String, title: String, identifier: String, destructive: Bool = false,
                           enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(icon: icon, title: title, destructive: destructive)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier(identifier)
    }

    private func actionLabel(icon: String, title: String, destructive: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 26)
            Text(title)
                .font(.system(size: 17, weight: .medium, design: .rounded))
            Spacer()
        }
        .foregroundStyle(destructive ? Color(red: 1.0, green: 0.42, blue: 0.4) : Color.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private func renameCard(_ id: UUID) -> some View {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        return ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { renameFor = nil }
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                Text("Rename")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                HStack(spacing: 6) {
                    TextField("Title", text: $renameText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 17))
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($renameFocused)
                        .accessibilityIdentifier("rename.field")
                        .onChange(of: renameText) { _, text in
                            if text.count > ProjectTitle.maxLength {
                                renameText = String(text.prefix(ProjectTitle.maxLength))
                            }
                        }

                    if !renameText.isEmpty {
                        Button(action: { renameText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(Color.white.opacity(0.55))
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear title")
                        .accessibilityIdentifier("rename.clear")
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))

                HStack(spacing: 12) {
                    Button(action: { renameFor = nil }) {
                        Text("Cancel")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rename.cancel")

                    Button(action: {
                        _ = controller.renameProject(id, to: trimmed)
                        renameFor = nil
                    }) {
                        Text("Save")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(AppTheme.accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(trimmed.isEmpty)
                    .opacity(trimmed.isEmpty ? 0.4 : 1)
                    .accessibilityIdentifier("rename.save")
                }
            }
            .padding(20)
            .frame(maxWidth: 340)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(AppTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(AppTheme.cardStroke, lineWidth: 1))
            .padding(24)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 120)
        }
        .task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            renameFocused = true
        }
    }

    private func confirmDelete() {
        guard let id = deleteFor else { return }
        deleteFor = nil
        controller.deleteProject(id)
    }

    private func confirmCleanup() {
        showCleanup = false
        controller.cleanUpRawClips()
    }
}

/// Full-screen player for a finished video.
@MainActor
struct VideoScreen: View {
    let url: URL
    let onClose: () -> Void
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel("Video")
                .accessibilityIdentifier("video.screen")

            if let player = player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            }

            Button(action: { onClose() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.black.opacity(0.6)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 16)
            .padding(.top, 8)
            .accessibilityLabel("Close video")
            .accessibilityIdentifier("video.close")
        }
        .onAppear {
            PlaybackAudio.shared.begin()
            if player == nil {
                let created = AVPlayer(url: url)
                player = created
                created.play()
            }
        }
        .onDisappear {
            player?.pause()
            PlaybackAudio.shared.end()
        }
    }
}
