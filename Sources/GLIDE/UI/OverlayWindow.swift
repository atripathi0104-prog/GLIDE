import Foundation
import AppKit
import SwiftUI

@MainActor
public final class OverlayState: ObservableObject {
    @Published public var annotations: [OverlayAnnotation] = []
    
    // Top Island Pill State (replaces center text completely)
    @Published public var isIslandActive: Bool = false
    @Published public var isListening: Bool = false
    @Published public var isProcessing: Bool = false
    @Published public var micLevel: Float = 0.0
    @Published public var islandText: String? = nil

    private var cleanupTimer: Timer?

    public init() {}

    public func add(_ annotation: OverlayAnnotation) {
        annotations.append(annotation)
        scheduleCleanup()
    }

    public func clear() {
        annotations.removeAll()
        isIslandActive = false
        isListening = false
        isProcessing = false
        islandText = nil
        micLevel = 0
        cleanupTimer?.invalidate()
        cleanupTimer = nil
    }

    private func scheduleCleanup() {
        cleanupTimer?.invalidate()
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = Date()
                self.annotations.removeAll { now.timeIntervalSince($0.createdAt) >= $0.duration }
                if self.annotations.isEmpty {
                    self.cleanupTimer?.invalidate()
                    self.cleanupTimer = nil
                }
            }
        }
    }
}

/// Transparent, click-through window spanning the active screen to render AI visual guides & the top island pill.
@MainActor
public final class OverlayWindowController {
    private var window: NSWindow?
    private let overlayState: OverlayState

    public init(overlayState: OverlayState) {
        self.overlayState = overlayState
    }

    public func show(on screen: NSScreen? = NSScreen.main) {
        guard let targetScreen = screen ?? NSScreen.main else { return }

        if let existing = window {
            existing.setFrame(targetScreen.frame, display: true)
            existing.orderFrontRegardless()
            return
        }

        let panel = NSPanel(
            contentRect: targetScreen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.contentView = NSHostingView(rootView: OverlayCanvasView(state: overlayState))
        panel.orderFrontRegardless()
        self.window = panel
    }

    public func hide() {
        window?.orderOut(nil)
    }
}

public struct OverlayCanvasView: View {
    @ObservedObject var state: OverlayState

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                // Background visual annotations (circles, highlight boxes, arrows)
                ForEach(state.annotations) { item in
                    AnnotationItemView(annotation: item, canvasSize: geo.size)
                }

                // Sleek Top Island Pill with GLIDE Emblem & Reactive Soundwave
                if state.isIslandActive {
                    TopIslandPill(
                        isListening: state.isListening,
                        isProcessing: state.isProcessing,
                        micLevel: state.micLevel,
                        statusText: state.islandText
                    )
                    .padding(.top, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background(Color.clear)
    }
}

/// Dynamic Island style top pill with glowing GLIDE logo and voice-reactive ring
public struct TopIslandPill: View {
    let isListening: Bool
    let isProcessing: Bool
    let micLevel: Float
    let statusText: String?

    public var body: some View {
        HStack(spacing: 10) {
            // Glowing GLIDE Logo Emblem with Voice Reactive Ring
            ZStack {
                // Expanding Voice-Reactive Waveform Ring
                if isListening {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.cyan, Color.blue.opacity(0.3)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2
                        )
                        .scaleEffect(1.0 + CGFloat(micLevel) * 0.9)
                        .opacity(0.85 - Double(micLevel) * 0.3)
                        .animation(.easeOut(duration: 0.12), value: micLevel)

                    Circle()
                        .fill(Color.cyan.opacity(0.25))
                        .scaleEffect(1.0 + CGFloat(micLevel) * 0.5)
                        .animation(.easeOut(duration: 0.12), value: micLevel)
                }

                if isProcessing {
                    Circle()
                        .stroke(Color.orange.opacity(0.7), lineWidth: 2)
                        .scaleEffect(1.15)
                }

                // Inner GLIDE icon orb
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                isListening ? Color.cyan : (isProcessing ? Color.orange : Color.blue),
                                Color(red: 0.05, green: 0.12, blue: 0.28)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)
                    .shadow(color: isListening ? Color.cyan.opacity(0.8) : Color.blue.opacity(0.5), radius: 6)

                Image(systemName: "paperplane.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)

            // Status message or transcription
            if let text = statusText, !text.isEmpty {
                Text(text)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 340, alignment: .leading)
            } else {
                Text(isListening ? "Listening…" : (isProcessing ? "Processing…" : "GLIDE"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
            }

            // Quick cancel indicator
            Text("Esc")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
        }
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        .background(
            ZStack {
                Capsule()
                    .fill(.ultraThinMaterial)
                Capsule()
                    .fill(Color(red: 0.03, green: 0.04, blue: 0.07).opacity(0.88))
            }
        )
        .overlay(
            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [
                            isListening ? Color.cyan.opacity(0.7) : (isProcessing ? Color.orange.opacity(0.7) : Color.white.opacity(0.2)),
                            Color.white.opacity(0.08)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(0.5), radius: 12, y: 4)
    }
}

private struct AnnotationItemView: View {
    let annotation: OverlayAnnotation
    let canvasSize: CGSize

    private var accent: Color {
        Color(hex: annotation.colorHex) ?? .cyan
    }

    var body: some View {
        let rect = CoordinateMapper.toViewRect(
            normX: annotation.x,
            normY: annotation.y,
            normWidth: annotation.width,
            normHeight: annotation.height,
            canvasSize: canvasSize
        )
        let center = CoordinateMapper.toViewPoint(normX: annotation.x, normY: annotation.y, canvasSize: canvasSize)

        ZStack(alignment: .topLeading) {
            switch annotation.kind {
            case .highlightBox:
                RoundedRectangle(cornerRadius: 12)
                    .stroke(accent, lineWidth: 3)
                    .background(RoundedRectangle(cornerRadius: 12).fill(accent.opacity(0.14)))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: center.x, y: center.y)
                    .shadow(color: accent.opacity(0.75), radius: 12)

            case .circle:
                Ellipse()
                    .stroke(accent, lineWidth: 3.5)
                    .background(Ellipse().fill(accent.opacity(0.12)))
                    .frame(width: max(rect.width, 48), height: max(rect.height, 48))
                    .position(x: center.x, y: center.y)
                    .shadow(color: accent.opacity(0.75), radius: 14)

            case .cursorPulse:
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.45), lineWidth: 2.5)
                        .frame(width: 48, height: 48)
                    Circle()
                        .stroke(accent, lineWidth: 2)
                        .frame(width: 26, height: 26)
                    Circle()
                        .fill(accent)
                        .frame(width: 10, height: 10)
                }
                .position(x: center.x, y: center.y)
                .shadow(color: accent.opacity(0.8), radius: 10)

            case .arrow:
                let end = CoordinateMapper.toViewPoint(
                    normX: annotation.targetX ?? (annotation.x + 80),
                    normY: annotation.targetY ?? (annotation.y + 60),
                    canvasSize: canvasSize
                )
                ArrowShape(start: center, end: end)
                    .stroke(accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .shadow(color: accent.opacity(0.75), radius: 8)

            case .callout:
                EmptyView()
            }

            if let label = annotation.label, !label.isEmpty {
                Text(label)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(Color.black.opacity(0.86))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(accent.opacity(0.85), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                    .position(
                        x: min(max(center.x, 96), canvasSize.width - 96),
                        y: max(30, center.y - max(rect.height, 40) / 2 - 24)
                    )
            }
        }
    }
}

private struct ArrowShape: Shape {
    let start: CGPoint
    let end: CGPoint

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength: CGFloat = 14
        let spread: CGFloat = .pi / 6

        let p1 = CGPoint(
            x: end.x - headLength * cos(angle - spread),
            y: end.y - headLength * sin(angle - spread)
        )
        let p2 = CGPoint(
            x: end.x - headLength * cos(angle + spread),
            y: end.y - headLength * sin(angle + spread)
        )

        path.move(to: end)
        path.addLine(to: p1)
        path.move(to: end)
        path.addLine(to: p2)
        return path
    }
}

extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
