import SwiftUI

/// iPhone-Tab „Plan“: Redaktionsplan, Ideen-Inbox und die Liste geplanter & veröffentlichter Posts.
struct PlanView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case calendar, ideas, live

        var id: String { rawValue }

        var title: String {
            switch self {
            case .calendar: "Kalender"
            case .ideas: "Ideen"
            case .live: "Live"
            }
        }
    }

    @SceneStorage("plan.segment") private var segment: Segment = .calendar

    var body: some View {
        Group {
            switch segment {
            case .calendar:
                EditorialCalendarView()
            case .ideas:
                IdeasInboxView()
            case .live:
                DraftListView(filter: .live)
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Bereich", selection: $segment) {
                    ForEach(Segment.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }
}
