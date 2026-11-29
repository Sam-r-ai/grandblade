import SwiftUI
import AVFoundation
import os
import GrandBladeCore

private let playerLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.grandblademedia.grandblade",
                             category: "review-player")

/// Where the preview item is. `failed` carries "<domain> <code>" of the item error.
enum ReviewPlayerState: Equatable {
    case loading
    case ready
    case failed(String)
}

/// Plays the composition of every clip, in order, with trims applied (D26: it reports its own state).
@Observable
@MainActor
final class ReviewPlayerModel {
    /// Created on first use, so a discarded copy of the model (a re-rendered parent) never makes a player.
    @ObservationIgnored private(set) lazy var player: AVPlayer = {
        let created = AVPlayer()
        created.actionAtItemEnd = .pause
        return created
    }()

    private(set) var state: ReviewPlayerState = .loading
    private(set) var isPlaying = false
    private(set) var layerReady = false
    private(set) var currentSeconds: Double = 0

    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var timeObserverPlayer: AVPlayer?

    init() {}

    deinit {
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let token = timeObserver {
            timeObserverPlayer?.removeTimeObserver(token)
        }
    }

    /// The value of `review.player`: `loading`, `ready` / `ready-frame` followed by ` t=<seconds>`,
    /// or `failed <domain> <code>`.
    var statusValue: String {
        switch state {
        case .loading:
            return "loading"
        case .ready:
            let base = layerReady ? "ready-frame" : "ready"
            return base + " t=" + String(format: "%.1f", currentSeconds)
        case .failed(let detail):
            return "failed " + detail
        }
    }

    var isReady: Bool { state == .ready }

    func load(_ item: AVPlayerItem) {
        pause()
        state = .loading
        currentSeconds = 0
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
        statusObservation = nil
        installTimeObserverIfNeeded()

        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: item,
                                                             queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                _ = await self?.player.seek(to: .zero)
                self?.currentSeconds = 0
            }
        }
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            Task { @MainActor in
                self?.statusChanged(of: observed)
            }
        }
        player.replaceCurrentItem(with: item)
    }

    private func statusChanged(of item: AVPlayerItem) {
        guard item === player.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            state = .ready
        case .failed:
            let error = item.error as NSError?
            let detail = "\(error?.domain ?? "unknown") \(error?.code ?? 0)"
            playerLog.error("preview item failed: \(detail, privacy: .public) \(item.error?.localizedDescription ?? "", privacy: .public)")
            pause()
            state = .failed(detail)
        default:
            state = .loading
        }
    }

    private func installTimeObserverIfNeeded() {
        guard timeObserver == nil else { return }
        let current = player
        timeObserverPlayer = current
        timeObserver = current.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10),
                                                       queue: .main) { [weak self] time in
            guard let self = self else { return }
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            let rounded = (seconds * 10).rounded() / 10
            if rounded != self.currentSeconds {
                self.currentSeconds = rounded
            }
        }
    }

    /// Jumps to `seconds` in the stitched timeline. Playing keeps playing; paused shows that frame.
    /// Ignored until the item is ready.
    func seek(toSeconds seconds: Double) {
        guard isReady, seconds.isFinite else { return }
        let target = max(0, seconds)
        currentSeconds = (target * 10).rounded() / 10
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor in
                guard let self = self else { return }
                let now = self.player.currentTime().seconds
                if now.isFinite {
                    self.currentSeconds = (now * 10).rounded() / 10
                }
            }
        }
    }

    func layerReadyChanged(_ ready: Bool) {
        if layerReady != ready {
            layerReady = ready
        }
    }

    /// The composition could not even be built.
    func markFailed(_ error: Error) {
        pause()
        let nsError = error as NSError
        playerLog.error("preview build failed: \(nsError.domain, privacy: .public) \(nsError.code)")
        state = .failed("\(nsError.domain) \(nsError.code)")
    }

    func toggle() {
        if isPlaying {
            pause()
        } else if isReady {
            PlaybackAudio.shared.begin()
            player.play()
            isPlaying = true
        }
    }

    func pause() {
        if timeObserverPlayer != nil || isPlaying {
            player.pause()
        }
        isPlaying = false
    }
}

/// The M2 editor: preview of all clips, the clip strip, per-clip actions and export.
@MainActor
struct ReviewView: View {
    let controller: RecordController
    @State private var selectedId: UUID?
    @State private var model = ReviewPlayerModel()
    @State private var showDeleteCard = false
    @State private var showTrimCard = false

    private var segments: [SegmentInfo] { controller.machine.segments }

    private var isExporting: Bool {
        if case .exporting = controller.machine.phase { return true }
        return false
    }

    private var selectedIndex: Int? {
        if let id = selectedId, let index = segments.firstIndex(where: { $0.id == id }) {
            return index
        }
        return segments.isEmpty ? nil : 0
    }

    /// Changes whenever a clip is added, removed, moved or trimmed.
    private var signature: String {
        return segments.map { "\($0.id.uuidString)-\($0.order)-\($0.trimStartMs)-\($0.trimEndMs)" }.joined(separator: "|")
    }

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel("Review")
                .accessibilityIdentifier("review.screen")

            if controller.machine.phase == .finished {
                ExportDoneView(controller: controller)
            } else {
                editor
                    .allowsHitTesting(!isExporting)
                    .accessibilityHidden(isExporting)
                if case .exporting = controller.machine.phase {
                    ExportProgressView(controller: controller)
                }
            }
        }
        .foregroundStyle(Color.white)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.15), value: showDeleteCard)
        .animation(.easeInOut(duration: 0.2), value: showTrimCard)
        .task(id: signature) {
            await rebuildPlayer()
        }
        .onChange(of: controller.machine.phase) { _, phase in
            if phase != .review {
                model.pause()
            }
        }
        .onDisappear {
            model.pause()
            PlaybackAudio.shared.end()
        }
    }

    private func rebuildPlayer() async {
        guard controller.machine.phase == .review, !segments.isEmpty else { return }
        do {
            let item = try await controller.makePlayerItem()
            if Task.isCancelled { return }
            model.load(item)
        } catch {
            if Task.isCancelled { return }
            model.markFailed(error)
        }
    }

    // MARK: Editor

    private var editor: some View {
        ZStack {
            VStack(spacing: 14) {
                header
                playerArea
                clipStrip
                actionBar
                exportButton
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)

            if let text = controller.toast {
                VStack {
                    ToastPill(text: text, identifier: "review.toast")
                        .padding(.top, 60)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if showDeleteCard, let index = selectedIndex {
                ConfirmCard(title: "Delete clip \(index + 1)?",
                            message: "The clip is removed from this video and its file is deleted.",
                            confirmTitle: "Delete",
                            confirmIdentifier: "review.deleteConfirm",
                            cancelIdentifier: "review.deleteCancel",
                            onConfirm: { deleteSelected() },
                            onCancel: { showDeleteCard = false })
            }

            if showTrimCard, let index = selectedIndex {
                TrimCard(controller: controller,
                         segment: segments[index],
                         onClose: { showTrimCard = false })
                    .id(segments[index].id)
                    .transition(.opacity)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: { controller.returnToCamera() }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to camera")
            .accessibilityIdentifier("review.back")

            Text("Review")
                .font(.system(size: 22, weight: .bold, design: .rounded))

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Text("Total")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.6))
                Text(Formatting.duration(ms: ExportPlan.totalMs(for: segments)))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(0.12)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Total length")
            .accessibilityValue(Formatting.duration(ms: ExportPlan.totalMs(for: segments)))
            .accessibilityIdentifier("review.total")
        }
    }

    private var playerArea: some View {
        let state = model.state
        return ZStack(alignment: .bottom) {
            PlayerLayerView(player: model.player,
                            onReadyForDisplay: { [model] ready in model.layerReadyChanged(ready) })
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel("Preview of all clips")
                .accessibilityValue(model.statusValue)
                .accessibilityIdentifier("review.player")

            if case .failed = state {
                Text("Preview unavailable. Export still works.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("review.player.failed")
            } else {
                Button(action: { model.toggle() }) {
                    ZStack {
                        if state == .loading {
                            ProgressView()
                                .tint(Color.white)
                        } else {
                            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 20, weight: .bold))
                        }
                    }
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(state != .ready)
                .padding(.bottom, 14)
                .accessibilityLabel("Play all")
                .accessibilityValue(model.isPlaying ? "playing" : "paused")
                .accessibilityIdentifier("review.playAll")
            }
        }
        .aspectRatio(9.0 / 16.0, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Clip strip

    private var clipStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    clipCell(index: index, segment: segment)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
        .frame(height: 126)
    }

    private func clipCell(index: Int, segment: SegmentInfo) -> some View {
        let selected = selectedIndex == index
        let folder = controller.projects.projectURL
        let progress = playbackFraction(forClip: index)
        return Button(action: { selectClip(index: index, id: segment.id) }) {
            ZStack(alignment: .bottomLeading) {
                ClipThumbnail(source: folder.appendingPathComponent(segment.fileName),
                              cache: folder.appendingPathComponent(ThumbnailCache.clipThumbnailName(forSegmentFile: segment.fileName)))
                    .frame(width: 70, height: 116)

                Text(EditorFormat.shortSeconds(ms: segment.trimmedDurationMs))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .padding(5)

                Text("\(index + 1)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(selected ? AppTheme.accent : Color.black.opacity(0.6)))
                    .foregroundStyle(selected ? Color.black : Color.white)
                    .padding(5)
                    .frame(width: 70, height: 116, alignment: .topLeading)
            }
            .frame(width: 70, height: 116)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? AppTheme.accent : Color.white.opacity(0.12), lineWidth: selected ? 3 : 1))
            // D30 playhead bar: inside the cell, above the length label, white on a dark track, so it
            // reads on top of the amber selection border (at the very bottom it was hidden by it).
            .overlay(alignment: .bottom) {
                if let fraction = progress {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.black.opacity(0.5))
                        Capsule().fill(Color.white)
                            .frame(width: 58 * CGFloat(min(max(fraction, 0), 1)))
                    }
                    .frame(width: 58, height: 4)
                    .padding(.bottom, 31)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .draggable(segment.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first,
                  let from = segments.firstIndex(where: { $0.id.uuidString == text }) else { return false }
            controller.moveSegment(from: from, to: index)
            return true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Clip \(index + 1)")
        .accessibilityValue(Formatting.duration(ms: segment.trimmedDurationMs))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier("review.clip.\(index)")
    }

    /// Trimmed length of every clip in play order (the same spans the preview and export use).
    private var spanDurationsMs: [Int] {
        ExportPlan.spans(for: segments).map { $0.durationMs }
    }

    /// Selects the clip and moves the preview to where it starts in the stitched timeline.
    private func selectClip(index: Int, id: UUID) {
        selectedId = id
        let startMs = PreviewTimeline.startMs(ofClip: index, durationsMs: spanDurationsMs)
        model.seek(toSeconds: Double(startMs) / 1000)
    }

    /// While the preview plays: how far the playhead is through this clip (nil for other clips).
    private func playbackFraction(forClip index: Int) -> Double? {
        guard model.isPlaying,
              let position = PreviewTimeline.position(atMs: Int((model.currentSeconds * 1000).rounded()),
                                                      durationsMs: spanDurationsMs),
              position.index == index else { return nil }
        return position.fraction
    }

    // MARK: Actions

    private var actionBar: some View {
        let index = selectedIndex
        let count = segments.count
        return HStack(spacing: 8) {
            actionButton(icon: "arrow.left", title: "Earlier", identifier: "review.moveEarlier",
                         enabled: index != nil && index! > 0) {
                if let i = index { controller.moveSegment(from: i, to: i - 1) }
            }
            actionButton(icon: "arrow.right", title: "Later", identifier: "review.moveLater",
                         enabled: index != nil && index! < count - 1) {
                if let i = index { controller.moveSegment(from: i, to: i + 1) }
            }
            actionButton(icon: "scissors", title: "Trim", identifier: "review.trim", enabled: index != nil) {
                model.pause()
                showTrimCard = true
            }
            actionButton(icon: "trash", title: "Delete", identifier: "review.deleteClip", enabled: index != nil) {
                showDeleteCard = true
            }
        }
    }

    private func actionButton(icon: String, title: String, identifier: String, enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.1)))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }

    private var exportButton: some View {
        let enabled = ExportPlan.totalMs(for: segments) > 0
        return Button(action: {
            model.pause()
            controller.startExport()
        }) {
            Text("Export")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Capsule().fill(AppTheme.accent))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier("review.export")
    }

    private func deleteSelected() {
        showDeleteCard = false
        guard let index = selectedIndex else { return }
        let all = segments
        let target = all[index]
        let next: UUID?
        if all.indices.contains(index + 1) {
            next = all[index + 1].id
        } else if index > 0 {
            next = all[index - 1].id
        } else {
            next = nil
        }
        model.pause()
        controller.deleteSegment(id: target.id)
        selectedId = next
    }
}

/// Progress while the export runs.
struct ExportProgressView: View {
    let controller: RecordController

    var body: some View {
        let progress = controller.exportProgress
        let percent = Int((progress * 100).rounded())
        ZStack {
            AppTheme.background
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 18) {
                Text("Exporting your video")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("\(percent)%")
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityHidden(true)

                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .tint(AppTheme.accent)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Export progress")
                    .accessibilityValue("\(percent)%")
                    .accessibilityIdentifier("export.progress")

                Text("Keep Grand Blade open while exporting.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("export.hint")

                Button(action: { controller.cancelExport() }) {
                    Text("Cancel")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!controller.exportCancellable)
                .opacity(controller.exportCancellable ? 1 : 0.4)
                .accessibilityIdentifier("export.cancel")
            }
            .padding(28)
            .frame(maxWidth: 340)
        }
        .transition(.opacity)
    }
}

/// Shown after a successful export.
struct ExportDoneView: View {
    let controller: RecordController
    @State private var showVideo = false

    var body: some View {
        let finished = controller.finishedExport
        VStack(spacing: 18) {
            Spacer(minLength: 0)

            if let finished = finished {
                ClipThumbnail(source: finished.url,
                              cache: finished.url.deletingLastPathComponent().appendingPathComponent(ProjectFiles.thumbnailFileName),
                              atMs: 1000, maxDimension: 720)
                    .frame(width: 130, height: 231)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
            }

            VStack(spacing: 6) {
                Text("Video exported")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .accessibilityIdentifier("export.done")
                if let finished = finished {
                    Text(finished.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                    Text("\(Formatting.duration(ms: finished.durationMs)) \u{00B7} \(Formatting.bytes(finished.sizeBytes))")
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }

            if finished?.savedToPhotos == true {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Saved to Photos")
                }
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(AppTheme.accent.opacity(0.22)))
                .foregroundStyle(AppTheme.accent)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Saved to Photos")
                .accessibilityIdentifier("export.savedBadge")
            }

            if let text = controller.toast {
                ToastPill(text: text, identifier: "review.toast")
            }

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                if finished != nil {
                    Button(action: { showVideo = true }) {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("export.play")
                }

                if let finished = finished {
                    ShareLink(item: finished.url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                    }
                    .accessibilityIdentifier("export.share")
                }

                Button(action: { controller.openFinishedInLibrary() }) {
                    Text("Open Library")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("export.library")

                Button(action: { controller.leaveFinished() }) {
                    Text("New video")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Capsule().fill(AppTheme.accent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("export.newVideo")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .accessibilityHidden(showVideo)
        .overlay {
            if showVideo, let finished = finished {
                VideoScreen(url: finished.url, onClose: { showVideo = false })
                    .transition(.opacity)
            }
        }
    }
}
