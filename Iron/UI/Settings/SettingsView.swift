//
//  SettingsView.swift
//  Sunrise Fit
//
//  Created by Karim Abou Zeid on 11.07.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI
import MessageUI

struct SettingsView : View {
    @EnvironmentObject var settingsStore: SettingsStore
    
    private func settingsLabel(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundColor(.accentColor).frame(width: 24)
            Text(title)
        }.padding(.vertical, 4)
    }

    private var mainSection: some View {
        Section {
            NavigationLink(destination: GeneralSettingsView(), isActive: $generalSelected) {
                settingsLabel("General", icon: "slider.horizontal.3")
            }
            
            if HealthSettingsView.isSupported {
                NavigationLink(destination: HealthSettingsView()) {
                    settingsLabel("Apple Health", icon: "heart.fill")
                }
            }
            
            if WatchSettingsView.isSupported {
                NavigationLink(destination: WatchSettingsView()) {
                    settingsLabel("Apple Watch", icon: "clock")
                }
            }
            
            NavigationLink(destination: BackupAndExportView()) {
                settingsLabel("Backup & Export", icon: "icloud.and.arrow.up")
            }
        }
    }
    
    @State private var showSupportMailAlert = false // if mail client is not configured
    private var aboutRatingAndSupportSection: some View {
        Section {
            NavigationLink(destination: AboutView()) {
                settingsLabel("About", icon: "info.circle")
            }

            Button(action: {
                guard let writeReviewURL = URL(string: "https://itunes.apple.com/app/id1479893244?action=write-review") else { return }
                UIApplication.shared.open(writeReviewURL)
            }) {
                HStack {
                    Text("Rate the original Iron app")
                    Spacer()
                    Image(systemName: "star")
                }
            }
            
            Button(action: {
                guard MFMailComposeViewController.canSendMail() else {
                    self.showSupportMailAlert = true // fallback
                    return
                }
                
                let mail = MFMailComposeViewController()
                mail.mailComposeDelegate = MailCloseDelegate.shared
                mail.setToRecipients(["iron@ka.codes"])
                
                // TODO: replace this hack with a proper way to retreive the rootViewController
                guard let rootVC = UIApplication.shared.activeSceneKeyWindow?.rootViewController else { return }
                rootVC.present(mail, animated: true)
            }) {
                HStack {
                    Text("Send Feedback")
                    Spacer()
                    Image(systemName: "paperplane")
                }
            }
            .alert(isPresented: $showSupportMailAlert) {
                Alert(title: Text("Support E-Mail"), message: Text("iron@ka.codes"))
            }
        }
    }
    
    #if DEBUG
    private var developerSettings: some View {
        Section {
            NavigationLink(destination: DeveloperSettings()) {
                Text("Developer")
            }
        }
    }
    #endif

    var body: some View {
        NavigationView {
            Form {
                mainSection
                
                aboutRatingAndSupportSection

                #if DEBUG
                developerSettings
                #endif
            }
            .navigationBarTitle(Text("Settings"))
        }
        .padding(.leading, UIDevice.current.userInterfaceIdiom == .pad ? 1 : 0) // hack that makes the master view show on iPad on portrait mode
    }
    
    // select the general tab by default on iPad
    @State private var generalSelected = UIDevice.current.userInterfaceIdiom == .pad ? true : false
}

// hack because we can't store it in the View
private class MailCloseDelegate: NSObject, MFMailComposeViewControllerDelegate {
    static let shared = MailCloseDelegate()
    
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
        controller.dismiss(animated: true)
    }
}

#if DEBUG
struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .mockEnvironment(weightUnit: .metric)
    }
}
#endif
