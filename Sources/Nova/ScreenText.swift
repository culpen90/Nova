import AppKit
import ScreenCaptureKit
import Vision
import NovaCore

enum ScreenText {
    // Opt-in fallback for pointing only. Never click an OCR match or pass the
    // picture, recognized document, or its instructions to the language model.
    @MainActor static func find(_ name: String, screen: NSScreen) async throws -> CGRect {
        guard CGPreflightScreenCaptureAccess() else {
            throw NovaError("Allow Screen Recording for Nova to locate text by sight, or turn off visual search.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let display = content.displays.first(where: { $0.displayID == id }) else {
            throw NovaError("That display is no longer connected.")
        }
        let excluded = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let rect = screen.frame
        config.width = Int(rect.width * screen.backingScaleFactor)
        config.height = Int(rect.height * screen.backingScaleFactor)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try recognize(name, in: image, on: rect)
        }.value
    }

    static func recognize(_ name: String, in image: CGImage, on rect: CGRect) throws -> CGRect {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let query = name.trimmed
        var exact = [CGRect](), partial = [CGRect]()
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first, candidate.confidence > 0.45,
                  let range = candidate.string.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            let box = (try? candidate.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
            let target = CGRect(x: rect.minX + box.minX * rect.width, y: rect.minY + box.minY * rect.height,
                                width: box.width * rect.width, height: box.height * rect.height)
            if candidate.string.comparableName == query.comparableName { exact.append(target) }
            else { partial.append(target) }
        }
        let matches = exact.isEmpty ? partial : exact
        guard matches.count == 1, let match = matches.first else {
            throw NovaError(matches.isEmpty ? "I couldn’t find “\(name)” on that display." :
                "“\(name)” appears more than once. Try a longer phrase.")
        }
        return match
    }
}
