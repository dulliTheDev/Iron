//
//  CurrentWorkoutView.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 19.07.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import StoreKit
import AVKit
import HealthKit
import WorkoutDataKit
import os.log

struct CurrentWorkoutView: View {
    @Environment(\.managedObjectContext) var managedObjectContext
    @EnvironmentObject var restTimerStore: RestTimerStore
    @EnvironmentObject var exerciseStore: ExerciseStore
    @EnvironmentObject var settingsStore: SettingsStore
    
    @ObservedObject var workout: Workout
    
    var onFinished: (Workout) -> Void = { _ in }
    @State private var confirmDiscard = false
    @State private var editingNotes = false
    @State private var activeSheet: SheetType?
    
    private enum SheetType: Identifiable {
        case exerciseSelector
        case finish
        
        var id: Self { self }
    }
    
    private func sheetView(type: SheetType) -> AnyView {
        switch type {
        case .exerciseSelector:
            return AddExercisesSheet(
                exercises: exerciseStore.shownExercises,
                recentExercises: AddExercisesSheet.loadRecentExercises(context: managedObjectContext, exercises: exerciseStore.shownExercises),
                onAdd: { selection in
                    for exercise in selection {
                        let workoutExercise = WorkoutExercise.create(context: self.managedObjectContext)
                        self.workout.addToWorkoutExercises(workoutExercise)
                        workoutExercise.exerciseUuid = exercise.uuid
                        precondition(self.workout.isCurrentWorkout == true)
                        workoutExercise.addToWorkoutSets(self.createDefaultWorkoutSets(workoutExercise: workoutExercise))
                    }
                    self.managedObjectContext.saveOrCrash()
                }
            ).typeErased
        case .finish:
            return self.finishWorkoutSheet.typeErased
        }
    }
    
    private func createDefaultWorkoutSets(workoutExercise: WorkoutExercise) -> NSOrderedSet {
        var numberOfSets = 3
        // try to guess the number of sets
        let entries = (try? managedObjectContext.fetch(workoutExercise.historyFetchRequest)) ?? []
        let history = GymStore.shared.layout.history(entries, for: workoutExercise.workout)
        if history.count >= 3 {
            // one month since last workout and at least three workouts
            if let firstHistoryStart = history[0].workout?.start, let thirdHistoryStart = history[2].workout?.start {
                let cutoff = min(thirdHistoryStart, Calendar.current.date(byAdding: .month, value: -1, to: firstHistoryStart)!)
                let filteredAndSortedHistory = history
                    .filter {
                        guard let start = $0.workout?.start else { return false }
                        return start >= cutoff
                }
                .sorted {
                    $0.workingSets.count < $1.workingSets.count
                }
                
                assert(filteredAndSortedHistory.count >= 3)
                let median = filteredAndSortedHistory[filteredAndSortedHistory.count / 2]
                numberOfSets = max(1, median.workingSets.count)
            }
        }
        var workoutSets = [WorkoutSet]()
        for _ in 0..<numberOfSets {
            let workoutSet = WorkoutSet.create(context: managedObjectContext)
            workoutSets.append(workoutSet)
        }
        return NSOrderedSet(array: workoutSets)
    }

    private var workoutExercises: [WorkoutExercise] {
        workout.workoutExercises?.array as? [WorkoutExercise] ?? []
    }
    
    @State private var workoutCommentInput: String? = nil
    private var workoutComment: Binding<String> {
        Binding(
            get: {
                self.workoutCommentInput ?? self.workout.comment ?? ""
        },
            set: { newValue in
                self.workoutCommentInput = newValue
        }
        )
    }
    private func adjustAndSaveWorkoutCommentInput() {
        guard let newValue = workoutCommentInput?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        workoutCommentInput = newValue
        workout.comment = newValue.isEmpty ? nil : newValue
        self.managedObjectContext.saveOrCrash()

    }
    
    @State private var workoutTitleInput: String? = nil
    private var workoutTitle: Binding<String> {
        Binding(
            get: {
                self.workoutTitleInput ?? self.workout.title ?? ""
            },
            set: { newValue in
                self.workoutTitleInput = newValue
            }
        )
    }
    private func adjustAndSaveWorkoutTitleInput() {
        guard let newValue = workoutTitleInput?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        workoutTitleInput = newValue
        workout.title = newValue.isEmpty ? nil : newValue
    }
    
    private func currentWorkoutExerciseDetailView(workoutExercise: WorkoutExercise) -> some View {
        VStack(spacing: 0) {
            // on the iPad we have two columns at once so we already have a TimerBannerView
            if UIDevice.current.userInterfaceIdiom != .pad {
                TimerBannerView(workout: workout)
            }
            WorkoutExerciseDetailView(workoutExercise: workoutExercise)
                .layoutPriority(1)
                .environmentObject(settingsStore)
        }
    }

    private func workoutExerciseCell(workoutExercise: WorkoutExercise) -> some View {
        let count = workoutExercise.workoutSets?.count ?? 0
        let done = workoutExercise.numberOfCompletedSets ?? 0
        let complete = count > 0 && done == count
        let exercise = workoutExercise.exercise(in: exerciseStore.exercises)
        return NavigationLink(destination: currentWorkoutExerciseDetailView(workoutExercise: workoutExercise)) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Color(UIColor.systemFill), lineWidth: 3)
                    Circle().trim(from: 0, to: CGFloat(done) / CGFloat(max(1, count)))
                        .stroke(complete ? Color.green : Color.accentColor,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if complete { Image(systemName: "checkmark").font(.caption.bold()).foregroundColor(.green) }
                }.frame(width: 22, height: 22).accessibility(hidden: true)
                Text(exercise?.title ?? "Unknown Exercise")
                    .foregroundColor(complete ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text("\(done)/\(count)").font(.subheadline.monospacedDigit()).foregroundColor(.secondary)
                    .fixedSize()
            }.padding(.vertical, 6)
        }
    }

    private var closeSheetButton: some View {
        Button("Close") {
            self.activeSheet = nil
        }
    }
    
    private func finishWorkout() {
        activeSheet = nil
        workout.finishOrCrash()
        onFinished(workout)
        
        // haptic feedback
        let feedbackGenerator = UINotificationFeedbackGenerator()
        feedbackGenerator.prepare()
        feedbackGenerator.notificationOccurred(.success)
        AudioServicesPlaySystemSound(1103) // Tink sound
        
        UserDefaults.standard.finishedWorkoutsCount += 1
        if UserDefaults.standard.finishedWorkoutsCount == 6 {
            // ask for review after the user finishes his third workout
            SKStoreReviewController.requestReview()
        }
    }
    
    @State private var finishWorkoutSheetActivityItems: [Any]?
    private var finishWorkoutSheet: some View {
        NavigationView {
            WorkoutLog(workout: self.workout)
                .navigationBarTitle("Summary", displayMode: .inline)
                .navigationBarItems(
                    leading: closeSheetButton,
                    trailing:
                    HStack(spacing: NAVIGATION_BAR_SPACING) {
                        Button(action: {
                            guard let logText = self.workout.logText(in: self.exerciseStore.exercises, weightUnit: self.settingsStore.weightUnit) else { return }
                            self.finishWorkoutSheetActivityItems = [logText]
                        }) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        
                        Button("Finish") {
                            self.finishWorkout()
                        }
                    }
                )
                .overlay(ActivitySheet(activityItems: $finishWorkoutSheetActivityItems))
                .environmentObject(settingsStore)
                .environmentObject(exerciseStore)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
    
    private func cancelWorkout() {
        workout.cancelOrCrash()
        
        let feedbackGenerator = UINotificationFeedbackGenerator()
        feedbackGenerator.prepare()
        feedbackGenerator.notificationOccurred(.success)
    }
    
    private var cancelButton: some View {
        Button("Cancel") { confirmDiscard = true }
    }

    private var notes: some View {
        VStack(spacing: 12) {
            TextField("Title", text: workoutTitle, onEditingChanged: { editing in
                if !editing { adjustAndSaveWorkoutTitleInput() }
            })
            Divider()
            TextField("Comment", text: workoutComment, onEditingChanged: { editing in
                if !editing { adjustAndSaveWorkoutCommentInput() }
            })
        }.padding(.vertical, 8)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                TimerBannerView(workout: workout)
                List {
                    Section {
                        GymBadge(workout: workout)
                        if #available(iOS 15, *) {
                            DisclosureGroup(isExpanded: $editingNotes) { notes } label: {
                                Label("Title & notes", systemImage: "square.and.pencil")
                            }
                            WorkoutMuscles(workout: workout, compact: true)
                            if #available(iOS 16.2, *) { LiveWorkoutNotice() }
                        } else {
                            notes
                        }
                    }
                    Section(header: Text("Exercises".uppercased())) {
                        ForEach(workoutExercises) { workoutExercise in
                            self.workoutExerciseCell(workoutExercise: workoutExercise)
                        }
                        .onDelete { offsets in
                            let workoutExercises = self.workoutExercises
                            for i in offsets {
                                let workoutExercise = workoutExercises[i]
                                self.managedObjectContext.delete(workoutExercise)
                                workoutExercise.workout?.removeFromWorkoutExercises(workoutExercise)
                            }
                        }
                        .onMove { source, destination in
                            var workoutExercises = self.workoutExercises
                            workoutExercises.move(fromOffsets: source, toOffset: destination)
                            self.workout.workoutExercises = NSOrderedSet(array: workoutExercises)
                        }
                        
                        Button(action: {
                            self.activeSheet = .exerciseSelector
                        }) {
                            HStack {
                                Image(systemName: "plus")
                                Text("Add Exercises")
                            }
                        }
                    }
                    Section {
                        Button(action: {
                            adjustAndSaveWorkoutTitleInput()
                            adjustAndSaveWorkoutCommentInput()
                            self.activeSheet = .finish
                        }) {
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                Text("Finish Workout").font(.headline)
                                Spacer()
                            }
                        }
                    }
                }
                .listStyleCompat_InsetGroupedListStyle()
            }
            .navigationBarTitle(Text(workout.displayTitle(in: exerciseStore.exercises)), displayMode: .inline)
            .navigationBarItems(leading: cancelButton, trailing: EditButton())
            
            Text("No exercise selected")
                .foregroundColor(.secondary)
        }
        .padding(.leading, UIDevice.current.userInterfaceIdiom == .pad ? 1 : 0) // hack that makes the master view show on iPad on portrait mode
        .sheet(item: $activeSheet) { type in
            self.sheetView(type: type).selectionSheet()
        }
        .alert(isPresented: $confirmDiscard) {
            Alert(title: Text("Discard workout?"),
                  message: Text("All sets in this workout will be lost."),
                  primaryButton: .destructive(Text("Discard Workout")) { cancelWorkout() },
                  secondaryButton: .cancel(Text("Keep Training")))
        }
    }
}

#if DEBUG
struct WorkoutView_Previews: PreviewProvider {
    static var previews: some View {
        if RestTimerStore.shared.restTimerRemainingTime == nil {
            RestTimerStore.shared.start(duration: 10)
        }
        return CurrentWorkoutView(workout: MockWorkoutData.metricRandom.currentWorkout)
            .mockEnvironment(weightUnit: .metric)
    }
}
#endif
