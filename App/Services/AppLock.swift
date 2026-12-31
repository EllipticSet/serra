import LocalAuthentication
import SwiftUI

/// Keeps the app shut until Face ID, Touch ID or the passcode opens it. The
/// widget works regardless: iOS already stops it while the iPhone is locked.
@MainActor @Observable
final class AppLock {
  /// How long the app may be away before it asks again: long enough to answer
  /// a message without unlocking the remote once more.
  private static let grace: TimeInterval = 60

  private(set) var isOn: Bool
  private(set) var isLocked: Bool
  private(set) var problem: String?
  private var isAsking = false
  /// The system's own prompt makes the app inactive for a moment, so without
  /// this, cancelling it would bring it straight back.
  private var hasAsked = false
  private var leftAt: Date?

  init() {
    let on = UserDefaults.standard.bool(forKey: "appLock")
    isOn = on
    isLocked = on
  }

  /// What this iPhone unlocks with.
  let method: (name: String, symbol: String) = {
    let context = LAContext()
    _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    switch context.biometryType {
    case .faceID: return ("Face ID", "faceid")
    case .touchID: return ("Touch ID", "touchid")
    default: return (String(localized: "Passcode"), "lock.fill")
    }
  }()

  /// Either way asks first, so nobody else can switch it.
  func set(_ on: Bool) async {
    guard on != isOn, await authenticate() else { return }
    isOn = on
    UserDefaults.standard.set(on, forKey: "appLock")
  }

  func unlock() async {
    guard isLocked, await authenticate() else { return }
    isLocked = false
  }

  /// Asks without being told to, once per visit to the app.
  func unlockOnArrival() async {
    guard isLocked, !hasAsked else { return }
    hasAsked = true
    await unlock()
  }

  func phaseChanged(to phase: ScenePhase) {
    switch phase {
    case .background:
      leftAt = .now
      if !isAsking { hasAsked = false }
    case .active:
      if isOn, let leftAt, Date.now.timeIntervalSince(leftAt) > Self.grace {
        isLocked = true
        hasAsked = false
      }
      leftAt = nil
    default:
      break
    }
  }

  private func authenticate() async -> Bool {
    guard !isAsking else { return false }
    isAsking = true
    defer { isAsking = false }
    problem = nil
    do {
      return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Unlock Serra to control your TV."))
    } catch {
      switch (error as? LAError)?.code {
      case .userCancel, .appCancel, .systemCancel:
        break
      case .passcodeNotSet:
        problem = String(localized: "Set a passcode on this iPhone first, in Settings.")
      default:
        problem = error.localizedDescription
      }
      return false
    }
  }
}
