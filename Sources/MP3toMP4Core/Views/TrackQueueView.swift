import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct TrackQueueView: View {
    @Bindable var viewModel: AppViewModel
    @State private var isCoverDropTargeted = false

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            sharedCoverCard
                .padding(14)

            Divider()

            queueHeader
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            if viewModel.tracks.isEmpty {
                emptyDropZone
            } else {
                trackList
            }

            Divider()

            footerToolbar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sharedCoverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .frame(width: 68, height: 68)

                    if let thumb = viewModel.sharedCoverThumbnail {
                        Image(nsImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(
                            isCoverDropTargeted ? Color.accentColor : Color.secondary.opacity(0.25),
                            style: isCoverDropTargeted
                                ? StrokeStyle(lineWidth: 2, dash: [4, 3])
                                : StrokeStyle(lineWidth: 1)
                        )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Default Cover Image")
                        .font(.headline)

                    if let url = viewModel.sharedCoverURL {
                        Text(url.lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("Drop an image here or click Browse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Button("Browse…") {
                            viewModel.openSharedCoverPicker()
                        }
                        .controlSize(.small)

                        if viewModel.sharedCoverURL != nil {
                            Button("Clear") {
                                viewModel.setSharedCover(nil)
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)
            }
            .onDrop(of: [.fileURL], isTargeted: $isCoverDropTargeted) { providers in
                DropURLParser.loadFileURLs(from: providers) { urls in
                    Task { @MainActor in
                        if let img = urls.first(where: {
                            AppViewModel.supportedImageExtensions.contains($0.pathExtension.lowercased())
                        }) {
                            viewModel.setSharedCover(img)
                        }
                    }
                }
            }

            Toggle("Use embedded MP3 artwork when available", isOn: $viewModel.settings.useEmbeddedArtwork)
                .font(.caption)
                .toggleStyle(.checkbox)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.secondary.opacity(0.15), lineWidth: 1)
        )
    }

    private var queueHeader: some View {
        HStack {
            Text("Audio Queue")
                .font(.headline)

            if !viewModel.tracks.isEmpty {
                Text("(\(viewModel.tracks.count))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !viewModel.tracks.isEmpty {
                Text(viewModel.totalQueueDurationText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "waveform.badge.plus")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)

            Text("Drop MP3 files here")
                .font(.title3.weight(.semibold))

            Text("Supports single tracks or batches.\nAlso accepts M4A, WAV, AIFF, and FLAC.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Add Audio Files…") {
                viewModel.openAudioPicker()
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var trackList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(viewModel.tracks) { track in
                    TrackRowView(
                        track: track,
                        isSelected: viewModel.selectedTrack?.id == track.id,
                        sharedCoverURL: viewModel.sharedCoverURL,
                        useEmbeddedArtwork: viewModel.settings.useEmbeddedArtwork,
                        onSelect: { viewModel.selectTrack(track.id) },
                        onPickCover: { viewModel.openTrackCoverPicker(for: track.id) },
                        onClearCustomCover: { viewModel.setCustomCover(nil, for: track.id) },
                        onDropCover: { url in viewModel.setCustomCover(url, for: track.id) },
                        onReveal: { url in viewModel.revealInFinder(url) },
                        onRemove: { viewModel.removeTrack(track.id) },
                        isExporting: viewModel.isExporting
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var footerToolbar: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.openAudioPicker()
            } label: {
                Label("Add Audio", systemImage: "plus")
            }
            .disabled(viewModel.isExporting)

            Spacer()

            if !viewModel.completedTracks.isEmpty {
                Button("Clear Done") {
                    viewModel.clearCompleted()
                }
                .disabled(viewModel.isExporting)
            }

            if !viewModel.tracks.isEmpty {
                Button("Clear All") {
                    viewModel.clearAll()
                }
                .disabled(viewModel.isExporting)
            }
        }
        .controlSize(.small)
    }
}

private struct TrackRowView: View {
    let track: TrackItem
    let isSelected: Bool
    let sharedCoverURL: URL?
    let useEmbeddedArtwork: Bool
    let onSelect: () -> Void
    let onPickCover: () -> Void
    let onClearCustomCover: () -> Void
    let onDropCover: (URL) -> Void
    let onReveal: (URL) -> Void
    let onRemove: () -> Void
    let isExporting: Bool

    @State private var isDropTargeted = false

    private var effectiveCover: EffectiveCover {
        track.effectiveCoverSource(sharedCoverURL: sharedCoverURL, useEmbeddedArtwork: useEmbeddedArtwork)
    }

    private var thumbnailNSImage: NSImage? {
        switch effectiveCover {
        case .custom(let url):
            return NSImage(contentsOf: url)
        case .embedded(let data):
            return NSImage(data: data)
        case .shared(let url):
            return NSImage(contentsOf: url)
        case .none:
            return nil
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .frame(width: 48, height: 48)

                if let thumb = thumbnailNSImage {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                }

                if let badge = effectiveCover.badgeLabel {
                    Text(badge == "Custom" ? "★" : (badge == "Embedded" ? "ID3" : ""))
                        .font(.system(size: 8, weight: .bold))
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(.ultraThickMaterial, in: Capsule())
                        .padding(2)
                        .opacity(badge == "Default" ? 0 : 1)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 2)
            }
            .help("Drop an image here to set a custom cover for this track")
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                DropURLParser.loadFileURLs(from: providers) { urls in
                    Task { @MainActor in
                        if let img = urls.first(where: {
                            AppViewModel.supportedImageExtensions.contains($0.pathExtension.lowercased())
                        }) {
                            onDropCover(img)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    Text(track.formattedDuration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(track.fileName)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                statusRow
            }

            VStack(spacing: 4) {
                if !track.status.isExporting {
                    Button {
                        onPickCover()
                    } label: {
                        Image(systemName: track.customCoverURL != nil ? "photo.fill" : "photo")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("Set custom cover for this track")
                    .disabled(isExporting)

                    if track.customCoverURL != nil {
                        Button {
                            onClearCustomCover()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                        .help("Revert to embedded or default cover")
                        .disabled(isExporting)
                    } else {
                        Button {
                            onRemove()
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove from queue")
                        .disabled(isExporting)
                    }
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.12), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch track.status {
        case .ready:
            if effectiveCover == .none {
                Text("Missing cover image")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            } else {
                Text("Ready")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .exporting(let progress):
            HStack(spacing: 6) {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

        case .completed(let outputURL, let elapsed, let sizeBytes):
            HStack(spacing: 8) {
                Label(
                    "\(ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)) • \(String(format: "%.1fs", elapsed))",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.caption2)
                .foregroundStyle(.green)

                Spacer(minLength: 4)

                Button("Finder") {
                    onReveal(outputURL)
                }
                .font(.caption2)
                .buttonStyle(.link)

                Label("Drag MP4", systemImage: "arrow.up.right.square")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                    .onDrag {
                        NSItemProvider(object: outputURL as NSURL)
                    }
                    .help("Drag directly into a browser or Finder")
            }

        case .failed(let message):
            Text(message)
                .font(.caption2)
                .foregroundStyle(.red)
                .lineLimit(2)

        case .cancelled:
            Text("Cancelled")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
