//
//  RestTimerStore.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 12.08.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import Foundation
import Combine

// to be used in other places
let restTimerDurationFormatter: DateComponentsFormatter = {
    let formatter = DateComponentsFormatter()
    formatter.unitsStyle = .positional
    formatter.allowedUnits = [.minute, .second]
    formatter.zeroFormattingBehavior = .pad
    return formatter
}()

let restTimerCustomTimes: [TimeInterval] = {
    stride(from: 30 as TimeInterval, through: 10*60, by: 5).map { $0 }
}()

final class RestTimerStore: ObservableObject {
    static let shared = RestTimerStore() // singleton

    let objectWillChange = ObservableObjectPublisher()
    
    private let userDefaults: UserDefaults
    
    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
    }
    
    private convenience init() {
        self.init(userDefaults: UserDefaults.standard)
    }
    
    var countUp: Bool {
        get { userDefaults.bool(forKey: "restTimerCountUp") }
        set {
            guard newValue != countUp else { return }
            // Preserve elapsed time when switching a running countdown to a stopwatch.
            let start = newValue && restTimerRemainingTime != nil ? restTimerStart : nil
            setTimer(start: start, duration: nil, mode: newValue)
        }
    }

    var restTimerStart: Date? { userDefaults.restTimerStart }
    var stopwatchStart: Date? { countUp ? restTimerStart : nil }

    var restTimerDuration: TimeInterval? {
        get { countUp ? nil : userDefaults.restTimerDuration }
        set {
            guard !countUp else { return }
            setTimer(start: newValue == nil ? nil : restTimerStart, duration: newValue)
        }
    }

    func start(duration: TimeInterval, now: Date = Date()) {
        setTimer(start: now, duration: countUp ? nil : duration)
    }

    private func setTimer(start: Date?, duration: TimeInterval?, mode: Bool? = nil) {
        objectWillChange.send()
        if let mode = mode { userDefaults.set(mode, forKey: "restTimerCountUp") }
        userDefaults.restTimerStart = start
        userDefaults.restTimerDuration = duration
        if userDefaults === UserDefaults.standard {
            updateNotification()
            updateWatch()
        }
    }

    var recentRestTimes: [TimeInterval] {
        get {
            userDefaults.recentRestTimes
        }
        set {
            self.objectWillChange.send()
            userDefaults.recentRestTimes = newValue
        }
    }
    
    func notifyKeepRestTimerRunningChanged() { // TODO in future somehow subscribe to SettingsStore.shared.keepRestTimerRunning changes
        self.objectWillChange.send()
        updateWatch()
    }
    
    private func updateNotification() {
        NotificationManager.shared.updateRestTimerUpNotificationRequest(remainingTime: self.restTimerRemainingTime, totalTime: self.restTimerDuration)
    }
    
    private func updateWatch() {
        if let uuid = WatchConnectionManager.shared.currentWatchWorkoutUuid {
            WatchConnectionManager.shared.updateWatchWorkoutRestTimer(end: restTimerEnd, keepRunning: SettingsStore.shared.keepRestTimerRunning, uuid: uuid)
        }
    }
}

extension RestTimerStore {
    var restTimerEnd: Date? {
        guard let duration = restTimerDuration else { return nil }
        return restTimerStart?.addingTimeInterval(duration)
    }
    
    var restTimerRemainingTime: TimeInterval? {
        guard let restTimerEnd = restTimerEnd else { return nil }
        let remainingTime = restTimerEnd.timeIntervalSince(Date())
        guard remainingTime >= 0 || SettingsStore.shared.keepRestTimerRunning else { return nil }
        return remainingTime
    }
}

extension RestTimerStore {
    func cancel() {
        setTimer(start: nil, duration: nil)
    }
}
