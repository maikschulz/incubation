import Foundation
import Testing
@testable import IncubationKit

struct UpdateCheckTests {
    private let page = URL(string: "https://github.com/maikschulz/incubation/releases/tag/v0.1.7")!

    @Test func aVersionParsesWithAndWithoutTheTagsV() throws {
        #expect(try #require(AppVersion("0.1.7")).components == [0, 1, 7])
        #expect(try #require(AppVersion("v0.1.7")).components == [0, 1, 7])
        #expect(AppVersion("abc") == nil)
        #expect(AppVersion("1") == nil)
        #expect(AppVersion("") == nil)
        #expect(AppVersion("0.1.x") == nil)
        #expect(AppVersion("0..1") == nil)
    }

    @Test func versionsCompareNumberByNumber() throws {
        let v = { (text: String) in try #require(AppVersion(text)) }
        #expect(try v("0.1.9") < v("0.1.10"))
        #expect(try v("0.1.10") < v("0.2.0"))
        #expect(try v("0.9.9") < v("1.0.0"))
        #expect(try v("0.1") == v("0.1.0"))
        #expect(try !(v("0.1.7") < v("0.1.7")))
    }

    @Test func aGitHubReleaseDecodesToItsTagPageAndDiskImage() throws {
        let json = """
        {"tag_name": "v0.1.7", "html_url": "https://github.com/maikschulz/incubation/releases/tag/v0.1.7", "body": "**New since 0.1.6:**\\n- *The Nest*: the arms stay put.",
         "draft": false, "assets": [{"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"},
                                    {"name": "Incubation-0.1.7.dmg", "browser_download_url": "https://github.com/maikschulz/incubation/releases/download/v0.1.7/Incubation-0.1.7.dmg"}]}
        """
        let release = try JSONDecoder().decode(ReleaseInfo.self, from: Data(json.utf8))
        #expect(release.tag == "v0.1.7")
        #expect(release.page == page)
        #expect(release.diskImage?.lastPathComponent == "Incubation-0.1.7.dmg")
        #expect(release.version == AppVersion("0.1.7"))
    }

    @Test func aReleaseWithoutFilesHasNoDiskImage() throws {
        let json = #"{"tag_name": "v0.2.0", "html_url": "https://github.com/maikschulz/incubation/releases/tag/v0.2.0", "body": null}"#
        let release = try JSONDecoder().decode(ReleaseInfo.self, from: Data(json.utf8))
        #expect(release.diskImage == nil)
        #expect(release.notes == "")
    }

    @Test func theOutcomeSaysWhetherTheReleaseIsNewer() throws {
        let current = try #require(AppVersion("0.1.7"))
        #expect(UpdateCheck.outcome(current: current, release: ReleaseInfo(tag: "v0.1.7", page: page)) == .upToDate)
        #expect(UpdateCheck.outcome(current: current, release: ReleaseInfo(tag: "v0.1.6", page: page)) == .upToDate)
        let newer = ReleaseInfo(tag: "v0.1.8", page: page)
        #expect(UpdateCheck.outcome(current: current, release: newer) == .newer(newer))
        #expect(UpdateCheck.outcome(current: current, release: ReleaseInfo(tag: "nightly", page: page)) == .unreadable)
    }

    @Test func theSummaryKeepsTheFirstLinesWithoutMarkdownMarks() {
        let notes = "**New since 0.1.6:**\r\n\r\n- *The Nest*: the arms stay put.\n- Second\n- Third"
        #expect(UpdateCheck.summary(of: notes, lines: 2) == "New since 0.1.6:\n• The Nest: the arms stay put.")
        #expect(UpdateCheck.summary(of: "") == "")
    }
}
