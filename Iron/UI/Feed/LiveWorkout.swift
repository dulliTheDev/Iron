import ActivityKit
import CoreData
import WorkoutDataKit
import UIKit

@available(iOS 16.2, *)
@MainActor
enum LiveWorkout {
    static func refresh() {
        let context = WorkoutDataStorage.shared.persistentContainer.viewContext
        guard let workouts = try? context.fetch(Workout.currentWorkoutFetchRequest) else { return }
        let current = workouts.first
        for activity in Activity<IronActivity>.activities where activity.attributes.workoutID != current?.uuid {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        guard let workout = current, let id = workout.uuid, let start = workout.start,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let exercises = workout.workoutExercises?.array as? [WorkoutExercise] ?? []
        let total = exercises.reduce(0) { $0 + ($1.workoutSets?.count ?? 0) }
        let state = IronActivity.ContentState(start: start, completed: workout.numberOfCompletedSets ?? 0, total: total)
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = Activity<IronActivity>.activities.first(where: { $0.attributes.workoutID == id }) {
            if activity.content.state != state {
                Task { await activity.update(content) }
            }
        } else if UIApplication.shared.applicationState == .active {
            do {
                _ = try Activity.request(attributes: IronActivity(workoutID: id), content: content, pushType: nil)
            } catch {
                NSLog("Iron Live Activity: %@", error.localizedDescription)
            }
        }
    }
}
