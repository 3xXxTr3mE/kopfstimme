import Foundation
import SwiftData
import UserNotifications
import CoreData

/// Lokale Mitteilungen zum Redaktionsplan: „Heute vorgemerkt: <Titel>“ an vorgemerkten Tagen und optional
/// „Sollte jetzt live sein: <Titel>“, wenn ein in WordPress geplanter Post erscheint.
///
/// Die Einstellung gilt je Gerät (UserDefaults, nicht synchronisiert). Geplant wird immer komplett neu:
/// Alle bisherigen Kennungen der App (Präfix `plan-`) fliegen raus, dann kommen höchstens die nächsten 30 Tage
/// wieder rein. Auslöser sind App-Start, Wechsel nach `.active` (Änderungen aus iCloud) und jedes Speichern
/// im ModelContext bzw. ein entfernter Store-Wechsel (CloudKit-Import).
@MainActor
final class PlanReminders: NSObject {
    static let shared = PlanReminders()

    /// Gemeinsames Präfix aller Kennungen – nur diese werden beim Neuplanen entfernt.
    static let identifierPrefix = "plan-"
    /// Wie weit im Voraus geplant wird.
    static let horizonDays = 30
    /// iOS behält höchstens 64 ausstehende Mitteilungen je App – mit Luft nach oben.
    static let maximumRequests = 60
    /// Standard-Uhrzeit: 9:00 Uhr (Minuten seit Mitternacht).
    static let defaultMinutes = 9 * 60

    private var container: ModelContainer?
    private var observers: [NSObjectProtocol] = []
    private var debounceTask: Task<Void, Never>?
    private var runningTask: Task<Void, Never>?
    /// Zuletzt geplanter Stand – gleicher Stand → nichts tun (spart Arbeit bei jedem Autosave).
    private var lastSignature: String?

    // MARK: Einstellungen (je Gerät)

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.planReminders)
    }

    static var publishRemindersEnabled: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.planPublishReminders)
    }

    static var reminderMinutes: Int {
        let stored = UserDefaults.standard.object(forKey: SettingsKey.planReminderMinutes) as? Int
        return min(max(stored ?? defaultMinutes, 0), 24 * 60 - 1)
    }

    // MARK: Start

    /// Einmal beim App-Start aufrufen: merkt sich den Container und beobachtet Speichern und iCloud-Importe.
    func start(container: ModelContainer) {
        guard self.container == nil else { return }
        self.container = container
        // Im Vordergrund sollen Mitteilungen trotzdem als Banner erscheinen.
        UNUserNotificationCenter.current().delegate = self

        let center = NotificationCenter.default
        for name in [ModelContext.didSave, Notification.Name.NSPersistentStoreRemoteChange] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in PlanReminders.shared.setNeedsUpdate() }
            }
            observers.append(observer)
        }
        refresh()
    }

    /// Entprellt neu planen (z. B. nach Autosave oder iCloud-Import).
    func setNeedsUpdate() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            self?.refresh()
        }
    }

    /// Sofort neu planen. `force` = auch bei unverändertem Stand (z. B. nach Änderung der Einstellung).
    func refresh(force: Bool = false) {
        debounceTask?.cancel()
        if force { lastSignature = nil }
        let previous = runningTask
        runningTask = Task { [weak self] in
            // Nacheinander, damit sich zwei Läufe nicht gegenseitig die Kennungen löschen.
            await previous?.value
            await self?.reschedule()
        }
    }

    // MARK: Planen

    private struct Entry: Equatable {
        let identifier: String
        let title: String
        let body: String
        let fireDate: Date
        let components: DateComponents
    }

    private func reschedule() async {
        let enabled = Self.isEnabled && !DemoData.isActive
        let entries = enabled ? collectEntries() : []
        let signature = enabled
            ? entries.map { "\($0.identifier)|\($0.title)|\($0.fireDate.timeIntervalSince1970)" }.joined(separator: "\n")
            : "off"
        guard signature != lastSignature else { return }

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        if !ours.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ours) }

        guard enabled else {
            lastSignature = signature
            return
        }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus != .denied, settings.authorizationStatus != .notDetermined else {
            // Ohne Erlaubnis nichts merken – nach dem Erlauben soll der nächste Lauf wirklich planen.
            lastSignature = nil
            return
        }

        var failed = false
        for entry in entries {
            let content = UNMutableNotificationContent()
            content.title = entry.title
            content.body = entry.body
            content.sound = .default
            content.threadIdentifier = "redaktionsplan"
            let trigger = UNCalendarNotificationTrigger(dateMatching: entry.components, repeats: false)
            let request = UNNotificationRequest(identifier: entry.identifier, content: content, trigger: trigger)
            do {
                try await center.add(request)
            } catch {
                failed = true
            }
        }
        lastSignature = failed ? nil : signature
    }

    /// Sammelt die Mitteilungen der nächsten 30 Tage aus dem Hauptkontext.
    private func collectEntries() -> [Entry] {
        guard let container else { return [] }
        let context = container.mainContext
        let drafts = (try? context.fetch(FetchDescriptor<Draft>(
            predicate: #Predicate { $0.plannedDate != nil || $0.scheduledAt != nil }
        ))) ?? []

        let calendar = Calendar.current
        let now = Date.now
        guard let horizon = calendar.date(byAdding: .day, value: Self.horizonDays, to: now) else { return [] }
        let minutes = Self.reminderMinutes
        let includePublish = Self.publishRemindersEnabled
        var entries: [Entry] = []

        for draft in drafts where !draft.isDeleted {
            let name = draft.displayTitle
            let key = draft.id.uuidString
            switch draft.phase {
            case .published:
                continue
            case .scheduled:
                // In WordPress geplant: optional zur Erscheinungszeit Bescheid geben.
                guard includePublish, let date = draft.scheduledAt, date > now, date <= horizon else { continue }
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                entries.append(Entry(identifier: "\(Self.identifierPrefix)live-\(key)",
                                     title: "Sollte jetzt live sein: \(name)",
                                     body: "Laut Plan erscheint dein Post gerade in WordPress. Schau ruhig mal kurz drüber.",
                                     fireDate: date, components: components))
            default:
                // Nur lokal vorgemerkt: am Tag zur eingestellten Uhrzeit erinnern.
                guard let planned = draft.plannedDate else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: planned)
                components.hour = minutes / 60
                components.minute = minutes % 60
                guard let fireDate = calendar.date(from: components), fireDate > now, fireDate <= horizon else { continue }
                entries.append(Entry(identifier: "\(Self.identifierPrefix)day-\(key)",
                                     title: "Heute vorgemerkt: \(name)",
                                     body: draft.markdown.nonEmpty == nil
                                        ? "Deine Notizen warten – Lust, heute daraus einen Text zu machen?"
                                        : "Dein Text ist für heute eingeplant. Leg los, wenn's passt.",
                                     fireDate: fireDate, components: components))
            }
        }
        entries.sort { $0.fireDate == $1.fireDate ? $0.identifier < $1.identifier : $0.fireDate < $1.fireDate }
        return Array(entries.prefix(Self.maximumRequests))
    }

    // MARK: Erlaubnis

    /// Fragt die Erlaubnis an (nur beim ersten Mal erscheint ein Dialog). `true` = Mitteilungen erlaubt.
    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return true
        }
    }

    /// Hat das Gerät Mitteilungen für Kopfstimme abgelehnt?
    func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}

extension PlanReminders: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
