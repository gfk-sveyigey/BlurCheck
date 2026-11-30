import SwiftUI

struct RegionEditorView: View {
    let image: CGImage
    @Binding var selections: [ManualSelection]
    @State private var newRegionMode: RegionPartitionMode = .whole
    @State private var selectedID: UUID?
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
                    .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
                        if case nil = gesture { begin(at: normalize(value.startLocation, in: geometry.size), size: geometry.size) }
                        if hypot(value.translation.width, value.translation.height) > 2 {
                            update(to: normalize(value.location, in: geometry.size))
                        }
                    }.onEnded { value in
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
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("拖动空白处新建矩形；拖动选区移动，拖动角点调整大小。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("新选区：\(newRegionMode.title)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Picker("新选区分析方式", selection: $newRegionMode) {
                        ForEach(RegionPartitionMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                } label: { Label("选区设置", systemImage: "slider.horizontal.3") }
            }
            ForEach(Array(selections.enumerated()), id: \.element.id) { index, region in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button { selectedID = region.id } label: {
                            Label("选区 \(index + 1)", systemImage: selectedID == region.id ? "checkmark.circle.fill" : "circle")
                        }
                        Spacer()
                        Menu {
                            Button("选中此区域", systemImage: "rectangle.dashed") { selectedID = region.id }
                            Button("删除选区", systemImage: "trash", role: .destructive) {
                                selections.removeAll { $0.id == region.id }
                                if selectedID == region.id { selectedID = nil }
                                gesture = nil; draft = nil
                            }
                        } label: { Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44).accessibilityLabel("选区 \(index + 1) 操作") }
                    }.font(.caption)
                    Picker("选区 \(index + 1) 分析方式", selection: partitionBinding(region.id)) {
                        ForEach(RegionPartitionMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }.pickerStyle(.segmented)
                }
            }
            Text("不选区域时自动定位；手动选区默认保持整体，每个选区可独立允许分割。调整后请重新分析。")
                .font(.caption).foregroundStyle(.secondary)
        }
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

    private func partitionBinding(_ id: UUID) -> Binding<RegionPartitionMode> {
        Binding(get: { selections.first(where: { $0.id == id })?.partitionMode ?? .whole }, set: { mode in
            guard let index = selections.firstIndex(where: { $0.id == id }) else { return }
            selections[index].partitionMode = mode
        })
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
