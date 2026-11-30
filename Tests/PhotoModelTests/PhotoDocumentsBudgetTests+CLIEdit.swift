// PhotoDocumentsBudgetTests+CLIEdit.swift: one CLI edit of a Photo document as `afterglow photo <command> --in a.ora
// --out b.ora` runs it (file-flow, quality gate #5833): open the .ora, run the command, save the .ora, with Photo's
// real codec. In a release build (`swift test -c release -Xswiftc -enable-testing --filter PhotoDocumentsBudgetTests`)
// the document is a 3000 x 2000 noisy photo with a 1500 x 1000 photo placed on it, and each edit must land within
// `editBudget`. Debug runs a 300 x 200 document and only reports. It sits in PhotoDocumentsBudgetTests, which
// `Tests/perf-suites.txt` keeps out of the gate.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
@testable import PhotoModel
import SuiteModel
import Testing

/// One CLI edit's bound on a 3000 x 2000 two-layer document in release (open, command, save).
private let editBudget = Duration.milliseconds(1500)
#if DEBUG
private let editSize = (width: 300, height: 200), gateEdit = false
#else
private let editSize = (width: 3000, height: 2000), gateEdit = true
#endif

extension PhotoDocumentsBudgetTests {
    @Test(arguments: ["adjust.invert", "layer.new"])
    func aCLIEditOfATwoLayerDocument(command: String) throws {
        var base = try PhotoHeadless.open(try noisyPNG(editSize.width, editSize.height), name: "base.png")
        base.receiveDropped(["Top.png": try noisyPNG(editSize.width / 2, editSize.height / 2)])
        _ = try PhotoHeadless.catalog.run("file.drop", params: .object(["paths": .array([.string("Top.png")])]), on: &base)
        let file = try base.save()
        var saved = Data()
        let cost = try ContinuousClock().measure {
            var document = try PhotoHeadless.open(file, name: "base.ora")
            _ = try PhotoHeadless.catalog.run(command, params: .object([:]), on: &document)
            saved = try document.save()
        }
        #expect(try PhotoHeadless.open(saved, name: "edited.ora").workspace.layers.count >= 2)
        print("PhotoBudget CLI \(command) (open, edit, save) \(editSize.width)x\(editSize.height) two layers "
              + "\(cost / .milliseconds(1)) ms, bound \(editBudget / .milliseconds(1)) ms "
              + "(\(gateEdit ? "gated" : "report only"))")
        if gateEdit { #expect(cost <= editBudget, "CLI \(command): \(cost)") }
    }
}
