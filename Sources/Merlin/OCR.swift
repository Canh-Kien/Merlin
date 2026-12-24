import Vision

/// On-device character recognition (Apple's Vision), for scans and screenshots.
enum OCR {
    static func text(in image: CGImage) -> String? {
        // Right after an update macOS gets its reader ready for the new app, and until then the usual way fails (seen: for the
        // first minutes, in the whole run). The quick reader still works then.
        guard let request = read(image, .accurate) ?? read(image, .fast) else { return nil }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func read(_ image: CGImage, _ level: VNRequestTextRecognitionLevel) -> VNRecognizeTextRequest? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = true
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch {
            NSLog("OCR: %@ failed: %@", level == .fast ? "quick" : "usual", "\(error)")
            return nil
        }
        return request
    }

    /// After an update, macOS needs most of a minute to get its reader ready. Done once at the start, in the background, or
    /// the first screenshot would wait for it.
    static func getReady() {
        DispatchQueue.global(qos: .utility).async {
            let size = 64
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
                  let blank = context.makeImage() else { return }
            _ = text(in: blank)
        }
    }

    /// What the picture shows, in a few words ("chart", "map", "cat"), also by Apple's Vision on this Mac. For search only.
    static func things(in image: CGImage) -> [String] {
        let request = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil else { return [] }
        return words((request.results ?? []).filter { $0.confidence >= 0.3 }.prefix(10).map(\.identifier))
    }

    /// Vision's labels as you would type them. Every screenshot is a "document", so that says nothing.
    static func words(_ labels: [String]) -> [String] {
        let same = ["chart": "graph", "diagram": "drawing figure", "handwriting": "handwritten notes", "illustrations": "drawing", "map": "atlas", "table": "spreadsheet", "whiteboard": "board", "people": "person", "adult": "person"]
        return labels.filter { !["screenshot", "document", "text", "material", "structure"].contains($0) }.map {
            let plain = $0.replacingOccurrences(of: "_", with: " ")
            return same[$0].map { plain + " " + $0 } ?? plain
        }
    }
}
