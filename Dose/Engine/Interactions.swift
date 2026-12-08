import Foundation

enum Severity: String, Comparable, CaseIterable {
    case caution, unsafe, dangerous

    var rank: Int {
        switch self {
        case .caution: 0
        case .unsafe: 1
        case .dangerous: 2
        }
    }

    var label: String {
        switch self {
        case .caution: "Caution"
        case .unsafe: "Unsafe"
        case .dangerous: "Dangerous"
        }
    }

    static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
}

struct InteractionWarning: Hashable, Identifiable {
    let substanceA: String
    let substanceB: String
    let severity: Severity
    let note: String
    let classA: String
    let classB: String
    let citation: String?

    var id: String { [substanceA, substanceB].sorted().joined(separator: "+") + classA + classB }
}

enum InteractionChecker {
    static func check(_ names: [String], catalog: Catalog) -> [InteractionWarning] {
        let unique = Array(Set(names)).sorted()
        var out: [InteractionWarning] = []
        for i in unique.indices {
            for j in unique.indices where j > i {
                if let w = check(unique[i], unique[j], catalog: catalog) { out.append(w) }
            }
        }
        return out.sorted { $0.severity > $1.severity }
    }

    static func check(_ a: String, _ b: String, catalog: Catalog) -> InteractionWarning? {
        guard a != b, let sa = catalog.substance(named: a), let sb = catalog.substance(named: b) else { return nil }
        var best: InteractionWarning?
        for ca in sa.interactionClasses {
            for cb in sb.interactionClasses {
                for rule in catalog.rules where (rule.classA == ca && rule.classB == cb) || (rule.classA == cb && rule.classB == ca) {
                    let sev = Severity(rawValue: rule.severity) ?? .caution
                    if best == nil || sev > best!.severity {
                        best = InteractionWarning(substanceA: a, substanceB: b, severity: sev, note: rule.note, classA: ca, classB: cb, citation: rule.citation)
                    }
                }
            }
        }
        return best
    }

    static func rules(for substance: Substance, catalog: Catalog) -> [InteractionRule] {
        catalog.rules.filter { substance.interactionClasses.contains($0.classA) || substance.interactionClasses.contains($0.classB) }
            .sorted { (Severity(rawValue: $0.severity) ?? .caution) > (Severity(rawValue: $1.severity) ?? .caution) }
    }
}
