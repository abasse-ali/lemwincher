import SwiftUI
import UniformTypeIdentifiers

/// « Mes prix » (dans l'onglet Budget) : les prix que j'ai relevés en magasin, et leur évolution.
struct MyPricesContent: View {
    @Environment(AppModel.self) private var model
    @State private var showAddPrice = false
    @State private var showReceipt = false
    @State private var filter = ""

    private var entries: [MyPrice] {
        let all = model.state.myPrices.sorted { $0.date > $1.date }
        let text = filter.trimmed
        guard !text.isEmpty else { return all }
        return all.filter {
            $0.product.name.localizedStandardContains(text) || $0.store.name.localizedStandardContains(text)
        }
    }

    var body: some View {
        let entries = self.entries
        List {
            if model.state.myPrices.isEmpty {
                ContentUnavailableView {
                    Label("Aucun prix relevé", systemImage: "tag")
                } description: {
                    Text("Scannez un produit en magasin, ou photographiez votre ticket pour ajouter tous ses prix d'un coup.")
                } actions: {
                    Button("Noter un prix") { showAddPrice = true }
                        .primaryButton()
                    Button("Scanner un ticket de caisse") { showReceipt = true }
                }
                .listRowBackground(Color.clear)
            } else {
                if filter.trimmed.isEmpty {
                    statsSection
                    changesSection
                }
                Section("Mes relevés") {
                    ForEach(entries) { entry in
                        NavigationLink(value: entry.product) {
                            MyPriceRow(entry: entry)
                        }
                    }
                    .onDelete { offsets in
                        model.deleteMyPrices(ids: Set(offsets.map { entries[$0].id }))
                    }
                    if entries.isEmpty {
                        Text("Aucun relevé pour « \(filter.trimmed) ».")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .startsAtTop()
        .navigationTitle("Mes prix")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Produit ou magasin")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !model.state.myPrices.isEmpty {
                    ShareLink(item: CSVExport(text: Backup.csv(model.state.myPrices)),
                              preview: SharePreview("Mes relevés de prix (CSV)")) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                }
                Menu("Ajouter", systemImage: "plus") {
                    Button("Noter un prix", systemImage: "tag") { showAddPrice = true }
                    Button("Scanner un ticket de caisse", systemImage: "doc.text.viewfinder") { showReceipt = true }
                }
                .accessibilityIdentifier("addPriceMenu")
            }
        }
        .sheet(isPresented: $showAddPrice) { AddPriceView() }
        .sheet(isPresented: $showReceipt) { ReceiptScanView() }
    }

    // MARK: Statistiques

    private var statsSection: some View {
        let prices = model.state.myPrices
        let shared = prices.filter { $0.sharedPriceID != nil }.count
        return Section {
            HStack(spacing: 0) {
                StatTile(value: prices.count, label: "relevés")
                StatTile(value: Set(prices.map(\.product.code)).count, label: "produits")
                StatTile(value: Set(prices.map(\.store.id)).count, label: "magasins")
            }
            .padding(.vertical, 4)
        } footer: {
            if shared > 0 {
                Text("\(shared) partagé\(shared > 1 ? "s" : "") sur Open Prices : vos voisins en profitent aussi.")
            }
        }
    }

    @ViewBuilder
    private var changesSection: some View {
        let changes = PriceEngine.priceChanges(model.state.myPrices).filter { abs($0.percent) >= 0.5 }
        if !changes.isEmpty {
            Section {
                ForEach(changes.prefix(6)) { change in
                    NavigationLink(value: change.product) {
                        PriceChangeRow(change: change)
                    }
                }
            } header: {
                Text("Ce qui a changé")
            } footer: {
                Text("Même produit, même magasin, hors promotions.")
            }
        }
    }
}

/// Fichier CSV partagé (Excel, Numbers, e-mail…).
struct CSVExport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { export in
            Data(export.text.utf8)
        }
        .suggestedFileName("lemwincher-releves.csv")
    }
}

struct StatTile: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(Fmt.count(value)).font(.title2.bold())
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// « Lait · Lidl · 0,99 € → 0,89 € » : en vert quand le prix a baissé.
struct PriceChangeRow: View {
    let change: PriceChange

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: change.product.imageURL, size: 48, name: change.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(change.product.name).lineLimit(2)
                Text(change.storeName)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.price(change.last, change.currency))
                    .font(.headline.monospacedDigit())
                Pill(text: Fmt.percent(change.percent), tone: change.delta < 0 ? .good : .plain)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

struct MyPriceRow: View {
    let entry: MyPrice

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: entry.product.imageURL, size: 48, name: entry.product.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.product.name).lineLimit(2)
                Text(Fmt.join(entry.store.name, Fmt.day(entry.date), entry.source,
                              entry.sharedPriceID == nil ? nil : "partagé"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.price(entry.price, entry.currency))
                    .font(.headline.monospacedDigit())
                if entry.isDiscounted { PromoBadge() }
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
