import SwiftUI

struct RegionEditorView: View {
    let image: CGImage
    @Binding var selections: [ManualSelection]
    @Binding var newRegionMode: RegionPartitionMode
    @Binding var selectedID: UUID?
    var isEditing = true
    @State private var gesture: EditingGesture?
    @State private var draft: ManualSelection?

    private enum EditingGesture {
        case creating(start: CGPoint)
        case moving(snapshot: ManualSelection, start: CGPoint)
        case resizing(snapshot: ManualSelection, opposite: CGPoint)
    }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geometry in
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .overlay {
                        Canvas { context, size in
                            for region in selections {
                                let outline = path(region.vertices, in: size)
                                let color: Color = region.id == selectedID ? .orange : .cyan
                                context.fill(outline, with: .color(color.opacity(0.18)))
                                context.stroke(outline, with: .color(color), lineWidth: region.id == selectedID ? 3 : 2)
                                if region.id == selectedID {
                                    for corner in region.vertices {
                                        let dot = CGRect(x: corner.x * size.width - 6, y: corner.y * size.height - 6, width: 12, height: 12)
                                        context.fill(Path(ellipseIn: dot), with: .color(.white))
                                        context.stroke(Path(ellipseIn: dot), with: .color(.orange), lineWidth: 2)
                                    }
                                }
                            }
                            if let draft {
                                context.stroke(path(draft.vertices, in: size), with: .color(.yellow), lineWidth: 2)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .allowsHitTesting(isEditing)
                    .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
                        guard isEditing else { return }
                        if case nil = gesture { begin(at: normalize(value.startLocation, in: geometry.size), size: geometry.size) }
                        if hypot(value.translation.width, value.translation.height) > 2 {
                            update(to: normalize(value.location, in: geometry.size))
                        }
                    }.onEnded { value in
                        guard isEditing else { gesture = nil; draft = nil; return }
                        if case nil = gesture { begin(at: normalize(value.startLocation, in: geometry.size), size: geometry.size) }
                        if hypot(value.translation.width, value.translation.height) > 2 {
                            update(to: normalize(value.location, in: geometry.size))
                        }
                        if case .some(.creating(_)) = gesture, let draft, draft.isValid {
                            selections.append(draft); selectedID = draft.id
                        }
                        gesture = nil; draft = nil
                    })
            }.aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
            Text(isEditing ? "拖动空白处新建矩形；拖动选区移动，拖动角点调整大小。分割设置和全部选区管理在右上角“选区设置”中。" : "当前仅预览选区；点击右上角选区图标开始选取。")
                .font(.caption).foregroundStyle(.secondary)
            if isEditing, let selectedID {
                Button("删除当前选区", systemImage: "trash", role: .destructive) {
                    selections.removeAll { $0.id == selectedID }
                    self.selectedID = nil; gesture = nil; draft = nil
                }
            }
        }
        .onChange(of: isEditing) { _, _ in gesture = nil; draft = nil }
    }

    private func begin(at point: CGPoint, size: CGSize) {
        let ordered = selections.filter { $0.id == selectedID } + selections.reversed().filter { $0.id != selectedID }
        for region in ordered where region.vertices.count == 4 {
            let corners = region.vertices.enumerated().map { index, corner in
                (index, hypot((corner.x - point.x) * size.width, (corner.y - point.y) * size.height))
            }
            if let closest = corners.min(by: { $0.1 < $1.1 }), closest.1 <= 22 {
                selectedID = region.id
                gesture = .resizing(snapshot: region, opposite: region.vertices[(closest.0 + 2) % 4])
                return
            }
        }
        if let region = selections.reversed().first(where: { $0.contains(point) }) {
            selectedID = region.id; gesture = .moving(snapshot: region, start: point)
        } else {
            selectedID = nil; gesture = .creating(start: point)
        }
    }

    private func update(to point: CGPoint) {
        guard let gesture else { return }
        switch gesture {
        case let .creating(start):
            var region = ManualSelection.rectangle(from: start, to: point)
            region.partitionMode = newRegionMode; draft = region
        case let .resizing(snapshot, opposite):
            var updated = snapshot
            updated.vertices = ManualSelection.rectangle(from: opposite, to: point).vertices
            apply(updated)
        case let .moving(snapshot, start):
            let xs = snapshot.vertices.map(\.x), ys = snapshot.vertices.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
            let dx = min(1 - maxX, max(-minX, point.x - start.x))
            let dy = min(1 - maxY, max(-minY, point.y - start.y))
            var updated = snapshot
            updated.vertices = snapshot.vertices.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            apply(updated)
        }
    }

    private func apply(_ region: ManualSelection) {
        guard region.isValid, let index = selections.firstIndex(where: { $0.id == region.id }) else { return }
        selections[index] = region
    }

    private func normalize(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, point.x / max(1, size.width))), y: min(1, max(0, point.y / max(1, size.height))))
    }

    private func path(_ vertices: [CGPoint], in size: CGSize) -> Path {
        Path { path in
            guard let first = vertices.first else { return }
            path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
            for point in vertices.dropFirst() { path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height)) }
            path.closeSubpath()
        }
    }
}
