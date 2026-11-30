import SwiftUI

@main
struct FormCoachApp: App {
    private let dependencies = AppDependencies.resolve()

    var body: some Scene {
        WindowGroup {
            RootView(dependencies: dependencies)
        }
    }
}
