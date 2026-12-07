import SwiftUI
import CoreMotion
import CoreHaptics
import Observation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

public enum PostureSensitivity: String, CaseIterable, Identifiable, Sendable {
    case focused = "Focused"
    case balanced = "Balanced"
    case relaxed = "Relaxed"
    
    public var id: String { rawValue }
    
    /// Allowed forward pitch drift in radians
    public var thresholdRadians: Double {
        switch self {
        case .focused:  return 12.0 * .pi / 180.0
        case .balanced: return 18.0 * .pi / 180.0
        case .relaxed:  return 25.0 * .pi / 180.0
        }
    }
    
    public var thresholdDegrees: Double {
        switch self {
        case .focused:  return 12.0
        case .balanced: return 18.0
        case .relaxed:  return 25.0
        }
    }
    
    public var subtitle: String {
        switch self {
        case .focused:  return "12° • Desk work"
        case .balanced: return "18° • Default"
        case .relaxed:  return "25° • Reading"
        }
    }
}

@Observable
@MainActor
public final class PostureCalibrationManager {
    // Live smoothed head attitude (radians)
    public private(set) var pitch: Double = 0.0
    public private(set) var roll: Double = 0.0
    
    // Calibration hold state
    public private(set) var holdProgress: Double = 0.0
    public private(set) var isCalibrated: Bool = false
    public private(set) var neutralPitch: Double = 0.0
    public private(set) var isDeviceAvailable: Bool = false
    public var isSimulated: Bool = false
    
    public var sensitivity: PostureSensitivity = .balanced
    
    private let motionManager = CMHeadphoneMotionManager()
    private var hapticEngine: CHHapticEngine?
    private var holdStartTime: Date?
    private var lastHapticStep: Int = 0
    private var simulationTimer: Timer?
    private var simPhase: Double = 0.0
    
    // Tuning constants
    private let smoothingFactor = 0.22
    private let requiredHoldDuration: TimeInterval = 2.0
    private let stabilityToleranceRadians = 3.5 * .pi / 180.0 // ~3.5° stillness window
    private var anchorPitch: Double?
    
    public init() {
        isDeviceAvailable = motionManager.isDeviceMotionAvailable
        prepareHaptics()
    }
    
    public func startTracking() {
        if isSimulated || (!motionManager.isDeviceMotionAvailable && MotionManager.shared.isSimulated) {
            startSimulationStream()
            return
        }
        
        guard motionManager.isDeviceMotionAvailable, !motionManager.isDeviceMotionActive else { return }
        
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            guard let self, let motion, error == nil else { return }
            self.processMotion(motion)
        }
    }
    
    public func stopTracking() {
        motionManager.stopDeviceMotionUpdates()
        simulationTimer?.invalidate()
        simulationTimer = nil
        holdStartTime = nil
        holdProgress = 0.0
    }
    
    public func setNeutralManually() {
        completeCalibration(with: pitch)
    }
    
    public func resetCalibration() {
        isCalibrated = false
        holdProgress = 0.0
        holdStartTime = nil
        anchorPitch = nil
        lastHapticStep = 0
    }
    
    // MARK: - Simulation Fallback for Testing & Onboarding Demo
    
    private func startSimulationStream() {
        simulationTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.simPhase += 0.02
                // Gentle natural micro-movement
                let targetPitch = sin(self.simPhase * 0.8) * (2.0 * .pi / 180.0)
                let targetRoll = cos(self.simPhase * 0.5) * (1.5 * .pi / 180.0)
                
                self.pitch += (targetPitch - self.pitch) * self.smoothingFactor
                self.roll += (targetRoll - self.roll) * self.smoothingFactor
                
                if !self.isCalibrated {
                    self.evaluateSteadyHold()
                }
            }
        }
        timer.tolerance = 0.005
        simulationTimer = timer
    }
    
    // MARK: - Private Sensor & Haptic Processing
    
    private func processMotion(_ motion: CMDeviceMotion) {
        // Low-pass filter for buttery 120Hz visual motion without sensor jitter
        let rawPitch = motion.attitude.pitch
        let rawRoll = motion.attitude.roll
        
        pitch += (rawPitch - pitch) * smoothingFactor
        roll += (rawRoll - roll) * smoothingFactor
        
        guard !isCalibrated else { return }
        evaluateSteadyHold()
    }
    
    private func evaluateSteadyHold() {
        // Initialize anchor on first steady frame
        guard let anchor = anchorPitch else {
            anchorPitch = pitch
            holdStartTime = Date()
            return
        }
        
        let driftFromAnchor = abs(pitch - anchor)
        
        // Check if user is holding head steady and reasonably upright (-35° to +25°)
        let isWithinUprightBounds = pitch > (-35.0 * .pi / 180.0) && pitch < (25.0 * .pi / 180.0)
        
        if driftFromAnchor <= stabilityToleranceRadians && isWithinUprightBounds {
            guard let start = holdStartTime else {
                holdStartTime = Date()
                return
            }
            
            let elapsed = Date().timeIntervalSince(start)
            holdProgress = min(elapsed / requiredHoldDuration, 1.0)
            
            // Fire 4 subtle rising tactile ticks during the 2-second hold
            let currentStep = Int(holdProgress * 4)
            if currentStep > lastHapticStep && currentStep < 4 {
                lastHapticStep = currentStep
                playTickHaptic(intensity: Float(currentStep) * 0.22)
            }
            
            if holdProgress >= 1.0 {
                completeCalibration(with: pitch)
            }
        } else {
            // User moved significantly—smoothly re-anchor without jarring resets
            anchorPitch = pitch
            holdStartTime = Date()
            holdProgress = 0.0
            lastHapticStep = 0
        }
    }
    
    private func completeCalibration(with targetPitch: Double) {
        neutralPitch = targetPitch
        holdProgress = 1.0
        isCalibrated = true
        playSuccessHaptic()
    }
    
    // MARK: - Core Haptics & Force Touch
    
    private func prepareHaptics() {
        guard NSClassFromString("XCTest") == nil,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            hapticEngine = try CHHapticEngine()
            try hapticEngine?.start()
        } catch {
            // Silently degrade to platform haptic fallback
        }
    }
    
    private func playTickHaptic(intensity: Float) {
        if let hapticEngine {
            let intensityParam = CHHapticEventParameter(parameterID: .hapticIntensity, value: max(0.25, intensity))
            let sharpnessParam = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4)
            let event = CHHapticEvent(eventType: .hapticTransient, parameters: [intensityParam, sharpnessParam], relativeTime: 0)
            
            if let pattern = try? CHHapticPattern(events: [event], parameters: []),
               let player = try? hapticEngine.makePlayer(with: pattern) {
                try? player.start(atTime: 0)
                return
            }
        }
        
        #if os(macOS)
        if NSApp != nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil && NSClassFromString("XCTest") == nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
        #elseif canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: CGFloat(intensity))
        #endif
    }
    
    private func playSuccessHaptic() {
        #if os(macOS)
        if NSApp != nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil && NSClassFromString("XCTest") == nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            SyntheticEarHapticEngine.shared.playSuccessChirp()
        }
        #elseif canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}
