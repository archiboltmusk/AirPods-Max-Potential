import SwiftUI

public struct PostureCalibrationView: View {
    @State private var manager = PostureCalibrationManager()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    public var onContinue: (_ neutralPitch: Double, _ sensitivity: PostureSensitivity) -> Void
    
    public init(
        initialSensitivity: PostureSensitivity = .balanced,
        isSimulated: Bool = false,
        onContinue: @escaping (_ neutralPitch: Double, _ sensitivity: PostureSensitivity) -> Void
    ) {
        self.onContinue = onContinue
        let mgr = PostureCalibrationManager()
        mgr.sensitivity = initialSensitivity
        mgr.isSimulated = isSimulated
        _manager = State(initialValue: mgr)
    }
    
    private var pitchDegrees: Int {
        Int((manager.pitch * 180.0 / .pi).rounded())
    }
    
    private var verticalOffset: CGFloat {
        // Maps pitch radians into subtle vertical translation inside the 220pt ring
        let clamped = max(-0.5, min(0.5, manager.pitch))
        return CGFloat(-clamped * 140.0)
    }
    
    public var body: some View {
        VStack(spacing: 28) {
            // Header
            VStack(spacing: 8) {
                Text(manager.isCalibrated ? "Neutral Locked" : "Find Your Neutral")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                
                Text(manager.isCalibrated
                     ? "Your upright baseline is set. You can recalibrate anytime."
                     : "Sit comfortably, take one deep breath, and hold steady for 2 seconds.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .padding(.top, 16)
            
            Spacer()
            
            // Live Kinetic Horizon Instrument
            ZStack {
                // Outer Track Ring
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 6)
                    .frame(width: 230, height: 230)
                
                // 2-Second Steady Hold Progress Ring
                Circle()
                    .trim(from: 0, to: manager.holdProgress)
                    .stroke(
                        manager.isCalibrated ? Color.green : CREDPalette.emeraldPlasma,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )
                    .frame(width: 230, height: 230)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.12), value: manager.holdProgress)
                
                // Center Target Reference Reticle
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .frame(width: 44, height: 44)
                
                if reduceMotion {
                    // Accessible Static Readout when Reduce Motion is enabled
                    VStack(spacing: 4) {
                        Text("\(pitchDegrees)°")
                            .font(.system(.title, design: .rounded).monospacedDigit().bold())
                        Text(manager.isCalibrated ? "Ready" : "Hold Steady")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // Live 120Hz Attitude Horizon Line
                    ZStack {
                        Capsule()
                            .fill(manager.isCalibrated ? Color.green : CREDPalette.emeraldPlasma)
                            .frame(width: 150, height: 4)
                        
                        Circle()
                            .fill(manager.isCalibrated ? Color.green : CREDPalette.emeraldPlasma)
                            .frame(width: 14, height: 14)
                    }
                    .offset(y: manager.isCalibrated ? 0 : verticalOffset)
                    .rotationEffect(.radians(manager.isCalibrated ? 0 : -manager.roll))
                    .animation(.interactiveSpring(response: 0.15, dampingFraction: 0.8), value: manager.isCalibrated)
                }
            }
            .frame(height: 240)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Posture Horizon")
            .accessibilityValue(
                manager.isCalibrated
                ? "Calibrated at \(pitchDegrees) degrees"
                : "Current tilt \(pitchDegrees) degrees. Hold steady to lock neutral."
            )
            
            Spacer()
            
            // Sensitivity Picker (Zero-Math Presets)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Drift Sensitivity")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(manager.sensitivity.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                
                Picker("Drift Sensitivity", selection: $manager.sensitivity) {
                    ForEach(PostureSensitivity.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
            
            // Primary & Secondary Thumb-Zone Actions
            VStack(spacing: 12) {
                if manager.isCalibrated {
                    Button {
                        onContinue(manager.neutralPitch, manager.sensitivity)
                    } label: {
                        HStack(spacing: 8) {
                            Text("Continue")
                                .font(.headline)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            Capsule()
                                .fill(CREDPalette.emeraldPlasma)
                        )
                        .foregroundColor(.black)
                    }
                    .buttonStyle(.plain)
                    
                    Button("Recalibrate") {
                        manager.resetCalibration()
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                } else {
                    Button {
                        manager.setNeutralManually()
                    } label: {
                        Text("Set Neutral Now")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                Capsule()
                                    .fill(Color(nsColor: .controlAccentColor))
                            )
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: 520)
        }
        .onAppear {
            manager.startTracking()
        }
        .onDisappear {
            manager.stopTracking()
        }
    }
}
