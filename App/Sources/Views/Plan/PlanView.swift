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
    @Environment(QuickCaptureRouter.self) private var quickCapture
    /// Frisch eingesprochene Idee, die kurz hervorgehoben wird.
    @State private var highlightedIdeaID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Kommentar-Inbox (iPhone: über die Symbolleiste des Plans erreichbar).
    @State private var showsComments = false

    var body: some View {
        Group {
            switch segment {
            case .calendar:
                EditorialCalendarView()
            case .ideas:
                IdeasInboxView(highlightedID: highlightedIdeaID)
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
            // Der Picker bringt sein eigenes Glas mit – sonst doppelter Rand.
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsComments = true
                } label: {
                    Label("Kommentare", systemImage: SidebarSection.comments.symbol)
                }
                .modifier(CommentBadgeModifier())
                .accessibilityLabel("Kommentare")
            }
        }
        .navigationDestination(isPresented: $showsComments) { CommentInboxView() }
        .onAppear {
            // Demo `-demoSection comments`: erst nach dem Aufbau des Stapels pushen (sonst bleibt alles leer).
            if DemoData.section == "comments", !showsComments {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    showsComments = true
                }
            }
            if let demo = DemoData.planSegment.flatMap(Segment.init(rawValue:)) { segment = demo }
        }
        // `initial`: Der Tab wird erst beim ersten Besuch gebaut – dann liegt die Anfrage schon bereit.
        .onChange(of: quickCapture.pendingIdeaHighlight, initial: true) {
            guard let id = quickCapture.consumeIdeaHighlight() else { return }
            segment = .ideas
            highlightedIdeaID = id
            Announcer.announce("Neue Idee gespeichert – sie steht oben in „Ideen“.")
        }
        .task(id: highlightedIdeaID) {
            guard highlightedIdeaID != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { highlightedIdeaID = nil }
        }
    }
}
