//
//  FeedView.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 19.06.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import CoreData
import Combine
import WorkoutDataKit

struct FeedView : View {
    @EnvironmentObject var settingsStore: SettingsStore
    @Environment(\.managedObjectContext) var context
    @EnvironmentObject var exerciseStore: ExerciseStore
    @ObservedObject private var pinnedChartsStore = PinnedChartsStore.shared
    
    @State private var activeSheet: SheetType?
    
    private enum SheetType: Identifiable {
        case pinnedChartSelector
        case pinnedChartEditor
        
        var id: Self { self }
    }
    
    private func sheetView(type: SheetType) -> AnyView {
        switch type {
        case .pinnedChartSelector:
            return PinnedChartSelectorSheet(exercises: self.exerciseStore.shownExercises) { pinnedChart in
                self.pinnedChartsStore.pinnedCharts.append(pinnedChart)
            }
            .environmentObject(self.pinnedChartsStore)
            .environmentObject(settingsStore)
            .environment(\.managedObjectContext, context)
            .typeErased
        case .pinnedChartEditor:
            return PinnedChartEditSheet()
                .environmentObject(pinnedChartsStore)
                .environmentObject(exerciseStore)
                .typeErased
        }
    }

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { feed }
        } else {
            NavigationView { feed }
                .navigationViewStyle(StackNavigationViewStyle())
        }
    }

    private var feed: some View {
        List {
            if #available(iOS 15, *) {
                NavigationLink(destination: TrainingDashboard()) {
                    Label("Training volume & muscle groups", systemImage: "chart.bar.fill")
                }
            }
            Section {
                ActivityCalendarViewCell()
            }

            Section {
                ActivityWorkoutsPerWeekCell()
            }

            Section {
                ActivitySummaryLast7DaysCell()
            }

            Button(action: {
                activeSheet = .pinnedChartSelector
            }) {
                HStack {
                    Image(systemName: "pin.fill")
                    Text("Pin Chart")
                }
            }

            ForEach(pinnedChartsStore.pinnedCharts, id: \.self) { chart in
                if let exercise = self.exerciseStore.find(with: chart.exerciseUuid) {
                    Section {
                        ExerciseChartViewCell(exercise: exercise, measurementType: chart.measurementType)
                    }
                }
            }


        }
        .listStyleCompat_InsetGroupedListStyle()
        .navigationBarTitle(Text("Feed"))
        .navigationBarItems(trailing: Button("Edit") { activeSheet = .pinnedChartEditor })
        .sheet(item: $activeSheet) { type in
            sheetView(type: type).selectionSheet()
        }
    }
}

private struct PinnedChartEditSheet: View {
    @EnvironmentObject var pinnedChartsStore: PinnedChartsStore
    @EnvironmentObject var exerciseStore: ExerciseStore
    
    @Environment(\.presentationMode) var presentationMode
    
    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "Edit Charts", leading: Button("Close") { self.presentationMode.wrappedValue.dismiss() }, trailing: EmptyView()).padding()
            
            Divider()
            
            List {
                ForEach(pinnedChartsStore.pinnedCharts, id: \.self) { chart in
                    Text((exerciseStore.find(with: chart.exerciseUuid)?.title ?? "Unknown Exercise") + " (\(chart.measurementType.title))")
                }
                .onDelete { offsets in
                    self.pinnedChartsStore.pinnedCharts.remove(atOffsets: offsets)
                }
                .onMove { source, destination in
                    self.pinnedChartsStore.pinnedCharts.move(fromOffsets: source, toOffset: destination)
                }
            }
            .listStyleCompat_InsetGroupedListStyle()
            .placeholder(show: pinnedChartsStore.pinnedCharts.isEmpty,
                         VStack {
                            Spacer()
                            
                            Text("You don't have any charts pinned.")
                                .multilineTextAlignment(.center)
                                .foregroundColor(.secondary)
                                .padding()
                            
                            Spacer()
                         }
            )
        }
        .environment(\.editMode, .constant(.active))
    }
}

private extension WorkoutExerciseChartData.MeasurementType {
    var explanation: String {
        switch self {
        case .workingWeight: return "Heaviest completed working set per workout, excluding warm-ups and drop sets."
        case .oneRM: return "Estimated maximum for a single repetition."
        case .totalWeight: return "Weight multiplied by reps, summed across completed sets."
        case .totalSets: return "Number of completed sets."
        case .totalRepetitions: return "Repetitions across all completed sets."
        }
    }

    var symbol: String {
        switch self {
        case .workingWeight: return "scalemass.fill"
        case .oneRM: return "bolt.fill"
        case .totalWeight: return "sum"
        case .totalSets: return "square.stack.fill"
        case .totalRepetitions: return "repeat"
        }
    }
}

private struct PinnedChartSelectorSheet: View {
    @EnvironmentObject var pinnedChartsStore: PinnedChartsStore
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.managedObjectContext) var context
    let exercises: [Exercise]
    let onSelection: (PinnedChart) -> Void
    @State private var query = ""
    @State private var recent: [Exercise] = []

    private func row(_ exercise: Exercise) -> some View {
        NavigationLink(destination: ChartConfiguration(exercise: exercise) { chart in
            if !pinnedChartsStore.pinnedCharts.contains(chart) {
                onSelection(chart)
            }
            presentationMode.wrappedValue.dismiss()
        }) {
            HStack(spacing: 12) {
                Circle().fill(exercise.muscleGroupColor).frame(width: 10, height: 10)
                Text(exercise.title).selectionLabel()
                if pinnedChartsStore.pinnedCharts.contains(where: { $0.exerciseUuid == exercise.uuid }) {
                    Image(systemName: "pin.fill").foregroundColor(.secondary).accessibility(label: Text("Pinned"))
                }
            }
        }
    }

    private var results: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let groups = ExerciseStore.splitIntoMuscleGroups(exercises: exercises)
        let matches = term.isEmpty ? groups : ExerciseStore.filter(exerciseGroups: groups, using: term)
        return List {
            if term.isEmpty && !recent.isEmpty {
                Section(header: Text("Recent exercises")) {
                    ForEach(recent) { exercise in row(exercise) }
                }
            }
            if matches.isEmpty {
                Text("No exercises found. Try another name.").foregroundColor(.secondary)
            }
            ForEach(matches) { group in
                Section(header: Text(group.title.capitalized)) {
                    ForEach(group.exercises) { exercise in row(exercise) }
                }
            }
        }
        .listStyleCompat_InsetGroupedListStyle()
    }

    @ViewBuilder private var searchableResults: some View {
        if #available(iOS 15, *) {
            results.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
        } else {
            VStack {
                TextField("Search exercises", text: $query).textFieldStyle(RoundedBorderTextFieldStyle()).padding()
                results
            }
        }
    }

    var body: some View {
        NavigationView {
            searchableResults
                .navigationBarTitle("Pin Chart", displayMode: .inline)
                .navigationBarItems(leading: Button("Cancel") { presentationMode.wrappedValue.dismiss() })
                .onAppear {
                    recent = AddExercisesSheet.loadRecentExercises(context: context, exercises: exercises, maxCount: 5)
                }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

private struct ChartConfiguration: View {
    typealias Metric = WorkoutExerciseChartData.MeasurementType
    @EnvironmentObject var pinnedChartsStore: PinnedChartsStore
    let exercise: Exercise
    let onPin: (PinnedChart) -> Void
    @State private var selection: Metric?

    private func chart(_ metric: Metric) -> PinnedChart {
        PinnedChart(exerciseUuid: exercise.uuid, measurementType: metric)
    }

    private func option(_ metric: Metric, current: Metric?) -> some View {
        let pinned = pinnedChartsStore.pinnedCharts.contains(chart(metric))
        return Button(action: { selection = metric }) {
            HStack(spacing: 12) {
                Image(systemName: metric.symbol).frame(width: 26).foregroundColor(exercise.muscleGroupColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric.title).font(.headline)
                    Text(metric.explanation).font(.subheadline).foregroundColor(.secondary)
                }.selectionLabel()
                if pinned {
                    Image(systemName: "pin.fill").foregroundColor(.secondary).accessibility(label: Text("Already pinned"))
                } else if current == metric {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.accentColor)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(pinned)
        .accessibility(addTraits: current == metric ? .isSelected : [])
    }

    var body: some View {
        let current = selection ?? Metric.allCases.first { !pinnedChartsStore.pinnedCharts.contains(chart($0)) }
        List {
            Section(header: Text("Last 3 months")) {
                if let metric = current {
                    ExerciseChartViewCell(exercise: exercise, measurementType: metric)
                } else {
                    Text("All charts for this exercise are already pinned.")
                }
            }
            Section(header: Text("Choose a measurement")) {
                ForEach(Metric.allCases, id: \.self) { metric in
                    option(metric, current: current)
                }
            }
        }
        .listStyleCompat_InsetGroupedListStyle()
        .navigationBarTitle("Preview", displayMode: .inline)
        .navigationBarItems(trailing: Button("Pin") {
            if let metric = current { onPin(chart(metric)) }
        }.disabled(current == nil))
    }
}

#if DEBUG
struct FeedView_Previews : PreviewProvider {
    static var previews: some View {
        Group {
            FeedView()
                .mockEnvironment(weightUnit: .metric)
        }
    }
}
#endif
