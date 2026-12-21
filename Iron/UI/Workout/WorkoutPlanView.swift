//
//  WorkoutPlanView.swift
//  Iron
//
//  Created by Karim Abou Zeid on 21.12.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import WorkoutDataKit

extension WorkoutPlan {
    var orderedRoutines: [WorkoutRoutine] { workoutRoutines?.array as? [WorkoutRoutine] ?? [] }

    func moveActive(_ active: [WorkoutRoutine], from source: IndexSet, to destination: Int) {
        var reordered = active
        reordered.move(fromOffsets: source, toOffset: destination)
        // Keep archived slots intact so a restore returns to the previous position.
        let visible = Set(active)
        var iterator = reordered.makeIterator()
        let result = orderedRoutines.map { visible.contains($0) ? (iterator.next() ?? $0) : $0 }
        workoutRoutines = NSOrderedSet(array: result)
        managedObjectContext?.saveOrCrash()
    }
}

struct RoutineActions: View {
    @ObservedObject var plan: WorkoutPlan
    let routine: WorkoutRoutine
    @ObservedObject private var archive = RoutineArchive.shared

    var body: some View {
        let active = plan.orderedRoutines.filter { !archive.contains($0) }
        Group {
            if let i = active.firstIndex(of: routine) {
                if i > 0 {
                    Button(action: { plan.moveActive(active, from: IndexSet(integer: i), to: i - 1) }) {
                        Text("Move Up")
                        Image(systemName: "arrow.up")
                    }
                }
                if i + 1 < active.count {
                    Button(action: { plan.moveActive(active, from: IndexSet(integer: i), to: i + 2) }) {
                        Text("Move Down")
                        Image(systemName: "arrow.down")
                    }
                }
                Button(action: { archive.setArchived(true, routine: routine) }) {
                    Text("Archive")
                    Image(systemName: "archivebox")
                }
            }
        }
    }
}

struct WorkoutPlanView: View {
    @ObservedObject private var archive = RoutineArchive.shared
    @EnvironmentObject var exerciseStore: ExerciseStore
    @Environment(\.managedObjectContext) var managedObjectContext
    
    @ObservedObject var workoutPlan: WorkoutPlan
    
    @State private var offsetsToDelete: IndexSet?
    
    @State private var workoutPlanTitleInput: String? = nil
    private var workoutPlanTitle: Binding<String> {
        Binding(
            get: {
                self.workoutPlanTitleInput ?? self.workoutPlan.title ?? ""
            },
            set: { newValue in
                self.workoutPlanTitleInput = newValue
            }
        )
    }
    private func adjustAndSaveWorkoutTitleInput() {
        guard let newValue = workoutPlanTitleInput?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        workoutPlanTitleInput = newValue
        workoutPlan.title = newValue.isEmpty ? nil : newValue
        self.managedObjectContext.saveOrCrash()
    }
    
    private var workoutRoutines: [WorkoutRoutine] {
        workoutPlan.orderedRoutines.filter { !archive.contains($0) }
    }
    
    var body: some View {
        let archived = workoutPlan.orderedRoutines.filter { archive.contains($0) }
        List {
            Section {
                TextField("Title", text: workoutPlanTitle, onEditingChanged: { isEditingTextField in
                    if !isEditingTextField {
                        self.adjustAndSaveWorkoutTitleInput()
                    }
                })
            }
            Section(header: Text("Routines"), footer: Text("Hold a routine to move or archive it. Tap Edit to drag routines.")) {
                ForEach(workoutRoutines) { workoutRoutine in
                    NavigationLink(destination: WorkoutRoutineView(workoutRoutine: workoutRoutine)) {
                        VStack(alignment: .leading) {
                            Text(workoutRoutine.displayTitle)
                            Text(workoutRoutine.subtitle(in: self.exerciseStore.exercises))
                                .lineLimit(1)
                                .foregroundColor(.secondary)
                                .font(.caption)
                        }
                    }
                    .contextMenu { RoutineActions(plan: workoutPlan, routine: workoutRoutine) }
                }
                .onDelete { offsets in
                    if self.needsConfirmBeforeDelete(offsets: offsets) {
                        self.offsetsToDelete = offsets
                    } else {
                        self.deleteAt(offsets: offsets)
                    }
                }
                .onMove { source, destination in
                    workoutPlan.moveActive(workoutRoutines, from: source, to: destination)
                }
                
                Button(action: {
                    self.createWorkoutRoutine()
                }) {
                    HStack {
                        Image(systemName: "plus")
                        Text("Add Routine")
                    }
                }
            }
            if !archived.isEmpty {
                Section(header: Text("Archived")) {
                    ForEach(archived) { routine in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(routine.displayTitle).font(.headline)
                                Text(routine.subtitle(in: exerciseStore.exercises))
                                    .font(.caption).foregroundColor(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Button("Restore") { archive.setArchived(false, routine: routine) }
                                .buttonStyle(BorderlessButtonStyle())
                        }
                    }
                }
            }
        }
        .listStyleCompat_InsetGroupedListStyle()
        .navigationBarTitle(Text(workoutPlan.displayTitle), displayMode: .inline)
        .navigationBarItems(trailing: EditButton())
        .alert(item: $offsetsToDelete) { offsets in
            Alert(title: Text("Delete this routine?"), message: Text("Archive it instead if you may need it again."), primaryButton:
                .destructive(Text("Delete Workout Routine"), action: {
                    self.deleteAt(offsets: offsets)
                }),
                secondaryButton: .cancel()
            )
        }
    }
    
    private func createWorkoutRoutine() {
        let workoutRoutine = WorkoutRoutine.create(context: managedObjectContext)
        workoutRoutine.workoutPlan = workoutPlan
        managedObjectContext.saveOrCrash()
    }
    
    /// Resturns `true` if at least one workout routine has workout routine exercises
    private func needsConfirmBeforeDelete(offsets: IndexSet) -> Bool {
        for index in offsets {
            if workoutRoutines[index].workoutRoutineExercises?.count ?? 0 != 0 {
                return true
            }
        }
        return false
    }
    
    private func deleteAt(offsets: IndexSet) {
        let workoutRoutines = self.workoutRoutines
        for i in offsets {
            self.managedObjectContext.delete(workoutRoutines[i])
        }
        self.managedObjectContext.saveOrCrash()
    }
}

#if DEBUG
struct WorkoutPlanView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            WorkoutPlanView(workoutPlan: MockWorkoutData.metric.workoutPlan)
                .mockEnvironment(weightUnit: .metric)
        }
    }
}
#endif
