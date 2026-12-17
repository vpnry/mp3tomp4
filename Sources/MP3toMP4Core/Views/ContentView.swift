import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct ContentView: View {
    @Bindable var viewModel: AppViewModel
    @State private var isWindowDropTargeted = false

    public init(viewModel: AppViewModel = .shared) {
        self.viewModel = viewModel
    }

    public var body: some View {
        HSplitView {
            TrackQueueView(viewModel: viewModel)
                .frame(minWidth: 360, idealWidth: 405, maxWidth: 480)

            PreviewAndSettingsView(viewModel: viewModel)
                .frame(minWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 940, minHeight: 640)
        .overlay {
            if isWindowDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 5]))
                    .background(Color.accentColor.opacity(0.06))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isWindowDropTargeted) { providers in
            DropURLParser.loadFileURLs(from: providers) { urls in
                Task { @MainActor in
                    viewModel.handleDroppedURLs(urls)
                }
            }
        }
    }
}
