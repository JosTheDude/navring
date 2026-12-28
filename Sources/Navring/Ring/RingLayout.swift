import Foundation

struct RingLayoutPlan {
    /// Top-level slices after ordering, filtering and the synthetic More/Utilities parent.
    var items: [RingItem]
    /// Eligible items absent from the chosen layout. These are the synthetic parent's children.
    var overflow: [RingItem]
    /// Layout ids that do not exist in the catalogue at all. They are ignored rather than fatal.
    var unknownIDs: [String]
    var maximumPerPage: Int

    var pageCount: Int { max(1, Int(ceil(Double(items.count) / Double(maximumPerPage)))) }

    func page(_ index: Int) -> [RingItem] {
        Self.page(items, index: index, maximumPerPage: maximumPerPage)
    }

    static func page(_ items: [RingItem], index: Int, maximumPerPage: Int = RingGeometry.maximumPerPage) -> [RingItem] {
        guard maximumPerPage > 0, !items.isEmpty else { return [] }
        let count = max(1, Int(ceil(Double(items.count) / Double(maximumPerPage))))
        let page = min(max(0, index), count - 1)
        let start = page * maximumPerPage
        let end = min(items.count, start + maximumPerPage)
        return Array(items[start..<end])
    }

    static func pageCount(for items: [RingItem], maximumPerPage: Int = RingGeometry.maximumPerPage) -> Int {
        max(1, Int(ceil(Double(items.count) / Double(maximumPerPage))))
    }
}

enum RingLayoutEngine {
    static func overflowID(for kind: RingKind) -> String { "ring.overflow.\(kind.rawValue)" }

    /// Merges the catalogue with the default layout and an optional user layout.
    /// The user layout is a complete ordered top-level list, not a delta; omission moves an item to overflow.
    static func plan(kind: RingKind,
                     catalogue: [RingItem],
                     defaultIDs: [String],
                     userIDs: [String]?,
                     urls: [URL],
                     maximumPerPage: Int = RingGeometry.maximumPerPage) -> RingLayoutPlan {
        let flat = flatten(catalogue)
        let eligibleFlat = flat.filter { $0.rings.contains(kind) && $0.accepts(urls) }
        let eligibleRoots = catalogue.filter { $0.rings.contains(kind) && $0.accepts(urls) }
        var byID: [String: RingItem] = [:]
        for item in eligibleFlat where byID[item.id] == nil { byID[item.id] = item }

        let chosenIDs = userIDs ?? defaultIDs
        var seen: Set<String> = []
        var pinned: [RingItem] = []
        var unknown: [String] = []
        let catalogueIDs = Set(flat.map(\.id))
        for id in chosenIDs where !seen.contains(id) {
            seen.insert(id)
            if let item = byID[id] {
                pinned.append(item)
            } else if !catalogueIDs.contains(id) {
                unknown.append(id)
            }
        }

        let pinnedIDs = Set(pinned.map(\.id))
        let overflow = eligibleRoots.filter { !pinnedIDs.contains($0.id) }
        var items = pinned
        if !overflow.isEmpty {
            items.append(RingItem(
                id: overflowID(for: kind),
                title: kind == .starter ? "Utilities" : "More",
                symbol: "ellipsis.circle",
                rings: [kind],
                children: overflow
            ))
        }
        return RingLayoutPlan(items: items, overflow: overflow, unknownIDs: unknown, maximumPerPage: maximumPerPage)
    }

    @MainActor static func eligibleChildren(of item: RingItem, context: RingContext) -> [RingItem] {
        let children = item.dynamicChildren?(context) ?? item.children
        return children.filter { $0.accepts(context.urls) }
    }

    static func flatten(_ items: [RingItem]) -> [RingItem] {
        items + items.flatMap { flatten($0.children) }
    }
}
