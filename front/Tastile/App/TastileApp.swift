import SwiftUI

@main
struct TastileApp: App {
    @State private var env = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootTabView(env: env)
        }
    }
}
