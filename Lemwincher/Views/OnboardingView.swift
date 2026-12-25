import SwiftUI

/// Accueil, au premier lancement.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    private let features: [(icon: String, title: String, text: String)] = [
        ("tag", "Le moins cher près de vous", "De vrais prix relevés en magasin, avec la date et la distance."),
        ("cart", "Votre liste, déjà chiffrée", "Le total dans chaque magasin, et où acheter chaque produit."),
        ("eurosign.circle", "Un budget qui tient", "Ce qu'il reste ce mois-ci, et combien par jour."),
        ("fork.knife", "Des recettes pas à pas", "Selon votre liste, sans porc, avec les minuteurs."),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                VStack(spacing: 20) {
                    BrandLogo(size: 88)
                    Text("Bienvenue dans\nLemwincher")
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(features, id: \.title) { feature in
                        HStack(spacing: 18) {
                            Image(systemName: feature.icon)
                                .font(.title)
                                .foregroundStyle(Color.brand)
                                .frame(width: 44)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(feature.title)
                                    .font(.headline)
                                Text(feature.text)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 56)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 16) {
                Text("Votre position sert seulement à trouver les magasins proches. Vos données restent sur cet iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: finish) {
                    WideLabel(title: "Continuer")
                }
                .primaryButton()
                .accessibilityIdentifier("onboardingNext")
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .background(Color(.systemBackground))
        .interactiveDismissDisabled()
    }

    private func finish() {
        model.state.settings.hasSeenOnboarding = true
        if !model.isUITest {
            model.locationManager.request()
        }
    }
}
