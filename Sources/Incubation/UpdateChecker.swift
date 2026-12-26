import AppKit
import IncubationKit

/// Looks for a newer release on GitHub: from the app menu's "Check for Updates...", and at every start unless the menu's automatic check is switched off. Nothing is downloaded or installed here: the dialog opens the disk image's address or
/// the release page in the browser, and the user drags the app to Applications as with the first installation. The only traffic is one GET of the public releases API (no key, no cookies, nothing about the user in the request).
@MainActor
enum UpdateChecker {
    static let projectURL = URL(string: "https://github.com/maikschulz/incubation")!
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/maikschulz/incubation/releases/latest")!
    private static let automaticKey = "UpdateAutoCheck"
    private static var isChecking = false

    /// The bundle's version, set by `scripts/package`; nil for a bare binary (`swift run`, the headless modes), which has no release number to compare.
    static var currentVersion: AppVersion? {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap { AppVersion($0) }
    }

    /// Whether the check runs at every start (default: yes).
    static var automatic: Bool {
        get { UserDefaults.standard.object(forKey: automaticKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: automaticKey) }
    }

    private enum Failure: Error {
        case offline(String), rateLimited, noRelease, badAnswer

        var explanation: String {
            switch self {
            case .offline(let reason): "GitHub could not be reached (\(reason))."
            case .rateLimited: "GitHub refused the request for now (too many requests from this network). Try again in an hour."
            case .noRelease: "GitHub has no published release of Incubation."
            case .badAnswer: "GitHub's answer could not be understood."
            }
        }
    }

    // MARK: Entry points

    /// The app menu's "Check for Updates...": always answers with a dialog.
    static func checkForUpdates() {
        guard let current = currentVersion else {
            show(title: "No version to compare", text: "This is a development build (not started from the app bundle), so it has no version number to compare with the releases.")
            return
        }
        guard !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                let release = try await fetchLatest(for: current)
                switch UpdateCheck.outcome(current: current, release: release) {
                case .upToDate: show(title: "Incubation is up to date", text: "You have version \(current), the latest release.")
                case .newer: offer(release, current: current)
                case .unreadable: show(title: "Could not check for updates", text: Failure.badAnswer.explanation)
                }
            } catch let failure as Failure {
                show(title: "Could not check for updates", text: failure.explanation)
            } catch {
                show(title: "Could not check for updates", text: Failure.offline(error.localizedDescription).explanation)
            }
        }
    }

    /// At every start, when the menu's automatic check is on: silent unless a newer release exists (no dialog for "up to date" or for any failure).
    static func checkAtLaunch() {
        guard automatic, let current = currentVersion, !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            guard let release = try? await fetchLatest(for: current), case .newer = UpdateCheck.outcome(current: current, release: release) else { return }
            offer(release, current: current)
        }
    }

    /// The text of the About panel under the bundle's version and copyright: the project page and what the update check contacts.
    static var credits: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        let link = "github.com/maikschulz/incubation"
        let text = NSMutableAttributedString(string: "Project page: \(link)\n\nThe app contacts api.github.com at every start, and when you choose Check for Updates, to see whether a newer version exists. It sends nothing else and installs nothing. Switch the start-up check off in the Incubation menu.", attributes: attributes)
        text.addAttribute(.link, value: projectURL, range: (text.string as NSString).range(of: link))
        return text
    }

    // MARK: Pieces

    private static func fetchLatest(for current: AppVersion) async throws -> ReleaseInfo {
        var request = URLRequest(url: latestReleaseURL, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Incubation/\(current)", forHTTPHeaderField: "User-Agent")
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw Failure.offline((error as? URLError)?.localizedDescription ?? error.localizedDescription) }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.badAnswer }
        switch status {
        case 200: break
        case 403, 429: throw Failure.rateLimited
        case 404: throw Failure.noRelease
        default: throw Failure.badAnswer
        }
        do { return try JSONDecoder().decode(ReleaseInfo.self, from: data) } catch { throw Failure.badAnswer }
    }

    private static func offer(_ release: ReleaseInfo, current: AppVersion) {
        let alert = NSAlert()
        alert.messageText = "Version \(release.version.map(String.init(describing:)) ?? release.tag) is available"
        var text = "You have version \(current)."
        let summary = UpdateCheck.summary(of: release.notes)
        if !summary.isEmpty { text += "\n\n" + summary }
        text += "\n\nDownload opens the new disk image in your browser; open it and drag Incubation to Applications, replacing the old one."
        alert.informativeText = text
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Release Notes")
        alert.addButton(withTitle: "Later")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(release.diskImage ?? release.page)
        case .alertSecondButtonReturn: NSWorkspace.shared.open(release.page)
        default: break
        }
    }

    private static func show(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}
