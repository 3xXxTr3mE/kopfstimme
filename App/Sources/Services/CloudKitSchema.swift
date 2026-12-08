#if DEBUG
import Foundation
import CoreData
import SwiftData

/// Legt das CloudKit-Schema (Record-Typen und Felder) in der **Development**-Umgebung an – Apples
/// dokumentierter Weg für SwiftData („Initialize the CloudKit development schema“).
///
/// Nur nötig, wenn sich das Modell ändert: einmal per Xcode auf einem echten Gerät mit iCloud starten,
/// Startargument `-initCloudKitSchema YES`, danach im CloudKit Console „Deploy Schema Changes…“ nach
/// Production. Erst dann synchronisieren TestFlight- und App-Store-Builds (die nutzen Production).
enum CloudKitSchema {
    static let containerID = "iCloud.de.patrickrathjen.kopfstimme"

    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "initCloudKitSchema") }

    /// Läuft gegen einen eigenen, temporären Store – der echte Store der App bleibt unberührt.
    static func initialize() {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(
            for: [Draft.self, DraftAttachment.self, StyleProfile.self]
        ) else {
            print("CloudKitSchema: Modell ließ sich nicht erzeugen")
            return
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "Kopfstimme-SchemaInit.store")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: containerID)
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "Kopfstimme", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError {
            print("CloudKitSchema: Store-Fehler \(loadError)")
            return
        }
        do {
            try container.initializeCloudKitSchema()
            print("CloudKitSchema: Development-Schema angelegt – jetzt im CloudKit Console nach Production deployen.")
        } catch {
            print("CloudKitSchema: \(error)")
        }
        if let store = container.persistentStoreCoordinator.persistentStores.first {
            try? container.persistentStoreCoordinator.remove(store)
        }
        try? FileManager.default.removeItem(at: url)
    }
}
#endif
