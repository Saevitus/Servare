import AppIntents
import Foundation
import UniformTypeIdentifiers
import Vision

struct ExtractSaevItImageTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Extract Text from Image with Servāre"
    static let description = IntentDescription(
        "Recognize image text and return it to the next action without changing the clipboard or history."
    )
    @Parameter(title: "Image", supportedTypeIdentifiers: ["public.image"])
    var image: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Extract text from \(\.$image)") }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let data: Data
        if #available(iOS 18, macOS 15, *) {
            let type = image.availableContentTypes.first(where: { $0.conforms(to: .image) }) ?? .png
            data = try await image.data(contentType: type)
        } else {
            data = image.data
        }
        guard !data.isEmpty else { throw ServareShortcutError.invalidImage }
        let ocr = VNRecognizeTextRequest()
        ocr.recognitionLevel = .accurate
        do {
            try VNImageRequestHandler(data: data).perform([ocr])
        } catch {
            throw ServareShortcutError.invalidImage
        }
        let lines = (ocr.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return .result(value: lines.joined(separator: "\n"))
    }
}
