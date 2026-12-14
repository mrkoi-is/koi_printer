// One glyph per record. PDFKit's characterBounds(at:) may lose sync after
// synthetic line breaks. Resolve the text selection and verify its value.
import Foundation
import PDFKit

let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let pdf = PDFDocument(url: url) else { exit(1) }
for number in 1626...1698 {
    autoreleasepool {
        guard let page = pdf.page(at: number - 1), let text = page.string as NSString?,
              text.length == page.numberOfCharacters, text.hasSuffix("\(number)\n") || text.hasSuffix("\(number)")
        else { exit(2) }

        var output = ""
        for index in 0..<text.length {
            let range = NSRange(location: index, length: 1)
            let char = text.substring(with: range)
            if char == "\n" || char == "\r" { continue }
            guard let selection = page.selection(for: range), let glyph = selection.string,
                  glyph == char || (["fi", "fl"].contains(glyph) && glyph.contains(char))
            else { exit(3) }
            let box = selection.bounds(for: page)
            let coords = [box.minX, box.minY, box.height].map { Int(($0 * 100).rounded()) }
            output += "\(number)\t\(index)\t\(char)\t\(coords[0])\t\(coords[1])\t\(coords[2])\n"
        }
        print(output, terminator: "")
    }
}
