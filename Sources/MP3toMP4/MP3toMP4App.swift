import AppKit
import MP3toMP4Core
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            AppViewModel.shared.handleDroppedURLs(urls)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

@main
struct MP3toMP4App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = AppViewModel.shared

    var body: some Scene {
        Window("MP3toMP4", id: "main") {
            ContentView(viewModel: viewModel)
        }
        .defaultSize(width: 1120, height: 720)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About MP3toMP4") {
                    NSApplication.shared.orderFrontStandardAboutPanel(
                        options: [.credits: makeAboutCredits()]
                    )
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("Add Audio Files…") {
                    viewModel.openAudioPicker()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Choose Cover Image…") {
                    viewModel.openSharedCoverPicker()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                if viewModel.isExporting {
                    Button("Cancel Export") {
                        viewModel.cancelExport()
                    }
                    .keyboardShortcut(".", modifiers: .command)
                } else {
                    Button("Export MP4") {
                        viewModel.startExport()
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(!viewModel.canStartExport)
                }
            }
        }
    }

    private func makeAboutCredits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 4

        let font = NSFont.systemFont(ofSize: 12)
        let result = NSMutableAttributedString(
            string: "Offline MP3 + Cover Art to MP4 Video\n",
            attributes: [
                .font: font,
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
        )

        let urlString = "https://github.com/vpnry/mp3tomp4"
        if let url = URL(string: urlString) {
            result.append(NSAttributedString(
                string: urlString,
                attributes: [
                    .font: font,
                    .link: url,
                    .paragraphStyle: paragraph
                ]
            ))
        }
        return result
    }
}
