//
//  GeneralTests.swift
//  IronTests
//
//  Created by Karim Abou Zeid on 14.01.18.
//  Copyright © 2018 Karim Abou Zeid Software. All rights reserved.
//

import CoreData
import XCTest
import WorkoutDataKit
@testable import Iron

class GeneralTests: XCTestCase {
    
    override func setUp() {
        super.setUp()
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }
    
    override func tearDown() {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
        super.tearDown()
    }
    
    private func loadExercises() -> [Exercise] {
        let data = try! Data(contentsOf: ExerciseStore.defaultBuiltInExercisesURL)
        return try! JSONDecoder().decode([Exercise].self, from: data)
    }
    
    func testEverkineticGroupingSpeed() {
        let exercises = loadExercises()
        self.measure {
            _ = ExerciseStore.splitIntoMuscleGroups(exercises: exercises)
        }
    }
    
    func testEverkineticGrouping() {
        let exercises = loadExercises()
        let groups = ExerciseStore.splitIntoMuscleGroups(exercises: exercises)
        var totalCount = 0
        for group in groups {
            totalCount += group.exercises.count

            for exercise in group.exercises {
                XCTAssert(exercise.muscleGroup == group.title)
            }
        }
        XCTAssert(totalCount == exercises.count)
    }

    func testEverkineticPDFsExist() {
        let exercises = loadExercises()
        for exercise in exercises {
            for pdf in exercise.pdfPaths {
                let url = ExerciseStore.defaultBuiltInExercisesResourceURL.appendingPathComponent(pdf)
                XCTAssertNoThrow(try Data(contentsOf: url))
            }
        }
    }

    func testUniq() {
        var array = ["Hello","Me","That","Me","Hello","Me","as","the"]
        
        let arrayUniqed = array.uniqed()
        XCTAssertEqual(arrayUniqed, ["Hello","Me","That","as","the"])
        
        array.uniq()
        XCTAssertEqual(array, arrayUniqed)
    }
    
    func testSortByFrequency() {
        var array = ["Hello","Me","That","Me","Hello","Me"]
        
        let arraySorted = array.sortedByFrequency()
        XCTAssertEqual(arraySorted, ["That", "Hello", "Hello", "Me", "Me", "Me"])
        
        array.sortByFrequency()
        XCTAssertEqual(array, arraySorted)
    }

    func testWeightUnitConversion() {
        // correct conversion
        XCTAssertEqual(WeightUnit.convert(weight: 20, from: .metric, to: .imperial).rounded(), 44)
        XCTAssertEqual(WeightUnit.convert(weight: 45, from: .imperial, to: .metric).rounded(), 20)
        
        // no precision loss when converting back and forth
        XCTAssertEqual(WeightUnit.convert(weight: WeightUnit.convert(weight: 20, from: .metric, to: .imperial), from: .imperial, to: .metric), 20)
        XCTAssertEqual(WeightUnit.convert(weight: WeightUnit.convert(weight: 127.5, from: .metric, to: .imperial), from: .imperial, to: .metric), 127.5)
        XCTAssertEqual(WeightUnit.convert(weight: WeightUnit.convert(weight: 123980323.59392, from: .metric, to: .imperial), from: .imperial, to: .metric), 123980323.59392)
        
        XCTAssertEqual(WeightUnit.convert(weight: WeightUnit.convert(weight: 45, from: .imperial, to: .metric), from: .metric, to: .imperial), 45)
        XCTAssertEqual(WeightUnit.convert(weight: WeightUnit.convert(weight: 900, from: .imperial, to: .metric), from: .metric, to: .imperial), 900)
        XCTAssertEqual(WeightUnit.convert(weight: WeightUnit.convert(weight: 123980323.59392, from: .imperial, to: .metric), from: .metric, to: .imperial), 123980323.59392)
    }
}

extension GeneralTests {
    func testProgressionAndPlateau() {
        let container = setUpInMemoryNSPersistentContainer()
        let context = container.viewContext
        let last = WorkoutSet.create(context: context)
        last.weightValue = 50
        last.repetitionsValue = 10
        let target = WorkoutSet.create(context: context)
        let coach = TrainingCoach(sessions: [[last], [last], [last]])
        XCTAssertTrue(coach.plateau)
        XCTAssertFalse(TrainingCoach(sessions: [[last]]).plateau)
        XCTAssertEqual(coach.next(for: target, step: 2.5)?.0, 52.5)
        XCTAssertEqual(coach.next(for: target, step: 2.5)?.1, 8)
        last.repetitionsValue = 8
        XCTAssertEqual(coach.next(for: target, step: 2.5)?.1, 9)
        last.tagValue = .failure
        XCTAssertNil(coach.next(for: target, step: 2.5))
        last.tagValue = nil
        target.weightValue = 40
        XCTAssertNil(coach.next(for: target, step: 2.5))
    }

    func testRestStopwatch() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let timer = RestTimerStore(userDefaults: defaults)
        let start = Date().addingTimeInterval(-15)
        timer.start(duration: 90, now: start)
        XCTAssertEqual(timer.restTimerEnd, start.addingTimeInterval(90))
        timer.countUp = true
        XCTAssertEqual(timer.stopwatchStart, start)
        XCTAssertNil(timer.restTimerRemainingTime)
        XCTAssertNil(timer.restTimerDuration)
        let restored = RestTimerStore(userDefaults: defaults)
        XCTAssertEqual(restored.stopwatchStart, start)
        restored.start(duration: 60, now: start.addingTimeInterval(10))
        XCTAssertEqual(restored.stopwatchStart, start.addingTimeInterval(10))
        XCTAssertNil(restored.restTimerEnd)
        restored.cancel()
        XCTAssertNil(restored.stopwatchStart)
        XCTAssertTrue(restored.countUp)
        restored.countUp = false
        XCTAssertNil(restored.restTimerStart)
    }

    func testPlannedWarmUps() throws {
        let container = setUpInMemoryNSPersistentContainer()
        let context = container.viewContext
        let routine = WorkoutRoutine.create(context: context)
        let entry = WorkoutRoutineExercise.create(context: context)
        entry.workoutRoutine = routine
        entry.exerciseUuid = UUID()
        let work = WorkoutRoutineSet.create(context: context)
        work.workoutRoutineExercise = entry
        entry.insertWarmUp(context: context)
        entry.insertWarmUp(context: context)
        let workout = routine.createWorkout(context: context)
        let exercise = try XCTUnwrap(workout.workoutExercises?.firstObject as? WorkoutExercise)
        let sets = try XCTUnwrap(exercise.workoutSets?.array as? [WorkoutSet])
        XCTAssertEqual(sets.map { $0.tagValue }, [.warmUp, .warmUp, nil])
        XCTAssertEqual(sets.map { $0.minTargetRepetitionsValue }, [8, 4, nil])
        XCTAssertTrue(sets.allSatisfy { !$0.isCompleted })
        XCTAssertEqual(exercise.workingSets.count, 1)
        XCTAssertEqual(entry.subtitle, "2 warm-ups · 1 set")
    }

    func testCSVTransactionAndWarmups() throws {
        let container = setUpInMemoryNSPersistentContainer()
        let context = container.viewContext
        let exercise = UUID()
        let prefix = "\(UUID()),1700000000,1700000600,0,\(exercise),"
        let csv = TrainingCSV.header + "\r\n" + prefix + "20,8,warmUp,,Test\r\n" + prefix + "40,6,,8,Test"
        XCTAssertThrowsError(try TrainingCSV.load(csv + "\ninvalid", into: context, known: [exercise]))
        XCTAssertEqual(try TrainingCSV.load(csv, into: context, known: [exercise]), 1)
        XCTAssertEqual(try TrainingCSV.load(csv, into: context, known: [exercise]), 0)
        let request: NSFetchRequest<Workout> = Workout.fetchRequest()
        let workouts = try context.fetch(request)
        let entry = try XCTUnwrap(workouts.first?.workoutExercises?.firstObject as? WorkoutExercise)
        XCTAssertEqual(entry.workingSets.count, 1)
        XCTAssertEqual(entry.workingSets.first?.rpeValue, 8)
        let output = try TrainingCSV.export(workouts, exercises: [])
        let second = setUpInMemoryNSPersistentContainer()
        XCTAssertEqual(try TrainingCSV.load(String(decoding: output, as: UTF8.self), into: second.viewContext, known: [exercise]), 1)
    }
}

extension GeneralTests {
    func testWorkingWeight() {
        let container = setUpInMemoryNSPersistentContainer()
        let context = container.viewContext
        let exercise = WorkoutExercise.create(context: context)
        func add(_ kg: Double, _ reps: Int16, tag: WorkoutSetTag? = nil, completed: Bool = true) {
            let set = WorkoutSet.create(context: context)
            set.weightValue = kg
            set.repetitionsValue = reps
            set.tagValue = tag
            set.isCompleted = completed
            exercise.addToWorkoutSets(set)
        }
        let evaluate = WorkoutExerciseChartData.evaluator(for: .workingWeight, weightUnit: .metric, maxRepetitionsForOneRepMax: 10)
        add(100, 2, tag: .warmUp)
        add(95, 4, tag: .dropSet)
        add(110, 0)
        add(120, 5, completed: false)
        XCTAssertNil(evaluate(exercise))
        add(80, 7)
        add(82.5, 4, tag: .failure)
        XCTAssertEqual(evaluate(exercise), 82.5)
    }
}

extension GeneralTests {
    func testPlanOrderKeepsArchivedSlotsAndSurvivesBackup() throws {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        var layout = PlanLayout(order: [a, b, c], archived: [b])
        layout.reorderActive([c, a])
        XCTAssertEqual(layout.order, [c, b, a])
        let data = try JSONEncoder().encode(layout)
        let restored = try JSONDecoder().decode(PlanLayout.self, from: data)
        XCTAssertEqual(restored, layout)
        XCTAssertEqual(restored.reconciled(with: [a, b, c, d]).order, [c, b, a, d])
        XCTAssertEqual(restored.reconciled(with: [a, c]).archived, [])
        layout.archived.remove(b)
        XCTAssertEqual(layout.order, [c, b, a])
    }

    func testRelativeMuscleLoadUsesOnePeakAcrossBothSides() {
        var load = MuscleLoad()
        XCTAssertEqual(load.relativeLoad("chest"), 0)
        load.add(primary: ["pectoralis major"], secondary: ["triceps brachii"], count: 2)
        XCTAssertEqual(load.relativeLoad("chest"), 1)
        XCTAssertEqual(load.relativeLoad("triceps"), 0.5)
        load.add(primary: ["latissimus dorsi"], secondary: [], count: 8)
        XCTAssertEqual(load.relativeLoad("latissimus"), 1)
        XCTAssertEqual(load.relativeLoad("chest"), 0.25)
        XCTAssertEqual(load.relativeLoad("triceps"), 0.125)
        load.add(primary: ["pectoralis major"], secondary: [], count: 6)
        XCTAssertEqual(load.relativeLoad("chest"), 1)
        XCTAssertEqual(load.relativeLoad("latissimus"), 1)
    }
}
