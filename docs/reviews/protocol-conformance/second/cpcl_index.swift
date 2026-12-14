// Index lines from the PDF text layer may not be in printed row order.
// Use the closest printed left column name for each page number.
import Foundation
import PDFKit

let file = URL(fileURLWithPath: CommandLine.arguments[1])
guard let doc = PDFDocument(url: file) else { throw CocoaError(.fileReadCorruptFile) }
for n in 29...33 {
    guard let page = doc.page(at: n - 1) else { throw CocoaError(.fileReadCorruptFile) }
    let box = page.bounds(for: .mediaBox)
    let rows = page.selection(for: box)?.selectionsByLine() ?? []
    let left = page.selection(for: CGRect(x: 0, y: 0, width: 165, height: box.height))?.selectionsByLine() ?? []
    for line in rows {
        let words = (line.string ?? "").split(whereSeparator: { $0.isWhitespace })
        guard let last = words.last, let dest = Int(last), dest > 33, dest < 330 else { continue }
        let bounds = line.bounds(for: page)
        guard bounds.maxX > box.width * 0.8 else { continue }
        let name = left.min { abs($0.bounds(for: page).midY - bounds.midY) < abs($1.bounds(for: page).midY - bounds.midY) }
        let prefix = (name?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let names = [
            "END (File Session C": "END (File Session Command)",
            "FORM (Utilities Com": "FORM (Utilities Command)",
            "PRINT (File Session": "PRINT (File Session Command)",
            "REVERSE (Utilities": "REVERSE (Utilities Command)",
            "VCOMPRESSED-GRAPHIC": "VCOMPRESSED-GRAPHICS",
        ]
        let key = names[prefix] ?? prefix
        print("\(n)\t\(key)\t\(dest)")
    }
}
