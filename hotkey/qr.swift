// Writes a QR code PNG of the first argument to standard output (Apple's CoreImage generator; no file, no package).
// Used by `iphone.py setup`: each QR code holds one shortcut's public iCloud link, never the key.
import AppKit
import CoreImage

let text = CommandLine.arguments[1]
let filter = CIFilter(name: "CIQRCodeGenerator")!
filter.setValue(text.data(using: .utf8), forKey: "inputMessage")
filter.setValue("M", forKey: "inputCorrectionLevel")
let image = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
let png = NSBitmapImageRep(ciImage: image).representation(using: .png, properties: [:])!
FileHandle.standardOutput.write(png)
