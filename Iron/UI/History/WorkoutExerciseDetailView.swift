//
//  WorkoutExerciseDetailView.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 23.06.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import CoreData
import AVKit
import WorkoutDataKit

struct WorkoutExerciseDetailView : View {
    @Environment(\.managedObjectContext) var managedObjectContext
    @Environment(\.editMode) var editMode
    @EnvironmentObject var settingsStore: SettingsStore
    @EnvironmentObject var restTimerStore: RestTimerStore
    @EnvironmentObject var exerciseStore: ExerciseStore
    
    @FetchRequest(fetchRequest: WorkoutExercise.fetchRequest()) var workoutExerciseHistory // will be overwritten in init()
    @ObservedObject var workoutExercise: WorkoutExercise

    @State private var selectedWorkoutSet: WorkoutSet? = nil
    
    @State private var showExerciseInfo = false
    
    @State private var workoutExerciseCommentInput: String? = nil
    private var workoutExerciseComment: Binding<String> {
        Binding(
            get: {
                return self.workoutExerciseCommentInput ?? self.workoutExercise.comment ?? ""
            },
            set: { newValue in
                self.workoutExerciseCommentInput = newValue
            }
        )
    }
    private func adjustAndSaveWorkoutExerciseCommentInput() {
        guard let newValue = workoutExerciseCommentInput?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        workoutExerciseCommentInput = newValue
        workoutExercise.comment = newValue.isEmpty ? nil : newValue
        self.managedObjectContext.saveOrCrash()
    }
    
    init(workoutExercise: WorkoutExercise) {
        self.workoutExercise = workoutExercise
        _workoutExerciseHistory = FetchRequest(fetchRequest: workoutExercise.historyFetchRequest)
    }

    private func workoutSets(for workoutExercise: WorkoutExercise) -> [WorkoutSet] {
        workoutExercise.workoutSets?.array as? [WorkoutSet] ?? []
    }
    
    private func indexedWorkoutSets(for workoutExercise: WorkoutExercise) -> [(Int, WorkoutSet)] {
        workoutSets(for: workoutExercise).enumerated().map { ($0 + 1, $1) }
    }
    
    private var isCurrentWorkout: Bool {
        workoutExercise.workout?.isCurrentWorkout ?? false
    }

    private var firstUncompletedSet: WorkoutSet? {
        workoutExercise.workoutSets?.first(where: { !($0 as! WorkoutSet).isCompleted }) as? WorkoutSet
    }
    
    private func select(set: WorkoutSet?, forceNoAnimation: Bool = false) {
        if let set = set, !set.isCompleted, set.repetitions == nil || set.weight == nil { // treat as uninitialized
            initRepsAndWeight(for: set)
        }
        
        // only animate if we would show/hide the editor
        if !forceNoAnimation, set == nil && selectedWorkoutSet != nil || set != nil && selectedWorkoutSet == nil {
            withAnimation {
                selectedWorkoutSet = set
            }
        } else {
            selectedWorkoutSet = set
        }
        
        if isCurrentWorkout, let uuid = set?.workoutExercise?.workout?.uuid {
            WatchConnectionManager.shared.updateAndObserveWatchWorkoutSelectedSet(workoutSet: set, uuid: uuid)
        }
    }
    
    private var coach: TrainingCoach { TrainingCoach(history: workoutExerciseHistory) }

    private var defaultStep: Double {
        workoutExercise.exercise(in: exerciseStore.exercises)?.type == .barbell ? settingsStore.weightUnit.barbellIncrement : 1
    }

    private func addWarmups(to work: WorkoutSet) {
        guard let index = workoutExercise.workoutSets?.index(of: work), index != NSNotFound else { return }
        for (fraction, reps) in [(0.5, 8), (0.75, 4)].reversed() {
            let warm = WorkoutSet.create(context: managedObjectContext)
            warm.tagValue = .warmUp
            warm.weightValue = work.weightValue * fraction
            warm.repetitionsValue = Int16(reps)
            workoutExercise.insertIntoWorkoutSets(warm, at: index)
        }
        select(set: firstUncompletedSet)
        managedObjectContext.saveOrCrash()
    }

    private func initRepsAndWeight(for set: WorkoutSet) {
        let unit = settingsStore.weightUnit
        let key = "step." + (workoutExercise.exerciseUuid?.uuidString ?? "") + unit.rawValue
        let step = UserDefaults.standard.object(forKey: key) as? Double ?? defaultStep
        let earlier = workoutExercise.workingSets.prefix { $0 != set }
        if #available(iOS 14, *), isCurrentWorkout,
           UserDefaults.standard.object(forKey: "automaticProgression") as? Bool != false,
           earlier.allSatisfy({ $0.isCompleted }),
           let target = coach.next(for: set, step: WeightUnit.convert(weight: step, from: unit, to: .metric)) {
            // Keep a manual correction for subsequent straight sets.
            if let prior = earlier.last, prior.weightValue != target.0, prior.tagValue == nil {
                set.weightValue = prior.weightValue
                set.repetitionsValue = prior.repetitionsValue
                return
            }
            set.weightValue = target.0
            set.repetitionsValue = target.1
            return
        }
        let index = workoutExercise.workoutSets!.index(of: set)
        let previousSet: WorkoutSet?
        if set.tagValue == .warmUp {
            let position = workoutSets(for: workoutExercise).prefix(index).filter { $0.tagValue == .warmUp }.count
            previousSet = workoutExerciseHistory.first.flatMap {
                workoutSets(for: $0).filter { $0.tagValue == .warmUp }.dropFirst(position).first
            }
            if set.repetitions == nil, let target = set.minTargetRepetitionsValue ?? set.maxTargetRepetitionsValue {
                set.repetitionsValue = target
            }
        } else if workoutSets(for: workoutExercise).prefix(index).contains(where: { $0.tagValue == .warmUp }) {
            previousSet = workoutSets(for: workoutExercise).prefix(index).last { $0.tagValue != .warmUp } ?? coach.sessions.first?.first
        } else if index > 0 { // not the first set
            if let set = previousSetFromEqualExercise(for: set, at: index) {
                previousSet = set
            } else {
                previousSet = workoutExercise.workoutSets![index - 1] as? WorkoutSet
            }
        } else { // first set
            previousSet = coach.sessions.first?.first
        }
        if let previousSet = previousSet {
            if set.repetitions == nil { set.repetitionsValue = previousSet.repetitionsValue }
            if set.weight == nil { set.weightValue = previousSet.weightValue }
        } else {
            // TODO: let the user configure default repetitions and weight
            if set.repetitions == nil { set.repetitionsValue = set.minTargetRepetitionsValue ?? 5 }
            if set.weight == nil, workoutExercise.exercise(in: exerciseStore.exercises)?.type == .barbell {
                let weightUnit = self.settingsStore.weightUnit
                set.weightValue = WeightUnit.convert(weight: weightUnit.barbellWeight, from: weightUnit, to: .metric)
            }
        }
    }
    
    // looks for a previous exercise where the same sequence of sets was performed
    private func previousSetFromEqualExercise(for set: WorkoutSet, at index: Int) -> WorkoutSet? {
        let exercise = workoutExerciseHistory.first {
            guard let count = $0.workoutSets?.count, index < count  else { return false }
            for i in 0..<index {
                guard let workoutSet1 = workoutExercise.workoutSets?[i] as? WorkoutSet else { return false }
                guard let workoutSet2 = $0.workoutSets?[i] as? WorkoutSet else { return false }
                if workoutSet1.weightValue != workoutSet2.weightValue || workoutSet1.repetitionsValue != workoutSet2.repetitionsValue {
                    return false
                }
            }
            return true
        }
        return exercise?.workoutSets?[index] as? WorkoutSet
    }
    
    private func moveWorkoutExerciseBehindLastBegun() {
        assert(isCurrentWorkout)
        guard let workout = workoutExercise.workout else { return }
        
        workout.removeFromWorkoutExercises(workoutExercise) // remove before doing the other stuff!
        
        let lastBegun = workout.workoutExercises?
            .compactMap { $0 as? WorkoutExercise }
            .last { $0.numberOfCompletedSets ?? 0 > 0 }
        
        if let lastBegun = lastBegun, let index = workout.workoutExercises?.index(of: lastBegun), index != NSNotFound {
            workout.insertIntoWorkoutExercises(workoutExercise, at: index + 1) // insert after last begun exercise
        } else {
            workout.insertIntoWorkoutExercises(workoutExercise, at: 0) // no workout exercise begun
        }
    }
    
    private func shouldHighlightRow(for set: WorkoutSet) -> Bool {
        !self.isCurrentWorkout || set == self.firstUncompletedSet
    }
    
    private func rpe(rpe: Double) -> some View {
        VStack {
            Group {
                Text(String(format: "%.1f", rpe))
                Text("RPE")
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
    }
    
    private var currentWorkoutSets: some View {
        ForEach(indexedWorkoutSets(for: workoutExercise), id: \.1.id) { (index, workoutSet) in
            WorkoutSetCell(workoutSet: workoutSet, index: index, colorMode: self.selectedWorkoutSet == workoutSet ? .selected : self.shouldHighlightRow(for: workoutSet) ? .activated : .deactivated, isPlaceholder: !workoutSet.isCompleted && workoutSet != self.firstUncompletedSet, showCompleted: self.isCurrentWorkout, showUpNextIndicator: self.firstUncompletedSet == workoutSet)
//                .listRowBackground(self.selectedWorkoutSet == workoutSet && self.editMode?.wrappedValue != .active ? Color(UIColor.systemGray4) : nil)
                .background(Color.fakeClear) // hack that allows tap gesture to work (13.1 beta2)
                .onTapGesture {
                    guard self.editMode?.wrappedValue != .active else { return }
                    if self.selectedWorkoutSet?.hasChanges ?? false {
                        self.managedObjectContext.saveOrCrash()
                    }
                    if self.selectedWorkoutSet == workoutSet {
                        self.select(set: nil)
                    } else if workoutSet.isCompleted || workoutSet == self.firstUncompletedSet {
                        self.select(set: workoutSet)
                    }
                }
        }
        .onDelete { offsets in
            var deletedSelectedSet = false
            let workoutSets = self.workoutSets(for: self.workoutExercise)
            for i in offsets {
                let workoutSet = workoutSets[i]
                self.managedObjectContext.delete(workoutSet)
                workoutSet.workoutExercise?.removeFromWorkoutSets(workoutSet)
                
                if workoutSet == self.selectedWorkoutSet {
                    deletedSelectedSet = true
                }
            }
            if deletedSelectedSet {
                self.select(set: self.firstUncompletedSet)
            }
            DispatchQueue.main.async { // iOS 14 beta crashes if this is not async
                self.managedObjectContext.saveOrCrash()
            }
        }
        // TODO: move is yet too buggy
        //                        .onMove { source, destination in
        //                            guard source.first != destination || source.count > 1 else { return }
        //                            // make sure the destination is completed
        //                            guard (self.workoutExercise.workoutSets![destination] as! WorkoutSet).isCompleted else { return }
        //                            // make sure all sources are completed
        //                            guard source.reduce(true, { (allCompleted, index) in
        //                                allCompleted && (self.workoutExercise.workoutSets![index] as! WorkoutSet).isCompleted
        //                            }) else { return }
        //
        //                            // TODO: replace with swift 5.1 move() function when available
        //                            guard let index = source.first else { return }
        //                            guard let workoutSet = self.workoutExercise.workoutSets?[index] as? WorkoutSet else { return }
        //                            self.workoutExercise.removeFromWorkoutSets(at: index)
        //                            self.workoutExercise.insertIntoWorkoutSets(workoutSet, at: destination)
        //                        }
    }
    
    private var addSetButton: some View {
        Button(action: {
            let workoutSet = WorkoutSet.create(context: self.workoutExercise.managedObjectContext!)
            workoutSet.workoutExercise = self.workoutExercise
            self.select(set: self.firstUncompletedSet)
            if !self.isCurrentWorkout {
                // don't allow uncompleted sets if not in current workout
                workoutSet.isCompleted = true
            }
            self.managedObjectContext.saveOrCrash()
        }) {
            HStack {
                Image(systemName: "plus")
                Text("Add Set")
            }
        }
    }
    
    private var historyWorkoutSets: some View {
        ForEach(workoutExerciseHistory) { workoutExercise in
            Section(header: WorkoutExerciseSectionHeader(workoutExercise: workoutExercise)) {
                workoutExercise.comment.map {
                    Text($0.enquoted)
                        .lineLimit(1)
                        .font(Font.body.italic())
                        .foregroundColor(.secondary)
                }
                ForEach(self.indexedWorkoutSets(for: workoutExercise), id: \.1.id) { (index, workoutSet) in
                    WorkoutSetCell(workoutSet: workoutSet, index: index, colorMode: .disabled)
                }
            }
        }
    }
    
    private var restTimerDuration: TimeInterval {
        // TODO: allow customizable default rest timer for each exercise
        switch workoutExercise.exercise(in: exerciseStore.exercises)?.type {
        case .barbell:
            return settingsStore.defaultRestTimeBarbellBased
        case .dumbbell:
            return settingsStore.defaultRestTimeDumbbellBased
        default:
            return settingsStore.defaultRestTime
        }
    }
    
    private var workoutSetEditor: some View {
        VStack(spacing: 0) {
            Divider()
            WorkoutSetEditor(workoutSet: self.selectedWorkoutSet!, onDone: {
                guard let set = self.selectedWorkoutSet else { return }
                
                if !set.isCompleted {
                     assert(self.isCurrentWorkout)
                    // these preconditions should never ever happen, but just to be sure
                    precondition(set.weightValue >= 0)
                    precondition(set.repetitionsValue >= 0)
                    set.isCompleted = true
                    let workout = set.workoutExercise?.workout
                    workout?.start = workout?.start ?? Date()
                    
                    if #available(iOS 14, *) { // fixed in iOS 14.0
                        self.moveWorkoutExerciseBehindLastBegun() // this causes a "jump back" bug since iOS 13.4
                    }
                    
                    let feedbackGenerator = UINotificationFeedbackGenerator()
                    feedbackGenerator.prepare()
                    feedbackGenerator.notificationOccurred(.success)
                    AudioServicesPlaySystemSound(1103) // Tink sound
                    
                    self.restTimerStore.start(duration: self.restTimerDuration)
                }
                self.select(set: self.firstUncompletedSet)
                
                self.managedObjectContext.saveOrCrash()
            })
            .background(Color(.systemFill).opacity(0.5))
        }
        .transition(AnyTransition.move(edge: .bottom))
    }

    var body: some View {
        VStack(spacing: 0) {
            List {
                if isCurrentWorkout {
                    Section {
                        if coach.plateau {
                            Text("Possible plateau · No estimated 1RM improvement over three sessions (1–12 reps). Check recovery before increasing load.")
                                .font(.footnote).foregroundColor(.orange)
                        }
                        if #available(iOS 14, *), let id = workoutExercise.exerciseUuid {
                            NavigationLink(destination: EquipmentSettings(id: id, unit: settingsStore.weightUnit, fallback: defaultStep)) {
                                EquipmentLabel(id: id)
                            }
                        }
                        if let first = workoutSets(for: workoutExercise).first, !first.isCompleted,
                           first.weightValue > 0, !workoutSets(for: workoutExercise).contains(where: { $0.tagValue == .warmUp }) {
                            Button("Add warm-ups · 50% × 8, 75% × 4") { addWarmups(to: first) }
                        }
                    }
                }
                Section {
                    TextField("Comment", text: workoutExerciseComment, onEditingChanged: { isEditingTextField in
                        if !isEditingTextField {
                            self.adjustAndSaveWorkoutExerciseCommentInput()
                        }
                    })

                    currentWorkoutSets
                    addSetButton
                }
                
                historyWorkoutSets
            }
            .listStyleCompat_InsetGroupedListStyle()
            
            if selectedWorkoutSet != nil &&
                (self.workoutExercise.workoutSets?.contains(self.selectedWorkoutSet!) ?? false) &&
                editMode?.wrappedValue != .active {
                workoutSetEditor
            } // TODO: else if workoutExercise is finished, show next exercise / finish workout button
            
            if let exercise = workoutExercise.exercise(in: exerciseStore.exercises) {
                NavigationLink(destination: ExerciseDetailView(exercise: exercise).environmentObject(self.settingsStore), isActive: $showExerciseInfo) { EmptyView() }
            }
        }
        .navigationBarTitle(Text(workoutExercise.exercise(in: exerciseStore.exercises)?.title ?? ""), displayMode: .inline)
        .navigationBarItems(trailing:
            HStack(spacing: NAVIGATION_BAR_SPACING) {
                if workoutExercise.exercise(in: exerciseStore.exercises) != nil {
                    // Use Button because NavigationLink in navigation bar works unreliable (iOS 14)
                    Button(action: {
                        showExerciseInfo = true
                    }, label: {
                        Image(systemName: "info.circle")
                            .padding([.leading, .top, .bottom])
                    })
                }
                EditButton()
            }
        )
        .onAppear {
            self.select(set: self.firstUncompletedSet, forceNoAnimation: true)
//            self.fetchWorkoutExerciseHistory()
        }
        .onDisappear {
            self.managedObjectContext.saveOrCrash()
        }
    }
    
    // kind of a hack
    private var iOS13_3: Void? {
        if #available(iOS 13.3, *) {
            return Void()
        } else {
            return nil
        }
    }
}

#if DEBUG
struct WorkoutExerciseDetailView_Previews : PreviewProvider {
    static var previews: some View {
        NavigationView {
            WorkoutExerciseDetailView(workoutExercise: MockWorkoutData.metricRandom.workoutExercise)
                .mockEnvironment(weightUnit: .metric)
        }
    }
}
#endif
