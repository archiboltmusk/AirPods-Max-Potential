import SwiftUI

public struct DailyRhythmView: View {
    @ObservedObject var motion = MotionManager.shared
    private var dailyStore = PostureDailyStore.shared
    
    public init() {}
    
    public var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Header Banner
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("DAILY RHYTHM & MOBILITY")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(CREDPalette.champagneGold)
                        Text("Daily Upright Goal & Guided Mobility Reset")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(CREDPalette.platinumWhite)
                    }
                    Spacer()
                }
                .padding(.horizontal, 4)
                
                // 1. Real Daily Upright Progress
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("TODAY'S UPRIGHT FOCUS")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(CREDPalette.platinumWhite)
                        Spacer()
                        Text("\(dailyStore.todayUprightMinutes) / \(dailyStore.dailyGoalMinutes) min")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(CREDPalette.emeraldPlasma)
                    }
                    
                    ProgressView(value: dailyStore.goalProgress)
                        .tint(CREDPalette.emeraldPlasma)
                    
                    Stepper(
                        "Daily Goal: \(dailyStore.dailyGoalMinutes) minutes",
                        value: Binding(
                            get: { dailyStore.dailyGoalMinutes },
                            set: { dailyStore.dailyGoalMinutes = $0 }
                        ),
                        in: 15...480,
                        step: 15
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                .padding(20)
                .credCard(cornerRadius: 18, elevation: 8)
                
                // 2. Guided Mobility Routine
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Image(systemName: "figure.mind.and.body")
                            .foregroundColor(CREDPalette.electricCyan)
                            .font(.system(size: 14, weight: .bold))
                        Text("GUIDED MOBILITY RESET (2-MIN)")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(CREDPalette.platinumWhite)
                        Spacer()
                    }
                    
                    StretchCoachView(motion: motion)
                }
                .padding(20)
                .credCard(cornerRadius: 18, elevation: 8)
            }
            .padding(24)
        }
    }
}
