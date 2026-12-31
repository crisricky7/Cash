import Flutter
import ImageIO
import Vision

/// Reads the text in a photo with Vision, on the device.
public class TextReaderPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "text_reader", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(TextReaderPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "read", let path = (call.arguments as? [String: Any])?["path"] as? String else {
      return result(FlutterMethodNotImplemented)
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let answer: Any
      do {
        answer = try Self.read(URL(fileURLWithPath: path))
      } catch {
        answer = FlutterError(code: "read", message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(answer) }
    }
  }

  private static func read(_ photo: URL) throws -> [[String: Any]] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["es-ES", "en-US"]
    // It would change names and codes into words that it knows.
    request.usesLanguageCorrection = false
    // The file says how the device was held, and Vision reads it.
    try VNImageRequestHandler(url: photo).perform([request])

    let size = try pixels(of: photo)
    return (request.results ?? []).compactMap { line in
      guard let text = line.topCandidates(1).first?.string else { return nil }
      // Vision measures from 0 to 1, and from the bottom.
      let corners = [line.topLeft, line.topRight, line.bottomRight, line.bottomLeft].flatMap {
        [Double($0.x * size.width), Double((1 - $0.y) * size.height)]
      }
      return ["text": text, "corners": corners]
    }
  }

  /// The size of the photo once it is turned the way the device was held.
  private static func pixels(of photo: URL) throws -> CGSize {
    guard let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
      let height = properties[kCGImagePropertyPixelHeight] as? CGFloat
    else { throw CocoaError(.fileReadCorruptFile) }
    let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
    return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
  }
}
