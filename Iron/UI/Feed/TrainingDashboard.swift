import SwiftUI
import CoreData
import WorkoutDataKit

@available(iOS 15, *)
struct TrainingDashboard: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var store: ExerciseStore
    @State private var count = 4
    @FetchRequest private var workouts: FetchedResults<Workout>
    private let weeks: [Date]

    init() {
        let calendar = Calendar.current
        let now = Date()
        let current = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let dates = (-7...0).compactMap { calendar.date(byAdding: .weekOfYear, value: $0, to: current) }
        weeks = dates
        let request: NSFetchRequest<Workout> = Workout.fetchRequest()
        request.predicate = NSPredicate(format: "isCurrentWorkout == NO AND start >= %@ AND start <= %@", (dates.first ?? current) as NSDate, now as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "start", ascending: true)]
        _workouts = FetchRequest(fetchRequest: request)
    }

    private struct Week: Identifiable {
        let id: Date
        var volume = 0.0
        var sets = 0
        var reps = 0
        var muscles = [String: Int]()
        var working: [WorkoutSet] = []
    }

    private var summary: [Week] {
        var result = weeks.suffix(count).map { Week(id: $0) }
        for workout in workouts {
            guard let start = workout.start, let i = result.lastIndex(where: { $0.id <= start }) else { continue }
            for entry in workout.workoutExercises?.array as? [WorkoutExercise] ?? [] {
                let name = entry.exercise(in: store.exercises)?.muscleGroup ?? "other"
                for set in entry.workingSets where set.isCompleted && set.repetitionsValue > 0 {
                    result[i].working.append(set)
                    result[i].sets += 1
                    result[i].reps += Int(set.repetitionsValue)
                    result[i].volume += set.weightValue * Double(set.repetitionsValue)
                    result[i].muscles[name, default: 0] += 1
                }
            }
        }
        return result
    }

    private func mass(_ value: Double) -> String {
        WeightUnit.format(weight: value, from: .metric, to: settings.weightUnit)
    }

    var body: some View {
        let data = summary
        let peak = data.map { $0.volume }.max() ?? 0
        let names = Set(data.flatMap { $0.muscles.keys }).sorted()
        let maxSets = data.flatMap { $0.muscles.values }.max() ?? 1
        List {
            Picker("Period", selection: $count) {
                Text("4 weeks").tag(4)
                Text("8 weeks").tag(8)
            }.pickerStyle(.segmented)
            Section("Working volume") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mass(data.reduce(0) { $0 + $1.volume })).font(.title.bold())
                    Text("\(data.reduce(0) { $0 + $1.sets }) sets · \(data.reduce(0) { $0 + $1.reps }) reps")
                }.padding().trainingSurface()
                ForEach(data) { week in
                    VStack {
                        HStack {
                            Text(week.id, format: .dateTime.day().month())
                            Spacer()
                            Text(mass(week.volume)).monospacedDigit()
                        }
                        ProgressView(value: peak > 0 ? week.volume / peak : 0)
                    }
                }
            }
            Section("Muscle load") {
                MuscleMap(load: MuscleLoad(sets: data.flatMap { $0.working }, exercises: store.exercises))
            }
            Section {
                if names.isEmpty {
                    Text("Finish a workout to see muscle groups.")
                }
                ForEach(names, id: \.self) { name in
                    VStack(alignment: .leading) {
                        Text(name.capitalized).font(.subheadline)
                        HStack(spacing: 3) {
                            ForEach(data) { week in
                                let n = week.muscles[name] ?? 0
                                Text(String(n)).font(.caption.bold())
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(Color.teal.opacity(0.08 + 0.72 * Double(n) / Double(maxSets)), in: RoundedRectangle(cornerRadius: 6))
                                    .accessibilityLabel("\(week.id.formatted(date: .abbreviated, time: .omitted)): \(n) sets")
                            }
                        }
                    }
                }
            } header: {
                Text("Muscle heatmap")
            } footer: {
                Text("Working sets by primary muscle group, oldest week to current week. Darker cells indicate more sets. Volume is logged weight × reps. Warm-ups are excluded.")
            }
        }
        .navigationTitle("Training volume")
    }
}

@available(iOS 15, *)
private extension View {
    @ViewBuilder func trainingSurface() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
        } else {
            self.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
        #else
        self.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
        #endif
    }
}
