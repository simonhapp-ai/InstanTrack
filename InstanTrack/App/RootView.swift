import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
            case .signedOut:
                if model.hasCompletedOnboarding || model.wantsSignIn {
                    LoginView()
                } else {
                    QuickOnboardingFlow()
                }
            case .signedIn(let session):
                MainTabView()
                    .environment(session)
                    .environment(session.workout)
                    .id(session.user.id)
            }
        }
        .fontDesign(.rounded)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: model.hasCompletedOnboarding)
    }
}

/// Home · Plan · Verstehen · Fortschritt – as in the UI sketch.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
                .tag(AppTab.home)
            PlanView()
                .tabItem { Label("Plan", systemImage: "calendar") }
                .tag(AppTab.plan)
            UnderstandView()
                .tabItem { Label("Verstehen", systemImage: "figure.arms.open") }
                .tag(AppTab.understand)
            ProgressTabView()
                .tabItem { Label("Fortschritt", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.progress)
        }
        .sheet(isPresented: $model.isStartWorkoutPresented) {
            StartWorkoutView { focus in
                workout.startWorkout(focus: focus)
                model.isStartWorkoutPresented = false
                model.isWorkoutPresented = true
            }
        }
        .sheet(isPresented: $model.isProfilePresented) {
            ProfileView().environment(session).environment(workout)
        }
        .sheet(isPresented: $model.isNutritionPresented) {
            NavigationStack { NutritionView(opensHistory: model.opensFoodHistory) }.environment(session)
        }
        .sheet(isPresented: $model.isActivityCalendarPresented) {
            ActivityCalendarView().environment(session)
        }
        .sheet(isPresented: $model.isWeekProgressPresented) {
            WeekProgressView().environment(session).environment(workout)
        }
        .fullScreenCover(isPresented: $model.isWorkoutPresented) {
            ActiveWorkoutView().environment(session).environment(workout)
        }
        .fullScreenCover(isPresented: $model.isOnboardingReplayPresented) {
            OnboardingFlow(mode: .update(session.profile, session.plans.currentPlan()))
                .environment(session)
        }
    }
}
