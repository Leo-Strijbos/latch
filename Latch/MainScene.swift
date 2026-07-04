import SwiftUI

struct MainScene: Scene {

    var body: some Scene {
        WindowGroup {
            MainView()
                .frame(minWidth: 760, minHeight: 520)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .appSettings) { }
            CommandGroup(replacing: .help) { }
        }
    }
}
