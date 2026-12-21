//
//  ExerciseChartView.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 20.06.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import Charts
import WorkoutDataKit

struct ExerciseChartView : View {
    @EnvironmentObject var settingsStore: SettingsStore
    @Environment(\.isEnabled) var isEnabled
    @FetchRequest private var history: FetchedResults<WorkoutExercise>

    let exercise: Exercise
    let measurementType: WorkoutExerciseChartData.MeasurementType

    init(exercise: Exercise, measurementType: WorkoutExerciseChartData.MeasurementType) {
        self.exercise = exercise
        self.measurementType = measurementType
        let from = WorkoutExerciseChartData.TimeFrame.threeMonths.from
        _history = FetchRequest(fetchRequest: WorkoutExercise.historyFetchRequest(of: exercise.uuid, from: from))
    }

    private var chartData: ChartData {
        let evaluate = WorkoutExerciseChartData.evaluator(
            for: measurementType, weightUnit: settingsStore.weightUnit,
            maxRepetitionsForOneRepMax: settingsStore.maxRepetitionsOneRepMax)
        let entries: [WorkoutExercise]
        if measurementType == .workingWeight {
            // Only one point per session, even when a routine repeats an exercise.
            let groups = Dictionary(grouping: history) { $0.workout?.objectID }
            entries = groups.values.compactMap { group in
                group.max { (evaluate($0) ?? 0) < (evaluate($1) ?? 0) }
            }.sorted { ($0.workout?.start ?? .distantPast) > ($1.workout?.start ?? .distantPast) }
        } else {
            entries = Array(history)
        }
        return WorkoutExerciseChartDataGenerator(workoutExercises: entries, evaluator: evaluate)
            .lineChartData(label: measurementType.title)
    }

    private var xAxisFormatter: AxisValueFormatter {
        WorkoutExerciseChartData.xAxisValueFormatter(for: measurementType, weightUnit: settingsStore.weightUnit)
    }
    
    private var yAxisFormatter: AxisValueFormatter {
        WorkoutExerciseChartData.yAxisValueFormatter(for: measurementType, weightUnit: settingsStore.weightUnit)
    }
    
    private var balloonFormatter: BalloonValueFormatter {
        WorkoutExerciseChartData.ballonValueFormatter(for: measurementType, weightUnit: settingsStore.weightUnit)
    }
    
    var body: some View {
        ChartsLineChartViewRepresentable(chartData: chartData, xAxisValueFormatter: xAxisFormatter, yAxisValueFormatter: yAxisFormatter, balloonValueFormatter: balloonFormatter, preCustomization: { chartView, data in
            chartView.noDataText = measurementType == .workingWeight
                ? "No weighted working sets in the last 3 months."
                : "No data in the last 3 months."
            chartView.isUserInteractionEnabled = isEnabled
            if isEnabled {
                if #available(iOS 14.0, *) {
                    chartView.tintColor = UIColor(exercise.muscleGroupColor)
                } else {
                    chartView.tintColor = .systemBlue
                }
            } else {
                if #available(iOS 14.0, *) {
                    chartView.tintColor = UIColor(.accentColor)
                } else {
                    chartView.tintColor = .systemBlue
                }
            }
        })
    }
}

#if DEBUG
struct ExerciseChartView_Previews : PreviewProvider {
    static var previews: some View {
        ExerciseChartView(exercise: ExerciseStore.shared.exercises.first(where: { $0.everkineticId == 42 })!, measurementType: .oneRM)
            .environmentObject(SettingsStore.mockMetric)
            .environment(\.managedObjectContext, MockWorkoutData.metricRandom.context)
            .previewLayout(.sizeThatFits)
    }
}
#endif
