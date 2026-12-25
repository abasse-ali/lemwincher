import SwiftUI
import Charts

/// Écrans ouverts depuis l'onglet Budget.
enum BudgetRoute: Hashable {
    case myPrices
}

/// Onglet « Budget » : ce qui reste à dépenser ce mois-ci, les dépenses, et mes relevés de prix.
struct BudgetView: View {
    @Environment(AppModel.self) private var model
    @State private var showAddExpense = false
    @State private var editing: Expense? = nil
    @State private var showReceipt = false
    @State private var showAddPrice = false
    @State private var showBudgetSettings = false
    @State private var showDriveCapture = false
    @State private var showAllTrips = false

    var body: some View {
        let summary = model.budgetSummary
        let currency = model.settings.currency
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 12) {
                        BudgetCard(summary: summary, currency: currency)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("budgetGauge")
                        Button {
                            showAddExpense = true
                        } label: {
                            WideLabel(title: "Ajouter une dépense", systemImage: "plus")
                        }
                        .primaryButton()
                        .accessibilityIdentifier("addExpenseButton")
                    }
                    .clearListRow(top: 0, bottom: 0)
                }

                if let tip = model.savingsTip {
                    Section {
                        AlertRow(symbol: "lightbulb", tone: .good,
                                 title: "Jusqu'à \(Fmt.price(tip.saving, currency)) à gagner",
                                 text: "En faisant ces courses chez \(tip.storeName ?? tip.chainName), dont les prix sont à \(tip.difference) de la moyenne.")
                    }
                }

                if summary.spent > 0 {
                    Section("Au fil du mois") {
                        BudgetChart(summary: summary, currency: currency)
                            .padding(.vertical, 6)
                    }
                }

                expensesSection(summary, currency: currency)
                breakdownSections(summary, currency: currency)
                historySection(currency: currency)

                Section {
                    // Lien « par valeur » : les fiches produit ouvertes depuis Mes prix restent ouvertes
                    // (avec un lien « par vue », la pile revenait en arrière quand la fiche mettait l'app à jour).
                    NavigationLink(value: BudgetRoute.myPrices) {
                        LabeledContent {
                            Text(Fmt.count(model.state.myPrices.count))
                        } label: {
                            Label("Mes relevés de prix", systemImage: "tag")
                        }
                    }
                    .accessibilityIdentifier("myPricesLink")
                }
            }
            .navigationTitle("Budget")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Réglages du budget", systemImage: "slider.horizontal.3") { showBudgetSettings = true }
                    addMenu
                }
            }
            .sheet(isPresented: $showAddExpense) { ExpenseEditor(expense: nil) }
            .sheet(item: $editing) { ExpenseEditor(expense: $0) }
            .sheet(isPresented: $showReceipt) { ReceiptScanView() }
            .sheet(isPresented: $showAddPrice) { AddPriceView() }
            .sheet(isPresented: $showBudgetSettings) { BudgetSettingsView() }
            .sheet(isPresented: $showDriveCapture) { DriveCaptureView(query: "") }
            .appDestinations()
            .navigationDestination(for: BudgetRoute.self) { route in
                switch route {
                case .myPrices: MyPricesContent()
                }
            }
        }
    }

    private var addMenu: some View {
        Menu("Ajouter", systemImage: "plus") {
            Button("Ajouter une dépense", systemImage: "eurosign.circle") { showAddExpense = true }
            Button("Scanner un ticket de caisse", systemImage: "doc.text.viewfinder") { showReceipt = true }
            Button("Noter un prix", systemImage: "tag") { showAddPrice = true }
            Button("Lire les prix d'un site", systemImage: "safari") { showDriveCapture = true }
        }
    }

    // MARK: Sections

    private func expensesSection(_ summary: BudgetSummary, currency: String) -> some View {
        let trips = BudgetEngine.trips(summary.expenses)
        let limit = 8
        return Section {
            if trips.isEmpty {
                Text("Aucune dépense ce mois-ci. Cochez vos articles dans Ma liste, ou scannez votre ticket de caisse.")
                    .foregroundStyle(.secondary)
            }
            ForEach(showAllTrips ? trips : Array(trips.prefix(limit))) { trip in
                if trip.expenses.count == 1 {
                    expenseButton(trip.expenses[0], currency: currency) {
                        ExpenseRow(expense: trip.expenses[0], currency: currency)
                    }
                } else {
                    DisclosureGroup {
                        ForEach(trip.expenses) { expense in
                            expenseButton(expense, currency: currency) {
                                LabeledContent {
                                    Text(Fmt.price(expense.amount, currency)).monospacedDigit()
                                } label: {
                                    Text(expense.note ?? expense.category.label).lineLimit(2)
                                }
                                .font(.subheadline)
                            }
                        }
                    } label: {
                        TripRow(trip: trip, currency: currency)
                    }
                }
            }
            if trips.count > limit && !showAllTrips {
                Button("Voir les \(trips.count) dépenses") {
                    withAnimation(.snappy) { showAllTrips = true }
                }
            }
        } header: {
            Text("Dépenses du mois")
        }
    }

    /// Une dépense : la toucher la modifie, la glisser vers la gauche la supprime.
    private func expenseButton(_ expense: Expense, currency: String, @ViewBuilder label: () -> some View) -> some View {
        Button {
            editing = expense
        } label: {
            label().contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button("Supprimer", systemImage: "trash", role: .destructive) {
                withAnimation(.snappy) { model.deleteExpenses(ids: [expense.id]) }
            }
        }
    }

    @ViewBuilder
    private func breakdownSections(_ summary: BudgetSummary, currency: String) -> some View {
        let byStore = BudgetEngine.shares(summary.expenses) { $0.storeName ?? "Sans magasin" }
        let byCategory = BudgetEngine.shares(summary.expenses) { $0.category.label }
        if byStore.count > 1 {
            Section("Par magasin") {
                ForEach(byStore.prefix(5)) { ShareBar(share: $0, currency: currency) }
            }
        }
        if byCategory.count > 1 {
            Section("Par catégorie") {
                ForEach(byCategory) { ShareBar(share: $0, currency: currency) }
            }
        }
    }

    @ViewBuilder
    private func historySection(currency: String) -> some View {
        let history = BudgetEngine.history(expenses: model.state.expenses,
                                           startDay: model.settings.budgetStartDay,
                                           count: 6)
        if history.filter({ $0.total > 0 }).count >= 2 {
            Section("Mois précédents") {
                BudgetHistoryChart(history: history, budget: model.settings.budgetAmount, currency: currency)
                    .padding(.vertical, 6)
            }
        }
    }
}

// MARK: - Carte du mois

/// Le chiffre qui compte : ce qu'on peut encore dépenser, puis où on en est.
struct BudgetCard: View {
    let summary: BudgetSummary
    let currency: String
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 46

    private var over: Bool { summary.status == .over }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(over ? "Dépensé en trop ce mois-ci" : "À dépenser ce mois-ci")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(Fmt.price(abs(summary.remaining), currency))
                    .font(.system(size: amountSize, weight: .bold))
                    .foregroundStyle(over ? Color.red : Color.primary)
                    .contentTransition(.numericText(value: summary.remaining))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Track(value: summary.fraction, tone: over ? .alert : .good, height: 10)
                .animation(.smooth(duration: 0.6), value: summary.fraction)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Fmt.price(summary.spent, currency)) dépensés sur \(Fmt.price(summary.budget, currency))")
                    .font(.subheadline.weight(.medium))
                Text(days)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let warning = summary.warning(currency: currency) {
                InlineLabel(warning.unbroken, systemImage: "exclamationmark.circle", spacing: 8)
                    .font(.footnote)
                    .foregroundStyle(over ? Color.red : Color.primary)
            }
        }
        .card(padding: 20)
    }

    private var days: String {
        let count = summary.daysLeft == 1 ? "Dernier jour du mois" : "\(summary.daysLeft) jours restants"
        return over ? count : "\(count) · \(Fmt.price(summary.dailyAllowance, currency)) par jour"
    }
}

// MARK: - Graphiques

/// Dépenses cumulées du mois (ligne verte) et rythme prévu pour finir au budget (pointillés).
struct BudgetChart: View {
    let summary: BudgetSummary
    let currency: String
    @State private var touched: Date? = nil

    /// Une date par semaine, sauf trop près du bord droit, où elle serait coupée.
    private var weeks: [Date] {
        stride(from: 0, through: summary.period.days - 5, by: 7).compactMap {
            Calendar.current.date(byAdding: .day, value: $0, to: summary.period.start)
        }
    }

    var body: some View {
        let points = BudgetEngine.cumulative(summary)
        let spent = points.filter { $0.series == BudgetPoint.spent }
        let pace = points.filter { $0.series == BudgetPoint.pace }
        let selected = touched.flatMap { date in spent.last { $0.date <= date } ?? spent.first }
        VStack(alignment: .leading, spacing: 14) {
            caption(selected)
            Chart {
                ForEach(pace) { point in
                    LineMark(x: .value("Jour", point.date), y: .value("Montant", point.amount),
                             series: .value("Courbe", point.series))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .foregroundStyle(Color.secondary)
                }
                ForEach(spent) { point in
                    LineMark(x: .value("Jour", point.date), y: .value("Montant", point.amount),
                             series: .value("Courbe", point.series))
                        .interpolationMethod(.stepEnd)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Color.brand)
                }
                if let selected {
                    RuleMark(x: .value("Jour", selected.date))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                }
                if let end = selected ?? spent.last {
                    PointMark(x: .value("Jour", end.date), y: .value("Montant", end.amount))
                        .symbolSize(70)
                        .foregroundStyle(Color.brand)
                }
            }
            .chartXAxis {
                AxisMarks(values: weeks) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Fmt.french))
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(Fmt.wholePrice(amount, currency))
                        }
                    }
                }
            }
            .chartXSelection(value: $touched)
            .frame(height: 180)
            .accessibilityLabel("Dépenses au fil du mois")

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Capsule().fill(Color.brand).frame(width: 16, height: 3)
                    Text("Dépensé")
                }
                HStack(spacing: 6) {
                    DashedLine().frame(width: 18, height: 2)
                    Text("Rythme prévu")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }

    /// En avance ou en retard sur le rythme prévu ; sous le doigt, le total du jour.
    private func caption(_ selected: BudgetPoint?) -> some View {
        let expected = summary.budget * Double(summary.daysElapsed) / Double(summary.period.days)
        let gap = expected - summary.spent
        let title = selected.map { Fmt.price($0.amount, currency) } ?? Fmt.price(abs(gap), currency)
        let text = selected.map { "dépensés au \($0.date.formatted(.dateTime.day().month(.wide).locale(Fmt.french)))" }
            ?? (gap >= 0 ? "de moins que le rythme prévu" : "de plus que le rythme prévu")
        return VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// Trait en pointillés d'une légende.
struct DashedLine: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: CGPoint(x: 0, y: proxy.size.height / 2))
                path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 2))
            }
            .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        }
    }
}

/// Six derniers mois : le mois en cours en vert, les autres en gris, le budget en pointillés.
struct BudgetHistoryChart: View {
    let history: [PeriodTotal]
    let budget: Double
    let currency: String

    var body: some View {
        let past = history.dropLast().filter { $0.total > 0 }
        let average = past.isEmpty ? 0 : past.reduce(0) { $0 + $1.total } / Double(past.count)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.price(average, currency)).font(.title3.weight(.semibold))
                Text("en moyenne par mois, mois en cours exclu").font(.footnote).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(history) { item in
                    BarMark(x: .value("Mois", month(item)), y: .value("Dépensé", item.total), width: .fixed(24))
                        .cornerRadius(5)
                        .foregroundStyle(item.id == history.last?.id ? Color.brand : Color.secondary.opacity(0.4))
                        .annotation(position: .top, spacing: 4) {
                            if item.total > 0 {
                                Text(Fmt.wholePrice(item.total, currency))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                }
                RuleMark(y: .value("Budget", budget))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .foregroundStyle(Color.secondary)
            }
            .chartYAxis(.hidden)
            .frame(height: 160)
            .accessibilityLabel("Dépenses des six derniers mois")

            HStack(spacing: 6) {
                DashedLine().frame(width: 18, height: 2)
                Text("Budget : \(Fmt.wholePrice(budget, currency))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func month(_ item: PeriodTotal) -> String {
        item.period.start.formatted(.dateTime.month(.abbreviated).locale(Fmt.french))
    }
}

// MARK: - Lignes

struct ExpenseRow: View {
    let expense: Expense
    let currency: String

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemImage: expense.category.icon, tone: .plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.storeName ?? expense.category.label).lineLimit(1)
                Text(Fmt.join(Fmt.day(expense.date), expense.note))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Fmt.price(expense.amount, currency))
                .font(.headline.monospacedDigit())
                .fixedSize()
        }
    }
}

/// Plusieurs achats du même jour dans le même magasin : un seul passage en caisse.
struct TripRow: View {
    let trip: ShoppingTrip
    let currency: String

    var body: some View {
        let first = trip.expenses[0]
        HStack(spacing: 12) {
            IconTile(systemImage: first.category.icon, tone: .plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(first.storeName ?? first.category.label).lineLimit(1)
                Text(Fmt.join(Fmt.day(first.date), "\(trip.expenses.count) achats"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(Fmt.price(trip.total, currency))
                .font(.headline.monospacedDigit())
                .fixedSize()
        }
    }
}

/// Part d'un magasin ou d'une catégorie dans les dépenses du mois.
struct ShareBar: View {
    let share: SpendingShare
    let currency: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(share.name).lineLimit(1)
                Spacer(minLength: 8)
                Text("\(Int((share.fraction * 100).rounded())) %")
                    .foregroundStyle(.secondary)
                Text(Fmt.price(share.total, currency))
                    .fixedSize()
            }
            .font(.subheadline.monospacedDigit())
            Track(value: share.fraction, height: 6)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Saisie d'une dépense

struct ExpenseEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let original: Expense?
    private let prefill: Expense?
    private let initialStoreID: String
    /// Appelé après l'enregistrement (ex. retirer les produits cochés de la liste).
    private let onSaved: (() -> Void)?
    private let clearOptionLabel: String?

    @State private var amountText: String
    @State private var date: Date
    @State private var storeID: String
    @State private var category: ExpenseCategory
    @State private var note: String
    @State private var applyAfterSave = true
    @FocusState private var typing: Bool

    init(expense: Expense?, prefill: Expense? = nil, clearOptionLabel: String? = nil, onSaved: (() -> Void)? = nil) {
        original = expense
        self.prefill = prefill
        self.onSaved = onSaved
        self.clearOptionLabel = clearOptionLabel
        let source = expense ?? prefill
        let amount = source?.amount ?? 0
        _amountText = State(initialValue: amount > 0 ? Fmt.amount(amount) : "")
        _date = State(initialValue: source?.date ?? Date())
        _storeID = State(initialValue: source?.storeID ?? "")
        initialStoreID = source?.storeID ?? ""
        _category = State(initialValue: source?.category ?? .groceries)
        _note = State(initialValue: source?.note ?? "")
    }

    private var amount: Double? {
        let value = Double(amountText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: ""))
        guard let value, value > 0 else { return nil }
        return value
    }

    private var storeChoices: [Store] { model.storesByDistance() }

    /// « Il restera 39,06 € ce mois-ci. » (seulement pour une dépense du mois en cours).
    private var consequence: String? {
        let summary = model.budgetSummary
        guard let amount, original == nil, summary.period.contains(date) else { return nil }
        let left = summary.remaining - amount
        return left >= 0
            ? "Il restera \(Fmt.price(left, model.settings.currency)) ce mois-ci."
            : "Le budget du mois sera dépassé de \(Fmt.price(-left, model.settings.currency))."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("0,00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($typing)
                            .font(.largeTitle.bold())
                            .accessibilityIdentifier("expenseAmount")
                        Text(Fmt.symbol(model.settings.currency))
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    if let consequence { Text(consequence) }
                }

                Section {
                    Picker("Magasin", selection: $storeID) {
                        Text("Aucun").tag("")
                        ForEach(storeChoices) { store in
                            Text(store.name).tag(store.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Picker("Catégorie", selection: $category) {
                        ForEach(ExpenseCategory.allCases) { category in
                            Text(category.label).tag(category)
                        }
                    }
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    TextField("Note (facultatif)", text: $note)
                }

                if let clearOptionLabel {
                    Section {
                        Toggle(clearOptionLabel, isOn: $applyAfterSave)
                    }
                }

                if original != nil {
                    Section {
                        Button("Supprimer cette dépense", role: .destructive) {
                            if let original { model.deleteExpenses(ids: [original.id]) }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Dépense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(amount == nil)
                }
            }
            .onAppear {
                // Nouvelle dépense : on tape le montant tout de suite.
                if original == nil && prefill == nil { typing = true }
            }
        }
    }

    private func save() {
        guard let amount else { return }
        let store = storeChoices.first { $0.id == storeID }
        var expense = original ?? prefill ?? Expense(amount: amount, date: date)
        expense.amount = amount
        expense.date = date
        expense.category = category
        if let store {
            expense.storeID = store.id
            expense.storeName = store.name
            expense.chainKey = store.chainKey
        } else if storeID.isEmpty && !initialStoreID.isEmpty {
            // L'utilisateur a choisi « Aucun » magasin.
            expense.storeID = nil
            expense.storeName = nil
            expense.chainKey = nil
        }
        expense.note = note.nilIfBlank?.trimmed
        if original == nil {
            model.addExpense(expense)
            if applyAfterSave { onSaved?() }
        } else {
            model.updateExpense(expense)
        }
        dismiss()
    }
}

// MARK: - Réglages du budget

struct BudgetSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""

    var body: some View {
        @Bindable var bindable = model
        let currency = model.settings.currency
        NavigationStack {
            Form {
                Section("Budget courses par mois") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        TextField("100", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.largeTitle.bold())
                            .onChange(of: amountText) { _, text in
                                if let value = Double(text.replacingOccurrences(of: ",", with: ".")), value > 0 {
                                    model.state.settings.budgetAmount = value
                                }
                            }
                        Text(Fmt.symbol(currency))
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach([100.0, 150, 200, 300], id: \.self) { value in
                            Button(Fmt.wholePrice(value, currency)) { amountText = Fmt.decimal(value) }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .tint(model.settings.budgetAmount == value ? Color.brand : Color.secondary)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }

                Section {
                    Picker("Le budget repart", selection: $bindable.state.settings.budgetStartDay) {
                        ForEach(1...28, id: \.self) { day in
                            Text(day == 1 ? "le 1er du mois" : "le \(day) du mois").tag(day)
                        }
                    }
                } footer: {
                    Text("Le jour de votre paie, par exemple.")
                }

                Section {
                    Toggle("Me prévenir à 80 % et à 100 %", isOn: $bindable.state.settings.budgetAlerts)
                }
            }
            .navigationTitle("Réglages du budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .onAppear { amountText = Fmt.decimal(model.settings.budgetAmount) }
        }
    }
}
