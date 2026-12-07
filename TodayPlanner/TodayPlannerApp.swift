import SwiftUI

@main
struct TodayPlannerApp: App {
    var body: some Scene {
        WindowGroup {
            TodayView()
                .tint(Color(uiColor: UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? UIColor(red: 0.40, green: 0.78, blue: 0.72, alpha: 1)
                        : UIColor(red: 0.08, green: 0.43, blue: 0.38, alpha: 1)
                }))
                .environment(\.locale, Locale(identifier: "ko_KR"))
        }
    }
}
