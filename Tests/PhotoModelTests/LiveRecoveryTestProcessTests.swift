// LiveRecoveryTestProcessTests.swift: a Photo recovery store built without a
// folder, in a test process with no `PhotoRecoveryDir`, never points at the
// user's real ~/Library/Application Support/Photo (#5221). Linux and macOS.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
@testable import PhotoModel
import Testing

@Suite struct LiveRecoveryTestProcessTests {
    @Test func theDefaultFolderIsNotTheRealOne() {
        let real = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false) + "Library/Application Support/"
        let folder = LiveRecovery().directory.standardizedFileURL.path(percentEncoded: false)
        #expect(!folder.hasPrefix(real), "Photo's recovery store in a test process is \(folder)")
    }
}
