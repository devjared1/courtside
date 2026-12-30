import SwiftUI

@main
struct CourtsideApp: App {
    @State private var model = AppModel.launch()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onChange(of: scenePhase) { _, phase in
                    // iOS drops the connection in the background, so close it cleanly and reopen it.
                    switch phase {
                    case .active: model.sync.wake()
                    case .background: model.sync.sleep()
                    default: break
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView {
            GamesScreen()
                .tabItem { Label("Games", systemImage: "basketball.fill") }
            SeasonScreen()
                .tabItem { Label("Season", systemImage: "chart.bar.fill") }
            TeamsScreen()
                .tabItem { Label("Teams", systemImage: "person.3.fill") }
        }
        .alert("Something went wrong", isPresented: $model.hasProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.problem ?? "")
        }
    }
}
