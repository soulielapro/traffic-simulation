import SwiftUI
import GameCore

/// Places small pictures on a grid of map cells, scaled to fit the available size.
struct PictureLayout {
    let side: Double
    let originX: Double
    let originY: Double

    init(size: CGSize, columns: Double, rows: Double) {
        let width = Double(size.width)
        let height = Double(size.height)
        side = min(width / columns, height / rows)
        originX = (width - side * columns) / 2
        originY = (height - side * rows) / 2
    }

    /// A point given in cells from the top-left corner.
    func point(_ column: Double, _ row: Double) -> CGPoint {
        CGPoint(x: originX + column * side, y: originY + row * side)
    }

    /// The cell whose top-left corner is at (`column`, `row`).
    func cell(_ column: Double, _ row: Double) -> CGRect {
        CGRect(x: originX + column * side, y: originY + row * side, width: side, height: side)
    }

    func line(_ from: (Double, Double), _ to: (Double, Double)) -> Path {
        var path = Path()
        path.move(to: point(from.0, from.1))
        path.addLine(to: point(to.0, to.1))
        return path
    }
}

/// The pictures of the legend and the tutorial: pieces of map drawn with `MapPieces`, exactly as
/// on the game map.
enum LegendPicture: Sendable {
    case house
    case destination
    case pins
    case overflow
    case waitingHouse
    case street
    case motorway
    case bridge
    case tunnel
    case priority
    case roundabout
    case trafficLight
    case cars
    case congestion
    case drawing
    case tutorialConnect
    case tutorialDemand
    case tutorialDraw
    case tutorialJunction

    /// Size of the picture, in cells.
    var columns: Double {
        switch self {
        case .house, .destination, .waitingHouse: return 1.4
        case .pins, .overflow: return 2.6
        case .street, .motorway, .cars, .congestion, .priority, .roundabout, .trafficLight: return 2.4
        case .bridge, .tunnel, .drawing, .tutorialJunction: return 3
        case .tutorialConnect, .tutorialDraw: return 4.4
        case .tutorialDemand: return 4.2
        }
    }

    var rows: Double {
        switch self {
        case .house, .destination, .waitingHouse, .bridge: return 1.4
        case .pins, .overflow, .tutorialDemand: return 2.6
        case .street, .motorway, .cars, .congestion, .drawing: return 1.2
        case .tunnel: return 1.6
        case .priority: return 2
        case .roundabout, .trafficLight, .tutorialJunction: return 2.4
        case .tutorialConnect, .tutorialDraw: return 1.8
        }
    }

    private static let blue = GameStyle.palette(BuildingColorIndex.blue)
    private static let orange = GameStyle.palette(BuildingColorIndex.orange)

    /// Shift of a car or a congestion line from the centre of the road, towards the right-hand
    /// lane (lane offset and drawing shift of the map, in fractions of a cell).
    private static let laneShift = 0.08

    func draw(_ context: GraphicsContext, layout: PictureLayout) {
        let side = layout.side
        let carLength = side * 0.27
        switch self {
        case .house:
            MapPieces.house(context, cell: layout.cell(0.2, 0.2), colors: Self.blue, waiting: 0)
        case .destination:
            MapPieces.destination(context, cell: layout.cell(0.2, 0.2), colors: Self.blue)
        case .pins:
            MapPieces.destination(context, cell: layout.cell(0.8, 0.8), colors: Self.blue)
            MapPieces.pins(context, center: layout.point(1.3, 1.3), side: side, waiting: 3, onTheWay: 3, slots: 8, colors: Self.blue)
        case .overflow:
            MapPieces.destination(context, cell: layout.cell(0.8, 0.8), colors: Self.orange)
            MapPieces.pins(context, center: layout.point(1.3, 1.3), side: side, waiting: 8, onTheWay: 0, slots: 8, colors: Self.orange)
            MapPieces.overflowArc(context, center: layout.point(1.3, 1.3), side: side, progress: 0.62, pulse: 1)
        case .waitingHouse:
            MapPieces.house(context, cell: layout.cell(0.2, 0.2), colors: Self.blue, waiting: 3)
        case .street:
            var paths = MapPieces.RoadPaths()
            paths.streets = layout.line((0, 0.6), (2.4, 0.6))
            MapPieces.roads(context, paths, side: side)
        case .motorway:
            var paths = MapPieces.RoadPaths()
            paths.motorways = layout.line((0, 0.6), (2.4, 0.6))
            MapPieces.roads(context, paths, side: side)
        case .bridge:
            Self.water(context, layout: layout, from: 0.9, to: 2.1, rows: rows)
            var paths = MapPieces.RoadPaths()
            paths.streets.addPath(layout.line((0, 0.7), (0.7, 0.7)))
            paths.streets.addPath(layout.line((2.3, 0.7), (3, 0.7)))
            paths.bridges = layout.line((0.7, 0.7), (2.3, 0.7))
            MapPieces.roads(context, paths, side: side)
        case .tunnel:
            context.fill(Path(ellipseIn: CGRect(origin: layout.point(0.6, 0.55), size: CGSize(width: side * 1.8, height: side * 0.95))), with: .color(GameStyle.rockBase.opacity(0.25)))
            Self.peak(context, base: layout.point(1.15, 1.35), width: side * 1.1, height: side * 0.95)
            Self.peak(context, base: layout.point(1.85, 1.4), width: side * 1.2, height: side * 1.15)
            var paths = MapPieces.RoadPaths()
            paths.streets.addPath(layout.line((0, 0.95), (0.5, 0.95)))
            paths.streets.addPath(layout.line((2.5, 0.95), (3, 0.95)))
            paths.tunnels = layout.line((0.5, 0.95), (2.5, 0.95))
            paths.portals = [layout.point(0.85, 0.95), layout.point(2.15, 0.95)]
            MapPieces.roads(context, paths, side: side)
        case .priority:
            var paths = MapPieces.RoadPaths()
            paths.streets.addPath(layout.line((0, 0.9), (2.4, 0.9)))
            paths.streets.addPath(layout.line((1.2, 0.9), (1.2, 2)))
            MapPieces.roads(context, paths, side: side)
        case .roundabout:
            MapPieces.roads(context, Self.crossroads(layout, columns: 2.4, rows: 2.4), side: side)
            MapPieces.roundabout(context, center: layout.point(1.2, 1.2), side: side)
        case .trafficLight:
            MapPieces.roads(context, Self.crossroads(layout, columns: 2.4, rows: 2.4), side: side)
            MapPieces.trafficLight(context, center: layout.point(1.2, 1.2), side: side, horizontalGreen: true)
        case .cars:
            var paths = MapPieces.RoadPaths()
            paths.streets = layout.line((0, 0.6), (2.4, 0.6))
            MapPieces.roads(context, paths, side: side)
            MapPieces.car(context, center: layout.point(0.8, 0.6 + Self.laneShift), heading: 0, length: carLength, color: GameStyle.building(BuildingColorIndex.blue))
            MapPieces.car(context, center: layout.point(1.6, 0.6 - Self.laneShift), heading: Double.pi, length: carLength, color: GameStyle.building(BuildingColorIndex.orange))
        case .congestion:
            var paths = MapPieces.RoadPaths()
            paths.streets = layout.line((0, 0.6), (2.4, 0.6))
            MapPieces.roads(context, paths, side: side)
            let y = 0.6 + Self.laneShift
            for (index, level) in [0.15, 0.6, 1.0].enumerated() {
                let start = 0.15 + Double(index) * 0.72
                MapPieces.stroke(context, layout.line((start, y), (start + 0.6, y)), MapStyle.congestion(level), max(1.5, side * 0.06))
            }
        case .drawing:
            MapPieces.stroke(context, layout.line((0.3, 0.6), (1.8, 0.6)), GameStyle.draft, side * 0.34)
            MapPieces.stroke(context, layout.line((1.8, 0.6), (2.7, 0.6)), GameStyle.blocked, side * 0.2, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)])
        case .tutorialConnect:
            var paths = MapPieces.RoadPaths()
            paths.streets = layout.line((0.7, 0.9), (3.7, 0.9))
            MapPieces.roads(context, paths, side: side)
            MapPieces.destination(context, cell: layout.cell(3.2, 0.4), colors: Self.blue)
            MapPieces.pins(context, center: layout.point(3.7, 0.9), side: side, waiting: 1, onTheWay: 1, slots: 8, colors: Self.blue)
            MapPieces.house(context, cell: layout.cell(0.2, 0.4), colors: Self.blue, waiting: 0)
            MapPieces.car(context, center: layout.point(2.1, 0.9 + Self.laneShift), heading: 0, length: carLength, color: GameStyle.building(BuildingColorIndex.blue))
        case .tutorialDemand:
            MapPieces.destination(context, cell: layout.cell(0.8, 0.8), colors: Self.orange)
            MapPieces.pins(context, center: layout.point(1.3, 1.3), side: side, waiting: 8, onTheWay: 0, slots: 8, colors: Self.orange)
            MapPieces.overflowArc(context, center: layout.point(1.3, 1.3), side: side, progress: 0.62, pulse: 1)
            MapPieces.house(context, cell: layout.cell(3, 0.8), colors: Self.orange, waiting: 2)
        case .tutorialDraw:
            var paths = MapPieces.RoadPaths()
            paths.streets = layout.line((0.7, 0.9), (1.7, 0.9))
            MapPieces.roads(context, paths, side: side)
            MapPieces.stroke(context, layout.line((1.7, 0.9), (3.1, 0.9)), GameStyle.draft, side * 0.34)
            MapPieces.house(context, cell: layout.cell(0.2, 0.4), colors: Self.blue, waiting: 0)
            MapPieces.destination(context, cell: layout.cell(3.4, 0.4), colors: Self.blue)
        case .tutorialJunction:
            MapPieces.roads(context, Self.crossroads(layout, columns: 3, rows: 2.4), side: side)
            let y = 1.2 + Self.laneShift
            MapPieces.stroke(context, layout.line((0, y), (1.12, y)), MapStyle.congestion(1), max(1.5, side * 0.06))
            MapPieces.roundabout(context, center: layout.point(1.5, 1.2), side: side)
            let colors = [BuildingColorIndex.blue, BuildingColorIndex.orange, BuildingColorIndex.pink]
            for (index, color) in colors.enumerated() {
                MapPieces.car(context, center: layout.point(0.32 + Double(index) * 0.33, y), heading: 0, length: carLength, color: GameStyle.building(color))
            }
        }
    }

    /// Two streets crossing in the middle of the picture.
    private static func crossroads(_ layout: PictureLayout, columns: Double, rows: Double) -> MapPieces.RoadPaths {
        var paths = MapPieces.RoadPaths()
        paths.streets.addPath(layout.line((0, rows / 2), (columns, rows / 2)))
        paths.streets.addPath(layout.line((columns / 2, 0), (columns / 2, rows)))
        return paths
    }

    /// A band of water from column `from` to column `to`, with its beaches.
    private static func water(_ context: GraphicsContext, layout: PictureLayout, from: Double, to: Double, rows: Double) {
        let side = layout.side
        let beach = CGRect(origin: layout.point(from - 0.1, -0.1), size: CGSize(width: (to - from + 0.2) * side, height: (rows + 0.2) * side))
        context.fill(Path(beach), with: .color(GameStyle.sand))
        let water = CGRect(origin: layout.point(from, -0.1), size: CGSize(width: (to - from) * side, height: (rows + 0.2) * side))
        context.fill(Path(water), with: .linearGradient(
            Gradient(colors: [GameStyle.waterShallow, GameStyle.waterDeep]),
            startPoint: CGPoint(x: water.minX, y: water.minY),
            endPoint: CGPoint(x: water.maxX, y: water.maxY)
        ))
        var shore = Path()
        shore.move(to: CGPoint(x: water.minX, y: water.minY))
        shore.addLine(to: CGPoint(x: water.minX, y: water.maxY))
        shore.move(to: CGPoint(x: water.maxX, y: water.minY))
        shore.addLine(to: CGPoint(x: water.maxX, y: water.maxY))
        context.stroke(shore, with: .color(.white.opacity(0.55)), lineWidth: max(1, side * 0.035))
    }

    /// A mountain peak, as on the map: a lit face, a shaded face and snow.
    private static func peak(_ context: GraphicsContext, base: CGPoint, width w: Double, height h: Double) {
        let x = Double(base.x)
        let y = Double(base.y)
        context.fill(
            Path(ellipseIn: CGRect(x: x - w * 0.4, y: y - w * 0.12, width: w * 1.1, height: w * 0.3)),
            with: .color(.black.opacity(0.18))
        )
        let apex = CGPoint(x: x, y: y - h)
        let left = CGPoint(x: x - w / 2, y: y)
        let right = CGPoint(x: x + w / 2, y: y)
        let middle = CGPoint(x: x + w * 0.08, y: y)
        context.fill(MapPieces.polygon([left, apex, middle]), with: .color(GameStyle.rockLight))
        context.fill(MapPieces.polygon([middle, apex, right]), with: .color(GameStyle.rockDark))
        context.fill(MapPieces.polygon([
            apex,
            CGPoint(x: x + w * 0.13, y: y - h * 0.70),
            CGPoint(x: x + w * 0.04, y: y - h * 0.74),
            CGPoint(x: x - w * 0.04, y: y - h * 0.66),
            CGPoint(x: x - w * 0.14, y: y - h * 0.72),
        ]), with: .color(GameStyle.snow))
    }
}

/// Indices of the building colours in `GameStyle` palettes (the order of `BuildingColor`).
enum BuildingColorIndex {
    static let blue = 0
    static let orange = 1
    static let pink = 2
    static let green = 3
}

/// A legend picture on a patch of grass, like a corner of the map.
struct MapPictureView: View {
    let picture: LegendPicture

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            let shape = Path(roundedRect: bounds, cornerRadius: min(size.width, size.height) * 0.16)
            context.fill(shape, with: .linearGradient(
                Gradient(colors: [GameStyle.landTop, GameStyle.landBottom]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            ))
            context.clip(to: shape)
            picture.draw(context, layout: PictureLayout(size: size, columns: picture.columns, rows: picture.rows))
        }
        .accessibilityHidden(true)
    }
}

/// What each element of the map means, with the element drawn as on the map.
struct LegendView: View {
    /// Set to true when the player asks to see the tutorial again (shown once this sheet closes).
    @Binding var wantsTutorial: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Bâtiments") {
                    row(.house, "Maison", "Les voitures partent d'ici (deux par maison) vers une destination de la même couleur. Une seule route peut la desservir.")
                    row(.destination, "Destination", "Les voitures de sa couleur viennent s'y garer. Une seule route peut la desservir aussi.")
                }
                Section("Demandes") {
                    row(.pins, "Pins", "Pin plein : une demande qui attend qu'une voiture parte. Pin creux : une voiture est en route. Il disparaît quand elle arrive : c'est une livraison, qui rapporte un point.")
                    row(.overflow, "Anneau rouge", "Dès \(GameRules().overflowPins) pins pleins (les pins creux ne comptent pas), un compte à rebours démarre (60 s en Normal, 90 s en Détendu, 45 s en Difficile) et l'anneau se referme. S'il se ferme complètement, la partie est perdue.")
                    row(.waitingHouse, "Points rouges", "Des voitures veulent partir mais ne peuvent pas : pas de route, aucune destination atteignable, ou route saturée.")
                }
                Section("Routes") {
                    row(.street, "Route", "50 km/h. Coûte un tronçon par case, y compris en diagonale.")
                    row(.motorway, "Autoroute", "90 km/h, bord jaune. Utilise les tronçons d'autoroute gagnés en récompense : active l'interrupteur « Autoroute » avant de dessiner.")
                    row(.bridge, "Pont", "Franchit l'eau en ligne droite, jusqu'à \(RoadPlanner.maxCrossingCells) cases. Il en faut un en stock.")
                    row(.tunnel, "Tunnel", "Traverse une montagne en ligne droite, jusqu'à \(RoadPlanner.maxCrossingCells) cases. Il en faut un en stock.")
                    row(.drawing, "Tracé en cours", "En bleu, la route qui sera construite. En rouge pointillé, l'endroit où elle ne peut pas passer.")
                }
                Section("Carrefours") {
                    row(.priority, "Priorité", "Sans équipement, les voitures passent une par une, la première arrivée d'abord, avec 2 s entre deux voitures. Sature vite.")
                    row(.roundabout, "Giratoire", "Les voitures s'enchaînent plus vite (1,2 s entre deux) : bien plus fluide qu'une simple priorité.")
                    row(.trafficLight, "Feux", "Les directions passent à tour de rôle, plusieurs voitures à la fois au vert. Utile aux carrefours très chargés.")
                }
                Section("Trafic") {
                    row(.cars, "Voitures", "Elles roulent à droite et prennent la couleur de leur destination.")
                    row(.congestion, "Bouchons", "Du vert à l'orange puis au rouge quand le trafic ralentit ou s'arrête. Se masque dans le menu, « Afficher les bouchons ».")
                }
                Section("Barre du bas") {
                    symbolRow("calendar", "Semaine et jour", "Chaque jour apporte des tronçons, chaque semaine une récompense au choix.")
                    symbolRow("star.fill", "Score", "Nombre de livraisons.")
                    symbolRow("road.lanes", "Tronçons", "Routes encore disponibles. Tu en reçois chaque jour et chaque semaine.")
                    symbolRow("car.fill", "Voitures", "Voitures sur la carte.")
                    symbolRow("mappin", "Pins", "Demandes qui attendent une voiture (pins pleins) sur toute la carte, en rouge quand une destination déborde.")
                }
                Section("Gestes") {
                    symbolRow("hand.draw", "Construire", "Glisse le doigt de case en case pour tracer une route.")
                    symbolRow("eraser", "Effacer", "Glisse sur une route pour la supprimer : ses tronçons te sont rendus.")
                    symbolRow("hand.tap", "Équiper", "Touche un carrefour (trois routes ou plus) pour y mettre un giratoire ou des feux.")
                    symbolRow("arrow.up.and.down.and.arrow.left.and.right", "Déplacer", "Fais glisser la carte. Pince avec deux doigts pour zoomer, touche deux fois pour revenir à la vue d'ensemble.")
                }
                Section {
                    Button {
                        wantsTutorial = true
                        dismiss()
                    } label: {
                        Label("Revoir le tutoriel", systemImage: "graduationcap")
                    }
                }
            }
            .navigationTitle("Légende")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func row(_ picture: LegendPicture, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            MapPictureView(picture: picture)
                .frame(width: 84, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func symbolRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 84, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
