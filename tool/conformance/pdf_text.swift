// macOS-only import step. Offline CI reads the reviewed inventory instead.
import Foundation
import PDFKit

for filename in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: filename)
    guard let document = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
    var text = "", names = ""
    for i in 0..<document.pageCount {
        guard let page = document.page(at: i) else { throw CocoaError(.fileReadCorruptFile) }
        let header = "\n--- PAGE \(i + 1) ---\n"
        text += header + (page.string ?? "")
        if url.deletingPathExtension().lastPathComponent == "cpcl" && (28...32).contains(i) {
            let rect = CGRect(x: 34, y: 30, width: 143, height: page.bounds(for: .mediaBox).height - 60)
            let lines = page.selection(for: rect)?.selectionsByLine().compactMap(\.string) ?? []
            names += header + lines.joined(separator: "\n")
        }
    }
    let base = url.deletingPathExtension()
    try text.write(to: base.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
    if !names.isEmpty {
        try names.write(to: base.appendingPathExtension("columns"), atomically: true, encoding: .utf8)
    }
}
