import CoreMotion
import Foundation
import Observation

public enum UserLocomotionState: Equatable, Sendable {
    case stationaryDesk
    case walkingOrMoving
}

/// Dual-Signal Locomotion & Pacing Detector.
/// Combines system CMMotionActivityManager (on iOS/watchOS) with a sliding-window
/// AirPods userAcceleration variance detector so walking/pacing suppresses desk slouch alerts.
@Observable
@MainActor
public final class LocomotionFilter {
    public static let shared = LocomotionFilter()
    
    public private(set) var state: UserLocomotionState = .stationaryDesk
    public private(set) var isSystemWalking = false
    public private(set) var isHeadBobbingDetected = false
    
    #if os(iOS)
    private let activityManager = CMMotionActivityManager()
    #endif
    
    // Sliding window of AirPods userAcceleration magnitudes (1.5 seconds @ ~25Hz = 38 samples)
    private var accelerationMagnitudes: [Double] = []
    private let windowCapacity = 38
    
    // Hysteresis timestamps to prevent rapid flickering between walking & stationary
    private var lastMovementDetectedDate: Date = .distantPast
    private let stationaryCooldownSeconds: TimeInterval = 4.0
    
    // Tuning threshold: standard deviation of userAcceleration (in G's)
    // Stationary desk sitting is typically 0.005–0.025G; walking/pacing is > 0.065G
    private let walkingStdDevThreshold = 0.065
    
    public init() {}
    
    public func startMonitoring() {
        accelerationMagnitudes.removeAll()
        isSystemWalking = false
        isHeadBobbingDetected = false
        state = .stationaryDesk
        
        #if os(iOS)
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        
        activityManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let self, let activity else { return }
            self.handleSystemActivity(activity)
        }
        #endif
    }
    
    public func stopMonitoring() {
        #if os(iOS)
        activityManager.stopActivityUpdates()
        #endif
        accelerationMagnitudes.removeAll()
        isSystemWalking = false
        isHeadBobbingDetected = false
        state = .stationaryDesk
    }
    
    /// Feed each CMDeviceMotion frame from CMHeadphoneMotionManager into this method
    public func ingestHeadphoneMotion(_ motion: CMDeviceMotion) {
        ingestAcceleration(
            x: motion.userAcceleration.x,
            y: motion.userAcceleration.y,
            z: motion.userAcceleration.z
        )
    }
    
    /// Feed raw userAcceleration components (in G's, gravity subtracted)
    public func ingestAcceleration(x: Double, y: Double, z: Double, now: Date = Date()) {
        let magnitude = sqrt(x * x + y * y + z * z)
        
        accelerationMagnitudes.append(magnitude)
        if accelerationMagnitudes.count > windowCapacity {
            accelerationMagnitudes.removeFirst()
        }
        
        // Require at least half a window (~0.75s) before evaluating variance
        guard accelerationMagnitudes.count >= windowCapacity / 2 else { return }
        
        let stdDev = calculateStandardDeviation(accelerationMagnitudes)
        let bobbingNow = stdDev > walkingStdDevThreshold
        
        if bobbingNow {
            lastMovementDetectedDate = now
            isHeadBobbingDetected = true
        } else if now.timeIntervalSince(lastMovementDetectedDate) >= stationaryCooldownSeconds {
            isHeadBobbingDetected = false
        }
        
        recomputeLocomotionState(now: now)
    }
    
    // MARK: - Private Classification
    
    #if os(iOS)
    private func handleSystemActivity(_ activity: CMMotionActivity) {
        guard activity.confidence != .low else { return }
        
        let moving = activity.walking || activity.running || activity.cycling || activity.automotive
        if moving {
            isSystemWalking = true
            lastMovementDetectedDate = Date()
        } else if activity.stationary {
            isSystemWalking = false
        }
        
        recomputeLocomotionState(now: Date())
    }
    #endif
    
    private func recomputeLocomotionState(now: Date) {
        if isSystemWalking || isHeadBobbingDetected {
            state = .walkingOrMoving
        } else if now.timeIntervalSince(lastMovementDetectedDate) >= stationaryCooldownSeconds {
            state = .stationaryDesk
        }
    }
    
    private func calculateStandardDeviation(_ values: [Double]) -> Double {
        let count = Double(values.count)
        guard count > 1 else { return 0 }
        let mean = values.reduce(0, +) / count
        let sumOfSquaredDiffs = values.reduce(0) { $0 + pow($1 - mean, 2) }
        return sqrt(sumOfSquaredDiffs / (count - 1))
    }
}
