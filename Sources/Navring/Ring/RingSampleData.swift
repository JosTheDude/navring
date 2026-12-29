import Foundation

/// Visual-only fixtures for snapshots and the Look preview. These are never registry items.
enum RingSampleData {
    static func slices() -> [RingVisualSlice] {
        [
            RingVisualSlice(id: "sample.convert", title: "Convert", symbol: "arrow.triangle.2.circlepath"),
            RingVisualSlice(id: "sample.compress", title: "Compress", symbol: "arrow.down.right.and.arrow.up.left"),
            RingVisualSlice(id: "sample.background", title: "Background", symbol: "person.crop.rectangle", hasChildren: true),
            RingVisualSlice(id: "sample.crop", title: "Crop", symbol: "crop"),
            RingVisualSlice(id: "sample.annotate", title: "Annotate", symbol: "pencil.tip.crop.circle"),
            RingVisualSlice(id: "sample.share", title: "Share safely", symbol: "eye.slash"),
            RingVisualSlice(id: "sample.files", title: "Files", symbol: "folder", hasChildren: true),
            RingVisualSlice(id: "sample.more", title: "More", symbol: "ellipsis.circle", hasChildren: true),
        ]
    }

    static func state(highlighted: Int? = 1, pageCount: Int = 1, pull: CGFloat = 0, chosen: Bool = false) -> RingVisualState {
        let all = slices()
        let highlightedID = highlighted.flatMap { all.indices.contains($0) ? all[$0].id : nil }
        return RingVisualState(
            slices: all,
            highlightedID: highlightedID,
            centreTitle: highlighted.flatMap { all.indices.contains($0) ? all[$0].title : nil } ?? "Images",
            pageIndex: 0,
            pageCount: pageCount,
            pull: pull,
            chosenID: chosen ? highlightedID : nil
        )
    }

    static func pagedState() -> RingVisualState {
        let many = (1...10).map { index in
            RingVisualSlice(id: "sample.\(index)", title: "Slice \(index)", symbol: "circle.hexagongrid")
        }
        return RingVisualState(slices: many, highlightedID: many[2].id, centreTitle: many[2].title, pageIndex: 0, pageCount: 3)
    }

    static func secondLevelState() -> RingVisualState {
        let children = [
            RingVisualSlice(id: "sample.jpg", title: "JPG", symbol: "photo"),
            RingVisualSlice(id: "sample.png", title: "PNG", symbol: "photo"),
            RingVisualSlice(id: "sample.heic", title: "HEIC", symbol: "photo"),
            RingVisualSlice(id: "sample.tiff", title: "TIFF", symbol: "photo"),
        ]
        return RingVisualState(slices: children, highlightedID: children[1].id, centreTitle: "PNG", levelTitle: "Convert")
    }
}
