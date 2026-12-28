//
//  IronBackup.swift
//  Iron
//
//  Created by Karim Abou Zeid on 26.10.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import Foundation
import CoreData
import Combine
import WorkoutDataKit
import os.log

// Keep archival independent of the Core Data schema used by earlier stores.
final class RoutineArchive: ObservableObject {
    static let shared = RoutineArchive()
    private static let key = "archivedWorkoutRoutines"
    @Published private(set) var ids: Set<UUID> {
        didSet { UserDefaults.standard.set(ids.map { $0.uuidString }, forKey: Self.key) }
    }

    private init() {
        ids = Set((UserDefaults.standard.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    func contains(_ routine: WorkoutRoutine) -> Bool {
        guard let id = routine.uuid else { return false }
        return ids.contains(id)
    }

    func setArchived(_ archived: Bool, routine: WorkoutRoutine) {
        guard let id = routine.uuid else { return }
        if archived { ids.insert(id) } else { ids.remove(id) }
    }

    func replace(with restored: Set<UUID>) { ids = restored }
}


struct GymPreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
}

struct GymLayout: Codable, Equatable {
    // Existing workouts and preferences belong to this gym without a data migration.
    static let home = UUID(uuidString: "B7009DD3-74AF-4715-B663-6B3D37889A08")!
    var presets = [GymPreset(id: home, name: "My Gym")]
    var active = home
    private(set) var assignments = [UUID: UUID]()

    func gymID(for workout: Workout?) -> UUID {
        workout?.uuid.flatMap { assignments[$0] } ?? Self.home
    }

    func name(for id: UUID) -> String {
        presets.first { $0.id == id }?.name ?? "My Gym"
    }

    mutating func assign(_ workout: Workout, to gym: UUID) {
        guard let id = workout.uuid, presets.contains(where: { $0.id == gym }) else { return }
        assignments[id] = gym == Self.home ? nil : gym
    }

    mutating func removeWorkout(_ id: UUID) {
        assignments.removeValue(forKey: id)
    }

    func reconciled(with workouts: [Workout]) -> Self {
        var result = self
        let ids = Set(workouts.compactMap { $0.uuid })
        let gyms = Set(presets.map { $0.id })
        if !gyms.contains(Self.home) { result.presets.insert(GymLayout().presets[0], at: 0) }
        if !gyms.contains(active) { result.active = Self.home }
        result.assignments = assignments.filter {
            ids.contains($0.key) && gyms.contains($0.value) && $0.value != Self.home
        }
        return result
    }

    func key(for exercise: UUID, workout: Workout?) -> String {
        let gym = gymID(for: workout)
        return exercise.uuidString + (gym == Self.home ? "" : "." + gym.uuidString)
    }

    func history<S: Sequence>(_ entries: S, for workout: Workout?) -> [WorkoutExercise] where S.Element == WorkoutExercise {
        let gym = gymID(for: workout)
        return entries.filter { gymID(for: $0.workout) == gym }
    }

    func recordScope(for gym: UUID) -> NSPredicate {
        let home = gym == Self.home
        let ids = assignments.compactMap { home || $0.value == gym ? $0.key : nil }
        guard !ids.isEmpty else { return NSPredicate(value: home) }
        let matches = NSPredicate(format: "workoutExercise.workout.uuid IN %@", ids as NSArray)
        return home ? NSCompoundPredicate(notPredicateWithSubpredicate: matches) : matches
    }

    func isRecord(_ set: WorkoutSet) -> Bool {
        let gym = gymID(for: set.workoutExercise?.workout)
        return set.isPersonalRecord(in: recordScope(for: gym)) ?? false
    }
}

final class GymStore: ObservableObject {
    static let shared = GymStore()
    private static let key = "gymLayout"
    @Published var layout: GymLayout {
        didSet {
            if let data = try? JSONEncoder().encode(layout) {
                UserDefaults.appGroup.set(data, forKey: Self.key)
            }
        }
    }

    static func read() -> GymLayout {
        UserDefaults.appGroup.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(GymLayout.self, from: $0) } ?? GymLayout()
    }

    private init() { layout = Self.read() }
}

struct PlanLayout: Codable, Equatable {
    var order: [UUID] = []
    var archived: Set<UUID> = []

    func reconciled(with ids: [UUID]) -> PlanLayout {
        var remaining = Set(ids)
        let saved = order.filter { remaining.remove($0) != nil }
        let new = ids.filter { remaining.remove($0) != nil }
        return PlanLayout(order: saved + new, archived: archived.intersection(ids))
    }

    // Drag operations address visible rows. Preserve the slots of hidden plans.
    mutating func reorderActive(_ reordered: [UUID]) {
        let active = order.filter { !archived.contains($0) }
        guard active.count == reordered.count, Set(active) == Set(reordered) else { return }
        var next = reordered.makeIterator()
        let hidden = archived
        order = order.map { hidden.contains($0) ? $0 : (next.next() ?? $0) }
    }
}

final class PlanOrganizer: ObservableObject {
    static let shared = PlanOrganizer()
    private static let key = "workoutPlanLayout"
    @Published var layout: PlanLayout {
        didSet {
            if let data = try? JSONEncoder().encode(layout) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }

    private init() {
        layout = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(PlanLayout.self, from: $0) } ?? PlanLayout()
    }
}

enum IronBackup {
    private struct IronBackup: Codable {
        /*
         Version History
         ===============
         
         Version 1: initial
         Version 2: workout UUIDs
         Version 3: workout plans, all entities have mandatory UUIDs
         */
        var version: Int = 3 // var not let so it can be overwritten by decodable
        let date: Date
        let customExercises: [Exercise]
        let workoutPlans: [WorkoutPlan]
        let workouts: [Workout]
        let archivedRoutines: Set<UUID>
        let planLayout: PlanLayout
        let gyms: GymLayout
        
        // MARK: - Codable
        
        private enum CodingKeys: String, CodingKey {
            case version
            case date
            case customExercises
            case workoutPlans
            case archivedRoutines
            case planLayout
            case gyms
            case workouts
        }
        
        init(date: Date, customExercises: [Exercise], workoutPlans: [WorkoutPlan], workouts: [Workout]) {
            self.date = date
            self.customExercises = customExercises
            self.workoutPlans = workoutPlans
            planLayout = PlanOrganizer.shared.layout.reconciled(with: workoutPlans.compactMap { $0.uuid })
            self.workouts = workouts
            gyms = GymStore.shared.layout.reconciled(with: workouts)
            let routines = workoutPlans.flatMap { $0.workoutRoutines?.array as? [WorkoutRoutine] ?? [] }
            archivedRoutines = RoutineArchive.shared.ids.intersection(routines.compactMap { $0.uuid })
        }
        
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            archivedRoutines = try container.decodeIfPresent(Set<UUID>.self, forKey: .archivedRoutines) ?? []
            version = try container.decode(Int.self, forKey: .version)
            date = try container.decode(Date.self, forKey: .date)
            customExercises = try container.decode([Exercise].self, forKey: .customExercises)
            workoutPlans = try container.decodeIfPresent([WorkoutPlan].self, forKey: .workoutPlans) ?? []
            let saved = try container.decodeIfPresent(PlanLayout.self, forKey: .planLayout) ?? PlanLayout()
            planLayout = saved.reconciled(with: workoutPlans.compactMap { $0.uuid })
            // workout plans must be decoded before workouts
            workouts = try container.decode([Workout].self, forKey: .workouts)
            let layout = try container.decodeIfPresent(GymLayout.self, forKey: .gyms) ?? GymLayout()
            gyms = layout.reconciled(with: workouts)
            /**
             Note: the UUIDs in the backup are not checked for uniqueness because it would take too much time (10s)
             */
        }
        
//        public func encode(to encoder: Encoder) throws {
//            let container = encoder.container(keyedBy: CodingKeys.self)
//            try container.encode(version, forKey: .version)
//            try container.encode(date, forKey: .date)
//            try container.encode(customExercises, forKey: .customExercises)
//            try container.encode(workoutPlans, forKey: .workoutPlans)
//            try container.encode(workouts, forKey: .workouts)
//        }
    }
    
    static func createBackupData(managedObjectContext: NSManagedObjectContext, exerciseStore: ExerciseStore) throws -> Data
    {
        let workoutRequest: NSFetchRequest<Workout> = Workout.fetchRequest()
        workoutRequest.predicate = NSPredicate(format: "\(#keyPath(Workout.isCurrentWorkout)) != %@", NSNumber(booleanLiteral: true))
        workoutRequest.sortDescriptors = [NSSortDescriptor(keyPath: \Workout.start, ascending: false)]
        let workouts = try managedObjectContext.fetch(workoutRequest)
        
        let workoutPlanRequest: NSFetchRequest<WorkoutPlan> = WorkoutPlan.fetchRequest()
        workoutPlanRequest.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutPlan.title, ascending: false)]
        let workoutPlans = try managedObjectContext.fetch(workoutPlanRequest)
        
        let backup = IronBackup(date: Date(), customExercises: exerciseStore.customExercises, workoutPlans: workoutPlans, workouts: workouts)
        
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let exercisesKey = CodingUserInfoKey.exercisesKey {
            encoder.userInfo[exercisesKey] = exerciseStore.exercises
        }
        
        return try encoder.encode(backup)
    }
    
    static var restoringBackupData = false
    static func restoreBackupData(data: Data, managedObjectContext: NSManagedObjectContext, exerciseStore: ExerciseStore) throws {
        // save the current state before we touch anything
        let previousCustomExercises = exerciseStore.customExercises
        
        var success = false
        defer {
            if !success {
                // if something went wrong, undo all changes
                os_log("Restoring backup data was unsuccessful, trying to undo changes", log: .backup, type: .default)
                do {
                    try exerciseStore.replaceCustomExercises(with: previousCustomExercises)
                    os_log("Successfully reverted changes to custom exercises", log: .backup, type: .default)
                } catch {
                    os_log("Could not revert changes to custom exercises", log: .backup, type: .error)
                }
            }
            restoringBackupData = false
        }
        restoringBackupData = true
        
        // use a child context so we don't lose the current data if anything goes wrong
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.parent = managedObjectContext
        
        // delete all workouts (except for the current workout)
        os_log("Deleting all workouts", log: .backup, type: .default)
        let workoutRequest: NSFetchRequest<Workout> = Workout.fetchRequest()
        workoutRequest.predicate = NSPredicate(format: "\(#keyPath(Workout.isCurrentWorkout)) != %@", NSNumber(booleanLiteral: true))
        let workouts = try context.fetch(workoutRequest)
        for workout in workouts {
            context.delete(workout)
        }
        
        os_log("Deleting all workout plans", log: .backup, type: .default)
        let workoutPlanRequest: NSFetchRequest<WorkoutPlan> = WorkoutPlan.fetchRequest()
        let workoutPlans = try context.fetch(workoutPlanRequest)
        for workoutPlan in workoutPlans {
            context.delete(workoutPlan)
        }
        
        // try to restore the workouts
        os_log("Restoring workouts", log: .backup, type: .default)
        guard let managedObjectContextKey = CodingUserInfoKey.managedObjectContextKey else { throw "Managed object context key is nill" }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.userInfo[managedObjectContextKey] = context
        let workoutDataBackup = try decoder.decode(IronBackup.self, from: data) // this already inserts the workout into the context
        
        // try to restore the custom exercises
        os_log("Restoring custom exercises", log: .backup, type: .default)
        try exerciseStore.replaceCustomExercises(with: workoutDataBackup.customExercises)
        
        // if everything went well, save the changes
        try context.save()
        PlanOrganizer.shared.layout = workoutDataBackup.planLayout
        GymStore.shared.layout = workoutDataBackup.gyms
        RoutineArchive.shared.replace(with: workoutDataBackup.archivedRoutines)
        success = true
        os_log("Successfully restored backup data", log: .backup, type: .info)
    }
}
