import SwiftUI
import WidgetKit

@main
struct LockWidgetBundle: WidgetBundle {
    var body: some Widget {
        ProveLockStatusWidget()
        ProveLockLiveActivity()
        ProveLockQuickFocusControl()
    }
}
