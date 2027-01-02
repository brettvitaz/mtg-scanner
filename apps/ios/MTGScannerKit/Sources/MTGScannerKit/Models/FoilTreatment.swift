import Foundation

/// What a person can choose for a copy of a card. Etched is a choice only where a printing is sold both ways.
enum CardFinish: CaseIterable, Sendable {
    case nonFoil, foil, etched

    init(isFoil: Bool, isEtched: Bool) { self = isFoil ? (isEtched ? .etched : .foil) : .nonFoil }

    var title: String {
        switch self {
        case .nonFoil: "Non-foil"
        case .foil: "Foil"
        case .etched: FoilTreatment.etched.name
        }
    }
}

/// A foil process other than ordinary foil. Raw values are the names in the card data.
enum FoilTreatment: String, CaseIterable, Sendable {
    case etched
    case surge = "surgefoil"
    case galaxy = "galaxyfoil"
    case silver = "silverfoil"
    case ripple = "ripplefoil"
    case rainbow = "rainbowfoil"
    case doubleRainbow = "doublerainbow"
    case halo = "halofoil"
    case firstPlace = "firstplacefoil"
    case embossed
    case textured
    case fracture = "fracturefoil"
    case stepAndCompleat = "stepandcompleat"
    case oilSlick = "oilslick"
    case raised = "raisedfoil"
    case mana = "manafoil"
    case gilded
    case confetti = "confettifoil"
    case neonInk = "neonink"
    case chocoboTrack = "chocobotrackfoil"
    case invisibleInk = "invisibleink"
    case facet = "facetfoil"
    case dazzle = "dazzlefoil"
    case glossy
    case dragonscale = "dragonscalefoil"
    case cosmic = "cosmicfoil"
    case singularity = "singularityfoil"
    case fromTheVault = "fromthevault"

    var name: String {
        switch self {
        case .etched: "Etched foil"
        case .surge: "Surge foil"
        case .galaxy: "Galaxy foil"
        case .silver: "Silver foil"
        case .ripple: "Ripple foil"
        case .rainbow: "Rainbow foil"
        case .doubleRainbow: "Double rainbow foil"
        case .halo: "Halo foil"
        default: rareName
        }
    }

    private var rareName: String {
        switch self {
        case .firstPlace: "First-place foil"
        case .embossed: "Embossed foil"
        case .textured: "Textured foil"
        case .fracture: "Fracture foil"
        case .stepAndCompleat: "Step-and-compleat foil"
        case .oilSlick: "Oil slick raised foil"
        case .raised: "Raised foil"
        case .mana: "Mana foil"
        case .gilded: "Gilded foil"
        case .confetti: "Confetti foil"
        case .neonInk: "Neon ink foil"
        case .chocoboTrack: "Chocobo track foil"
        case .invisibleInk: "Invisible ink foil"
        case .facet: "Facet foil"
        case .dazzle: "Dazzle foil"
        case .glossy: "Glossy foil"
        case .dragonscale: "Dragonscale foil"
        case .cosmic: "Cosmic foil"
        case .singularity: "Singularity foil"
        case .fromTheVault: "From the Vault foil"
        default: "Foil"
        }
    }

    /// An image in the package's assets. Rare treatments share one.
    var symbol: String {
        switch self {
        case .etched: "foil-etched"
        case .surge: "foil-surge"
        case .galaxy: "foil-galaxy"
        case .silver: "foil-silver"
        case .ripple: "foil-ripple"
        case .rainbow, .doubleRainbow: "foil-rainbow"
        case .halo: "foil-halo"
        default: "foil-special"
        }
    }
}

/// The treatment of each printing's foil copies, from the card data in the app.
/// Looked up when shown, so saved cards need no extra field and follow newer card data.
struct FoilTreatments: Sendable {
    static let fileName = "treatments.json"
    static let bundled = FoilTreatments(
        url: Bundle.main.resourceURL?.appendingPathComponent("OfflineRecognition/\(fileName)"))

    /// The list of printings sold both in ordinary foil and etched, so that only the person knows which one a copy is.
    static let etchedChoiceKey = "foil_or_etched"

    private let treatments: [String: FoilTreatment]
    private let etchedChoices: Set<String>

    /// Without readable data, every foil counts as ordinary.
    init(url: URL?) {
        self.init(lists: url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:])
    }

    /// Scryfall IDs by the treatment's name in the card data.
    init(lists: [String: [String]]) {
        var treatments = [String: FoilTreatment]()
        for (name, ids) in lists {
            guard let treatment = FoilTreatment(rawValue: name) else { continue }
            for id in ids { treatments[id] = treatment }
        }
        self.treatments = treatments
        etchedChoices = Set(lists[Self.etchedChoiceKey] ?? [])
    }

    /// Nil for ordinary foil and for non-foil copies: many of these printings are also sold non-foil.
    func treatment(scryfallId: String?, isFoil: Bool, isEtched: Bool = false) -> FoilTreatment? {
        guard isFoil else { return nil }
        return isEtched ? .etched : scryfallId.flatMap { treatments[$0.lowercased()] }
    }

    func hasEtchedChoice(scryfallId: String?) -> Bool {
        scryfallId.map { etchedChoices.contains($0.lowercased()) } ?? false
    }

    func finishName(scryfallId: String?, isFoil: Bool, isEtched: Bool = false) -> String {
        let finish = isFoil ? CardFinish.foil : .nonFoil
        return treatment(scryfallId: scryfallId, isFoil: isFoil, isEtched: isEtched)?.name ?? finish.title
    }
}

extension Bundle {
    /// The package's resources, also for its tests, which have a bundle of their own.
    static let mtgScannerKit = Bundle.module
}

extension CollectionItem {
    var foilTreatment: FoilTreatment? { foilTreatment(in: .bundled) }

    func foilTreatment(in treatments: FoilTreatments) -> FoilTreatment? {
        treatments.treatment(scryfallId: scryfallId, isFoil: foil, isEtched: isEtched)
    }

    func finishName(in treatments: FoilTreatments = .bundled) -> String {
        treatments.finishName(scryfallId: scryfallId, isFoil: foil, isEtched: isEtched)
    }
}
