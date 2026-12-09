import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: App-Icons

/// Alternative App-Icons (iOS/iPadOS). Die Icon-Dateien liegen in `App/Icon/AppIcon<Name>.icon`, abgeleitet in
/// `Design/Icon/Varianten-2026-12/gen.py`, die Vorschaubilder im Asset-Katalog (`IconVorschau…`).
/// Auf dem Mac gibt es keinen dauerhaften Icon-Wechsel zur Laufzeit (`NSApplication.applicationIconImage` gilt nur fürs
/// Dock, solange die App läuft, und verlöre das Liquid-Glass-Icon) – dort bleibt der Wähler ausgeblendet.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard, blau, gruen, bordeaux, graphit, nacht

    var id: String { rawValue }

    /// Name für `setAlternateIconName` (`nil` = Standard-Icon).
    var iconName: String? {
        switch self {
        case .standard: nil
        case .blau: "AppIconBlau"
        case .gruen: "AppIconGruen"
        case .bordeaux: "AppIconBordeaux"
        case .graphit: "AppIconGraphit"
        case .nacht: "AppIconNacht"
        }
    }

    var name: String {
        switch self {
        case .standard: "Tintenbraun"
        case .blau: "Königsblau"
        case .gruen: "Tannengrün"
        case .bordeaux: "Bordeaux"
        case .graphit: "Graphit auf Weiß"
        case .nacht: "Nachtpapier"
        }
    }

    var previewImage: String { "IconVorschau" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    init(iconName: String?) {
        self = Self.allCases.first { $0.iconName == iconName } ?? .standard
    }
}

// MARK: Ansicht

/// Einstellungen → Darstellung: Grund, Akzent und (iOS) App-Icon. Jede Auswahl wirkt sofort in allen Fenstern.
struct AppearanceSettingsSections: View {
    @Bindable private var theme = ThemeStore.shared

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                ForEach(ThemeGround.allCases) { ground in
                    GroundCard(ground: ground, accent: theme.accent, isSelected: theme.ground == ground) {
                        withAnimation(.easeInOut(duration: 0.25)) { theme.ground = ground }
                    }
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("Grund")
        } footer: {
            Text("Hell oder dunkel folgt deinem System.")
        }

        Section {
            AccentPicker(selection: $theme.accent)
                .padding(.vertical, 6)
        } header: {
            Text("Akzent")
        } footer: {
            Text("Für Knöpfe, Links, Claudes Fragen und den Bleistift.")
        }

        #if os(iOS)
        AppIconSection()
        #endif
    }
}

/// Eigene Seite für iOS (aus den Einstellungen verlinkt).
struct AppearanceSettingsView: View {
    var body: some View {
        Form {
            Group {
                AppearanceSettingsSections()
            }
            .paperRow()
        }
        .formStyle(.grouped)
        .paperFormBackground()
        .navigationTitle("Darstellung")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: Grund

/// Vorschaukarte eines Grunds: kleines Blatt mit Titelzeile, Text und Akzentknopf – in seinen eigenen Farben.
private struct GroundCard: View {
    let ground: ThemeGround
    let accent: ThemeAccent
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let colors = ThemeStore.colors(ground: ground, accent: accent)
        Button(action: action) {
            VStack(spacing: 8) {
                sheet(colors)
                HStack(spacing: 4) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Paper.accent)
                    }
                    Text(ground.name)
                        .font(.sans(.subheadline, weight: isSelected ? .bold : .regular))
                        .foregroundStyle(Paper.ink)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grund: \(ground.name)")
        .accessibilityValue(isSelected ? "ausgewählt" : "")
        .accessibilityHint(ground.detail)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func sheet(_ c: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Mein Text")
                .font(.serif(.caption, weight: .bold))
                .foregroundStyle(c.ink)
                .lineLimit(1)
            ForEach([1.0, 0.85, 0.6], id: \.self) { width in
                Capsule().fill(c.inkSecondary.opacity(0.55))
                    .frame(height: 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .scaleEffect(x: width, anchor: .leading)
            }
            Spacer(minLength: 2)
            Text("Weiter")
                .font(.sans(.caption2, weight: .bold))
                .foregroundStyle(c.onAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(c.accent, in: Capsule())
        }
        .padding(8)
        .frame(height: 92)
        .background(c.card, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c.line))
        .padding(7)
        .background(c.ground, in: .rect(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? Paper.accent : Paper.line, lineWidth: isSelected ? 2.5 : 1)
        )
    }
}

// MARK: Akzent

/// Runde Farbtupfer, darunter der Name der Wahl.
private struct AccentPicker: View {
    @Binding var selection: ThemeAccent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                ForEach(ThemeAccent.allCases) { accent in
                    dot(accent)
                        .frame(maxWidth: .infinity)
                }
            }
            Text(selection.name)
                .font(.sans(.subheadline, weight: .medium))
                .foregroundStyle(Paper.inkSecondary)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }

    private func dot(_ accent: ThemeAccent) -> some View {
        // Akzent im aktiven Grund – so zeigt der Tupfer genau die Farbe, die gleich überall steht.
        let colors = ThemeStore.colors(ground: ThemeStore.shared.ground, accent: accent)
        let isSelected = accent == selection
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) { selection = accent }
        } label: {
            ZStack {
                Circle().fill(colors.accent)
                    .frame(width: 34, height: 34)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(colors.onAccent)
                }
            }
            .padding(4)
            .overlay(Circle().strokeBorder(isSelected ? colors.accent : .clear, lineWidth: 2))
            .frame(width: 46, height: 46)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Akzent: \(accent.name)")
        .accessibilityValue(isSelected ? "ausgewählt" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: App-Icon (iOS)

#if os(iOS)
private struct AppIconSection: View {
    @State private var current = AppIconChoice(iconName: UIApplication.shared.alternateIconName)
    @State private var failed = false
    @State private var isChanging = false
    private let columns = [GridItem(.adaptive(minimum: 84), spacing: 14)]

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            Section {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(AppIconChoice.allCases) { choice in
                        tile(choice)
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Text("App-Icon")
            } footer: {
                Text(failed
                     ? "Das hat gerade nicht geklappt – versuch es gleich noch mal."
                     : "iOS bestätigt jeden Wechsel mit einer kurzen Meldung. Das Icon bleibt, bis du es wieder änderst.")
            }
        }
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let isSelected = choice == current
        return Button {
            select(choice)
        } label: {
            VStack(spacing: 6) {
                Image(choice.previewImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .overlay(alignment: .bottomTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Paper.onAccent, Paper.accent)
                                .background(Circle().fill(Paper.card).padding(1))
                                .offset(x: 6, y: 6)
                        }
                    }
                Text(choice.name)
                    .font(.sans(.caption, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(Paper.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("App-Icon: \(choice.name)")
        .accessibilityValue(isSelected ? "ausgewählt" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func select(_ choice: AppIconChoice) {
        // Ein Wechsel nach dem anderen – sonst überholten sich schnelle Folgetipps, und das Häkchen zeigte ein
        // anderes Icon als das echte.
        guard choice != current, !isChanging else { return }
        isChanging = true
        current = choice
        failed = false
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(choice.iconName)
            } catch {
                failed = true
            }
            // Immer den echten Zustand zeigen.
            current = AppIconChoice(iconName: UIApplication.shared.alternateIconName)
            isChanging = false
        }
    }
}
#endif
