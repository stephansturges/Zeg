import Foundation
import ZegCore

/// Quick and Smart share one serialized local worker. The mode determines
/// which context reads a transcript. Smart always receives the original ASR.
struct SmartEditor: Sendable {
    let client: SharedEditorClient

    init(helper: URL, weights: URL, adapter: URL) {
        client = SharedEditorClient(helper: helper, weights: weights, adapter: adapter)
    }

    static func bundled(in bundle: Bundle = .main) -> SmartEditor? {
        guard let resources = bundle.resourceURL,
              let weights = S1MiniModelAsset.verifiedBundledURL(resourceURL: resources) else { return nil }
        let helper = bundle.bundleURL.appendingPathComponent("Contents/Helpers/ZegSmart.app/Contents/MacOS/ZegSmart")
        let adapter = resources.appendingPathComponent("Models/SmartMode/SmartEditor.gguf")
        guard FileManager.default.isExecutableFile(atPath: helper.path),
              let values = try? adapter.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == 20_212_032 else { return nil }
        return Self(helper: helper, weights: weights, adapter: adapter)
    }

    func edit(source: String) async throws -> SmartText.Output {
        guard !source.isEmpty, source.utf8.count <= 16000, source.wordCount <= 1400 else {
            throw SmartFailure.tooLong
        }
        let answer = try await client.smart(source)
        try Task.checkCancellation()
        return try SmartIntegrity.review(answer, source: source)
    }
}
