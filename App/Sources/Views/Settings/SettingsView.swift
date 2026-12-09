import SwiftUI
import SwiftData
import KopfstimmeKit
#if os(iOS)
import UIKit
#endif

/// Einstellungen: Zugänge, Modelle, Schalter, Kosten, Über.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Query private var drafts: [Draft]
    @AppStorage(SettingsKey.styleCheck) private var styleCheck = true
    #if os(macOS)
    /// Demo `-demoSection appearance`: gleich im Reiter „Darstellung“ öffnen.
    @State private var tab = DemoData.section == "appearance" ? "darstellung" : "claude"
    #endif

    var body: some View {
        #if os(macOS)
        // Mac-Konvention: Einstellungsfenster mit Tabs statt eines langen iOS-Formulars.
        TabView(selection: $tab) {
            Tab("Claude", systemImage: "sparkles", value: "claude") {
                settingsForm(height: app.claude == nil ? 400 : 470) {
                    claudeSection
                    modelsSection
                }
            }
            Tab("WordPress", systemImage: "globe", value: "wordpress") {
                settingsForm(height: app.wordpress == nil ? 280 : 560) {
                    wordpressSection
                    if app.wordpress != nil {
                        BlogFeaturesSection()
                    }
                }
            }
            Tab("Deine Stimme", systemImage: "wand.and.sparkles", value: "stimme") {
                NavigationStack {
                    StyleView()
                }
                .frame(width: 600, height: 560)
            }
            Tab("Schreiben", systemImage: "pencil.and.outline", value: "schreiben") {
                settingsForm(height: 340) {
                    writingSection
                    costSection
                }
            }
            Tab("Darstellung", systemImage: "paintpalette", value: "darstellung") {
                settingsForm(height: 470) {
                    AppearanceSettingsSections()
                }
            }
            Tab("Vorlagen", systemImage: "doc.on.doc", value: "vorlagen") {
                NavigationStack {
                    TemplateManagerView()
                }
                .frame(width: 600, height: 480)
            }
            Tab("Erinnerungen", systemImage: "bell", value: "erinnerungen") {
                settingsForm(height: 320) {
                    PlanReminderSection()
                }
            }
            Tab("Info", systemImage: "info.circle", value: "info") {
                settingsForm(height: 220) {
                    aboutSection
                }
            }
        }
        // Höhe je Tab (siehe `settingsForm`) – das Fenster passt sich an, statt leere Fläche zu zeigen.
        .frame(width: 600)
        #else
        Form {
            // Group verteilt den Zeilenhintergrund auf alle Abschnitte – Papierkarten wie in Prüfen/Veröffentlichen.
            Group {
            Section {
                NavigationLink {
                    StyleView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Deine Stimme")
                            Text("Stil-Dossier lesen, anpassen und neu lernen")
                                .font(.sans(.footnote))
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "wand.and.sparkles")
                    }
                }
                NavigationLink {
                    AppearanceSettingsView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Darstellung")
                            Text("\(ThemeStore.shared.ground.name) · \(ThemeStore.shared.accent.name)")
                                .font(.sans(.footnote))
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "paintpalette")
                    }
                }
            }
            claudeSection
            modelsSection
            writingSection
            TemplatesSettingsSection()
            PlanReminderSection()
            wordpressSection
            if app.wordpress != nil {
                BlogFeaturesSection()
            }
            costSection
            aboutSection
            }
            .paperRow()
        }
        .formStyle(.grouped)
        .navigationTitle("Einstellungen")
        #endif
    }

    #if os(macOS)
    private func settingsForm<Content: View>(height: CGFloat,
                                             @ViewBuilder _ content: () -> Content) -> some View {
        Form {
            content()
        }
        .formStyle(.grouped)
        .frame(width: 600, height: height)
    }
    #endif

    // MARK: Abschnitte (iOS und Mac teilen sie)

    private var claudeSection: some View {
        Section {
            ClaudeKeyFields()
            if app.claude != nil {
                Button("Key entfernen", role: .destructive) { app.removeClaudeKey() }
            }
        } header: {
            Text("Claude")
        } footer: {
            Text("Der Key liegt nur in deinem Schlüsselbund. Tipp: Setz dir in der Claude Console ein Ausgabenlimit.")
        }
    }

    private var modelsSection: some View {
        Section {
            LabeledContent("Schreibt", value: ClaudeModel.sonnet.displayName)
            LabeledContent("Prüft & lernt", value: ClaudeModel.opus.displayName)
            LabeledContent("Titel, Tags & SEO", value: ClaudeModel.haiku.displayName)
        } header: {
            Text("Modelle")
        } footer: {
            Text("Fest eingestellt – jedes Modell macht, was es am besten kann.")
        }
    }

    private var writingSection: some View {
        Section {
            Toggle("Stil-Check nach dem Schreiben", isOn: $styleCheck)
        } header: {
            Text("Schreiben")
        } footer: {
            Text("Der Stil-Check lässt Opus den Text gegen deinen Stil prüfen und überarbeiten.")
        }
    }

    private var wordpressSection: some View {
        Section {
            WordPressConnectFields()
        } header: {
            Text("WordPress")
        } footer: {
            Text("Kopfstimme nutzt ein Anwendungspasswort, das du in WordPress unter Benutzer → Profil jederzeit widerrufen kannst.")
        }
    }

    private var costSection: some View {
        Section {
            LabeledContent("Diesen Monat", value: monthlyCost, format: .currency(code: "USD"))
            LabeledContent("Insgesamt", value: totalCost, format: .currency(code: "USD"))
        } header: {
            Text("Kosten")
        } footer: {
            Text("Schätzung aus den Token-Angaben beim Schreiben. Die erste Zeile zählt die gesamten Kosten aller Posts, die du diesen Monat angefasst hast – die genaue Abrechnung steht in der Claude Console.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: appVersion)
            Link(destination: URL(string: "https://github.com/3xXxTr3mE/kopfstimme")!) {
                Label("Quellcode auf GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        } header: {
            Text("Über")
        } footer: {
            Text("Kopfstimme schreibt mit dir – veröffentlicht wird nur, wenn du es sagst.")
        }
    }

    private var monthlyCost: Double {
        drafts
            .filter { Calendar.current.isDate($0.updatedAt, equalTo: .now, toGranularity: .month) }
            .reduce(0) { $0 + $1.costUSD }
    }

    private var totalCost: Double {
        drafts.reduce(0) { $0 + $1.costUSD }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Erinnerungen an vorgemerkte Tage im Redaktionsplan – gilt nur für dieses Gerät.
private struct PlanReminderSection: View {
    @AppStorage(SettingsKey.planReminders) private var isEnabled = false
    @AppStorage(SettingsKey.planReminderMinutes) private var minutes = PlanReminders.defaultMinutes
    @AppStorage(SettingsKey.planPublishReminders) private var publishReminders = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var isDenied = false
    @State private var isAsking = false

    var body: some View {
        Section {
            Toggle("An vorgemerkte Tage erinnern", isOn: toggleBinding)
                .disabled(isAsking)
            if isEnabled {
                DatePicker("Uhrzeit", selection: timeBinding, displayedComponents: .hourAndMinute)
                Toggle("Bescheid geben, wenn ein geplanter Post erscheint", isOn: $publishReminders)
            }
            if isDenied {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Mitteilungen sind für Kopfstimme aus.", systemImage: "bell.slash")
                        .foregroundStyle(.secondary)
                    if let url = Self.notificationSettingsURL {
                        Link("In den Einstellungen erlauben", destination: url)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Erinnerungen")
        } footer: {
            Text("Gilt nur auf diesem Gerät. Du bekommst morgens eine Mitteilung „Heute vorgemerkt: …“ – für die nächsten 30 Tage, Änderungen aus iCloud inklusive.")
        }
        .task { await updateDenied() }
        .onChange(of: scenePhase) { _, phase in
            // Zurück aus den Systemeinstellungen: Erlaubnis neu prüfen.
            if phase == .active { Task { await updateDenied() } }
        }
        .onChange(of: minutes) { PlanReminders.shared.refresh(force: true) }
        .onChange(of: publishReminders) { PlanReminders.shared.refresh(force: true) }
    }

    /// Einschalten fragt erst jetzt nach der Erlaubnis; bei Ablehnung bleibt der Schalter aus.
    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { isEnabled },
            set: { newValue in
                guard newValue else {
                    isEnabled = false
                    PlanReminders.shared.refresh(force: true)
                    return
                }
                isAsking = true
                Task {
                    let granted = await PlanReminders.shared.requestAuthorization()
                    isAsking = false
                    isDenied = !granted
                    isEnabled = granted
                    PlanReminders.shared.refresh(force: true)
                }
            }
        )
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes = (parts.hour ?? 9) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func updateDenied() async {
        isDenied = await PlanReminders.shared.isDenied()
    }

    private static var notificationSettingsURL: URL? {
        #if os(iOS)
        URL(string: UIApplication.openNotificationSettingsURLString)
        #else
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #endif
    }
}

/// Was der Blog per REST annimmt – erkannt, nicht eingestellt. Dazu die Standards fürs Erscheinen.
private struct BlogFeaturesSection: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.publishEmailSubscribers) private var emailSubscribers = true
    @AppStorage(SettingsKey.publishShareMastodon) private var shareOnMastodon = true
    @State private var isChecking = false

    var body: some View {
        Section {
            if let features = app.siteFeatures {
                LabeledContent("SEO-Titel & Beschreibung") {
                    Text(features.seoTarget == .none ? "Nicht beschreibbar" : features.seoTarget.displayName)
                }
                if features.supportsNewsletter {
                    Toggle("Neue Posts an Newsletter-Abonnenten mailen", isOn: $emailSubscribers)
                }
                if features.supportsMastodon {
                    Toggle("Neue Posts auf Mastodon teilen", isOn: $shareOnMastodon)
                }
            } else {
                Text("Noch nicht geprüft").foregroundStyle(.secondary)
            }
            Button {
                isChecking = true
                Task {
                    await app.refreshSiteFeatures()
                    isChecking = false
                }
            } label: {
                HStack {
                    Text("Erneut prüfen")
                    if isChecking {
                        Spacer()
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .disabled(isChecking)
        } header: {
            Text("Blog-Funktionen")
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        guard let features = app.siteFeatures else {
            return "Kopfstimme fragt deinen Blog, welche Felder er annimmt – SEO, Newsletter, Mastodon."
        }
        var lines: [String] = []
        if let plugin = features.unwritableSEOPlugin {
            lines.append("\(plugin) ist installiert, nimmt per REST aber nichts an. Mit dem Mini-Plugin „kopfstimme-seo-fields.php“ in wp-content/mu-plugins klappt’s.")
        } else if features.seoTarget == .none {
            lines.append("Für SEO-Titel und Meta-Beschreibung braucht dein Blog Jetpack SEO, Yoast oder Rank Math.")
        }
        if features.supportsNewsletter || features.supportsMastodon {
            lines.append("Das sind nur die Standards – je Post stellst du es im Detail-Bereich um. Gilt für dieses Gerät.")
        }
        lines.append("Zuletzt geprüft: \(features.checkedAt.formatted(date: .abbreviated, time: .shortened)).")
        return lines.joined(separator: " ")
    }
}

extension View {
    /// Mac: Formulare in breiten Fenstern nicht über die ganze Breite ziehen – der Inhalt bleibt lesbar
    /// schmal und mittig, gescrollt wird trotzdem überall. iOS rückt gruppierte Formulare selbst ein.
    func readableFormWidth(_ maxWidth: CGFloat = 720) -> some View {
        modifier(ReadableFormWidth(maxWidth: maxWidth))
    }
}

private struct ReadableFormWidth: ViewModifier {
    let maxWidth: CGFloat
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .contentMargins(.horizontal, max(0, (width - maxWidth) / 2), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #else
        content
        #endif
    }
}
