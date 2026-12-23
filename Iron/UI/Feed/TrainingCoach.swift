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

    init(sessions: [[WorkoutSet]]) {
        self.sessions = Array(sessions.map(Self.eligible).filter { !$0.isEmpty }.prefix(3))
    }

    private static func eligible(_ sets: [WorkoutSet]) -> [WorkoutSet] {
        sets.filter {
            $0.isCompleted && $0.repetitionsValue > 0 && $0.tagValue != .warmUp && $0.tagValue != .dropSet
        }
    }

    init(history: FetchedResults<WorkoutExercise>) {
        var seen = Set<NSManagedObjectID>()
        var recent = [[WorkoutSet]]()
        for entry in history {
            let sets = Self.eligible(entry.workoutSets?.array as? [WorkoutSet] ?? [])
            guard !sets.isEmpty, let id = entry.workout?.objectID, seen.insert(id).inserted else { continue }
            recent.append(sets)
            if recent.count == 3 { break }
        }
        sessions = recent
    }

    var lastFirstSet: WorkoutSet? { sessions.first?.first }

    var plateau: Bool {
        guard sessions.count == 3, let baseline = sessions.last,
              let strength = baseline.first?.estimatedOneRepMax(maxReps: 12), strength > 0
        else { return false }

        func volume(_ sets: [WorkoutSet]) -> Double {
            sets.reduce(0) { $0 + $1.weightValue * Double($1.repetitionsValue) }
        }
        let baselineVolume = volume(baseline)
        return sessions.prefix(2).allSatisfy { sets in
            guard sets.count == baseline.count,
                  let score = sets.first?.estimatedOneRepMax(maxReps: 12), score > 0 else { return false }
            return score <= strength && volume(sets) <= baselineVolume
        }
    }

    static func targetRange(for set: WorkoutSet) -> ClosedRange<Int> {
        let minimum = Int(set.minTargetRepetitionsValue ?? 0)
        let maximum = Int(set.maxTargetRepetitionsValue ?? 0)
        let lower = minimum > 0 ? minimum : (maximum > 0 ? min(6, maximum) : 6)
        let upper = maximum > 0 ? maximum : max(10, lower)
        guard lower <= upper, upper <= Int(WorkoutSet.MAX_REPETITIONS) else { return 6...10 }
        return lower...upper
    }

    // Reading the suggestion must never change the selected set or prescribe reps.
    func suggestedWeight(step: Double, range: ClosedRange<Int>) -> Double? {
        guard let last = lastFirstSet, last.weightValue > 0, step.isFinite, step > 0 else { return nil }
        let reps = Int(last.repetitionsValue)
        let adjustment = reps >= range.upperBound ? step : (reps < range.lowerBound ? -step : 0)
        let weight = last.weightValue + adjustment
        guard weight > 0, weight <= WorkoutSet.MAX_WEIGHT else { return nil }
        return weight
    }
}

@available(iOS 14, *)
private struct ProgressionPreferences: DynamicProperty {
    @AppStorage("automaticProgression") var enabled = true
    @AppStorage var increment: Double
    @AppStorage var custom: Bool
    @AppStorage var lower: Int
    @AppStorage var upper: Int

    init(id: UUID, unit: WeightUnit, fallback: Double) {
        let key = "progression." + id.uuidString
        _increment = AppStorage(wrappedValue: fallback, "step." + id.uuidString + unit.rawValue)
        _custom = AppStorage(wrappedValue: false, key + ".custom")
        _lower = AppStorage(wrappedValue: 6, key + ".min")
        _upper = AppStorage(wrappedValue: 10, key + ".max")
    }
}

@available(iOS 14, *)
struct ProgressionHint: View {
    @ObservedObject var set: WorkoutSet
    private var preferences: ProgressionPreferences
    let coach: TrainingCoach
    let unit: WeightUnit

    init(set: WorkoutSet, coach: TrainingCoach, id: UUID, unit: WeightUnit, fallback: Double) {
        self.set = set
        self.coach = coach
        self.unit = unit
        preferences = ProgressionPreferences(id: id, unit: unit, fallback: fallback)
    }

    private var range: ClosedRange<Int> {
        if preferences.custom {
            return preferences.lower...max(preferences.lower, preferences.upper)
        }
        return TrainingCoach.targetRange(for: set)
    }

    private var rangeLabel: String {
        range.lowerBound == range.upperBound ? String(range.lowerBound) : "\(range.lowerBound)–\(range.upperBound)"
    }

    private func weight(_ value: Double) -> String {
        WeightUnit.format(weight: value, from: .metric, to: unit)
    }

    var body: some View {
        let step = WeightUnit.convert(weight: preferences.increment, from: unit, to: .metric)
        if preferences.enabled, !set.isCompleted, set.tagValue != .warmUp, set.tagValue != .dropSet,
           let last = coach.lastFirstSet, let suggested = coach.suggestedWeight(step: step, range: range) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Last: \(weight(last.weightValue)) × \(last.repetitionsValue) · Target: \(rangeLabel)")
                        .font(.caption).foregroundColor(.secondary)
                    Label("Suggested: \(weight(suggested))", systemImage: suggested == last.weightValue ? "equal" : (suggested > last.weightValue ? "arrow.up.right" : "arrow.down.right"))
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                if abs(set.weightValue - suggested) > 0.00001 {
                    Button("Apply") {
                        set.weightValue = suggested
                        set.managedObjectContext?.saveOrCrash()
                    }
                    .frame(minHeight: 44)
                }
            }
            .padding(.horizontal).padding(.vertical, 5)
        }
    }
}

@available(iOS 14, *)
struct EquipmentSettings: View {
    private var preferences: ProgressionPreferences
    @AppStorage private var note: String
    let unit: WeightUnit

    init(id: UUID, unit: WeightUnit, fallback: Double) {
        self.unit = unit
        _note = AppStorage(wrappedValue: "", "setup." + id.uuidString)
        preferences = ProgressionPreferences(id: id, unit: unit, fallback: fallback)
    }

    var body: some View {
        Form {
            Section(header: Text("Equipment for this exercise")) {
                TextField("Machine, seat, pins or grip", text: $note)
                Stepper(value: preferences.$increment, in: 0.25...50, step: 0.25) {
                    Text("Increment: \(WeightUnit.format(weight: preferences.increment, from: unit, to: unit))")
                }
            }
            Section(footer: Text("Based on your first working set, including failure. Apply changes only the weight. Your previous reps stay in the editor.")) {
                Toggle("Weight suggestions · all exercises", isOn: preferences.$enabled)
            }
            if preferences.enabled {
                Section(header: Text("This exercise"), footer: Text("Use the routine target or 6–10 reps by default. A custom range overrides the routine. At the upper limit, try one increment more. Below the minimum, consider one less.")) {
                    Toggle("Custom rep range", isOn: preferences.$custom)
                    if preferences.custom {
                        Stepper("Minimum: \(preferences.lower)", value: preferences.$lower, in: 1...preferences.upper)
                        Stepper("Maximum: \(preferences.upper)", value: preferences.$upper, in: preferences.lower...Int(WorkoutSet.MAX_REPETITIONS))
                    }
                }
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
