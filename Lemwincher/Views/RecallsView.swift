import SwiftUI

/// Rappels de produits alimentaires récents dans le département (RappelConso).
struct RecallsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""

    private var filtered: [Recall] {
        let q = filter.trimmed
        guard !q.isEmpty else { return model.localRecalls }
        return model.localRecalls.filter { recall in
            recall.title.localizedCaseInsensitiveContains(q)
                || (recall.brand ?? "").localizedCaseInsensitiveContains(q)
                || (recall.subcategory ?? "").localizedCaseInsensitiveContains(q)
        }
    }

    private struct RecalledProduct: Identifiable {
        let product: Product
        let recall: Recall
        var id: String { product.code }
    }

    /// Produits de ma liste, suivis ou consultés qui sont rappelés.
    private var myRecalledProducts: [RecalledProduct] {
        var seen = Set<String>()
        var result: [RecalledProduct] = []
        let products = model.state.shoppingList.map(\.pricedProduct) + model.state.watchlist.map(\.product)
            + model.state.recentProducts
        for product in products where !seen.contains(product.code) {
            seen.insert(product.code)
            if let recall = model.recall(for: product.code) {
                result.append(RecalledProduct(product: product, recall: recall))
            }
        }
        return result
    }

    var body: some View {
        let mine = myRecalledProducts
        let list = filtered
        List {
            if !mine.isEmpty {
                Section("Vos produits concernés") {
                    ForEach(mine) { entry in
                        RecallBanner(recall: entry.recall, productName: entry.product.name)
                    }
                }
            }

            Section {
                if model.recallsLoading && list.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Chargement des rappels…").foregroundStyle(.secondary)
                    }
                }
                if let error = model.recallsError { TroubleLabel(text: error) }
                if !model.recallsLoading && list.isEmpty && model.recallsError == nil {
                    Text(filter.trimmed.isEmpty ? "Aucun rappel ces 30 derniers jours." : "Aucun rappel ne correspond.")
                        .foregroundStyle(.secondary)
                }
                ForEach(list) { recall in
                    NavigationLink {
                        RecallDetailView(recall: recall)
                    } label: {
                        RecallRow(recall: recall)
                    }
                }
            } header: {
                Text(headerText(count: list.count))
            } footer: {
                Text("Un rappel concerne des lots précis : vérifiez le numéro sur l'emballage. Source : RappelConso.")
            }
        }
        .searchable(text: $filter, prompt: "Produit, marque ou rayon")
        .navigationTitle("Rappels de produits")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.refreshRecalls()
            await model.checkRecalls(for: model.state.shoppingList.map(\.pricedProduct.code)
                                     + model.state.watchlist.map(\.id)
                                     + model.state.recentProducts.map(\.code))
        }
        .refreshable { await model.refreshRecalls(force: true) }
    }

    private func headerText(count: Int) -> String {
        let place = model.departmentName ?? "France"
        return "\(place), 30 derniers jours : \(count) rappel\(count > 1 ? "s" : "")"
    }
}

struct RecallRow: View {
    let recall: Recall

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: recall.imageURL, size: 56, name: recall.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(recall.title).lineLimit(2)
                if let reason = recall.reason {
                    Text(reason)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text(Fmt.join(recall.brand, recall.published.map { Fmt.day($0) }))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

struct RecallDetailView: View {
    let recall: Recall

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    ProductThumb(url: recall.imageURL, size: 104, name: recall.title)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recall.title)
                            .font(.title3.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        if let brand = recall.brand {
                            Text(brand).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let published = recall.published {
                            Text("Rappelé le \(published.formatted(.dateTime.day().month(.wide).year().locale(Fmt.french)))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .card()
                .clearListRow(top: 0, bottom: 0)
            }

            if let reason = recall.reason {
                Section {
                    AlertRow(symbol: "exclamationmark.triangle.fill", tone: .alert, title: reason,
                             text: recall.risks ?? "Ne le consommez pas.")
                }
            }

            if !recall.lots.isEmpty {
                Section("Lots concernés") {
                    ForEach(recall.lots, id: \.self) { lot in
                        Text(lot).monospacedDigit()
                    }
                }
            }

            if !recall.advice.isEmpty {
                Section("Que faire ?") {
                    ForEach(recall.advice, id: \.self) { advice in Text(advice) }
                    if let compensation = recall.compensation {
                        LabeledContent("Compensation", value: compensation)
                    }
                }
            }

            if recall.distributors != nil || recall.zone != nil {
                Section("Vendu") {
                    if let distributors = recall.distributors {
                        Text("Chez \(distributors)")
                    }
                    if let zone = recall.zone {
                        Text(zone.replacingOccurrences(of: "|", with: ", "))
                            .foregroundStyle(.secondary)
                            .lineLimit(6)
                    }
                }
            }

            if let page = recall.pageURL.flatMap(URL.init(string:)) {
                Section {
                    Link(destination: page) {
                        Label("Voir la fiche officielle", systemImage: "safari")
                    }
                }
            }
        }
        .startsAtTop()
        .navigationTitle("Rappel")
        .navigationBarTitleDisplayMode(.inline)
    }
}
