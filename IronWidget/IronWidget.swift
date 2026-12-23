//
//  IronWidget.swift
//  IronWidget
//
//  Created by Karim Abou Zeid on 12.10.20.
//  Copyright © 2020 Karim Abou Zeid Software. All rights reserved.
//

import WidgetKit
import SwiftUI
import WorkoutDataKit
import CoreData

struct Provider: TimelineProvider {
    private var lastWorkoutInfo: WorkoutInfo? {
        guard FileManager.appGroupIdentifier != nil else { return nil }
        return WorkoutDataStorage.shared.lastWorkoutInfo
    }

    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), workoutInfo: lastWorkoutInfo)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> ()) {
        completion(Entry(date: Date(), workoutInfo: lastWorkoutInfo))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> ()) {
        let date = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date)!
        let startOfTomorrow = Calendar.current.startOfDay(for: tomorrow)
        
        completion(Timeline(entries: [Entry(date: date, workoutInfo: lastWorkoutInfo)], policy: .after(startOfTomorrow)))
    }
}

private extension WorkoutDataStorage {
    var lastWorkoutInfo: WorkoutInfo? {
        let request: NSFetchRequest<Workout> = Workout.fetchRequest()
        request.predicate = NSPredicate(format: "\(#keyPath(Workout.isCurrentWorkout)) != %@", NSNumber(booleanLiteral: true))
        request.sortDescriptors = [.init(keyPath: \Workout.start, ascending: false)]
        request.propertiesToFetch = ["\(#keyPath(Workout.start))", "\(#keyPath(Workout.end))"]
        request.fetchLimit = 1
        do {
            let workouts = try persistentContainer.viewContext.fetch(request)
            assert(workouts.count <= 1) // the request should only fetch the max
            guard let start = workouts.first?.start, let end = workouts.first?.end else { return nil }
            return WorkoutInfo(start: start, end: end)
        } catch {
            return nil
        }
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let workoutInfo: WorkoutInfo?
}

struct WorkoutInfo {
    let start: Date
    let end: Date
    
    var duration: TimeInterval {
        end.timeIntervalSince(start)
    }
}

struct LastWorkoutWidgetEntryView : View {
    @Environment(\.widgetFamily) var widgetFamily
    @Environment(\.calendar) var calendar
    
    var entry: Provider.Entry
    
    private var daysSinceLastWorkout: Int? {
        guard let workoutInfo = entry.workoutInfo else { return nil }
        return calendar.calendarDays(from: workoutInfo.start, to: entry.date)
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            VStack(alignment: .leading) {
                Spacer()
                
                Text("Activity")
                    .font(.headline)
                    .foregroundColor(.primary)
                
                Spacer()
                
                HStack {
                    VStack(alignment: .leading) {
                        Text("Last Workout")
                            .font(.subheadline)
                            .foregroundColor(Color.white.opacity(0.8))
                        
                        if let days = daysSinceLastWorkout {
                            Text(String(days))
                                .font(.system(.title3, design: .rounded))
                                .foregroundColor(.white)
                                +
                                Text(" ")
                                +
                                Text(days == 1 ? "day" : "days")
                                .font(.system(.body, design: .rounded))
                        } else {
                            Text("-")
                                .font(.system(.title3, design: .rounded))
                        }
                    }
                    .foregroundColor(Color.white.opacity(0.9))
                    .padding(8)
                    
                    Spacer()
                }
                .background(ContainerRelativeShape().fill(Color.accentColor))
            }
            .padding()
        }
    }
}

private extension Calendar {
    func calendarDays(from: Date, to: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: from), to: to).day!
    }
}

struct IronWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.lastWorkout.rawValue, provider: Provider()) { entry in
            LastWorkoutWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Last Workout")
        .description("The number of days since the last workout.")
        .supportedFamilies([.systemSmall])
    }
}

struct IronWidget_Previews: PreviewProvider {
    static let start = Calendar.current.date(byAdding: .day, value: -2, to: Date())!
    static let end = Calendar.current.date(byAdding: .minute, value: 72, to: start)!
    
    static var previews: some View {
        Group {
            LastWorkoutWidgetEntryView(entry: Entry(date: Date(), workoutInfo: nil))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
            
            LastWorkoutWidgetEntryView(entry: Entry(date: Date(), workoutInfo: WorkoutInfo(start: start, end: end)))
                .previewContext(WidgetPreviewContext(family: .systemSmall))

            LastWorkoutWidgetEntryView(entry: Entry(date: Date(), workoutInfo: WorkoutInfo(start: start, end: end)))
                .previewContext(WidgetPreviewContext(family: .systemSmall))
                .environment(\.colorScheme, .dark)
        }
    }
}

import ActivityKit

@main
struct IronWidgets: WidgetBundle {
    var body: some Widget {
        IronWidget()
        if #available(iOSApplicationExtension 16.2, *) {
            WorkoutActivityWidget()
        }
    }
}

@available(iOSApplicationExtension 16.2, *)
struct WorkoutActivityWidget: Widget {
    private typealias State = IronActivity.ContentState
    private let accent = Color(red: 1, green: 0.63, blue: 0.25)

    @ViewBuilder
    private func rest(_ state: State) -> some View {
        if let start = state.stopwatchStart {
            HStack(spacing: 4) {
                Image(systemName: "stopwatch")
                Text(start, style: .timer).frame(width: 65, alignment: .leading)
            }
            .accessibilityLabel("Rest elapsed")
        } else if let end = state.restEnd, end > Date.now {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                Text(timerInterval: min(Date.now, end)...end, countsDown: true)
                    .frame(width: 65, alignment: .leading)
            }
            .accessibilityLabel("Rest remaining")
        }
    }

    private func progress(_ state: State) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if let name = state.nextExercise {
                        Text(name).font(.headline).lineLimit(1)
                        Text(state.nextSet ?? "Next set").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(state.total > 0 ? "All sets complete" : "Ready for your first set")
                            .font(.headline)
                    }
                }
                Spacer(minLength: 0)
                rest(state).font(.headline.monospacedDigit()).foregroundColor(accent)
            }
            if state.total > 0 {
                HStack(spacing: 10) {
                    ProgressView(value: Double(min(state.completed, state.total)), total: Double(state.total))
                        .progressViewStyle(.linear).tint(accent)
                    Text("\(state.completed)/\(state.total) sets")
                        .font(.caption.monospacedDigit()).fixedSize()
                }
            }
        }
        .lineLimit(1)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: IronActivity.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "dumbbell.fill")
                        .foregroundColor(accent)
                        .frame(width: 30, height: 30)
                        .background(accent.opacity(0.16), in: Circle())
                    Text(context.state.workoutTitle ?? "Steel")
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(context.state.start, style: .timer)
                        .font(.headline.monospacedDigit())
                        .multilineTextAlignment(.trailing).frame(width: 90)
                }
                progress(context.state)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .foregroundColor(.white)
            .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.12))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(DeepLink.url(for: .currentWorkout))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Steel", systemImage: "dumbbell.fill").foregroundColor(accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.start, style: .timer)
                        .monospacedDigit().multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    progress(context.state).padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundColor(accent)
            } compactTrailing: {
                if let start = context.state.stopwatchStart {
                    Text(start, style: .timer).monospacedDigit().frame(width: 55).foregroundColor(accent)
                } else {
                    Text("\(context.state.completed)/\(context.state.total)").monospacedDigit()
                }
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundColor(accent)
            }
            .keylineTint(accent)
            .widgetURL(DeepLink.url(for: .currentWorkout))
        }
    }
}
