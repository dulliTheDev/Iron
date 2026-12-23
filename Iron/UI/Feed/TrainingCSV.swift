import CoreData
import SwiftUI
import UniformTypeIdentifiers
import WorkoutDataKit

enum TrainingCSV {
    static let header = "workout_id,start_unix,end_unix,exercise_index,exercise_id,kg,reps,tag,rpe,exercise_name"

    static func export(_ workouts: [Workout], exercises: [Exercise]) throws -> Data {
        var lines = [header]
        for workout in workouts where !workout.isCurrentWorkout {
            guard let id = workout.uuid, let start = workout.start, let end = workout.end else {
                throw "Missing workout ID or date."
            }
            let entries = workout.workoutExercises?.array as? [WorkoutExercise] ?? []
            for (index, entry) in entries.enumerated() {
                guard let exerciseID = entry.exerciseUuid else { throw "Missing exercise ID." }
                let title = entry.exercise(in: exercises)?.title ?? ""
                var name = title.components(separatedBy: .newlines).joined(separator: " ")
                    .replacingOccurrences(of: "\"", with: "\"\"")
                if let first = name.trimmingCharacters(in: .whitespaces).first, "=+-@".contains(first) {
                    name = "'" + name
                }
                for set in entry.workoutSets?.array as? [WorkoutSet] ?? [] where set.isCompleted {
                    let row = [id.uuidString, String(start.timeIntervalSince1970), String(end.timeIntervalSince1970),
                               String(index), exerciseID.uuidString, String(set.weightValue), String(set.repetitionsValue),
                               set.tagValue?.rawValue ?? "", set.rpeValue.map { String($0) } ?? "", "\"\(name)\""]
                    lines.append(row.joined(separator: ","))
                }
            }
        }
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    static func load(_ text: String, into view: NSManagedObjectContext, known: Set<UUID>) throws -> Int {
        let lines = text.split(whereSeparator: { $0.isNewline })
        guard lines.first.map(String.init) == header, lines.count > 1 else { throw "Expected a Steel or Iron CSV with set rows." }
        guard let coordinator = view.persistentStoreCoordinator else { throw "Storage unavailable." }
        // Keep invalid imports and unrelated unsaved edits out of each other's transactions.
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let request: NSFetchRequest<Workout> = Workout.fetchRequest()
        let existing = Set(try context.fetch(request).compactMap { $0.uuid })
        var added = [UUID: Workout]()
        var entries = [UUID: [Int: WorkoutExercise]]()
        for (i, line) in lines.enumerated().dropFirst() {
            let fields = line.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 10, let id = UUID(uuidString: fields[0]),
                  let start = Double(fields[1]), let end = Double(fields[2]),
                  (0...253402300799).contains(start), (start...253402300799).contains(end),
                  let index = Int(fields[3]), index >= 0, let exercise = UUID(uuidString: fields[4]),
                  let kg = Double(fields[5]), (0...WorkoutSet.MAX_WEIGHT).contains(kg),
                  let reps = Int16(fields[6]), (0...WorkoutSet.MAX_REPETITIONS).contains(reps),
                  fields[7].isEmpty || WorkoutSetTag(rawValue: fields[7]) != nil,
                  fields[8].isEmpty || RPE.allowedValues.contains(Double(fields[8]) ?? -1)
            else { throw "Invalid set on row \(i + 1)." }
            if existing.contains(id) { continue }
            guard known.contains(exercise) else { throw "Unknown exercise ID on row \(i + 1)." }
            let workout = added[id] ?? Workout.create(context: context)
            let from = Date(timeIntervalSince1970: start)
            let to = Date(timeIntervalSince1970: end)
            if added[id] == nil {
                workout.uuid = id
                workout.start = from
                workout.end = to
                workout.isCurrentWorkout = false
                added[id] = workout
            }
            guard workout.start == from, workout.end == to else { throw "Conflicting dates on row \(i + 1)." }
            let entry = entries[id]?[index] ?? WorkoutExercise.create(context: context)
            if entries[id]?[index] == nil {
                entry.exerciseUuid = exercise
                workout.addToWorkoutExercises(entry)
                entries[id, default: [:]][index] = entry
            }
            guard entry.exerciseUuid == exercise else { throw "Conflicting exercise on row \(i + 1)." }
            let set = WorkoutSet.create(context: context)
            set.weightValue = kg
            set.repetitionsValue = reps
            set.tagValue = WorkoutSetTag(rawValue: fields[7])
            set.rpeValue = Double(fields[8])
            set.isCompleted = true
            entry.addToWorkoutSets(set)
        }
        if context.hasChanges {
            let inserted = Array(context.insertedObjects)
            try context.save()
            NSManagedObjectContext.mergeChanges(fromRemoteContextSave: [NSInsertedObjectsKey: inserted.map { $0.objectID }], into: [view])
        }
        return added.count
    }
}

@available(iOS 14, *)
struct CSVImportView: View {
    @Environment(\.managedObjectContext) var context
    @EnvironmentObject var store: ExerciseStore
    @State private var picking = false
    @State private var status = ""

    var body: some View {
        Form {
            Section(footer: Text("Adds completed sets from Steel or Iron CSV files. Existing workout IDs are skipped. Exercises must already exist. For notes, plans and custom exercises use a backup.")) {
                Button("Choose CSV") { picking = true }
            }
            if !status.isEmpty { Text(status) }
        }
        .navigationTitle("Import CSV")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText]) { result in
            do {
                let url = try result.get()
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let count = try TrainingCSV.load(String(contentsOf: url, encoding: .utf8), into: context,
                                                 known: Set(store.exercises.map { $0.uuid }))
                status = "Imported workouts: \(count)"
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
