import SwiftUI
import AppKit
import AirPodsCore

public struct SettingsView: View {
    @ObservedObject var motion: MotionManager
    @ObservedObject var haptics = SyntheticEarHapticEngine.shared
    @ObservedObject var breakTimer = ErgonomicBreakTimer.shared
    @ObservedObject var glance = GlanceAndLockAutoCalibrator.shared
    private var dailyStore = PostureDailyStore.shared
    private var physicsTrainer = DualSensorPhysicsTrainer.shared
    
    @AppStorage("appPresentationMode") private var appPresentationMode: String = "hideWhenClosed"
    
    public init(motion: MotionManager) {
        self.motion = motion
    }
    
    public var body: some View {
        Form {
            // 1. Coaching & Sensitivity
            Section(header: Text("Coaching & Sensitivity").font(.headline)) {
                Picker("Active Profile", selection: $motion.activeProfile) {
                    ForEach(PostureProfile.allCases) { profile in
                        Text(profile.rawValue).tag(profile)
                    }
                }
                .pickerStyle(.segmented)
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Forward Tilt Threshold")
                        Spacer()
                        Text("\(Int(motion.pitchThreshold))°")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $motion.pitchThreshold, in: 8...35, step: 1) { _ in
                        motion.savePreferences()
                    }
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Dwell Time Before Cue")
                        Spacer()
                        Text("\(Int(motion.gracePeriodSeconds))s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $motion.gracePeriodSeconds, in: 5...45, step: 1) { _ in
                        motion.savePreferences()
                    }
                }
                
                Toggle("Glance & Lock Auto-Calibration", isOn: $glance.isGlanceLockEnabled)
                
                HStack {
                    Button("Set Neutral Upright") {
                        _ = motion.calibrateCurrentPosture(force: true)
                    }
                    .disabled(!motion.isConnected)
                    
                    Spacer()
                    
                    Button(physicsTrainer.isTrainingActive ? "Stop Camera Training" : "Train Physics (Camera + AirPods)") {
                        if physicsTrainer.isTrainingActive {
                            physicsTrainer.stopPhysicsTrainingSession()
                        } else {
                            physicsTrainer.startPhysicsTrainingSession()
                        }
                    }
                    .buttonStyle(.bordered)
                }
                
                if physicsTrainer.hasCompletedPhysicsTraining {
                    Text(String(format: "Learned ear-fit pitch offset: %+.1f° • Crane ratio: %.2f cm/°", physicsTrainer.learnedEarFitPitchOffsetDeg, physicsTrainer.pitchToCraneSlopeCmPerDeg))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            // 2. Audio & Haptics
            Section(header: Text("Audio & Haptics").font(.headline)) {
                Toggle("Overhead Spatial Lift Chime", isOn: $motion.soundAlertsEnabled)
                    .onChange(of: motion.soundAlertsEnabled) { _, _ in
                        motion.savePreferences()
                    }
                
                HStack {
                    Text("Preview Spatial Lift Cue")
                    Spacer()
                    Button("Test Cue") {
                        haptics.performTrackpadHaptic(pattern: .alignment)
                        SpatialPostureCueEngine.shared.playLiftCue(severity: 0.6)
                    }
                    .buttonStyle(.bordered)
                }
                
                Toggle("MacBook Trackpad Haptics", isOn: $haptics.isTrackpadHapticEnabled)
                
                Toggle("Mute Cues During Calls & Meetings", isOn: $motion.muteInMeetings)
                    .onChange(of: motion.muteInMeetings) { _, _ in
                        motion.savePreferences()
                    }
            }
            
            // 3. Daily Goal & Breaks
            Section(header: Text("Daily Goal & Breaks").font(.headline)) {
                Stepper(
                    "Daily Upright Goal: \(dailyStore.dailyGoalMinutes) minutes",
                    value: Binding(
                        get: { dailyStore.dailyGoalMinutes },
                        set: { dailyStore.dailyGoalMinutes = $0 }
                    ),
                    in: 15...480,
                    step: 15
                )
                
                Toggle("20-20-20 Eye & Posture Break Reminder", isOn: $breakTimer.isEnabled)
            }
            
            // 4. App, Demo & Updates
            Section(header: Text("App & Updates").font(.headline)) {
                Picker("Dock & Menu Bar Mode", selection: $appPresentationMode) {
                    Text("Menu Bar + Dock When Open").tag("hideWhenClosed")
                    Text("Menu Bar Only").tag("menuBarOnly")
                    Text("Always Show in Dock").tag("alwaysShowDock")
                }
                .onChange(of: appPresentationMode) { _, _ in
                    AppDelegate.shared?.applyPresentationMode()
                }
                
                Toggle("Launch at Login", isOn: $motion.launchAtLogin)
                
                Button("Replay 3-Screen Onboarding Tour") {
                    UserDefaults.standard.set(false, forKey: "hasCompletedADAOnboarding")
                }
                
                Toggle("Demo Simulation Mode", isOn: Binding(
                    get: { motion.isSimulated },
                    set: { _ in motion.toggleSimulation() }
                ))
                
                if motion.isSimulated {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Simulated Pitch")
                            Spacer()
                            Text("\(Int(motion.simulatedPitch))°").monospacedDigit()
                        }
                        Slider(value: $motion.simulatedPitch, in: -35...25, step: 1)
                        
                        HStack {
                            Text("Simulated Roll")
                            Spacer()
                            Text("\(Int(motion.simulatedRoll))°").monospacedDigit()
                        }
                        Slider(value: $motion.simulatedRoll, in: -25...25, step: 1)
                    }
                }
                
                SoftwareUpdateCardView()
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 8)
    }
}
