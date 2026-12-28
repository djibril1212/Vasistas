import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// A line of text on screen and its centre, in the same points as touches.
public struct Word: Equatable {
    public let text: String
    public let x: Int
    public let y: Int
}

/// Reads the captured picture itself, so it always matches what is on screen.
public enum ScreenText {
    public static func words(in screen: Screen) throws -> [Word] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(data: screen.jpeg).perform([request])
        return (request.results ?? []).compactMap { item in
            guard let text = item.topCandidates(1).first?.string else { return nil }
            let box = item.boundingBox
            return Word(text: text, x: Int(box.midX * Double(screen.width)),
                        y: Int((1 - box.midY) * Double(screen.height)))
        }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// An exact match wins over a partial one. Several equally good matches are an error.
    public static func find(_ query: String, in words: [Word]) throws -> Word {
        func matches(_ test: (String) -> Bool) -> [Word] {
            words.filter { test($0.text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)) }
        }
        let wanted = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var found = matches { $0 == wanted }
        if found.isEmpty { found = matches { $0.contains(wanted) } }
        guard let first = found.first else { throw Failure("“\(query)” isn't visible. Call phone_screen to see the screen.") }
        guard found.count == 1 else {
            let places = found.map { "“\($0.text)” at \($0.x),\($0.y)" }.joined(separator: "; ")
            throw Failure("Several matches: \(places). Tap with x and y instead.")
        }
        return first
    }

    /// Shrinks the capture so that one image pixel is one touch point.
    public static func pointSized(_ screen: Screen) throws -> Data {
        guard let source = CGImageSourceCreateWithData(screen.jpeg as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(screen.width, screen.height)
              ] as CFDictionary) else { throw Failure("Couldn't read the capture.") }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure("Couldn't encode the capture.")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure("Couldn't encode the capture.") }
        return output as Data
    }
}
