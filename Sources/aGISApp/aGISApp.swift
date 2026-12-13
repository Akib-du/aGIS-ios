import SwiftUI
import GDALKit

@main
struct AGISApp: App {
    init() {
        GDALEnvironment.bootstrap()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
