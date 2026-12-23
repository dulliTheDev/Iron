import ActivityKit
import CoreData
import WorkoutDataKit
import UIKit
import SwiftUI

@available(iOS 16.2, *)
@MainActor
final class LiveWorkout: ObservableObject {
    static let shared = LiveWorkout()
    @Published private(set) var issue: String?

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

    private static func upcoming(_ exercises: [WorkoutExercise], catalog: [Exercise]) -> (String, String)? {
        for entry in exercises {
            let sets = entry.workoutSets?.array as? [WorkoutSet] ?? []
            guard let index = sets.firstIndex(where: { !$0.isCompleted }) else { continue }
            let set = sets[index]
            let name = entry.exercise(in: catalog)?.title ?? "Exercise"
            let kind = set.tagValue?.title.capitalized ?? "Set"
            var detail = "\(kind) \(index + 1)/\(sets.count)"
            if let reps = WorkoutRoutineSetCell.repetitionIntervalString(
                minRepetitions: set.minTargetRepetitions?.intValue,
                maxRepetitions: set.maxTargetRepetitions?.intValue
            ) {
                detail += " · \(reps) reps"
            }
            return (String(name.unicodeScalars.prefix(80)), detail)
        }
        return nil
    }

    static func refresh() {
        let context = WorkoutDataStorage.shared.persistentContainer.viewContext
        guard let workouts = try? context.fetch(Workout.currentWorkoutFetchRequest) else { return }
        let current = workouts.first
        for activity in Activity<IronActivity>.activities where activity.attributes.workoutID != current?.uuid {
            publish { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        guard let workout = current, let id = workout.uuid, let start = workout.start else {
            if shared.issue != nil { shared.issue = nil }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            shared.issue = "Check Live Activities in iOS Settings and keep the Steel widget when signing."
            return
        }
        let exercises = workout.workoutExercises?.array as? [WorkoutExercise] ?? []
        let total = exercises.reduce(0) { $0 + ($1.workoutSets?.count ?? 0) }
        let catalog = ExerciseStore.shared.exercises
        let next = upcoming(exercises, catalog: catalog)
        let timer = RestTimerStore.shared
        let state = IronActivity.ContentState(
            start: start, completed: workout.numberOfCompletedSets ?? 0, total: total,
            restEnd: timer.restTimerEnd, stopwatchStart: timer.stopwatchStart,
            workoutTitle: String(workout.displayTitle(in: catalog).unicodeScalars.prefix(80)),
            nextExercise: next?.0, nextSet: next?.1
        )
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = Activity<IronActivity>.activities.first(where: { $0.attributes.workoutID == id }) {
            if shared.issue != nil { shared.issue = nil }
            if activity.content.state != state {
                publish { await activity.update(content) }
            }
        } else if UIApplication.shared.applicationState == .active ||
                    UIApplication.shared.connectedScenes.contains(where: { $0.activationState == .foregroundActive }) {
            do {
                _ = try Activity.request(attributes: IronActivity(workoutID: id), content: content, pushType: nil)
                shared.issue = nil
            } catch {
                shared.issue = error.localizedDescription
                NSLog("Iron Live Activity: %@", error.localizedDescription)
            }
        }
    }
}

@available(iOS 16.2, *)
struct LiveWorkoutNotice: View {
    @ObservedObject private var status = LiveWorkout.shared

    var body: some View {
        if let message = status.issue {
            VStack(alignment: .leading, spacing: 6) {
                Label("Live Activity unavailable", systemImage: "exclamationmark.circle")
                Text(message).font(.footnote).foregroundColor(.secondary)
                Button("Retry") { LiveWorkout.refresh() }.buttonStyle(.borderless)
            }
        }
    }
}
