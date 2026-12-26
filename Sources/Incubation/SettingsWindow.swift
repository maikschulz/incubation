import AppKit
import IncubationKit

/// The standard macOS settings window (the app menu's "Settings...", Cmd+,): whether the start-up update check runs, and which folder holds the user's copy of the game.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private static var shared: SettingsWindow?

    static func show(runningFolder: URL) {
        let window = shared ?? SettingsWindow(runningFolder: runningFolder)
        shared = window
        window.refresh()
        window.window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private let window: NSWindow
    private let runningFolder: URL
    private let updates = NSButton(checkboxWithTitle: "Check for updates at launch", target: nil, action: nil)
    private let path = NSTextField(labelWithString: "")
    private let note = NSTextField(labelWithString: "")

    private init(runningFolder: URL) {
        self.runningFolder = runningFolder
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 150), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        updates.target = self
        updates.action = #selector(toggleUpdates)
        path.lineBreakMode = .byTruncatingMiddle
        path.setContentHuggingPriority(.defaultLow, for: .horizontal)
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        let choose = NSButton(title: "Choose…", target: self, action: #selector(chooseFolder))
        let label = NSTextField(labelWithString: "Game folder:")
        let folderRow = NSStackView(views: [label, path, choose])
        folderRow.spacing = 8
        let stack = NSStackView(views: [updates, folderRow, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        folderRow.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        window.contentView = content
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            folderRow.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            content.widthAnchor.constraint(equalToConstant: 480),
        ])
        window.center()
    }

    private func refresh() {
        updates.state = UpdateChecker.automatic ? .on : .off
        let next = GameFolder.next(default: runningFolder)
        path.stringValue = next.path
        path.toolTip = next.path
        note.stringValue = next.standardizedFileURL.path == runningFolder.standardizedFileURL.path ? "" : "Incubation uses this folder the next time it starts."
    }

    @objc private func toggleUpdates() { UpdateChecker.automatic = updates.state == .on }

    @objc private func chooseFolder() {
        _ = GameFolder.choose()
        refresh()
    }
}
