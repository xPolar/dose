import Foundation

struct CatalogMeta: Decodable, Hashable {
    let source: String
    let commit: String
    let license: String
    let built: String
}

struct RouteData: Decodable, Hashable {
    let route: String
    let unit: String?
    let tiers: [Double?]?
    let doseSource: String?
    let phases: [String: [Double]]?
    let phaseSource: String?

    enum CodingKeys: String, CodingKey {
        case route = "r", unit = "u", tiers = "d", doseSource = "ds", phases = "p", phaseSource = "ps"
    }

    var commonMid: Double? {
        guard let tiers, tiers.count >= 5, let lo = tiers[3] else { return nil }
        let hi = tiers[4] ?? lo
        return (lo + hi) / 2
    }
}

struct Substance: Decodable, Hashable, Identifiable {
    let name: String
    let displayName: String?
    let category: String
    let aliases: [String]
    let halfLifeMin: Double?
    let tmaxMin: Double?
    let bioavailability: Double?
    let mechanism: String?
    let tags: [String]
    let effects: [String]
    let interactionClasses: [String]
    let references: [String]
    let routes: [RouteData]
    var isCustom = false

    var id: String { name }
    var title: String { displayName ?? name }

    enum CodingKeys: String, CodingKey {
        case name = "n", displayName = "dn", category = "c", aliases = "a", halfLifeMin = "hl", tmaxMin = "tm"
        case bioavailability = "ba", mechanism = "m", tags = "tg", effects = "e", interactionClasses = "ic"
        case references = "rf", routes = "rt"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "Other"
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        halfLifeMin = try c.decodeIfPresent(Double.self, forKey: .halfLifeMin)
        tmaxMin = try c.decodeIfPresent(Double.self, forKey: .tmaxMin)
        bioavailability = try c.decodeIfPresent(Double.self, forKey: .bioavailability)
        mechanism = try c.decodeIfPresent(String.self, forKey: .mechanism)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        effects = try c.decodeIfPresent([String].self, forKey: .effects) ?? []
        interactionClasses = try c.decodeIfPresent([String].self, forKey: .interactionClasses) ?? []
        references = try c.decodeIfPresent([String].self, forKey: .references) ?? []
        routes = try c.decodeIfPresent([RouteData].self, forKey: .routes) ?? []
    }

    init(name: String, category: String, halfLifeMin: Double?, tmaxMin: Double?, routes: [RouteData], interactionClasses: [String] = [], mechanism: String? = nil) {
        self.name = name
        displayName = nil
        self.category = category
        aliases = []
        self.halfLifeMin = halfLifeMin
        self.tmaxMin = tmaxMin
        bioavailability = nil
        self.mechanism = mechanism
        tags = []
        effects = []
        self.interactionClasses = interactionClasses
        references = []
        self.routes = routes
        isCustom = true
    }

    func route(_ name: String) -> RouteData? {
        routes.first { $0.route == name }
    }

    var primaryRoute: RouteData? { route("oral") ?? routes.first }
    var defaultRoute: String { primaryRoute?.route ?? "oral" }
    var unit: String { primaryRoute?.unit ?? "mg" }
}

struct Product: Decodable, Hashable, Identifiable {
    let name: String
    let parent: String
    let release: String
    let code: String
    let form: String?
    let strengths: [Double]
    let inputs: [ReleaseInput]?
    let approximate: Bool
    let duration: [String: [Double]]?
    let effectCourse: [[Double]]?
    let foodDelayMin: Double?
    let sources: [String]

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name = "n", parent = "p", release = "rel", code, form = "f", strengths = "s", inputs = "in"
        case approximate = "ax", duration = "dur", effectCourse = "ec", foodDelayMin = "fd", sources = "src"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        parent = try c.decode(String.self, forKey: .parent)
        release = try c.decode(String.self, forKey: .release)
        code = try c.decode(String.self, forKey: .code)
        form = try c.decodeIfPresent(String.self, forKey: .form)
        strengths = try c.decodeIfPresent([Double].self, forKey: .strengths) ?? []
        inputs = try c.decodeIfPresent([ReleaseInput].self, forKey: .inputs)
        approximate = try c.decodeIfPresent(Bool.self, forKey: .approximate) ?? false
        duration = try c.decodeIfPresent([String: [Double]].self, forKey: .duration)
        effectCourse = try c.decodeIfPresent([[Double]].self, forKey: .effectCourse)
        foodDelayMin = try c.decodeIfPresent(Double.self, forKey: .foodDelayMin)
        sources = try c.decodeIfPresent([String].self, forKey: .sources) ?? []
    }

    var isExtended: Bool { release == "XR" }
}

struct ReleaseForm: Decodable, Hashable {
    let code: String
    let product: String
}

struct Family: Decodable, Hashable, Identifiable {
    let name: String
    let parent: String
    let forms: [ReleaseForm]
    var id: String { name }
}

struct InteractionRule: Decodable, Hashable {
    let classA: String
    let classB: String
    let severity: String
    let note: String
    let citation: String?

    enum CodingKeys: String, CodingKey {
        case classA = "a", classB = "b", severity = "s", note = "n", citation = "c"
    }
}

struct FoodTable: Decodable, Hashable {
    let generic: Double
    let substances: [String: Double]
}

struct CatalogData: Decodable {
    let meta: CatalogMeta
    let substances: [Substance]
    let products: [Product]
    let families: [Family]
    let brands: [String: String]
    let rules: [InteractionRule]
    let food: FoodTable
}

enum SearchHit: Hashable, Identifiable {
    case family(Family)
    case product(Product)
    case substance(Substance)

    var id: String {
        switch self {
        case .family(let f): "f:" + f.name
        case .product(let p): "p:" + p.name
        case .substance(let s): "s:" + s.name
        }
    }
}

final class Catalog: @unchecked Sendable {
    let meta: CatalogMeta
    private(set) var substances: [Substance]
    let products: [Product]
    let families: [Family]
    let brands: [String: String]
    let rules: [InteractionRule]
    let food: FoodTable

    private var substanceByName: [String: Substance] = [:]
    private let productByName: [String: Product]
    private let familyByName: [String: Family]
    private var index: [(key: String, hit: SearchHit, boost: Int)] = []

    static let shared: Catalog = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json") ?? Bundle(for: Catalog.self).url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            fatalError("catalog.json missing from bundle")
        }
        return try! Catalog(data: data)
    }()

    init(data: Data) throws {
        let raw = try JSONDecoder().decode(CatalogData.self, from: data)
        meta = raw.meta
        substances = raw.substances
        products = raw.products
        families = raw.families
        brands = raw.brands
        rules = raw.rules
        food = raw.food
        productByName = Dictionary(raw.products.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        familyByName = Dictionary(raw.families.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        rebuildIndex()
    }

    func install(custom: [Substance]) {
        substances = substances.filter { !$0.isCustom } + custom
        rebuildIndex()
    }

    private func rebuildIndex() {
        substanceByName = Dictionary(substances.map { ($0.name, $0) }, uniquingKeysWith: { _, b in b })
        var idx: [(String, SearchHit, Int)] = []
        for f in families {
            idx.append((Self.fold(f.name), .family(f), 30))
        }
        let familyProducts = Set(families.flatMap { $0.forms.map(\.product) })
        for p in products where !familyProducts.contains(p.name) {
            idx.append((Self.fold(p.name), .product(p), 20))
        }
        for s in substances {
            idx.append((Self.fold(s.name), .substance(s), s.routes.isEmpty ? 5 : 10))
            if let d = s.displayName { idx.append((Self.fold(d), .substance(s), 9)) }
            for a in s.aliases { idx.append((Self.fold(a), .substance(s), 0)) }
        }
        for (brand, parent) in brands {
            if let s = substanceByName[parent], familyByName[brand] == nil, productByName[brand] == nil {
                idx.append((Self.fold(brand), .substance(s), 4))
            }
        }
        index = idx.map { (key: $0.0, hit: $0.1, boost: $0.2) }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "-", with: " ")
    }

    func substance(named name: String) -> Substance? { substanceByName[name] }
    func product(named name: String) -> Product? { productByName[name] }
    func family(named name: String) -> Family? { familyByName[name] }

    func families(forParent parent: String) -> [Family] {
        families.filter { $0.parent == parent }
    }

    func family(containing product: String) -> Family? {
        families.first { $0.forms.contains { $0.product == product } && $0.forms.count > 1 }
            ?? families.first { $0.forms.contains { $0.product == product } }
    }

    func products(forParent parent: String) -> [Product] {
        products.filter { $0.parent == parent }
    }

    func search(_ query: String, limit: Int = 40) -> [SearchHit] {
        let q = Self.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        var best: [String: (score: Int, hit: SearchHit)] = [:]
        for entry in index {
            let score: Int
            if entry.key == q {
                score = 1000 + entry.boost
            } else if entry.key.hasPrefix(q) {
                score = 600 + entry.boost - min(entry.key.count - q.count, 60)
            } else if q.hasPrefix(entry.key + " ") {
                score = 500 + entry.boost
            } else if entry.key.contains(q) {
                score = 300 + entry.boost - min(entry.key.count, 60)
            } else {
                continue
            }
            let id = entry.hit.id
            if let existing = best[id], existing.score >= score { continue }
            best[id] = (score, entry.hit)
        }
        return best.values.sorted { a, b in
            a.score != b.score ? a.score > b.score : a.hit.id < b.hit.id
        }.prefix(limit).map(\.hit)
    }

    func preferredForm(in family: Family, query: String) -> ReleaseForm? {
        let q = Self.fold(query)
        return family.forms.first { form in
            let code = Self.fold(form.code)
            return q.hasSuffix(" " + code) || q == Self.fold(form.product)
        }
    }

    func foodDelay(substance: String, product: String?) -> Double {
        if let product, let p = productByName[product], let d = p.foodDelayMin { return d }
        return food.substances[substance] ?? food.generic
    }
}
