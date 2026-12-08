import AppIntents
import SwiftUI
import LockCore
import WidgetKit

/// Control Center button (and Lock Screen / Action Button control) that opens ProveLock
/// and immediately triggers a 30-minute quick focus lock.
struct StartQuickFocusControlIntent: AppIntent {
    static var title: LocalizedStringResource = "30分ロックを開始"
    static var description = IntentDescription("ProveLock を開いて30分間ロックします。")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        if let defaults = UserDefaults(suiteName: AppGroupConfig.identifier) {
            defaults.set(30, forKey: "provelock.pendingQuickLockMinutes")
            defaults.set(Date().timeIntervalSince1970, forKey: "provelock.pendingQuickLockTimestamp")
            defaults.synchronize()
        }
        return .result()
    }
}

struct ProveLockQuickFocusControl: ControlWidget {
    static let kind = "com.pork.lockapp.control.quickfocus"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: StartQuickFocusControlIntent()) {
                Label("30分ロック", systemImage: "lock.fill")
            }
        }
        .displayName("30分ロック")
        .description("1タップで30分間ロックを開始します。")
    }
}
