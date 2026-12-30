import CoreTransferable
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// A CSV that is only written when the share sheet asks for it.
struct CSVFile: Transferable {
    let name: String
    let text: @Sendable () -> String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.fileName)
            try Data(file.text().utf8).write(to: url)
            return SentTransferredFile(url)
        }
    }

    /// The name without characters that a file name cannot have.
    private var fileName: String {
        let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters)
        return name.components(separatedBy: illegal).joined(separator: "-") + ".csv"
    }
}

struct ShareCSVButton: View {
    let title: String
    let file: CSVFile

    var body: some View {
        ShareLink(item: file, preview: SharePreview(file.name)) {
            Label(title, systemImage: "square.and.arrow.up")
        }
    }
}
