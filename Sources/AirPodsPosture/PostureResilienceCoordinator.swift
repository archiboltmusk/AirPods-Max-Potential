import AVFoundation
import CoreMotion
import Foundation
import Observation

/// Hardware & Route Resilience Monitor combining CMHeadphoneMotionManagerDelegate
/// and AVAudioSession route/interruption notifications with a 1.2s insertion buffer.
@Observable
@MainActor
public final class PostureResilienceCoordinator: NSObject {
    public private(set) var state: PostureLifecycleState = .idle
    public private(set) var connectedDeviceName: String?
    
    private let motionManager = CMHeadphoneMotionManager()
    private var notificationTokens: [NSObjectProtocol] = []
    
    // Callbacks into tracking & audio engines
    public var onShouldResumeTracking: (() -> Void)?
    public var onShouldSuspendTracking: ((_ reason: PostureInterruptionReason) -> Void)?
    
    public override init() {
        super.init()
        motionManager.delegate = self
        registerSystemObservers()
        evaluateCurrentHardwareRoute()
    }
    
    deinit {
        // NotificationCenter tokens are only registered on iOS; clean up safely
    }
    
    // MARK: - User Intent Controls
    
    /// Called when the user explicitly starts a coaching session
    public func userStartedSession() {
        if let interruption = detectCurrentHardwareBlocker() {
            state = .autoPaused(interruption)
            onShouldSuspendTracking?(interruption)
        } else {
            state = .active
            onShouldResumeTracking?()
        }
    }
    
    /// Called when the user explicitly pauses or ends a session
    public func userStoppedSession() {
        state = .idle
    }
    
    // MARK: - Hardware & Route Inspection
    
    private func detectCurrentHardwareBlocker() -> PostureInterruptionReason? {
        guard motionManager.isDeviceMotionAvailable else {
            return .airPodsRemovedOrDisconnected
        }
        
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        
        if session.secondaryAudioShouldBeSilencedHint {
            return .phoneCallOrAudioInterruption
        }
        
        let outputs = session.currentRoute.outputs
        guard let primaryOutput = outputs.first else {
            return .airPodsRemovedOrDisconnected
        }
        
        let validBluetoothTypes: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        if validBluetoothTypes.contains(primaryOutput.portType) {
            connectedDeviceName = primaryOutput.portName
            return nil
        } else {
            return .unsupportedAudioRoute(deviceName: primaryOutput.portName)
        }
        #else
        return nil
        #endif
    }
    
    private func evaluateCurrentHardwareRoute() {
        let blocker = detectCurrentHardwareBlocker()
        
        switch state {
        case .idle:
            break
            
        case .active:
            if let blocker {
                transitionToAutoPaused(reason: blocker)
            }
            
        case .autoPaused(let existingReason):
            if let newBlocker = blocker {
                if newBlocker != existingReason {
                    state = .autoPaused(newBlocker)
                }
            } else {
                transitionToActiveFromAutoPause()
            }
        }
    }
    
    private func transitionToAutoPaused(reason: PostureInterruptionReason) {
        state = .autoPaused(reason)
        onShouldSuspendTracking?(reason)
    }
    
    private func transitionToActiveFromAutoPause() {
        // Brief 1.2s stabilization delay when putting AirPods back in ears
        // so the motion of inserting the earbuds doesn't register as a slouch
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard case .autoPaused = self.state,
                  self.detectCurrentHardwareBlocker() == nil else { return }
            
            self.state = .active
            self.onShouldResumeTracking?()
        }
    }
    
    // MARK: - AVAudioSession Notifications
    
    private func registerSystemObservers() {
        #if os(iOS)
        let center = NotificationCenter.default
        
        let interruptionToken = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            
            Task { @MainActor in
                switch type {
                case .began:
                    if self.state == .active {
                        self.transitionToAutoPaused(reason: .phoneCallOrAudioInterruption)
                    }
                case .ended:
                    self.evaluateCurrentHardwareRoute()
                @unknown default:
                    break
                }
            }
        }
        
        let routeToken = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let reasonVal = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal) else { return }
            
            Task { @MainActor in
                switch reason {
                case .oldDeviceUnavailable, .newDeviceAvailable, .override, .categoryChange:
                    self.evaluateCurrentHardwareRoute()
                default:
                    break
                }
            }
        }
        
        let silenceToken = center.addObserver(
            forName: AVAudioSession.silenceSecondaryAudioHintNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let typeVal = info[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt,
                  let hintType = AVAudioSession.SilenceSecondaryAudioHintType(rawValue: typeVal) else { return }
            
            Task { @MainActor in
                if hintType == .begin, self.state == .active {
                    self.transitionToAutoPaused(reason: .phoneCallOrAudioInterruption)
                } else if hintType == .end {
                    self.evaluateCurrentHardwareRoute()
                }
            }
        }
        
        notificationTokens = [interruptionToken, routeToken, silenceToken]
        #endif
    }
}

// MARK: - CMHeadphoneMotionManagerDelegate

extension PostureResilienceCoordinator: CMHeadphoneMotionManagerDelegate {
    nonisolated public func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        Task { @MainActor in
            self.evaluateCurrentHardwareRoute()
        }
    }
    
    nonisolated public func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        Task { @MainActor in
            if self.state == .active {
                self.transitionToAutoPaused(reason: .airPodsRemovedOrDisconnected)
            }
        }
    }
}
