import AppKit
import SwiftUI

public struct PreviewAndSettingsView: View {
    @Bindable var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            previewStage
                .padding(16)

            Divider()

            ScrollView {
                settingsInspector
                    .padding(16)
            }

            Divider()

            exportFooter
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private var previewStage: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black.opacity(0.88))

                GeometryReader { proxy in
                    let aspect = CGFloat(viewModel.settings.resolution.width) / CGFloat(viewModel.settings.resolution.height)
                    let fitted = fittedSize(aspectRatio: aspect, inside: proxy.size)

                    ZStack {
                        if let preview = viewModel.previewImage {
                            Image(nsImage: preview)
                                .resizable()
                                .aspectRatio(aspect, contentMode: .fit)
                                .frame(width: fitted.width, height: fitted.height)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                        } else {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.white.opacity(0.05))
                                .frame(width: fitted.width, height: fitted.height)
                                .overlay {
                                    VStack(spacing: 8) {
                                        Image(systemName: "tv")
                                            .font(.system(size: 32))
                                            .foregroundStyle(.white.opacity(0.45))
                                        Text("Drop an MP3 & cover image to preview")
                                            .font(.subheadline)
                                            .foregroundStyle(.white.opacity(0.65))
                                    }
                                }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(12)
            }
            .frame(minHeight: 240, idealHeight: 290, maxHeight: 340)

            HStack {
                Text(viewModel.settings.resolution.aspectLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                if let track = viewModel.selectedTrack {
                    Text("Previewing: \(track.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private var settingsInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Resolution & Framing
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Resolution")
                            .frame(width: 95, alignment: .leading)
                        Picker("Resolution", selection: $viewModel.settings.resolution) {
                            ForEach(ResolutionPreset.allCases) { preset in
                                Text(preset.displayName).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    HStack {
                        Text("Framing")
                            .frame(width: 95, alignment: .leading)
                        Picker("Framing", selection: $viewModel.settings.framingMode) {
                            ForEach(FramingMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    if viewModel.settings.framingMode == .blurredAmbient {
                        HStack {
                            Text("Blur")
                                .frame(width: 95, alignment: .leading)
                            Slider(value: $viewModel.settings.blurIntensity, in: 0.15...1.0)
                            Text("\(Int((viewModel.settings.blurIntensity * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 38, alignment: .trailing)
                        }
                    } else if viewModel.settings.framingMode == .fitColor {
                        HStack {
                            Text("Backdrop")
                                .frame(width: 95, alignment: .leading)
                            Picker("Backdrop", selection: $viewModel.settings.fitColorMode) {
                                ForEach(FitColorMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)

                            if viewModel.settings.fitColorMode == .custom {
                                ColorPicker("", selection: customColorBinding, supportsOpacity: false)
                                    .labelsHidden()
                            }
                        }
                    }
                }
                .padding(6)
            } label: {
                Label("Video Frame", systemImage: "aspectratio")
                    .font(.subheadline.weight(.semibold))
            }

            // Text Overlay
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show Title & Artist overlay on video", isOn: $viewModel.settings.showTextOverlay)

                    if viewModel.settings.showTextOverlay {
                        HStack {
                            Text("Alignment")
                                .frame(width: 95, alignment: .leading)
                            Picker("Alignment", selection: $viewModel.settings.overlayPosition) {
                                ForEach(OverlayPosition.allCases) { pos in
                                    Text(pos.displayName).tag(pos)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                        }

                        if let track = viewModel.selectedTrack {
                            HStack {
                                Text("Title")
                                    .frame(width: 95, alignment: .leading)
                                TextField(
                                    "Song title",
                                    text: Binding(
                                        get: { viewModel.selectedTrack?.title ?? "" },
                                        set: { viewModel.updateTitle($0, for: track.id) }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)
                            }

                            HStack {
                                Text("Artist")
                                    .frame(width: 95, alignment: .leading)
                                TextField(
                                    "Artist name (optional)",
                                    text: Binding(
                                        get: { viewModel.selectedTrack?.artist ?? "" },
                                        set: { viewModel.updateArtist($0, for: track.id) }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                }
                .padding(6)
            } label: {
                Label("Text Overlay", systemImage: "textformat")
                    .font(.subheadline.weight(.semibold))
            }

            // Output Destination
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Save To")
                            .frame(width: 95, alignment: .leading)
                        Picker("Save To", selection: $viewModel.settings.outputDestinationMode) {
                            ForEach(OutputDestinationMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    if viewModel.settings.outputDestinationMode == .customFolder {
                        HStack {
                            Text("Folder")
                                .frame(width: 95, alignment: .leading)
                            Text(viewModel.customOutputFolderURL?.path ?? "Not selected (uses source folder)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.head)
                            Spacer()
                            Button("Choose…") {
                                viewModel.openOutputFolderPicker()
                            }
                            .controlSize(.small)
                        }
                    } else {
                        Text("Creates Song.mp4 next to Song.mp3 (auto-numbers if a file already exists).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("Output: H.264 High Profile + AAC-LC 320 kbps stereo (48 kHz) • Faststart enabled for web upload.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(6)
            } label: {
                Label("Export Destination", systemImage: "folder")
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private var exportFooter: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let banner = viewModel.bannerMessage, !viewModel.isExporting {
                    Text(banner)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                } else if viewModel.isExporting {
                    Text("Encoding MP4 video…")
                        .font(.subheadline.weight(.medium))
                } else if let reason = viewModel.exportDisabledReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Ready to export \(viewModel.pendingExportCount) \(viewModel.pendingExportCount == 1 ? "track" : "tracks")")
                        .font(.subheadline.weight(.medium))
                }
            }

            Spacer()

            if let outputURL = viewModel.latestCompletedOutputURL, !viewModel.isExporting {
                Button("Reveal in Finder") {
                    viewModel.revealInFinder(outputURL)
                }

                Label("Drag MP4", systemImage: "arrow.up.right.square")
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                    .onDrag {
                        NSItemProvider(object: outputURL as NSURL)
                    }
                    .help("Drag the exported MP4 straight into a browser or Finder")
            }

            if viewModel.isExporting {
                Button("Cancel") {
                    viewModel.cancelExport()
                }
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button {
                    viewModel.startExport()
                } label: {
                    let count = viewModel.pendingExportCount
                    Text(count > 1 ? "Export All (\(count))" : "Export MP4")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canStartExport)
                .keyboardShortcut("e", modifiers: .command)
            }
        }
    }

    private var customColorBinding: Binding<Color> {
        Binding<Color>(
            get: {
                let c = viewModel.settings.customColor
                return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: 1.0)
            },
            set: { newColor in
                if let nsColor = NSColor(newColor).usingColorSpace(.sRGB) {
                    viewModel.settings.customColor = RGBAColor(
                        red: Double(nsColor.redComponent),
                        green: Double(nsColor.greenComponent),
                        blue: Double(nsColor.blueComponent),
                        alpha: 1.0
                    )
                }
            }
        )
    }

    private func fittedSize(aspectRatio: CGFloat, inside bounds: CGSize) -> CGSize {
        guard bounds.width > 0, bounds.height > 0, aspectRatio > 0 else { return .zero }
        let widthLimited = CGSize(width: bounds.width, height: bounds.width / aspectRatio)
        if widthLimited.height <= bounds.height {
            return widthLimited
        }
        return CGSize(width: bounds.height * aspectRatio, height: bounds.height)
    }
}
