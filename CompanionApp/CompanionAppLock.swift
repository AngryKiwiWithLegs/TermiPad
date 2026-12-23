// M2b defense line 1 (design §4): Face ID / device passcode at launch and after more than 30 seconds away.
import LocalAuthentication
import SwiftUI
import UIKit

@MainActor
final class CompanionAppLock: ObservableObject {
    static let shared = CompanionAppLock()

    @Published private var policy = CompanionLockPolicy()
    /// Authentication failure notice (shown on the lock screen; nil means no notice).
    @Published private(set) var authNotice: String?
    private var isActive = true
    /// A window of its own: a cover presented by the root view cannot appear above a terminal that is already
    /// presented full screen.
    private var cover: UIWindow?
    private weak var coveredWindow: UIWindow?

    var isLocked: Bool { policy.isLocked }

    private init() {
        // willEnterForeground arrives before any view learns that the app is active again, so a terminal cannot
        // reconnect before the lock has been decided.
        observe(UIApplication.didEnterBackgroundNotification) { $0.policy.didEnterBackground() }
        observe(UIApplication.willEnterForegroundNotification) { $0.policy.willEnterForeground() }
        observe(UIApplication.willResignActiveNotification) { $0.isActive = false }
        observe(UIApplication.didBecomeActiveNotification) { $0.isActive = true }
    }

    private func observe(_ name: Notification.Name, _ change: @escaping @MainActor (CompanionAppLock) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                self.updateCover()
            }
        }
    }

    /// Covered while locked, and while inactive so the app switcher does not show terminal content.
    func updateCover() {
        guard isLocked || !isActive else {
            guard let cover, !cover.isHidden else { return }
            cover.isHidden = true
            coveredWindow?.makeKey()
            return
        }
        if cover == nil,
           let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = UIHostingController(rootView: CompanionLockView(appLock: self))
            window.rootViewController?.view.backgroundColor = .clear
            cover = window
        }
        guard let cover else { return }
        cover.isHidden = false
        if isLocked, !cover.isKeyWindow {
            // The keyboard belongs to the covered window and would otherwise stay usable.
            coveredWindow = cover.windowScene?.windows.first { $0 !== cover && $0.isKeyWindow } ?? coveredWindow
            cover.windowScene?.windows.filter { $0 !== cover }.forEach { $0.endEditing(true) }
            cover.makeKey()
        }
    }

    func requestUnlock() {
        let context = LAContext()
        var error: NSError?
        // Device passcode fallback: devices without Face ID / Touch ID fall back to the passcode.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Devices with no biometric or passcode protection at all (rare in theory) — do not lock the user out.
            unlock()
            return
        }
        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: localized("Once verified, you can view Mac task status and send actions")
        ) { [weak self] success, authError in
            Task { @MainActor in
                if success {
                    self?.unlock()
                } else if (authError as? LAError)?.code == .biometryLockout {
                    // Face ID was locked by the system after repeated failures — only the passcode can unlock it (enforced by the system).
                    self?.authNotice = localized("Face ID is locked. Enter your device passcode to unlock.")
                }
            }
        }
    }

    private func unlock() {
        authNotice = nil
        policy.unlock()
        updateCover()
    }
}

/// Lock screen overlay: full-screen cover + unlock button (tapping triggers Face ID).
struct CompanionLockView: View {
    @ObservedObject var appLock: CompanionAppLock

    var body: some View {
        ZStack {
            // Opaque: terminal text must not shine through.
            Color(.systemBackground).ignoresSafeArea()
            if appLock.isLocked { VStack(spacing: 16) {
                Image(systemName: "lock.shield")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("TermiPad Companion is locked")
                    .font(.headline)
                Button("Unlock") {
                    appLock.requestUnlock()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("companion-applock-unlock")
                if let notice = appLock.authNotice {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
                }
            } }
        }
        // Do not trigger Face ID automatically in onAppear — the system auth prompt races the overlay in the same frame
        // and gets hidden behind it (observed by the user on 2026-09-24). The user taps "Unlock" to bring it up.
    }
}
