//
//  BackupAndExportView.swift
//  Iron
//
//  Created by Karim Abou Zeid on 17.09.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import UIKit
import CoreData
import WorkoutDataKit
import os.log

struct BackupAndExportView: View {
    @Environment(\.managedObjectContext) var managedObjectContext
    @EnvironmentObject var settingsStore: SettingsStore
    @EnvironmentObject var exerciseStore: ExerciseStore
    
    @ObservedObject var backupStore = BackupFileStore.shared
    
    @State private var saveAfterChoosing = false
    @State private var choosingFolder = false
    @State private var showExportWorkoutDataSheet = false
    
    @State private var backupError: BackupError?
    private struct BackupError: Identifiable {
         let id = UUID()
         let error: Error?
    }
    
    @State private var activityItems: [Any]?
     
    private func alert(backupError: BackupError) -> Alert {
        let errorMessage = backupError.error?.localizedDescription
        let text = errorMessage.map { Text($0) }
        return Alert(title: Text("Backup Error"), message: text)
    }
    
    private var cloudBackupFooter: some View {
        var strings = ["Choose a private folder in iCloud Drive for cloud backups. On My iPhone stores local copies only. Files syncs iCloud Drive separately."]
        if settingsStore.autoBackup {
            strings.append("Steel tries to back up when you leave the app. Only the latest copy per day is kept. Finish your workout first.")
        }
        if let creationDate = backupStore.lastBackup?.creationDate {
            strings.append("Last backup: " + BackupFileStore.BackupFile.dateFormatter.string(from: creationDate))
        }
        
        return Text(strings.joined(separator: "\n"))
    }
    
    var body: some View {
        Form {
            if FileManager.appGroupIdentifier == nil {
                Section(header: Text("On this iPhone")) {
                    Text("This installation saves workouts locally. The Last Workout widget and Siri records need shared storage. Export a backup before reinstalling.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            if #available(iOS 14, *) {
                NavigationLink("Import CSV", destination: CSVImportView())
            }
            Section(header: Text("Export".uppercased())) {
                Button("Workout Data") {
                    self.showExportWorkoutDataSheet = true
                }
                Button("Backup") {
                    do {
                        os_log("Creating backup data", log: .backup, type: .default)
                        let data = try IronBackup.createBackupData(managedObjectContext: self.managedObjectContext, exerciseStore: self.exerciseStore)
                        
                        let formatter = DateFormatter()
                        formatter.dateFormat = "yyyy-MM-dd"
                        let url = try self.tempFile(data: data, name: "\(formatter.string(from: Date())).ironbackup")
                        
                        self.shareFile(url: url)
                    } catch {
                        os_log("Could not create backup: %@", log: .backup, type: .default, error.localizedDescription)
                        self.backupError = BackupError(error: error)
                    }
                }
            }
            
            Section(header: Text("Backup location"), footer: cloudBackupFooter) {
                Button(action: { self.saveAfterChoosing = false; self.choosingFolder = true }) {
                    HStack {
                        Image(systemName: "folder")
                        Text(backupStore.folderName ?? "Choose Folder in Files")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .disabled(backupStore.saving)
                .sheet(isPresented: $choosingFolder) {
                    BackupFolderPicker { url in
                        self.choosingFolder = false
                        do {
                            try self.backupStore.choose(url)
                            if self.saveAfterChoosing {
                                self.backupStore.create(context: self.managedObjectContext, exercises: self.exerciseStore)
                            }
                        } catch { self.backupError = BackupError(error: error) }
                    }
                }
                if backupStore.folderName != nil {
                    Button("Use Default iCloud Container") { try? self.backupStore.choose(nil) }
                        .disabled(backupStore.saving)
                }
                if let message = backupStore.accessError ?? backupStore.lastFailure {
                    Text(message).font(.footnote).foregroundColor(.orange)
                }
                NavigationLink(destination: RestoreBackupView(backupStore: backupStore)) {
                    Text("Restore")
                }
                Toggle("Auto Backup", isOn: $settingsStore.autoBackup)
                Button(backupStore.saving ? "Saving…" : "Back Up Now") {
                    if self.backupStore.accessError != nil && self.backupStore.folderName == nil {
                        self.saveAfterChoosing = true
                        self.choosingFolder = true
                    } else {
                        self.backupStore.create(context: self.managedObjectContext, exercises: self.exerciseStore)
                    }
                }
                .disabled(backupStore.saving)
            }
        }
        .onAppear(perform: backupStore.fetchBackups)
        .navigationBarTitle("Backup & Export", displayMode: .inline)
        .actionSheet(isPresented: $showExportWorkoutDataSheet) {
            ActionSheet(title: Text("Workout Data"), buttons: [
                .default(Text("CSV"), action: {
                    guard let workouts = self.fetchWorkouts() else { return }
                    do {
                        let data = try TrainingCSV.export(workouts, exercises: self.exerciseStore.exercises)
                        self.shareFile(url: try self.tempFile(data: data, name: "workout_data.csv"))
                    } catch {
                        self.backupError = BackupError(error: error)
                    }
                }),
                .default(Text("JSON"), action: {
                    guard let workouts = self.fetchWorkouts() else { return }
                    
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
                    encoder.dateEncodingStrategy = .iso8601
                    if let exercisesKey = CodingUserInfoKey.exercisesKey {
                        encoder.userInfo[exercisesKey] = ExerciseStore.shared.exercises
                    }
                    
                    guard let data = try? encoder.encode(workouts) else { return }
                    guard let url = try? self.tempFile(data: data, name: "workout_data.json") else { return }
                    self.shareFile(url: url)
                }),
                .default(Text("TXT"), action: {
                    guard let workouts = self.fetchWorkouts() else { return }
                    
                    let text = workouts.compactMap { $0.logText(in: self.exerciseStore.exercises, weightUnit: self.settingsStore.weightUnit) }.joined(separator: "\n\n\n\n\n")
                    
                    guard let data = text.data(using: .utf8) else { return }
                    guard let url = try? self.tempFile(data: data, name: "workout_data.txt") else { return }
                    self.shareFile(url: url)
                }),
                .cancel()
            ])
        }
        .alert(item: $backupError) { backupError in
            self.alert(backupError: backupError)
        }
        .overlay(ActivitySheet(activityItems: $activityItems))
    }
    
    private func fetchWorkouts() -> [Workout]? {
        let request: NSFetchRequest<Workout> = Workout.fetchRequest()
        request.predicate = NSPredicate(format: "\(#keyPath(Workout.isCurrentWorkout)) != %@", NSNumber(booleanLiteral: true))
        request.sortDescriptors = [NSSortDescriptor(keyPath: \Workout.start, ascending: false)]
        return (try? self.managedObjectContext.fetch(request))
    }
    
    private func tempFile(data: Data, name: String) throws -> URL {
        let path = FileManager.default.temporaryDirectory
        let url = path.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
    
    private func shareFile(url: URL) {
        self.activityItems = [url]
    }
}

private struct BackupFolderPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(_ onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(documentTypes: ["public.folder"], in: .open)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

#if DEBUG
struct BackupAndExportView_Previews: PreviewProvider {
    static var previews: some View {
        BackupAndExportView()
            .mockEnvironment(weightUnit: .metric)
    }
}
#endif
