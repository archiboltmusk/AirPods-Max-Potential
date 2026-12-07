import Foundation
import Observation

/// Lightweight persistence store tracking today's accumulated upright minutes
/// and daily goal progress (automatically resetting at midnight).
@Observable
@MainActor
public final class PostureDailyStore {
    public static let shared = PostureDailyStore()
    
    private let defaults = UserDefaults.standard
    private let secondsKey = "dailyUprightSeconds"
    private let dateKey = "dailyUprightDate"
    private let goalMinutesKey = "dailyUprightGoalMinutes"
    
    public private(set) var todayUprightSeconds: TimeInterval = 0
    public var dailyGoalMinutes: Int = 120 {
        didSet { defaults.set(dailyGoalMinutes, forKey: goalMinutesKey) }
    }
    
    public var todayUprightMinutes: Int {
        Int(todayUprightSeconds) / 60
    }
    
    public var goalProgress: Double {
        let targetSeconds = Double(max(1, dailyGoalMinutes) * 60)
        return min(1.0, todayUprightSeconds / targetSeconds)
    }
    
    public init() {
        let savedGoal = defaults.integer(forKey: goalMinutesKey)
        if savedGoal > 0 {
            dailyGoalMinutes = savedGoal
        }
        loadTodayIfValid()
    }
    
    public func addUprightDelta(_ seconds: TimeInterval) {
        loadTodayIfValid()
        todayUprightSeconds += seconds
        defaults.set(todayUprightSeconds, forKey: secondsKey)
        defaults.set(Calendar.current.startOfDay(for: Date()), forKey: dateKey)
    }
    
    public func resetToday() {
        todayUprightSeconds = 0
        defaults.set(0.0, forKey: secondsKey)
        defaults.set(Calendar.current.startOfDay(for: Date()), forKey: dateKey)
    }
    
    private func loadTodayIfValid() {
        let today = Calendar.current.startOfDay(for: Date())
        if let storedDate = defaults.object(forKey: dateKey) as? Date,
           Calendar.current.isDate(storedDate, inSameDayAs: today) {
            todayUprightSeconds = defaults.double(forKey: secondsKey)
        } else {
            todayUprightSeconds = 0
            defaults.set(0.0, forKey: secondsKey)
            defaults.set(today, forKey: dateKey)
        }
    }
}
