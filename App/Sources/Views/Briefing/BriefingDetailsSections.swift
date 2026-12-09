import SwiftUI
import KopfstimmeKit

/// Das klassische Briefing (Thema, Stichpunkte, Moment, Stimmung, Länge, Kategorie, Links) – eingeklappt unter
/// „Briefing“. Claude füllt es beim Sortieren, du kannst alles ändern.
struct BriefingDetailsSections: View {
    @Bindable var draft: Draft
    @Binding var isExpanded: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    // „Angaben“ statt „Details“ – „Details“ heißt schon die Seitenleiste mit Titel, Tags & SEO.
                    Label("Angaben", systemImage: "slider.horizontal.3")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if !isExpanded {
                        Text(collapsedSummary)
                            .font(.sans(.callout))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.sans(.footnote, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Angaben")
            .accessibilityValue(isExpanded ? "aufgeklappt" : "zugeklappt")
            .accessibilityHint("Thema, Stichpunkte, Stimmung, Länge, Moment, Links und Kategorie")
        } footer: {
            if !isExpanded {
                Text("Thema, Stichpunkte, Stimmung & Co. – füllt Claude beim Sortieren aus, du kannst alles ändern.")
            }
        }

        if isExpanded {
            topicSection
            notesSection
            momentSection
            moodSection
            frameSection
            linksSection
        }
    }

    private var collapsedSummary: String {
        draft.topic.nonEmpty ?? "Noch leer"
    }

    // MARK: Abschnitte

    private var topicSection: some View {
        Section("Thema") {
            // Mit `prompt` und ohne Label: In der gruppierten Mac-Form würde der erste String sonst zum Zeilenlabel.
            TextField("Thema", text: $draft.topic, prompt: Text("Worüber willst du schreiben?"), axis: .vertical)
                .labelsHidden()
                .font(.sans(.title3, weight: .semibold))
                .lineLimit(1...3)
        }
    }

    private var notesSection: some View {
        Section {
            PlainTextEditor(text: $draft.notes, placeholder: "- Was unbedingt rein muss", minHeight: 110)
                .accessibilityLabel("Stichpunkte")
        } header: {
            Text("Stichpunkte")
        }
    }

    private var momentSection: some View {
        Section {
            PlainTextEditor(text: $draft.personalMoment, placeholder: "Was hat das mit dir gemacht?", minHeight: 70)
                .accessibilityLabel("Was hat das mit dir gemacht?")
        } header: {
            Text("Was hat das mit dir gemacht?")
        } footer: {
            Text("Der persönliche Moment macht den Post zu deinem.")
        }
    }

    private var moodSection: some View {
        Section("Stimmung") {
            MoodChips(selection: $draft.mood)
        }
    }

    private var frameSection: some View {
        Section {
            Picker("Länge", selection: $draft.length) {
                ForEach(TargetLength.allCases) { length in
                    Text(length.label).tag(length)
                }
            }
            #if os(macOS)
            .pickerStyle(.segmented)
            #else
            .pickerStyle(.menu)
            #endif

            Picker("Kategorie", selection: $draft.category) {
                Text("Lass Claude entscheiden").tag(String?.none)
                ForEach(app.categories) { term in
                    Text(term.name).tag(String?.some(term.name))
                }
                if let current = draft.category, !app.categories.contains(where: { $0.name == current }) {
                    Text(current).tag(String?.some(current))
                }
            }
        }
    }

    private var linksSection: some View {
        Section {
            PlainTextEditor(text: $draft.linksText, placeholder: "https://…", minHeight: 50, monospaced: true)
                .autocorrectionDisabled()
                .accessibilityLabel("Links")
        } header: {
            Text("Links")
        } footer: {
            Text("Ein Link pro Zeile – ich lese sie mit. Links in deinen Gedanken findet das Sortieren auch.")
        }
    }
}

/// TextEditor als eine ruhige Fläche in der Formularzeile (ohne zweite weiße Box auf dem Mac), mit Platzhalter.
struct PlainTextEditor: View {
    @Binding var text: String
    var placeholder: String
    var minHeight: CGFloat
    var monospaced = false

    /// Dein eigener Text in der Serife wie im Gedanken-Feld; Links bleiben dicktengleich.
    private var font: Font { monospaced ? .callout.monospaced() : Paper.body() }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(font)
                .scrollContentBackground(.hidden)
                .autohidingTextEditorScrollers()
                .frame(minHeight: minHeight)
            if text.isEmpty {
                Text(placeholder)
                    .font(font)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    #if os(iOS)
                    .padding(.top, 8)
                    #endif
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
