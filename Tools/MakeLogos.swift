import AppKit

let arguments = CommandLine.arguments
let source = URL(fileURLWithPath: arguments[1], isDirectory: true)
let output = URL(fileURLWithPath: arguments[2], isDirectory: true)

for name in ["claude", "cursor", "openai"] {
    let svg = source.appendingPathComponent("\(name).svg")
    guard let image = NSImage(contentsOf: svg) else {
        FileHandle.standardError.write(Data("cannot read \(svg.path)\n".utf8))
        exit(1)
    }
    var box = CGRect(x: 0, y: 0, width: 24, height: 24)
    let destination = output.appendingPathComponent("\(name).pdf")
    guard let context = CGContext(destination as CFURL, mediaBox: &box, nil) else { exit(1) }
    context.beginPDFPage(nil)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: box)
    NSGraphicsContext.restoreGraphicsState()
    context.endPDFPage()
    context.closePDF()
}
