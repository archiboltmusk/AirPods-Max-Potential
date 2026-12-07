import Foundation
#if canImport(HealthKit)
import HealthKit
import Observation

public enum HealthKitPostureError: LocalizedError {
    case healthDataUnavailable
    case writePermissionDenied
    case sessionTooShort
    
    public var errorDescription: String? {
        switch self {
        case .healthDataUnavailable:
            return "Apple Health is not available on this device."
        case .writePermissionDenied:
            return "Permission to write Mindful Minutes is turned off in the Health app."
        case .sessionTooShort:
            return "Sessions shorter than 1 minute of upright posture are not logged to Apple Health."
        }
    }
}

/// Apple HealthKit Sync Engine for AirPodsIQ.
/// Enforces App Store Review Guideline 5.1.3:
/// - Write-only scope (no read permission requested)
/// - Just-in-time authorization
/// - Minimum 60-second upright session threshold
/// - Honest automated metadata (HKMetadataKeyWasUserEntered: false)
@Observable
@MainActor
public final class HealthKitPostureStore {
    public static let shared = HealthKitPostureStore()
    
    private let healthStore = HKHealthStore()
    public private(set) var isAuthorizedForWriting = false
    public private(set) var lastSyncDate: Date?
    public private(set) var totalMindfulMinutesExported: Double = 0.0
    
    private var mindfulSessionType: HKCategoryType {
        HKCategoryType(.mindfulSession)
    }
    
    public init() {
        refreshAuthorizationStatus()
    }
    
    public func refreshAuthorizationStatus() {
        guard HKHealthStore.isHealthDataAvailable() else {
            isAuthorizedForWriting = false
            return
        }
        let status = healthStore.authorizationStatus(for: mindfulSessionType)
        isAuthorizedForWriting = (status == .sharingAuthorized)
    }
    
    /// Call this ONLY when the user explicitly toggles "Sync Mindful Minutes" ON.
    public func requestWriteAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthKitPostureError.healthDataUnavailable
        }
        let typesToShare: Set<HKSampleType> = [mindfulSessionType]
        let typesToRead: Set<HKObjectType> = []
        
        try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
        refreshAuthorizationStatus()
    }
    
    /// Logs a completed upright posture session as Mindful Minutes in Apple Health.
    public func logUprightSession(
        sessionStart: Date,
        uprightDuration: TimeInterval,
        sensitivityName: String
    ) async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthKitPostureError.healthDataUnavailable
        }
        refreshAuthorizationStatus()
        guard isAuthorizedForWriting else {
            throw HealthKitPostureError.writePermissionDenied
        }
        guard uprightDuration >= 60.0 else {
            throw HealthKitPostureError.sessionTooShort
        }
        
        let sessionEnd = sessionStart.addingTimeInterval(uprightDuration)
        let metadata: [String: Any] = [
            HKMetadataKeyWasUserEntered: false,
            "PostureSensitivityMode": sensitivityName
        ]
        
        let sample = HKCategorySample(
            type: mindfulSessionType,
            value: HKCategoryValue.notApplicable.rawValue,
            start: sessionStart,
            end: sessionEnd,
            metadata: metadata
        )
        
        try await healthStore.save(sample)
        totalMindfulMinutesExported += uprightDuration / 60.0
        lastSyncDate = Date()
    }
}

/// Backward-compatible alias for existing callers
@MainActor
public final class HealthKitPostureSync: ObservableObject {
    public static let shared = HealthKitPostureSync()
    @Published public var isAuthorized: Bool = false
    
    private init() {
        HealthKitPostureStore.shared.refreshAuthorizationStatus()
        isAuthorized = HealthKitPostureStore.shared.isAuthorizedForWriting
    }
    
    public func requestAuthorization() async -> Bool {
        do {
            try await HealthKitPostureStore.shared.requestWriteAuthorization()
            isAuthorized = HealthKitPostureStore.shared.isAuthorizedForWriting
            return isAuthorized
        } catch {
            isAuthorized = false
            return false
        }
    }
    
    public func recordPostureSession(startDate: Date, endDate: Date, averageScore: Int, slouchCount: Int) async {
        let duration = endDate.timeIntervalSince(startDate)
        try? await HealthKitPostureStore.shared.logUprightSession(
            sessionStart: startDate,
            uprightDuration: duration,
            sensitivityName: "Balanced"
        )
    }
}
#endif
