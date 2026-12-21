//
//  WorkoutTab.swift
//  Iron
//
//  Created by Karim Abou Zeid on 11.09.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import WorkoutDataKit

struct WorkoutTab: View {
    @State private var finished: Workout?
    @FetchRequest(fetchRequest: Workout.currentWorkoutFetchRequest) var currentWorkouts
    
    private var currentWorkout: Workout? {
        assert(currentWorkouts.count <= 1)
        return currentWorkouts.first
    }
    
    var body: some View {
        ZStack { // ZStack is needed because of a bug where the TabView switches to another Tab (iOS 14.0)
            if let workout = currentWorkout {
                CurrentWorkoutView(workout: workout, onFinished: { finished = $0 })
            } else if let summary = finished, !summary.isDeleted, summary.managedObjectContext != nil {
                NavigationView {
                    WorkoutLog(workout: summary)
                        .navigationBarTitle("Workout complete", displayMode: .inline)
                        .navigationBarItems(trailing: Button("Done") { finished = nil })
                }.navigationViewStyle(StackNavigationViewStyle())
            } else {
                StartWorkoutView()
            }
        }
    }
}

#if DEBUG
struct WorkoutTab_Previews: PreviewProvider {
    static var previews: some View {
        WorkoutTab()
            .mockEnvironment(weightUnit: .metric)
    }
}
#endif
