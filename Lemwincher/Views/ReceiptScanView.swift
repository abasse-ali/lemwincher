import SwiftUI
import UIKit

/// Ticket de caisse en photo : ses articles et leurs prix, à vérifier puis à ajouter à « Mes prix ».
struct ReceiptScanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showCamera = false
    @State private var processing = false
    @State private var items: [ReceiptItem] = []
    @State private var detectedTotal: Double? = nil
    @State private var storeID = ""
    @State private var date = Date()
    @State private var message: String? = nil
    @State private var storeHint: String? = nil
    @State private var addToBudget = true
    /// Remplacer les achats déjà cochés dans la liste, une fois choisi à la main.
    @State private var replaceChoice: Bool? = nil

    /// Montant du ticket : le total lu, sinon la somme des articles cochés.
    private var receiptAmount: Double { detectedTotal ?? includedTotal }

    private var storeChoices: [Store] { model.storesByDistance() }

    private var selectedStore: Store? { storeChoices.first { $0.id == storeID } }

    private var includedItems: [ReceiptItem] { items.filter(\.include) }

    private var includedTotal: Double {
        includedItems.reduce(0) { $0 + $1.price * Double($1.quantity) }
    }

    /// Achats cochés dans la liste le jour du ticket : il les contient sans doute.
    private var alreadyCounted: [Expense] { BudgetEngine.listPurchases(model.state.expenses, on: date) }

    /// D'office quand ils viennent tous du magasin du ticket.
    private var replacesCounted: Bool {
        replaceChoice ?? alreadyCounted.allSatisfy { purchase in
            selectedStore.map { BudgetEngine.matches(purchase, store: $0) } ?? false
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if items.isEmpty {
                    introSection
                } else {
                    storeSection
                    itemsSection
                    budgetSection
                    Section {
                        Button("Reprendre la photo", systemImage: "camera") { showCamera = true }
                    }
                }
            }
            .navigationTitle("Ticket de caisse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") { save() }
                        .disabled(selectedStore == nil || includedItems.isEmpty)
                }
            }
            .busy(processing ? "Lecture du ticket…" : nil)
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    if let image {
                        Task { await process(image) }
                    }
                }
                .ignoresSafeArea()
            }
            .onAppear {
                if storeID.isEmpty, let here = model.storeAtCurrentPosition() {
                    storeID = here.id
                }
            }
        }
    }

    // MARK: Sections

    private var introSection: some View {
        Section {
            ContentUnavailableView {
                Label("Tous vos prix d'un coup", systemImage: "doc.text.viewfinder")
            } description: {
                Text("Posez le ticket bien à plat, en entier et bien éclairé. Il est lu sur l'iPhone, la photo ne part nulle part.")
            } actions: {
                Button("Photographier le ticket") { showCamera = true }
                    .primaryButton()
                if let message { TroubleLabel(text: message) }
            }
            .listRowBackground(Color.clear)
        }
    }

    private var storeSection: some View {
        Section {
            Picker("Magasin", selection: $storeID) {
                Text("Choisir").tag("")
                ForEach(storeChoices) { store in
                    Text(store.name).tag(store.id)
                }
            }
            .pickerStyle(.navigationLink)
            DatePicker("Date des achats", selection: $date, in: ...Date(), displayedComponents: .date)
        } footer: {
            if let storeHint { Text(storeHint) }
        }
    }

    private var itemsSection: some View {
        Section {
            ForEach($items) { $item in
                ReceiptItemRow(item: $item, currency: model.settings.currency)
            }
            .onDelete { offsets in items.remove(atOffsets: offsets) }
        } header: {
            Text(includedItems.count > 1 ? "\(includedItems.count) articles lus" : "\(includedItems.count) article lu")
        } footer: {
            Text(totalText)
        }
    }

    @ViewBuilder
    private var budgetSection: some View {
        let currency = model.settings.currency
        let counted = alreadyCounted
        let asks = addToBudget && !counted.isEmpty
        Section {
            Toggle("Ajouter \(Fmt.price(receiptAmount, currency)) à mes dépenses", isOn: $addToBudget)
            if asks {
                let articles = counted.reduce(0) { $0 + ($1.itemCount ?? 1) }
                let amount = counted.reduce(0) { $0 + $1.amount }
                Toggle(isOn: Binding(get: { replacesCounted }, set: { replaceChoice = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Remplacer les achats de Ma liste")
                        Text("\(articles) article\(articles > 1 ? "s" : "") ce jour-là, \(Fmt.price(amount, currency))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } footer: {
            if asks {
                Text("À activer s'ils sont sur ce ticket, pour ne pas les compter deux fois.")
            }
        }
    }

    private var totalText: String {
        let currency = model.settings.currency
        var text = "Articles cochés : \(Fmt.price(includedTotal, currency))"
        if let detectedTotal { text += ", total du ticket : \(Fmt.price(detectedTotal, currency))" }
        return text + ". Corrigez les noms si besoin, et décochez ce qui n'est pas un article."
    }

    // MARK: Actions

    @MainActor
    private func process(_ image: UIImage) async {
        processing = true
        message = nil
        let pieces = await TextRecognizer.recognize(image)
        let rows = ReceiptParser.rows(from: pieces)
        let found = ReceiptParser.items(fromRows: rows)
        detectedTotal = ReceiptParser.total(fromRows: rows)
        processing = false
        if found.isEmpty {
            message = "Aucun article reconnu : reprenez la photo de plus près."
            return
        }
        items = found
        // Enseigne écrite en haut du ticket -> magasin le plus proche de cette enseigne.
        if let key = ReceiptParser.chainKey(fromRows: rows),
           let store = storeChoices.first(where: { $0.chainKey == key }) {
            if storeID.isEmpty || selectedStore?.chainKey != key {
                storeID = store.id
            }
            storeHint = "\(Chain.displayName(for: key) ?? key) est écrit sur le ticket : vérifiez le magasin."
        }
    }

    private func save() {
        guard let store = selectedStore else { return }
        for item in includedItems where !item.name.trimmed.isEmpty {
            model.addMyPrice(MyPrice(product: .custom(named: item.name),
                                     store: store,
                                     price: item.price,
                                     currency: model.settings.currency,
                                     date: date))
        }
        if addToBudget && receiptAmount > 0 {
            model.addExpense(Expense(amount: (receiptAmount * 100).rounded() / 100,
                                     date: date,
                                     storeName: store.name,
                                     storeID: store.id,
                                     chainKey: store.chainKey,
                                     category: .groceries,
                                     note: "Ticket de caisse",
                                     itemCount: includedItems.reduce(0) { $0 + $1.quantity }),
                             replacing: replacesCounted ? Set(alreadyCounted.map(\.id)) : [])
        }
        dismiss()
    }
}

struct ReceiptItemRow: View {
    @Binding var item: ReceiptItem
    let currency: String

    var body: some View {
        HStack(spacing: 10) {
            Button {
                item.include.toggle()
            } label: {
                Image(systemName: item.include ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.include ? Color.brand : Color.secondary)
                    .frame(width: 30, height: 36)
                    .easyToTap()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.include ? "Ne pas garder" : "Garder")
            TextField("Nom de l'article", text: $item.name)
                .foregroundStyle(item.include ? Color.primary : Color.secondary)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.price(item.price, currency)).monospacedDigit()
                if item.quantity > 1 {
                    Text("× \(item.quantity)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .fixedSize()
        }
    }
}
