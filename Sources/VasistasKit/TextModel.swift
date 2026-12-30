import CoreText
import Foundation
import Vision

/// macOS compiles its accurate text model once for each program, which can take half a minute, and
/// starts over if that program ends first. Commands here last a second, so another process does it,
/// once, while this one reads with the fast model.
public enum TextModel {
    /// What was prepared: a new build or a new macOS needs it again.
    private static let edition: String? = {
        guard let program = Bundle.main.executableURL?.resolvingSymlinksInPath(), program.lastPathComponent == "vasistas",
              let date = try? FileManager.default.attributesOfItem(atPath: program.path)[.modificationDate] as? Date
        else { return nil }
        return [program.path, String(date.timeIntervalSince1970), ProcessInfo.processInfo.operatingSystemVersionString]
            .joined(separator: "\n")
    }()

    /// Tests and the picture tool have no command to run, and take the model as they find it.
    static var isReady: Bool {
        guard let edition else { return true }
        return Store().read(String.self, "text-model.json") == edition
    }

    private static var asked = false
    private static let lock = NSLock()

    static func prepareElsewhere() {
        lock.lock()
        defer { lock.unlock() }
        guard !asked, let program = Bundle.main.executableURL else { return }
        asked = true
        let process = Process()
        process.executableURL = program
        process.arguments = ["prepare-text"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    /// The command behind it. Leaves at once when another process is at it, or tried a moment ago.
    public static func prepare() throws {
        guard let edition, !isReady else { return }
        let store = Store()
        let lock = open(try store.url("text-model.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { return }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { return }
        // A model macOS can't compile must not be tried again at each command.
        var last = stat()
        guard fstat(lock, &last) == 0, last.st_size == 0 || Date().timeIntervalSince1970 - Double(last.st_mtimespec.tv_sec) > 600
        else { return }
        ftruncate(lock, 0)
        write(lock, "tried", 5)

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try sample()).perform([request])
        try store.write(edition, "text-model.json")
    }

    /// Words to read, or the part of the model that reads would stay unprepared.
    private static func sample() throws -> CGImage {
        guard let context = CGContext(data: nil, width: 600, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Failure("Couldn't draw the sample text.")
        }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 200))
        let font = CTFontCreateWithName("Helvetica" as CFString, 48, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: "Settings and messages", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        context.textPosition = CGPoint(x: 40, y: 80)
        CTLineDraw(line, context)
        guard let image = context.makeImage() else { throw Failure("Couldn't draw the sample text.") }
        return image
    }
}
