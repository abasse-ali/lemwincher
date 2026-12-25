import SwiftUI

// MARK: - Apparence commune

/// L'apparence de l'app, la même que celle de « Mes Applis » : les fonds de l'iPhone, des cartes unies et une seule
/// couleur, le vert de Lemwincher (ce qu'on peut toucher, et le moins cher). Le rouge est réservé à ce qui ne va
/// pas : budget dépassé, produit rappelé, erreur, suppression. Les autres couleurs viennent des photos et des logos.
enum Look {
    static let corner: CGFloat = 24
    static let ground = Color(.systemGroupedBackground)
    static let surface = Color(.secondarySystemGroupedBackground)
    static let fill = Color(.tertiarySystemFill)
}

extension Color {
    /// Vert Lemwincher (catalogue d'images : plus lumineux en mode sombre), pour les textes et les icônes.
    static let brand = Color("Brand")
    /// Le même vert, plus soutenu : fond des boutons et des puces choisies, où un texte blanc reste lisible.
    static let brandFill = Color(red: 0.090, green: 0.600, blue: 0.310)
}

/// Le sens d'une couleur.
enum Tone {
    case plain, good, alert

    var color: Color {
        switch self {
        case .plain: return .secondary
        case .good: return .brand
        case .alert: return .red
        }
    }
}

/// Apparence choisie dans les Réglages.
extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Cartes

extension View {
    /// Pose le contenu sur une carte unie, large comme la page.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.surface, in: .rect(cornerRadius: Look.corner))
    }

    /// Ligne de liste sans fond ni marges, pour les cartes.
    func clearListRow(top: CGFloat = 6, bottom: CGFloat = 6) -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
            .listRowSeparator(.hidden)
    }

    /// Page dont le premier élément n'a pas de titre : il se pose juste sous la barre, sans la place prévue pour un titre.
    func startsAtTop() -> some View {
        contentMargins(.top, 8, for: .scrollContent)
    }
}

/// Une carte entière qu'on touche : elle s'enfonce un peu sous le doigt.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Pressed(configuration: configuration)
    }

    private struct Pressed: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .contentShape(.rect)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .animation(.snappy(duration: 0.2), value: configuration.isPressed)
        }
    }
}

extension View {
    /// Un petit bouton se touche sur environ 44 points, sans paraître plus grand.
    func easyToTap(_ margin: CGFloat = 7) -> some View {
        contentShape(Rectangle().inset(by: -margin))
    }
}

/// Une petite icône à toucher dans une ligne.
struct IconButton: View {
    static let width: CGFloat = 26

    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .frame(width: Self.width, height: 30)
                .easyToTap(9)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
    }
}

/// Une croix discrète, mais facile à toucher.
struct CrossButton: View {
    let title: String
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .frame(width: filled ? 30 : 18, height: filled ? 30 : 18)
                .background(filled ? Look.fill : Color.clear, in: .circle)
                .easyToTap(filled ? 7 : 13)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Une action principale en carte : icône verte, titre, une ligne d'explication.
struct ActionCard: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2.weight(.medium))
                .foregroundStyle(Color.brand)
                .frame(height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .card()
    }
}

// MARK: - Textes et étiquettes

/// Icône collée à son texte : dans une liste, un `Label` réserve une large colonne à son icône.
struct InlineLabel: View {
    let text: String
    let systemImage: String
    var spacing: CGFloat

    init(_ text: String, systemImage: String, spacing: CGFloat = 5) {
        self.text = text
        self.systemImage = systemImage
        self.spacing = spacing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            Text(text)
        }
    }
}

/// Petite étiquette : « Promo », « −13 % ».
struct Pill: View {
    let text: String
    var tone: Tone = .plain

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tone == .plain ? Look.fill : tone.color.opacity(0.16), in: .capsule)
            .foregroundStyle(tone.color)
    }
}

/// Icône sur un carré gris arrondi (début d'une ligne).
struct IconTile: View {
    let systemImage: String
    var size: CGFloat = 40
    var tone: Tone = .good

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: size, height: size)
            .background(Look.fill, in: .rect(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

/// Rang dans un classement : le premier est vert.
struct RankDisc: View {
    let rank: Int
    var best = false

    var body: some View {
        Circle()
            .fill(best ? Color.brandFill : Look.fill)
            .frame(width: 26, height: 26)
            // Par-dessus, comme `RemotePhoto` : ce n'est pas le texte de la ligne.
            .overlay {
                Text("\(rank)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(best ? Color.white : Color.secondary)
            }
            // À côté d'un texte sur plusieurs lignes : le rond au milieu de la première.
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
    }
}

/// Ce qui est fait, en une barre.
struct Track: View {
    /// 0…1 (au-delà : pleine).
    let value: Double
    var tone: Tone = .good
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Look.fill)
                Capsule()
                    .fill(tone.color)
                    .frame(width: value <= 0 ? 0 : max(height, proxy.size.width * min(value, 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Rond qui tourne. Celui d'iOS reste invisible quand une liste réutilise sa ligne : on en fait un neuf à chaque fois.
struct Spinner: View {
    @State private var id = UUID()

    var body: some View {
        ZStack { ProgressView().id(id) }
            .onAppear { id = UUID() }
    }
}

/// Quelque chose n'a pas marché : le seul texte d'une page avec du rouge.
struct TroubleLabel: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(text.unbroken)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Un travail en cours empêche d'agir : le dit par-dessus l'écran.
    func busy(_ text: String?) -> some View {
        disabled(text != nil)
            .overlay {
                if let text {
                    VStack(spacing: 14) {
                        Spinner().controlSize(.large)
                        Text(text).font(.subheadline)
                    }
                    .padding(28)
                    .glassEffect(.regular, in: .rect(cornerRadius: Look.corner))
                    .transition(.opacity)
                }
            }
            .animation(.snappy, value: text)
    }
}

// MARK: - Boutons

/// Texte (et icône) centré d'un grand bouton.
struct WideLabel: View {
    let title: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 30)
    }
}

extension View {
    /// Bouton principal d'un écran : plein, vert, sur toute la largeur.
    func primaryButton() -> some View {
        buttonStyle(.glassProminent)
            .tint(Color.brandFill)
            .controlSize(.large)
    }

    /// Bouton secondaire, de la même taille.
    func secondaryButton() -> some View {
        buttonStyle(.glass)
            .controlSize(.large)
    }
}

/// Puce de filtre : verte quand elle est choisie.
struct Chip: View {
    let title: String
    var systemImage: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(selected ? Color.white : Color.brand)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .foregroundStyle(selected ? Color.white : Color.primary)
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(selected ? Color.brandFill : Look.surface, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Bouton d'action d'une fiche : icône au-dessus, texte court en dessous.
struct ActionTileLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3.weight(.medium))
                .foregroundStyle(Color.brand)
                .frame(height: 24)
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .background(Look.surface, in: .rect(cornerRadius: 18))
    }
}

// MARK: - Logo et enseignes

/// Le logo de l'app (le citron), découpé comme sur l'écran d'accueil.
struct BrandLogo: View {
    var size: CGFloat = 96

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Image("Logo")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
            .accessibilityLabel("Lemwincher")
    }
}

/// Initiale d'une enseigne dont le logo manque (« E » pour E.Leclerc).
struct ChainMonogram: View {
    let text: String
    var size: CGFloat = 40

    var body: some View {
        Text(text)
            .font(.system(size: size * (text.count > 1 ? 0.36 : 0.46), weight: .semibold))
            .foregroundStyle(.secondary)
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .background(Look.fill)
            .accessibilityHidden(true)
    }
}

// MARK: - Navigation

/// Espace de noms des transitions « zoom » (une carte de recette s'agrandit jusqu'à la recette).
extension EnvironmentValues {
    @Entry var zoomNamespace: Namespace.ID? = nil
    /// Ouvre une recette dans l'onglet Recettes (après l'avoir créée ou personnalisée) ; nil ailleurs.
    @Entry var openRecipe: ((Recipe) -> Void)? = nil
}

extension View {
    /// Source d'une transition zoom (carte, vignette) quand l'écran en a une.
    @ViewBuilder
    func zoomSource(_ id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Écran ouvert par une transition zoom depuis sa carte.
    @ViewBuilder
    func zoomDestination(_ id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
