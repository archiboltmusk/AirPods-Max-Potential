import SwiftUI

public struct PostureAuraView: View {
    public let pitchDelta: Double          // Current pitch minus calibrated neutral (radians)
    public let roll: Double                // Head roll (radians)
    public let thresholdRadians: Double    // Sensitivity threshold (radians)
    public let isSessionRunning: Bool
    public let isSlouching: Bool
    public let driftDegrees: Int
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    // Smoothed animation states
    @State private var animatedSlouch: Float = 0.0
    @State private var animatedActive: Float = 0.0
    @State private var animatedOffset: CGSize = .zero
    
    private static let hasDefaultMetalLibrary: Bool = {
        Bundle.main.url(forResource: "default", withExtension: "metallib") != nil
    }()
    
    public init(
        pitchDelta: Double,
        roll: Double,
        thresholdRadians: Double,
        isSessionRunning: Bool,
        isSlouching: Bool,
        driftDegrees: Int
    ) {
        self.pitchDelta = pitchDelta
        self.roll = roll
        self.thresholdRadians = thresholdRadians
        self.isSessionRunning = isSessionRunning
        self.isSlouching = isSlouching
        self.driftDegrees = driftDegrees
    }
    
    private var targetSlouchFactor: Float {
        guard isSessionRunning else { return 0.0 }
        if isSlouching { return 1.0 }
        let forwardDrift = max(0.0, -pitchDelta)
        let ratio = forwardDrift / max(0.05, thresholdRadians)
        return Float(min(0.85, max(0.0, ratio * 0.75)))
    }
    
    private var targetTiltOffset: CGSize {
        guard isSessionRunning else { return .zero }
        let threshold = max(0.05, thresholdRadians)
        let normalizedY = max(-1.1, min(1.1, (-pitchDelta) / threshold))
        let normalizedX = max(-0.8, min(0.8, roll / 0.5))
        return CGSize(width: normalizedX, height: normalizedY)
    }
    
    public var body: some View {
        ZStack {
            if reduceMotion || !Self.hasDefaultMetalLibrary {
                // Accessible / non-metallib fallback
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    (isSlouching ? Color.orange : Color.teal).opacity(isSessionRunning ? 0.45 : 0.15),
                                    Color.clear
                                ],
                                center: UnitPoint(
                                    x: 0.5 + Double(animatedOffset.width) * 0.15,
                                    y: 0.5 + Double(animatedOffset.height) * 0.15
                                ),
                                startRadius: 15,
                                endRadius: 120
                            )
                        )
                        .frame(width: 240, height: 240)
                    
                    Circle()
                        .strokeBorder(Color.white.opacity(isSessionRunning ? 0.25 : 0.1), lineWidth: 1)
                        .frame(width: 44, height: 44)
                }
            } else {
                // Live GPU-isolated Metal Shader Aura (15Hz for ultra-low CPU)
                TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !isSessionRunning)) { timeline in
                    let elapsed = Float(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000))
                    let offsetX = Float(animatedOffset.width)
                    let offsetY = Float(animatedOffset.height)
                    let slouch = animatedSlouch
                    let active = animatedActive
                    
                    Rectangle()
                        .fill(.clear)
                        .frame(width: 240, height: 240)
                        .visualEffect { content, proxy in
                            content.colorEffect(
                                ShaderLibrary.postureAura(
                                    .float2(proxy.size),
                                    .float(elapsed),
                                    .float2(offsetX, offsetY),
                                    .float(slouch),
                                    .float(active)
                                )
                            )
                        }
                }
                .drawingGroup()
            }
            
            // Crisp Center Typography Floating Over the Aura Core
            VStack(spacing: 2) {
                Text(isSessionRunning ? "\(driftDegrees)°" : "—")
                    .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
                
                Text(isSessionRunning ? (isSlouching ? "Lift Head" : "Aligned") : "Paused")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)
            }
        }
        .onChange(of: targetSlouchFactor, initial: true) { _, newValue in
            withAnimation(.easeInOut(duration: 0.45)) {
                animatedSlouch = newValue
            }
        }
        .onChange(of: isSessionRunning, initial: true) { _, running in
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                animatedActive = running ? 1.0 : 0.0
            }
        }
        .onChange(of: targetTiltOffset, initial: true) { _, newOffset in
            withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.82)) {
                animatedOffset = newOffset
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posture Aura")
        .accessibilityValue(
            isSessionRunning
            ? "\(isSlouching ? "Slouching" : "Aligned"), forward tilt \(driftDegrees) degrees"
            : "Session paused"
        )
    }
}
