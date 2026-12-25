import SwiftUI
import UIKit

/// Noter un prix en magasin : on scanne ou on photographie, le magasin est trouvé tout seul, puis on enchaîne.
struct AddPriceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let fixedStore: Store?

    @State private var barcode: String
    @State private var name: String
    @State private var brand: String
    @State private var details: Product?
    @State private var priceText = ""
    @State private var date = Date()
    @State private var isDiscounted = false
    @State private var storeID: String
    @State private var storeAutoDetected = false
    @State private var showScanner = false
    @State private var lookingUp = false
    @State private var photo: UIImage? = nil
    @State private var showCamera = false
    @State private var shareOnOpenPrices = true
    @State private var saving = false
    @State private var shareError: String? = nil
    @State private var continueAfterError = false
    @State private var savedCount = 0
    @State private var reading = false
    @State private var readMessage: String? = nil

    init(product: Product? = nil, store: Store? = nil) {
        fixedStore = store
        let isCustom = product?.isCustom ?? true
        _barcode = State(initialValue: isCustom ? "" : (product?.code ?? ""))
        _name = State(initialValue: (product?.hasDetails ?? false) ? (product?.name ?? "") : "")
        _brand = State(initialValue: product?.brand ?? "")
        _details = State(initialValue: product)
        _storeID = State(initialValue: store?.id ?? "")
    }

    // MARK: Données dérivées

    private var storeChoices: [Store] {
        model.storesByDistance(including: fixedStore)
    }

    private var selectedStore: Store? {
        storeChoices.first { $0.id == storeID }
    }

    private var parsedPrice: Double? {
        let text = priceText
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: " ", with: "")
        guard let value = Double(text), value > 0 else { return nil }
        return value
    }

    private var canSave: Bool {
        parsedPrice != nil && selectedStore != nil && !name.trimmed.isEmpty && !saving
    }

    /// Partage possible : connecté, produit avec code-barres et magasin OpenStreetMap.
    private var shareAvailable: Bool {
        model.account.isLoggedIn && barcode.trimmed.isBarcodeLike && selectedStore?.osmId != nil
    }

    private var willShare: Bool {
        shareAvailable && shareOnOpenPrices && photo != nil
    }

    // MARK: Vue

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Button {
                            showScanner = true
                        } label: {
                            ActionTileLabel(title: "Scanner le produit", systemImage: "barcode.viewfinder")
                        }
                        Button {
                            showCamera = true
                        } label: {
                            ActionTileLabel(title: photo == nil ? "Photo de l'étiquette" : "Reprendre la photo",
                                            systemImage: "camera.viewfinder")
                        }
                    }
                    .buttonStyle(PressStyle())
                    .clearListRow(top: 0, bottom: 0)
                } footer: {
                    if savedCount > 0 {
                        Text("\(savedCount) prix enregistré\(savedCount > 1 ? "s" : ""). Au suivant !")
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        if let image = details?.imageURL {
                            ProductThumb(url: image, size: 48, name: name)
                        }
                        TextField("Nom du produit", text: $name, axis: .vertical)
                            .lineLimit(1...3)
                        if lookingUp { ProgressView() }
                    }
                    TextField("Marque (facultatif)", text: $brand)
                    TextField("Code-barres (facultatif)", text: $barcode)
                        .keyboardType(.numberPad)
                } header: {
                    Text("Produit")
                } footer: {
                    if barcode.trimmed.isEmpty && !name.trimmed.isEmpty {
                        Text("Sans code-barres, redonnez-lui toujours le même nom : c'est ce qui permet de le comparer.")
                    }
                }

                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("0,00", text: $priceText)
                            .keyboardType(.decimalPad)
                            .font(.largeTitle.bold())
                        if reading { ProgressView() }
                        Text(Fmt.symbol(model.settings.currency))
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    Toggle("En promotion", isOn: $isDiscounted)
                } header: {
                    Text("Prix")
                } footer: {
                    if let readMessage { Text(readMessage) }
                }

                Section {
                    if storeChoices.isEmpty {
                        Text("Aucun magasin connu : ouvrez d'abord l'onglet « Autour de moi ».")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Magasin", selection: $storeID) {
                            Text("Choisir").tag("")
                            ForEach(storeChoices) { store in
                                Text(storeLabel(store)).tag(store.id)
                            }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                } footer: {
                    if storeAutoDetected && selectedStore != nil {
                        Text("Choisi d'après votre position.")
                    }
                }

                if model.account.isLoggedIn {
                    Section {
                        Toggle("Partager sur Open Prices", isOn: $shareOnOpenPrices)
                            .disabled(!shareAvailable)
                    } footer: {
                        Text(shareHint)
                    }
                }

                Section {
                    Button {
                        save(continueAfter: true)
                    } label: {
                        WideLabel(title: "Enregistrer et passer au suivant")
                    }
                    .primaryButton()
                    .disabled(!canSave)
                    .clearListRow(top: 0, bottom: 0)
                }
            }
            .navigationTitle("Noter un prix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(savedCount > 0 ? "Terminer" : "Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save(continueAfter: false) }
                        .disabled(!canSave)
                }
            }
            .busy(saving ? "Envoi à Open Prices…" : nil)
            .sheet(isPresented: $showScanner) {
                BarcodeScannerSheet { code in
                    barcode = code
                    showScanner = false
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    if let image {
                        photo = image
                        Task { await readTag(image) }
                    }
                }
                .ignoresSafeArea()
            }
            .alert("Prix enregistré, mais pas partagé", isPresented: Binding(
                get: { shareError != nil },
                set: { if !$0 { shareError = nil } }
            )) {
                Button("OK") { finish(continueAfter: continueAfterError) }
            } message: {
                Text(shareError ?? "")
            }
            .onAppear(perform: detectStore)
            .task(id: barcode) { await lookupProduct() }
        }
    }

    /// Ce qu'il manque pour partager, ou ce que ça change.
    private var shareHint: String {
        if !shareAvailable { return "Il faut un code-barres et un magasin de la carte." }
        if photo == nil && shareOnOpenPrices { return "Photographiez l'étiquette : Open Prices la demande comme preuve du prix." }
        return "Votre prix sera visible par tous près de chez vous."
    }

    private func storeLabel(_ store: Store) -> String {
        let reference = model.locationManager.location ?? model.referenceLocation
        guard let distance = store.distance(from: reference) else { return store.name }
        return "\(store.name) · \(Fmt.distance(distance))"
    }

    // MARK: Actions

    /// Choisit automatiquement le magasin où l'on se trouve.
    private func detectStore() {
        guard fixedStore == nil, storeID.isEmpty, let here = model.storeAtCurrentPosition() else { return }
        storeID = here.id
        storeAutoDetected = true
    }

    /// Remplit nom / marque / photo / contenance à partir du code-barres.
    private func lookupProduct() async {
        let code = barcode.trimmed
        guard code.isBarcodeLike else { return }
        if let details, details.code == code, details.hasDetails {
            if name.trimmed.isEmpty { name = details.name }
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        if Task.isCancelled { return }
        lookingUp = true
        let found = await ProductLookup.lookup(code: code)
        lookingUp = false
        guard !Task.isCancelled, let found else { return }
        details = found
        if name.trimmed.isEmpty { name = found.name }
        if brand.trimmed.isEmpty { brand = found.brand ?? "" }
    }

    /// Lit le prix (et le code-barres) sur la photo de l'étiquette.
    @MainActor
    private func readTag(_ image: UIImage) async {
        reading = true
        async let textTask = TextRecognizer.recognize(image)
        async let codesTask = TextRecognizer.barcodes(image)
        let pieces = await textTask
        let codes = await codesTask
        reading = false

        var found: [String] = []
        if let price = PriceTagParser.bestPrice(in: pieces) {
            priceText = Fmt.amount(price)
            found.append("prix \(Fmt.price(price, model.settings.currency))")
        }
        if barcode.trimmed.isEmpty, let code = codes.first ?? PriceTagParser.barcode(in: pieces) {
            barcode = code
            found.append("code-barres")
        }
        readMessage = found.isEmpty
            ? "Prix illisible sur la photo : tapez-le."
            : "Lu sur l'étiquette : " + found.joined(separator: " et ") + ". Vérifiez avant d'enregistrer."
    }

    private func makeProduct() -> Product {
        let productName = name.trimmed
        let code = barcode.trimmed
        guard !code.isEmpty else {
            var custom = Product.custom(named: productName)
            custom.brand = brand.nilIfBlank?.trimmed
            return custom
        }
        var product = Product(code: code, name: productName)
        product.brand = brand.nilIfBlank?.trimmed
        if let details, details.code == code {
            product.imageURL = details.imageURL
            product.quantity = details.quantity
            product.unitQuantity = details.unitQuantity
            product.unitName = details.unitName
            product.categories = details.categories
        }
        return product
    }

    private func save(continueAfter: Bool) {
        guard let price = parsedPrice, let store = selectedStore else { return }
        let entry = MyPrice(product: makeProduct(),
                            store: store,
                            price: price,
                            currency: model.settings.currency,
                            date: date,
                            isDiscounted: isDiscounted)
        model.addMyPrice(entry)

        guard willShare, let photo else {
            finish(continueAfter: continueAfter)
            return
        }
        saving = true
        Task {
            do {
                let priceID = try await model.account.share(entry, photo: photo)
                model.markShared(entry.id, priceID: priceID)
                saving = false
                finish(continueAfter: continueAfter)
            } catch {
                saving = false
                continueAfterError = continueAfter
                shareError = error.localizedDescription
            }
        }
    }

    private func finish(continueAfter: Bool) {
        guard continueAfter else {
            dismiss()
            return
        }
        // Mode « à la chaîne » : on garde le magasin et la date, on vide le produit et on rouvre le scanner.
        savedCount += 1
        barcode = ""
        name = ""
        brand = ""
        details = nil
        priceText = ""
        isDiscounted = false
        photo = nil
        readMessage = nil
        showScanner = true
    }
}
