import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .launching:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
        case .signedOut:
            if model.hasCompletedOnboarding {
                LoginView()
                    .transition(.opacity)
            } else {
                OnboardingView { preferences in
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) {
                        model.completeOnboarding(preferences)
                    }
                }
                .transition(.opacity)
            }
        case .signedIn(let session):
            MainTabView()
                .environment(session)
                .environment(session.workout)
                .id(session.user.id)
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            HomeView()
                .tabItem { Label("Today", systemImage: "house") }
                .tag(AppTab.home)
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(AppTab.history)
            ProgressDashboardView()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.progress)
            NutritionView()
                .tabItem { Label("Nutrition", systemImage: "fork.knife") }
                .tag(AppTab.nutrition)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .sheet(isPresented: $model.isStartWorkoutPresented) {
            StartWorkoutView { focus in
                workout.startWorkout(focus: focus)
                model.isStartWorkoutPresented = false
                model.isWorkoutPresented = true
            }
        }
        .fullScreenCover(isPresented: $model.isWorkoutPresented) {
            ActiveWorkoutView()
                .environment(session)
                .environment(workout)
        }
    }
}
