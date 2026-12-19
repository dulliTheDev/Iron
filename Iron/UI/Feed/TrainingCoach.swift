import CoreData
import SwiftUI
import WorkoutDataKit

extension WorkoutExercise {
    var workingSets: [WorkoutSet] {
        (workoutSets?.array as? [WorkoutSet] ?? []).filter { $0.tagValue != .warmUp }
    }
}

struct TrainingCoach {
    let sessions: [[WorkoutSet]]

    init(sessions: [[WorkoutSet]]) { self.sessions = sessions }

    init(history: FetchedResults<WorkoutExercise>) {
        var seen = Set<NSManagedObjectID>()
        var recent = [[WorkoutSet]]()
        for entry in history {
            let sets = entry.workingSets.filter { $0.isCompleted && $0.repetitionsValue > 0 }
            guard !sets.isEmpty, let id = entry.workout?.objectID, seen.insert(id).inserted else { continue }
            recent.append(sets)
            if recent.count == 3 { break }
        }
        sessions = recent
    }

    var plateau: Bool {
        let scores = sessions.compactMap { sets in
            sets.compactMap { $0.estimatedOneRepMax(maxReps: 12) }.max()
        }
        return scores.count == 3 && scores[2] > 0 && max(scores[0], scores[1]) <= scores[2]
    }

    func next(for set: WorkoutSet, step: Double) -> (Double, Int16)? {
        guard let last = sessions.first, let first = last.first, first.weightValue > 0,
              set.tagValue == nil, set.weight == nil, set.repetitions == nil,
              last.allSatisfy({ $0.weightValue == first.weightValue && $0.tagValue == nil && ($0.rpeValue ?? 0) < 10 })
        else { return nil }

        let upper = set.maxTargetRepetitionsValue ?? set.minTargetRepetitionsValue ?? 10
        let lower = set.minTargetRepetitionsValue ?? min(8, upper)
        guard lower > 0, upper >= lower, upper <= WorkoutSet.MAX_REPETITIONS,
              let reps = last.map({ $0.repetitionsValue }).min() else { return nil }
        if reps >= upper {
            guard first.weightValue + step <= WorkoutSet.MAX_WEIGHT else { return nil }
            return (first.weightValue + step, lower)
        }
        return (first.weightValue, reps + 1)
    }
}

@available(iOS 14, *)
struct EquipmentSettings: View {
    @AppStorage("automaticProgression") var automatic = true
    @AppStorage private var note: String
    @AppStorage private var increment: Double
    let unit: WeightUnit

    init(id: UUID, unit: WeightUnit, fallback: Double) {
        self.unit = unit
        _note = AppStorage(wrappedValue: "", "setup." + id.uuidString)
        _increment = AppStorage(wrappedValue: fallback, "step." + id.uuidString + unit.rawValue)
    }

    var body: some View {
        Form {
            Section(header: Text("Equipment for this exercise")) {
                TextField("Machine, seat, pins or grip", text: $note)
                Stepper(value: $increment, in: 0.25...50, step: 0.25) {
                    Text("Increment: \(WeightUnit.format(weight: increment, from: unit, to: unit))")
                }
            }
            Section(footer: Text("For straight sets, add one rep to the lowest count. Once all sets reach 10 reps or the plan target, increase the load and restart at 8 or the plan minimum. Review before lifting.")) {
                Toggle("Auto progression · all exercises", isOn: $automatic)
            }
        }
        .navigationTitle("Equipment")
    }
}

@available(iOS 14, *)
struct EquipmentLabel: View {
    @AppStorage private var note: String
    init(id: UUID) {
        _note = AppStorage(wrappedValue: "", "setup." + id.uuidString)
    }
    var body: some View {
        Label(note.isEmpty ? "Equipment & progression" : note, systemImage: "slider.horizontal.3")
    }
}
