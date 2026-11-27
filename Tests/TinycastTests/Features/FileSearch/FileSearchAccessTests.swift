import Foundation
import Testing

@testable import FileIndexing

extension FileSearchSuite {
    @Suite("Access")
    struct FileSearchAccessTests {
        private static let home = URL(filePath: "/Users/test")

        private static func policy(_ scopes: [String], ignoring patterns: [String] = []) -> FileSearchPolicy {
            FileSearchPolicy(
                scopes: scopes, ignorePatterns: patterns, includesHiddenFiles: false, homeDirectory: home)
        }

        private static func fullDiskRoots(_ scopes: [String], ignoring patterns: [String] = []) -> [String] {
            FileSearchAccess.rootsNeedingFullDiskAccess(policy(scopes, ignoring: patterns))
        }

        private static func probed(_ scopes: [String], ignoring patterns: [String] = []) -> [String] {
            FileSearchAccess.foldersToProbe(policy(scopes, ignoring: patterns))
        }

        // MARK: Full Disk Access

        @Test func theDefaultHomeScopeStillReachesSafariAndMessages() {
            #expect(
                Self.fullDiskRoots(FileSearchScope.defaultScopes, ignoring: FileSearchIgnoreList.defaults)
                    == ["/Users/test"])
        }

        @Test(arguments: [
            ("/", ["/"]),
            ("~", ["/Users/test"]),
            ("~/Library", ["/Users/test/Library"]),
            ("~/Library/Mail/V10", ["/Users/test/Library/Mail/V10"]),
            ("~/Library/Application Support", ["/Users/test/Library/Application Support"]),
            ("/Library", ["/Library"])
        ])
        func aScopeThatIsOrHoldsOrLiesInsideAProtectedFolderNeedsIt(_ scope: String, _ roots: [String]) {
            #expect(Self.fullDiskRoots([scope]) == roots)
        }

        @Test(arguments: [
            "~/Developer", "~/Documents", "~/Desktop", "~/Downloads", "/Applications", "/Users/Shared",
            "/Volumes/Work", "~/Library/Application Support/Tinycast",
            "~/Library/Mobile Documents/com~apple~CloudDocs"
        ])
        func aScopeThatAvoidsEveryProtectedFolderNeedsNothing(_ scope: String) {
            #expect(Self.fullDiskRoots([scope]).isEmpty)
        }

        @Test func aClearedScopeListNeedsNothing() {
            #expect(Self.fullDiskRoots([]).isEmpty)
        }

        @Test func onlyTheScopeThatReachesAProtectedFolderIsNamed() {
            #expect(Self.fullDiskRoots(["~/Developer", "~/Library"]) == ["/Users/test/Library"])
        }

        @Test(arguments: [
            (["~/Library"], true),
            (["~/Library", "~/.Trash"], false),
            (["Mail", "Safari"], true),
            (["Library", ".Trash"], false)
        ])
        func ignoringAHomeScopesProtectedFoldersLiftsTheNeedOnlyWhenNoneIsLeft(
            _ patterns: [String], _ needsAccess: Bool
        ) {
            #expect(!Self.fullDiskRoots(["~"], ignoring: patterns).isEmpty == needsAccess)
        }

        @Test func aRootIsNeverMatchedByItsOwnIgnorePattern() {
            #expect(
                Self.fullDiskRoots(["~/Library"], ignoring: ["~/Library"]) == ["/Users/test/Library"])
        }

        @Test func theWholeDiskStillReachesTheSystemFoldersWhateverHomeIgnores() {
            #expect(!Self.fullDiskRoots(["/"], ignoring: ["~/Library", "~/.Trash"]).isEmpty)
        }

        // MARK: Prompted folders

        @Test func theRootsAreWhatGetsAskedAbout() {
            #expect(
                Self.probed(["~/Documents", "~/Developer"]) == ["/Users/test/Documents", "/Users/test/Developer"])
        }

        @Test func aRootWalkingIntoAPromptedFolderAsksAboutItToo() {
            #expect(
                Self.probed(["~"], ignoring: ["~/Library", "~/.Trash"]) == [
                    "/Users/test", "/Users/test/Desktop", "/Users/test/Documents", "/Users/test/Downloads"
                ])
        }

        @Test func anIgnoredPromptedFolderIsNeverOpenedSoNeverAskedAbout() {
            #expect(
                !Self.probed(["~"], ignoring: ["~/Library", "~/.Trash", "Downloads"])
                    .contains("/Users/test/Downloads"))
        }

        @Test func iCloudDriveIsAPromptedFolderInsideLibrary() {
            #expect(
                Self.probed(["~"]).contains("/Users/test/Library/Mobile Documents/com~apple~CloudDocs"))
        }

        @Test func aRootThatIsItselfPromptedIsListedOnce() {
            #expect(Self.probed(["~/Documents"]) == ["/Users/test/Documents"])
        }

        // MARK: Paths

        @Test(arguments: [("/", "Users", "/Users"), ("/Users", "test", "/Users/test")])
        func joiningNeverDoublesTheRootsSlash(_ parent: String, _ name: String, _ joined: String) {
            #expect(FileSearchScope.join(parent, name) == joined)
        }
    }
}
