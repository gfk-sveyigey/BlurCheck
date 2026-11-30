import SwiftUI

@main
struct BlurCheckApp: App {
    @StateObject private var comparisonPreferences = ComparisonPreferences()
    @StateObject private var analysisPreferences = AnalysisPreferences()
    var body: some Scene {
        WindowGroup { HomeView().environmentObject(comparisonPreferences).environmentObject(analysisPreferences) }
    }
}
