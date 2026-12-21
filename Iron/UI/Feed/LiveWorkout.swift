import ActivityKit
import CoreData
import WorkoutDataKit
import UIKit

@available(iOS 16.2, *)
@MainActor
enum LiveWorkout {
    // Give ActivityKit time to publish the final update when the user locks the phone.
    private static func publish(_ operation: @escaping () async -> Void) {
        var task = UIBackgroundTaskIdentifier.invalid
        func finish() {
            if task != .invalid {
                UIApplication.shared.endBackgroundTask(task)
                task = .invalid
            }
        }
        task = UIApplication.shared.beginBackgroundTask(withName: "Iron workout update") { finish() }
        Task { await operation(); finish() }
    }

    static func refresh() {
        let context = WorkoutDataStorage.shared.persistentContainer.viewContext
        guard let workouts = try? context.fetch(Workout.currentWorkoutFetchRequest) else { return }
        let current = workouts.first
        for activity in Activity<IronActivity>.activities where activity.attributes.workoutID != current?.uuid {
            publish { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        guard let workout = current, let id = workout.uuid, let start = workout.start,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let exercises = workout.workoutExercises?.array as? [WorkoutExercise] ?? []
        let total = exercises.reduce(0) { $0 + ($1.workoutSets?.count ?? 0) }
        let state = IronActivity.ContentState(start: start, completed: workout.numberOfCompletedSets ?? 0, total: total, restEnd: RestTimerStore.shared.restTimerEnd)
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = Activity<IronActivity>.activities.first(where: { $0.attributes.workoutID == id }) {
            if activity.content.state != state {
                publish { await activity.update(content) }
            }
        } else if UIApplication.shared.applicationState == .active ||
                    UIApplication.shared.connectedScenes.contains(where: { $0.activationState == .foregroundActive }) {
            do {
                _ = try Activity.request(attributes: IronActivity(workoutID: id), content: content, pushType: nil)
            } catch {
                NSLog("Iron Live Activity: %@", error.localizedDescription)
            }
        }
    }
}
