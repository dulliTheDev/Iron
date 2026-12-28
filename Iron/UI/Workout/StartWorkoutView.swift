//
//  StartWorkoutView.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 19.07.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import CoreData
import WorkoutDataKit
import os.log

struct StartWorkoutView: View {
    @Environment(\.managedObjectContext) var managedObjectContext
    
    @ObservedObject private var organizer = PlanOrganizer.shared
    
    @State private var planToDelete: WorkoutPlan?
    
    @FetchRequest(fetchRequest: StartWorkoutView.fetchRequest) var allPlans

    static var fetchRequest: NSFetchRequest<WorkoutPlan> {
        let request: NSFetchRequest<WorkoutPlan> = WorkoutPlan.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutPlan.title, ascending: false),
                                   NSSortDescriptor(key: "uuid", ascending: true)]
        return request
    }
    
    var body: some View {
        let plans = PlanRows(Array(allPlans), organizer.layout)
        NavigationView {
            List {
                Section { GymPickerLink(workout: nil) }
                if #available(iOS 15.0, *) {
                    Button {
                        Workout.create(context: self.managedObjectContext).startOrCrash()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Start Workout").font(.headline)
                            Spacer()
                        }
                        .padding(6)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        Workout.create(context: self.managedObjectContext).startOrCrash()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Start Workout").font(.headline)
                            Spacer()
                        }
                        .padding(6)
                    }
                    .foregroundColor(.white)
                    .listRowBackground(Color.accentColor)
                    .listRowInsets(.init(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
                
                ForEach(plans.active) { workoutPlan in
                    Section {
                        WorkoutPlanCell(workoutPlan: workoutPlan, rows: plans)
                        WorkoutPlanRoutines(workoutPlan: workoutPlan)
                            .deleteDisabled(true)
                    }
                }
                .onDelete { offsets in
                    if let index = offsets.first { planToDelete = plans.active[index] }
                }

                Section {
                    Button(action: {
                        self.newWorkoutPlan()
                    }) {
                        HStack {
                            Image(systemName: "plus")
                            Text("New Workout Plan")
                        }
                    }
                }
            }
            .listStyleCompat_InsetGroupedListStyle()
            .navigationBarTitle("Workout")
            .navigationBarItems(trailing: NavigationLink(destination: ManagePlans()) {
                Text("Manage Plans")
            }.disabled(allPlans.isEmpty))
            .alert(item: $planToDelete) { plan in
                Alert(title: Text("Delete \(plan.displayTitle)?"),
                      message: Text("This removes active and archived routines. Archive the plan to keep them."),
                      primaryButton: .destructive(Text("Delete Workout Plan")) {
                          managedObjectContext.delete(plan)
                          managedObjectContext.saveOrCrash()
                      }, secondaryButton: .cancel())
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
    
    private func newWorkoutPlan() {
        _ = WorkoutPlan.create(context: managedObjectContext)
        managedObjectContext.saveOrCrash()
    }
    
}

private struct PlanRows {
    let layout: PlanLayout
    let active: [WorkoutPlan]
    let archived: [WorkoutPlan]

    init(_ plans: [WorkoutPlan], _ saved: PlanLayout) {
        let current = saved.reconciled(with: plans.compactMap { $0.uuid })
        layout = current
        var byID = [UUID: WorkoutPlan]()
        for plan in plans {
            if let id = plan.uuid { byID[id] = plan }
        }
        active = current.order.filter { !current.archived.contains($0) }.compactMap { byID[$0] }
        archived = current.order.filter { current.archived.contains($0) }.compactMap { byID[$0] }
    }

    func move(_ source: IndexSet, to destination: Int) {
        var ids = active.compactMap { $0.uuid }
        ids.move(fromOffsets: source, toOffset: destination)
        var updated = layout
        updated.reorderActive(ids)
        PlanOrganizer.shared.layout = updated
    }

    func setArchived(_ value: Bool, for plan: WorkoutPlan) {
        guard let id = plan.uuid else { return }
        var updated = layout
        if value { updated.archived.insert(id) } else { updated.archived.remove(id) }
        PlanOrganizer.shared.layout = updated
    }
}

private struct ManagePlans: View {
    @ObservedObject private var organizer = PlanOrganizer.shared
    @FetchRequest(fetchRequest: StartWorkoutView.fetchRequest) private var plans

    private func row(_ plan: WorkoutPlan, archived: Bool, rows: PlanRows) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.displayTitle).font(.headline)
                Text("\(plan.orderedRoutines.count) routines").font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Button(archived ? "Restore" : "Archive") { rows.setArchived(!archived, for: plan) }
                .buttonStyle(BorderlessButtonStyle())
                .frame(minHeight: 44)
        }
    }

    var body: some View {
        let rows = PlanRows(Array(plans), organizer.layout)
        List {
            Section(header: Text("Active"), footer: Text("Drag to reorder. Archiving keeps routines and workout history.")) {
                if rows.active.isEmpty { Text("No active plans").foregroundColor(.secondary) }
                ForEach(rows.active) { plan in row(plan, archived: false, rows: rows) }
                    .onMove { rows.move($0, to: $1) }
            }
            if !rows.archived.isEmpty {
                Section(header: Text("Archived")) {
                    ForEach(rows.archived) { plan in row(plan, archived: true, rows: rows) }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .listStyleCompat_InsetGroupedListStyle()
        .navigationBarTitle("Manage Plans", displayMode: .inline)
    }
}

private struct WorkoutPlanCell: View {
    @Environment(\.managedObjectContext) var managedObjectContext
    
    @ObservedObject var workoutPlan: WorkoutPlan
    let rows: PlanRows
    
    var body: some View {
        NavigationLink(destination: WorkoutPlanView(workoutPlan: workoutPlan)) {
            VStack(alignment: .leading) {
                Text(workoutPlan.displayTitle).font(.headline)
            }
            .contextMenu {
                if let index = rows.active.firstIndex(of: workoutPlan) {
                    if index > 0 {
                        Button("Move Up") { rows.move(IndexSet(integer: index), to: index - 1) }
                    }
                    if index + 1 < rows.active.count {
                        Button("Move Down") { rows.move(IndexSet(integer: index), to: index + 2) }
                    }
                }
                Button("Archive Plan") { rows.setArchived(true, for: workoutPlan) }
                Button(action: {
                    _ = self.workoutPlan.duplicate(context: self.managedObjectContext)
                    self.managedObjectContext.saveOrCrash()
                }) {
                    Text("Duplicate")
                    Image(systemName: "doc.on.doc")
                }

            }
        }
    }
}

private struct WorkoutPlanRoutines: View {
    @ObservedObject private var archive = RoutineArchive.shared
    @EnvironmentObject var settingsStore: SettingsStore
    @EnvironmentObject var exerciseStore: ExerciseStore
    
    @Environment(\.managedObjectContext) var managedObjectContext
    
    @ObservedObject var workoutPlan: WorkoutPlan
    
    private var workoutRoutines: [WorkoutRoutine] {
        workoutPlan.orderedRoutines.filter { !archive.contains($0) }
    }
    
    var body: some View {
        ForEach(workoutRoutines) { workoutRoutine in
            Button(action: {
                workoutRoutine.createWorkout(context: self.managedObjectContext).startOrCrash()
            }) {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle.fill").font(.title)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(workoutRoutine.displayTitle).font(.headline).foregroundColor(.primary)
                    Text(workoutRoutine.subtitle(in: self.exerciseStore.exercises))
                        .lineLimit(1)
                        .foregroundColor(.secondary)
                        .font(.caption)
                    }
                    Spacer()
                }.contentShape(Rectangle()).padding(.vertical, 4)
            }
            .contextMenu { RoutineActions(plan: workoutPlan, routine: workoutRoutine) }
        }
    }
}

#if DEBUG
struct StartWorkoutView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            StartWorkoutView()
            
            StartWorkoutView()
                .environment(\.colorScheme, .dark)
            
            StartWorkoutView()
                .previewDevice(.init("iPhone SE"))
            
            StartWorkoutView()
                .previewDevice(.init("iPhone 11 Pro Max"))
        }
        .mockEnvironment(weightUnit: .metric)
    }
}
#endif

struct GymBadge: View {
    let workout: Workout
    @ObservedObject var gyms = GymStore.shared

    var body: some View {
        let id = gyms.layout.gymID(for: workout)
        let other = id != gyms.layout.active
        return HStack(spacing: 4) {
            Image(systemName: "mappin.and.ellipse")
            Text(gyms.layout.name(for: id))
            if other { Text("· Other gym") }
        }
        .font(.caption)
        .foregroundColor(other ? .accentColor : .secondary)
    }
}

struct GymPickerLink: View {
    let workout: Workout?
    @ObservedObject var gyms = GymStore.shared

    var body: some View {
        let id = workout.map { gyms.layout.gymID(for: $0) } ?? gyms.layout.active
        return NavigationLink(destination: GymPicker(workout: workout)) {
            HStack {
                Image(systemName: "mappin.and.ellipse").foregroundColor(.accentColor)
                Text("Gym")
                Spacer()
                Text(gyms.layout.name(for: id)).foregroundColor(.secondary)
            }
        }
    }
}

private struct GymPicker: View {
    let workout: Workout?
    @Environment(\.presentationMode) private var presentation
    @ObservedObject private var gyms = GymStore.shared
    @State private var name = ""
    @State private var editing: UUID?

    init(workout: Workout?) { self.workout = workout }

    private var selected: UUID {
        workout.map { gyms.layout.gymID(for: $0) } ?? gyms.layout.active
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var duplicate: Bool {
        gyms.layout.presets.contains {
            $0.id != editing && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
        }
    }

    private func select(_ id: UUID, in layout: GymLayout) {
        var updated = layout
        if let workout = workout {
            updated.assign(workout, to: id)
        } else {
            updated.active = id
        }
        gyms.layout = updated
        presentation.wrappedValue.dismiss()
    }

    private func save() {
        guard !trimmed.isEmpty, !duplicate else { return }
        var layout = gyms.layout
        if let id = editing, let index = layout.presets.firstIndex(where: { $0.id == id }) {
            layout.presets[index].name = trimmed
            gyms.layout = layout
            editing = nil
            name = ""
        } else {
            let gym = GymPreset(id: UUID(), name: trimmed)
            layout.presets.append(gym)
            select(gym.id, in: layout)
        }
    }

    var body: some View {
        List {
            Section(footer: Text(workout == nil
                ? "Records and weight suggestions are separate for each gym. History shows all gyms."
                : "This changes the gym for this workout only. Records and future suggestions update automatically.")) {
                ForEach(gyms.layout.presets) { gym in
                    HStack {
                        Button(action: { select(gym.id, in: gyms.layout) }) {
                            HStack {
                                Text(gym.name).foregroundColor(.primary)
                                Spacer()
                                if gym.id == selected { Image(systemName: "checkmark") }
                            }
                            .contentShape(Rectangle())
                        }
                        Button(action: { editing = gym.id; name = gym.name }) {
                            Image(systemName: "pencil").frame(width: 44, height: 44)
                        }
                        .accessibility(label: Text("Rename gym"))
                    }
                    .buttonStyle(BorderlessButtonStyle())
                }
            }
            Section(header: Text(editing == nil ? "New gym" : "Rename gym")) {
                TextField("Gym name", text: $name, onCommit: save)
                if duplicate { Text("This name is already in use.").font(.caption).foregroundColor(.secondary) }
                Button(editing == nil ? "Add & select" : "Save", action: save)
                    .disabled(trimmed.isEmpty || duplicate)
                if editing != nil {
                    Button("Cancel") { editing = nil; name = "" }
                }
            }
        }
        .listStyleCompat_InsetGroupedListStyle()
        .navigationBarTitle("Gym", displayMode: .inline)
    }
}
