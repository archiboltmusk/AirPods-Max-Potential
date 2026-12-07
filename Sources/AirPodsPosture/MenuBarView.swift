import SwiftUI

public struct MenuBarView: View {
    @ObservedObject var motion: MotionManager
    @ObservedObject var audioMonitor = AudioEnvironmentMonitor.shared
    @ObservedObject var breakTimer = ErgonomicBreakTimer.shared
    @ObservedObject var calibrator = AutonomousAutoCalibrator.shared
    @ObservedObject var miniDesk = FloatingMiniDeskCompanionManager.shared
    @ObservedObject var inCase = AirPodsInCaseLifecycleManager.shared
    @ObservedObject var callSentinel = CallActivitySentinel.shared
    @ObservedObject var wearSentinel = AirPodsWearStateSentinel.shared
    let openDashboard: () -> Void
    
    public init(motion: MotionManager, openDashboard: @escaping () -> Void) {
        self.motion = motion
        self.openDashboard = openDashboard
    }
    
    private var statusColor: Color {
        if LocomotionFilter.shared.state == .walkingOrMoving { return .teal }
        switch motion.postureState {
        case .optimal: return .green
        case .warning: return .orange
        case .slouching: return .red
        case .snoozed: return .blue
        case .disconnected: return .gray
        }
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header status
            HStack {
                Image(systemName: motion.postureState.systemImage)
                    .foregroundColor(statusColor)
                    .font(.title3)
                
                VStack(alignment: .leading, spacing: 1) {
                    Text(headerTitle)
                        .font(.headline)
                    Text(headerSubtitle)
                        .font(.caption2)
                        .foregroundColor(motion.isSnoozed ? .blue : .secondary)
                }
                
                Spacer()
                
                let tone: LiveSpineMenuBarGlyph.Tone = !motion.isConnected ? .disconnected : (motion.postureState == .slouching ? .alert : .calm)
                let glyph = LiveSpineMenuBarGlyph.image(pitchDegrees: motion.deltaPitch, tone: tone, height: 20)
                Image(nsImage: glyph)
                
                Text("\(motion.postureScore)%")
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .foregroundColor(motion.postureScore > 80 ? .green : (motion.postureScore > 60 ? .orange : .red))
            }
            .padding(.bottom, 2)
            
            // Context Notices (only shown when active)
            if LocomotionFilter.shared.state == .walkingOrMoving {
                contextPill(icon: "figure.walk", text: "Walking Detected — Alerts Paused", color: .teal)
            } else if callSentinel.isInCall {
                contextPill(icon: "phone.bubble.fill", text: callSentinel.statusMessage, color: .purple)
            } else if audioMonitor.isMicrophoneInUse {
                contextPill(icon: "mic.fill", text: "Meeting Active — Chimes Muted", color: .purple)
            } else if wearSentinel.isRestingOnNeck {
                contextPill(icon: "pause.circle.fill", text: wearSentinel.statusMessage, color: .teal)
            }
            
            if let alert = motion.calibrationInterlockAlert {
                contextPill(icon: "hand.raised.fill", text: alert, color: .yellow)
            }
            
            if inCase.isCountingDownToQuit {
                HStack(spacing: 8) {
                    Image(systemName: "timer").foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("AirPods in Case")
                            .font(.system(size: 11, weight: .bold))
                        Text("Auto-quitting in \(inCase.quitCountdownRemaining)s...")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Cancel") { inCase.cancelQuitCountdown() }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
                .padding(6)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(6)
            }
            
            Divider()
            
            // Profile Selector
            Menu {
                ForEach(PostureProfile.allCases) { profile in
                    Button(action: { motion.activeProfile = profile }) {
                        HStack {
                            Text(profile.rawValue)
                            if motion.activeProfile == profile {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Label("Profile: \(motion.activeProfile.rawValue)", systemImage: motion.activeProfile.icon)
            }
            
            // Quick Snooze Menu
            if motion.isSnoozed {
                Button(action: { motion.clearSnooze() }) {
                    Label("Resume Reminders (Clear Snooze)", systemImage: "play.circle")
                }
            } else {
                Menu {
                    Button("Snooze for 5 minutes") { motion.snooze(minutes: 5) }
                    Button("Snooze for 15 minutes") { motion.snooze(minutes: 15) }
                    Button("Snooze for 30 minutes") { motion.snooze(minutes: 30) }
                    Button("Snooze for 1 hour") { motion.snooze(minutes: 60) }
                } label: {
                    Label("Snooze Alerts...", systemImage: "moon.zzz")
                }
            }
            
            if breakTimer.isEnabled {
                HStack {
                    Label(
                        breakTimer.isBreakDue ? "20-20-20 Break Due!" : "Next Break: \(Int(ceil(breakTimer.secondsRemaining / 60)))m",
                        systemImage: "timer"
                    )
                    .font(.caption)
                    .foregroundColor(breakTimer.isBreakDue ? .orange : .secondary)
                    
                    Spacer()
                    
                    if breakTimer.isBreakDue {
                        Button("Rest Eyes") { breakTimer.startBreak() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                }
            }
            
            Divider()
            
            // Primary Quick Actions
            Button(action: { calibrator.triggerInstantDoubleNodCalibration() }) {
                Label("Set Neutral Upright", systemImage: "scope")
            }
            .disabled(!motion.isConnected)
            
            Button(action: {
                if motion.isTracking { motion.stopTracking() } else { motion.startTracking() }
            }) {
                Label(motion.isTracking ? "Pause Tracking" : "Resume Tracking", systemImage: motion.isTracking ? "pause.circle" : "play.circle")
            }
            
            Button(action: { SpatialPostureCueEngine.shared.playLiftCue(severity: 0.6) }) {
                Label("Test Spatial Lift Cue", systemImage: "headphones")
            }
            
            Button(action: { miniDesk.toggleCompanion() }) {
                Label(miniDesk.isCompanionVisible ? "Hide Posture Buddy" : "Show Posture Buddy", systemImage: "person.crop.circle")
            }
            
            Button(action: { motion.toggleSimulation() }) {
                Label(motion.isSimulated ? "Exit Demo Mode" : "Try Demo Mode", systemImage: "wand.and.stars")
            }
            
            Divider()
            
            Button(action: { openDashboard() }) {
                Label("Open Dashboard...", systemImage: "macwindow")
            }
            
            Button(action: { AppDelegate.shared?.closeAllWindowsAndHideToMenuBar() }) {
                Label("Hide to Menu Bar", systemImage: "menubar.arrow.up.rectangle")
            }
            
            Button(action: {
                openDashboard()
                AppUpdateManager.shared.checkForUpdates()
            }) {
                Label("Check for Updates...", systemImage: "arrow.triangle.2.circlepath")
            }
            
            Divider()
            
            Button(action: {
                AppDelegate.isExplicitQuitFromMenuBar = true
                NSApplication.shared.terminate(nil)
            }) {
                Label("Quit AirPods Posture", systemImage: "power")
            }
        }
        .padding(14)
        .frame(width: 285)
    }
    
    private var headerTitle: String {
        if !motion.isConnected { return "No AirPods Connected" }
        if LocomotionFilter.shared.state == .walkingOrMoving { return "Walking Detected" }
        return motion.postureState.rawValue
    }
    
    private var headerSubtitle: String {
        if motion.isSnoozed { return "Snoozed for \(Int(ceil(motion.snoozeTimeRemaining / 60)))m" }
        if motion.isConnected { return "Pitch \(Int(motion.deltaPitch))°, Roll \(Int(motion.deltaRoll))°" }
        return "Put on AirPods 3, 4, Pro, or Max"
    }
    
    private func contextPill(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundColor(color)
                .font(.caption)
            Text(text)
                .font(.caption.bold())
                .foregroundColor(color)
                .lineLimit(1)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12))
        .cornerRadius(6)
    }
}
