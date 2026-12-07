import Foundation
import Observation
import simd

public enum PhysicalPostureDiagnosis: String, Sendable {
    case aligned = "Aligned & Balanced"
    case neckFlexion = "Neck Flexion (Looking Down)"
    case forwardHeadCraning = "Forward Head (Turtle Neck)"
    case thoracicSlump = "Thoracic Slump (Chest Dropped)"
    case lateralTilt = "Lateral Head Tilt"
    
    public var coachingTip: String {
        switch self {
        case .aligned:
            return "Ears stacked over shoulders. Keep breathing smoothly."
        case .neckFlexion:
            return "Raise your chin and bring your gaze back to screen level."
        case .forwardHeadCraning:
            return "Gently glide your chin back — your head is drifting toward the screen."
        case .thoracicSlump:
            return "Sit tall through your ribcage and lift your crown upward."
        case .lateralTilt:
            return "Level your ears horizontally."
        }
    }
}

/// Dual-Sensor Physics Trainer & Biomechanical Fusion Engine.
/// Fuses MacBook FaceTime camera ground-truth pose (scale/translation + facial plane)
/// with AirPods 6-axis IMU attitude to:
/// 1. Learn each user's true ear-fit IMU offset relative to their skull plane.
/// 2. Detect forward-head translation ("turtle neck") and thoracic vertical drop
///    that an ear-worn IMU alone cannot observe.
/// 3. Train a personal regression curve mapping IMU pitch + micro-tilt to spinal load.
@Observable
@MainActor
public final class DualSensorPhysicsTrainer {
    public static let shared = DualSensorPhysicsTrainer()
    
    // Training State
    public private(set) var isTrainingActive: Bool = false
    public private(set) var trainingSamplesCount: Int = 0
    public private(set) var trainingProgress: Double = 0.0 // 0.0 to 1.0 (target: 150 paired frames ~ 10s)
    public private(set) var hasCompletedPhysicsTraining: Bool = false
    
    // Learned Physical Parameters (persisted)
    public private(set) var learnedEarFitPitchOffsetDeg: Double = 0.0
    public private(set) var learnedEarFitRollOffsetDeg: Double = 0.0
    public private(set) var pitchToCraneSlopeCmPerDeg: Double = 0.25
    public private(set) var correlationConfidence: Double = 0.0
    
    // Live Fused Biomechanics
    public private(set) var forwardHeadTranslationCm: Double = 0.0
    public private(set) var verticalSlumpDropCm: Double = 0.0
    public private(set) var diagnosis: PhysicalPostureDiagnosis = .aligned
    public private(set) var statusSummary: String = "AirPods IMU Active"
    
    // Latest sensor snapshots
    private var lastCameraTimestamp: Date = .distantPast
    private var lastCameraPitchDeg: Double = 0.0
    private var lastCameraRollDeg: Double = 0.0
    private var lastCameraCraneCm: Double = 0.0
    private var baselineFaceMidY: Double?
    private var currentFaceMidY: Double = 0.5
    
    private var lastAirPodsTimestamp: Date = .distantPast
    private var lastAirPodsPitchDeg: Double = 0.0
    private var lastAirPodsRollDeg: Double = 0.0
    
    // Online regression accumulators for (|pitch| -> craningCm)
    private var sumX: Double = 0.0
    private var sumY: Double = 0.0
    private var sumXX: Double = 0.0
    private var sumXY: Double = 0.0
    private var pairCount: Int = 0
    
    private let defaults = UserDefaults.standard
    private let targetTrainingSamples = 120
    
    public init() {
        loadLearnedParameters()
    }
    
    // MARK: - Training Session Lifecycle
    
    public func startPhysicsTrainingSession() {
        isTrainingActive = true
        trainingSamplesCount = 0
        trainingProgress = 0.0
        baselineFaceMidY = nil
        sumX = 0; sumY = 0; sumXX = 0; sumXY = 0; pairCount = 0
        statusSummary = "Training: Sit upright & look naturally at screen..."
        
        let sentinel = OpticalContinuitySentinel.shared
        sentinel.checkAuthorization()
        if sentinel.isCameraAuthorized && !sentinel.isRunning {
            sentinel.startSentinel()
        }
    }
    
    public func stopPhysicsTrainingSession(keepCameraRunning: Bool = false) {
        isTrainingActive = false
        if !keepCameraRunning && OpticalContinuitySentinel.shared.isRunning {
            OpticalContinuitySentinel.shared.stopSentinel()
        }
        saveLearnedParameters()
        statusSummary = hasCompletedPhysicsTraining
            ? String(format: "Physics Trained (Ear Offset %+.1f°)", learnedEarFitPitchOffsetDeg)
            : "AirPods IMU Active"
    }
    
    // MARK: - Sensor Ingestion
    
    public func ingestCameraFrame(
        facePitchDeg: Double,
        faceRollDeg: Double,
        forwardCraningCm: Double,
        faceMidY: Double,
        now: Date = Date()
    ) {
        lastCameraTimestamp = now
        lastCameraPitchDeg = facePitchDeg
        lastCameraRollDeg = faceRollDeg
        lastCameraCraneCm = forwardCraningCm
        currentFaceMidY = faceMidY
        
        if baselineFaceMidY == nil {
            baselineFaceMidY = faceMidY
        }
        
        let baseY = baselineFaceMidY ?? faceMidY
        // Vision normalized Y: 0 is bottom, 1 is top. Dropping down reduces midY.
        // Approximate 45cm vertical frame height at normal laptop distance.
        verticalSlumpDropCm = max(0.0, (baseY - faceMidY) * 45.0)
        forwardHeadTranslationCm = max(0.0, forwardCraningCm)
        
        // If AirPods streamed recently (< 0.5s), fuse & train
        if now.timeIntervalSince(lastAirPodsTimestamp) < 0.5 {
            fuseAndLearn(now: now)
        }
    }
    
    public func ingestAirPodsFrame(
        deltaPitchDeg: Double,
        deltaRollDeg: Double,
        pitchThresholdDeg: Double,
        rollThresholdDeg: Double,
        now: Date = Date()
    ) {
        lastAirPodsTimestamp = now
        lastAirPodsPitchDeg = deltaPitchDeg
        lastAirPodsRollDeg = deltaRollDeg
        
        let cameraFresh = now.timeIntervalSince(lastCameraTimestamp) < 0.75
        if cameraFresh {
            fuseAndLearn(now: now)
        } else {
            // Camera off: use learned physics model to infer craning & diagnose cleanly
            forwardHeadTranslationCm = max(0.0, (-deltaPitchDeg) * pitchToCraneSlopeCmPerDeg)
            verticalSlumpDropCm = 0.0
        }
        
        updateDiagnosis(
            pitchDeg: deltaPitchDeg,
            rollDeg: deltaRollDeg,
            pitchThreshold: pitchThresholdDeg,
            rollThreshold: rollThresholdDeg,
            cameraActive: cameraFresh
        )
    }
    
    // MARK: - Fusion & Online Regression
    
    private func fuseAndLearn(now: Date) {
        // 1. Learn Ear-Fit Offset when user is looking straight at camera (|facePitch| < 5° and |faceRoll| < 5°)
        if abs(lastCameraPitchDeg) < 5.0 && abs(lastCameraRollDeg) < 5.0 {
            let instantPitchOffset = lastAirPodsPitchDeg - lastCameraPitchDeg
            let instantRollOffset = lastAirPodsRollDeg - lastCameraRollDeg
            
            // Smooth EWMA update
            let alpha = 0.08
            learnedEarFitPitchOffsetDeg += (instantPitchOffset - learnedEarFitPitchOffsetDeg) * alpha
            learnedEarFitRollOffsetDeg += (instantRollOffset - learnedEarFitRollOffsetDeg) * alpha
        }
        
        // 2. Online linear regression: x = max(0, -airPodsPitch), y = cameraForwardCraningCm
        let x = max(0.0, -lastAirPodsPitchDeg)
        let y = lastCameraCraneCm
        sumX += x
        sumY += y
        sumXX += x * x
        sumXY += x * y
        pairCount += 1
        
        if pairCount >= 20 {
            let n = Double(pairCount)
            let denom = (n * sumXX) - (sumX * sumX)
            if denom > 1e-4 {
                let slope = ((n * sumXY) - (sumX * sumY)) / denom
                // Clamp to physiologically realistic range (0.10 to 0.65 cm per degree)
                pitchToCraneSlopeCmPerDeg = min(0.65, max(0.10, slope))
            }
            correlationConfidence = min(1.0, Double(pairCount) / Double(targetTrainingSamples))
        }
        
        if isTrainingActive {
            trainingSamplesCount += 1
            trainingProgress = min(1.0, Double(trainingSamplesCount) / Double(targetTrainingSamples))
            
            if trainingSamplesCount >= targetTrainingSamples {
                hasCompletedPhysicsTraining = true
                stopPhysicsTrainingSession(keepCameraRunning: false)
            }
        }
    }
    
    private func updateDiagnosis(
        pitchDeg: Double,
        rollDeg: Double,
        pitchThreshold: Double,
        rollThreshold: Double,
        cameraActive: Bool
    ) {
        if cameraActive {
            // Multi-modal classification: catches turtle-neck craning & thoracic slump even at 0° pitch!
            if forwardHeadTranslationCm >= 4.5 && abs(pitchDeg) < pitchThreshold {
                diagnosis = .forwardHeadCraning
                return
            }
            if verticalSlumpDropCm >= 4.0 {
                diagnosis = .thoracicSlump
                return
            }
        }
        
        if pitchDeg < -pitchThreshold {
            diagnosis = .neckFlexion
        } else if abs(rollDeg) > rollThreshold {
            diagnosis = .lateralTilt
        } else {
            diagnosis = .aligned
        }
    }
    
    /// Returns an augmented effective forward drift (in degrees) combining AirPods pitch
    /// with camera-detected forward-head craning ("turtle neck") when camera is active.
    public func augmentedForwardDriftDegrees(rawAirPodsPitchDeg: Double, now: Date = Date()) -> Double {
        let baseDrift = abs(rawAirPodsPitchDeg)
        guard now.timeIntervalSince(lastCameraTimestamp) < 0.75 else {
            return baseDrift
        }
        // Each 1.0 cm of forward head craning adds ~3.5° equivalent cervical load
        let craneEquivalentDeg = max(0.0, forwardHeadTranslationCm - 2.0) * 3.5
        let slumpEquivalentDeg = max(0.0, verticalSlumpDropCm - 2.0) * 2.5
        return max(baseDrift, baseDrift * 0.6 + craneEquivalentDeg + slumpEquivalentDeg)
    }
    
    // MARK: - Persistence
    
    private func saveLearnedParameters() {
        defaults.set(hasCompletedPhysicsTraining, forKey: "dualSensorHasTrained")
        defaults.set(learnedEarFitPitchOffsetDeg, forKey: "dualSensorEarFitPitchOffset")
        defaults.set(learnedEarFitRollOffsetDeg, forKey: "dualSensorEarFitRollOffset")
        defaults.set(pitchToCraneSlopeCmPerDeg, forKey: "dualSensorPitchToCraneSlope")
    }
    
    private func loadLearnedParameters() {
        hasCompletedPhysicsTraining = defaults.bool(forKey: "dualSensorHasTrained")
        learnedEarFitPitchOffsetDeg = defaults.double(forKey: "dualSensorEarFitPitchOffset")
        learnedEarFitRollOffsetDeg = defaults.double(forKey: "dualSensorEarFitRollOffset")
        let savedSlope = defaults.double(forKey: "dualSensorPitchToCraneSlope")
        if savedSlope > 0.05 {
            pitchToCraneSlopeCmPerDeg = savedSlope
        }
    }
}
