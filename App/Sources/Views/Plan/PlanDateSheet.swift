import SwiftUI

/// Tag für eine Idee bzw. einen Entwurf vormerken – rein lokal, WordPress bleibt unberührt.
struct PlanDateSheet: View {
    let title: String
    let initialDate: Date?
    let onConfirm: (Date?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(title: String, initialDate: Date?, onConfirm: @escaping (Date?) -> Void) {
        self.title = title
        self.initialDate = initialDate
        self.onConfirm = onConfirm
        let fallback = PlanCalendar.calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
        // Ein alter Termin in der Vergangenheit startet auf morgen – der Picker erlaubt nur Tage ab heute.
        let start = initialDate.flatMap { PlanCalendar.isPast($0) ? nil : $0 } ?? fallback
        _date = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(title)
                        .font(.sans(.headline))
                        .lineLimit(3)
                }
                Section {
                    DatePicker("Erscheinen am", selection: $date, in: PlanCalendar.calendar.startOfDay(for: .now)...,
                               displayedComponents: [.date])
                        .datePickerStyle(.graphical)
                        // Der Abschnittstitel ist das Label – sonst schiebt es auf dem Mac den Kalender zur Seite.
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .environment(\.locale, PlanCalendar.locale)
                        .environment(\.calendar, PlanCalendar.calendar)
                } header: {
                    Text("Erscheinen am")
                } footer: {
                    Text("Nur für deinen Redaktionsplan – in WordPress ändert sich dadurch nichts.")
                }
                if initialDate != nil {
                    Section {
                        Button("Termin entfernen", role: .destructive) {
                            onConfirm(nil)
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Einplanen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Vormerken") {
                        onConfirm(date)
                        dismiss()
                    }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.large])
        #else
        .frame(minWidth: 380, minHeight: 520)
        .presentationSizing(.form)
        #endif
    }
}
