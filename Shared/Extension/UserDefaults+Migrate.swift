//
//  UserDefaults+Migrate.swift
//  Iron
//
//  Created by Karim Abou Zeid on 06.12.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import Foundation

extension UserDefaults {
    func migrate(to: UserDefaults) {
        let dict = dictionaryRepresentation()
        to.setValuesForKeys(dict)
        dict.keys.forEach { removeObject(forKey: $0) }
    }
}

extension UserDefaults {
    func migrateToAppGroupIfNecessary() {
        guard let groupUserDefaults = UserDefaults.sharedPreferences else { return }
        
        let didMigrateToAppGroups = "didMigrateToAppGroups"
        if !bool(forKey: didMigrateToAppGroups) {
            migrate(to: groupUserDefaults)
            set(true, forKey: didMigrateToAppGroups)
        }
    }
}
