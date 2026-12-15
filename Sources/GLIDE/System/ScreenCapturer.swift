import Foundation
import AppKit
import ScreenCaptureKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct CapturedFrame: Sendable {
    public let jpegData: Data
    public let displayBounds: CGRect
    public let width: Int
    public let height: Int
    public let timestamp: Date
}

public final class ScreenCapturer: NSObject, @unchecked Sendable {
    public enum CaptureError: LocalizedError {
        case noDisplayFound
        case imageEncodingFailed
        case permissionDenied(String)

        public var errorDescription: String? {
            switch self {
            case .noDisplayFound:
                return "No active display found to capture."
            case .imageEncodingFailed:
                return "Failed to encode captured screen frame as JPEG."
            case let .permissionDenied(detail):
                return "Screen Recording blocked (\(detail)). Open Settings → Permissions, or remove & re-add GLIDE in System Settings → Screen & System Audio Recording."
            }
        }
    }

    private let maxLongEdge: CGFloat = 1280
    private let jpegQuality: CGFloat = 0.72

    /// Captures a single screenshot of the main (or cursor-active) display, excluding GLIDE's own windows.
    public func captureFrame() async throws -> CapturedFrame {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.permissionDenied(error.localizedDescription)
        }
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main

        let targetDisplay: SCDisplay?
        if let screenID = activeScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
            targetDisplay = content.displays.first(where: { $0.displayID == screenID }) ?? content.displays.first
        } else {
            targetDisplay = content.displays.first
        }

        guard let display = targetDisplay else {
            throw CaptureError.noDisplayFound
        }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == currentPID }

        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let bounds = CGDisplayBounds(display.displayID)

        let scale = min(1.0, maxLongEdge / max(bounds.width, bounds.height))
        let targetWidth = max(1, Int((bounds.width * scale).rounded()))
        let targetHeight = max(1, Int((bounds.height * scale).rounded()))

        let config = SCStreamConfiguration()
        config.width = targetWidth
        config.height = targetHeight
        config.showsCursor = true
        config.capturesAudio = false

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let jpegData = Self.encodeJPEG(cgImage: cgImage, quality: jpegQuality) else {
            throw CaptureError.imageEncodingFailed
        }

        return CapturedFrame(
            jpegData: jpegData,
            displayBounds: bounds,
            width: cgImage.width,
            height: cgImage.height,
            timestamp: Date()
        )
    }

    private static func encodeJPEG(cgImage: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }
}
