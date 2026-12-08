import Foundation
#if os(iOS)
import UIKit
#endif

/// Hält das Gerät wach, solange lange Claude-Schritte laufen (Stil lernen, Schreiben): Ohne das sperrt
/// iOS den Bildschirm, schickt die App in den Hintergrund und die laufende Anfrage reißt ab.
/// Zählt verschachtelte Aufrufe; zusätzlich gibt es eine kurze Hintergrund-Schonfrist, falls du die
/// App doch verlässt.
@MainActor
enum KeepAwake {
    private static var count = 0
    #if os(iOS)
    private static var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    #endif

    static func begin() {
        count += 1
        guard count == 1 else { return }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Kopfstimme arbeitet") {
            // UIKit verlangt das Beenden noch *im* Ablauf-Handler (läuft auf dem Main Thread) – sonst Watchdog-Kill.
            MainActor.assumeIsolated { endBackgroundTask() }
        }
        #endif
    }

    static func end() {
        guard count > 0 else { return }
        count -= 1
        guard count == 0 else { return }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        endBackgroundTask()
        #endif
    }

    #if os(iOS)
    private static func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
    #endif
}
