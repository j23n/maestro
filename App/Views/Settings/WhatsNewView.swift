import SwiftUI

/// What each pack release added to the library, newest first (HANDOFF.md 3.5).
struct WhatsNewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.releases) { item in
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        if !item.release.note.isEmpty { Text(item.release.note) }
                        ForEach(item.titles, id: \.self) { title in
                            Text(target: title)
                                .font(.system(.subheadline, design: .serif))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    HStack {
                        SectionLabel(item.pack.title)
                        Spacer()
                        if let day = item.release.day() {
                            Text(day, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .plainPage()
        .navigationTitle("What's new")
        .overlay {
            if model.releases.isEmpty {
                EmptyState(title: "Nothing released yet", message: "New texts are listed here when they come out.",
                           systemImage: "books.vertical")
            }
        }
    }
}
