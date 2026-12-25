import SwiftUI
import UIKit

extension LogLevel {
    var color: Color {
        switch self {
        case .success: return Tone.good.color
        case .info, .warning: return Tone.plain.color
        case .error: return Tone.alert.color
        }
    }
}

/// Réglages › Journal : ce qui s'est passé dans l'app (réussites, alertes, erreurs), à partager pour montrer un problème.
struct LogView: View {
    private let log = AppLog.shared

    @State private var filter: Filter = .all
    @State private var search = ""
    @State private var confirmClear = false
    @State private var copied = false

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Tout"
        case problems = "Problèmes"
        case successes = "Succès"

        var id: String { rawValue }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let entries: [LogEntry]
        var id: Date { day }
    }

    private var filtered: [LogEntry] {
        let text = search.trimmed
        return log.entries.filter { entry in
            switch filter {
            case .all: break
            case .problems: if !entry.level.isProblem { return false }
            case .successes: if entry.level != .success { return false }
            }
            guard !text.isEmpty else { return true }
            return entry.message.localizedCaseInsensitiveContains(text)
                || entry.category.rawValue.localizedCaseInsensitiveContains(text)
                || (entry.details ?? "").localizedCaseInsensitiveContains(text)
        }
    }

    private func groups(_ entries: [LogEntry]) -> [DayGroup] {
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { DayGroup(day: $0, entries: byDay[$0] ?? []) }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Aujourd'hui" }
        if calendar.isDateInYesterday(day) { return "Hier" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Fmt.french))
    }

    private func exportText(_ entries: [LogEntry]? = nil) -> String {
        log.exportText(appVersion: AppLog.appVersion, system: AppLog.systemVersion, device: AppLog.deviceModel,
                       entries: entries)
    }

    var body: some View {
        let entries = filtered
        List {
            Section {
                Picker("Afficher", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("logFilter")
            } footer: {
                Text(summary)
            }

            if entries.isEmpty {
                ContentUnavailableView(filter == .problems ? "Aucun problème" : "Rien à montrer",
                                       systemImage: filter == .problems ? "checkmark.circle" : "list.bullet.rectangle")
                    .listRowBackground(Color.clear)
            }

            ForEach(groups(entries)) { group in
                Section(dayTitle(group.day)) {
                    ForEach(group.entries) { entry in
                        LogRow(entry: entry)
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Chercher dans le journal")
        .navigationTitle("Journal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: exportText(filter == .all && search.trimmed.isEmpty ? nil : entries),
                          subject: Text("Journal Lemwincher")) {
                    Label("Partager le journal", systemImage: "square.and.arrow.up")
                }
                .disabled(entries.isEmpty)
                Menu("Plus", systemImage: "ellipsis") {
                    Button("Copier le journal", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = exportText(filter == .all && search.trimmed.isEmpty ? nil : entries)
                        copied = true
                    }
                    Button("Effacer le journal…", systemImage: "trash", role: .destructive) { confirmClear = true }
                }
            }
        }
        .confirmationDialog("Effacer tout le journal ?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) { log.clear() }
        }
        .alert("Journal copié", isPresented: $copied) {
            Button("OK") {}
        } message: {
            Text("Collez-le dans un message pour montrer ce qui s'est passé.")
        }
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
    }

    private var summary: String {
        let all = log.entries
        let problems = all.filter(\.level.isProblem).count
        return Fmt.join(all.count == 1 ? "1 événement" : "\(all.count) événements",
                        problems == 0 ? "aucun problème" : problems == 1 ? "1 problème" : "\(problems) problèmes")
            + ". Ni votre position ni vos recherches n'y figurent."
    }
}

/// Un événement : icône de gravité, message, partie de l'app et heure ; les détails se déplient.
struct LogRow: View {
    let entry: LogEntry
    @State private var showDetails = false

    var body: some View {
        Button {
            guard entry.details != nil else { return }
            withAnimation(.snappy) { showDetails.toggle() }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: entry.level.symbol)
                    .font(.body)
                    .foregroundStyle(entry.level.color)
                    .frame(width: 22)
                    .accessibilityLabel(entry.level.label)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.message)
                        .font(.subheadline)
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Fmt.join(entry.category.rawValue,
                                  entry.date.formatted(.dateTime.hour().minute().second().locale(Fmt.french)),
                                  entry.count > 1 ? "\(entry.count) fois" : nil))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if showDetails, let details = entry.details {
                        Text(details)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
                if entry.details != nil {
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showDetails ? 180 : 0))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
