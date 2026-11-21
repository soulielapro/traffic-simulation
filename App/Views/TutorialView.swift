import SwiftUI

/// Keys of the help screens in UserDefaults.
enum HelpKeys {
    /// True once the tutorial has been shown (it opens by itself at the first launch only).
    static let tutorialSeen = "tutorialSeen"
}

/// One page of the tutorial.
struct TutorialPage: Sendable {
    let title: String
    let text: String
    /// A piece of map drawn as in the game, or nil to show `symbol` instead.
    let picture: LegendPicture?
    let symbol: String
    /// Shows a finger over the picture, for the pages about gestures.
    var showsFinger = false

    static let all: [TutorialPage] = [
        TutorialPage(
            title: "Relie les maisons",
            text: "Les voitures partent des maisons et vont se garer dans la destination de la même couleur. Trace une route de la maison jusqu'à l'entrée de la destination, côté parking.",
            picture: .tutorialConnect,
            symbol: "house.fill"
        ),
        TutorialPage(
            title: "Surveille les pins",
            text: "Chaque pin blanc sur le toit d'une destination est une demande qui attend une voiture ; il n'a plus qu'un contour quand une voiture part. À 8 pins blancs, un grand repère rouge s'affiche et un anneau se referme : relie plus de maisons ou dégage les bouchons avant qu'il ne se ferme. Les points rouges au-dessus d'une maison signalent des voitures bloquées.",
            picture: .tutorialDemand,
            symbol: "mappin"
        ),
        TutorialPage(
            title: "Dessine avec le doigt",
            text: "Avec l'outil Construire (le crayon, à droite), glisse de case en case, dans le cadre en pointillé. Chaque case coûte un tronçon ; tu en reçois chaque jour. L'eau se franchit avec un pont, une colline avec un tunnel. La gomme rend les tronçons, et deux doigts zooment.",
            picture: .tutorialDraw,
            symbol: "hand.draw",
            showsFinger: true
        ),
        TutorialPage(
            title: "Évite les bouchons",
            text: "Le trafic est simulé voiture par voiture : un carrefour saturé bloque tout le quartier. Quand l'horloge de la semaine a fait le tour, la carte s'agrandit et tu prends une récompense parmi les deux proposées (giratoire, feux, pont, autoroute surélevée…) ; elle s'ajoute à sa tuile en bas. Touche une tuile pour l'utiliser.",
            picture: .tutorialJunction,
            symbol: "car.fill"
        ),
        TutorialPage(
            title: "À toi de jouer",
            text: "Le bouton « ? » en haut à gauche ouvre la légende à tout moment. Tu y retrouveras chaque élément de la carte et ce tutoriel.",
            picture: nil,
            symbol: "questionmark.circle"
        ),
    ]
}

/// A short tutorial, shown at the first launch and from the legend.
struct TutorialView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    private let pages = TutorialPage.all

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Passer") {
                    dismiss()
                }
                .padding()
            }
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index])
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            Button {
                if page < pages.count - 1 {
                    withAnimation {
                        page += 1
                    }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < pages.count - 1 ? "Suivant" : "Jouer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
        }
    }

    private func pageView(_ page: TutorialPage) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                illustration(page)
                    .frame(maxWidth: 360)
                    .frame(height: 190)
                Text(page.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(page.text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func illustration(_ page: TutorialPage) -> some View {
        if let picture = page.picture {
            MapPictureView(picture: picture)
                .overlay(alignment: .bottomTrailing) {
                    if page.showsFinger {
                        Image(systemName: "hand.point.up.left.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                            .padding(.trailing, 70)
                            .padding(.bottom, 30)
                    }
                }
                .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        } else {
            Image(systemName: page.symbol)
                .font(.system(size: 110, weight: .light))
                .foregroundStyle(.tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
