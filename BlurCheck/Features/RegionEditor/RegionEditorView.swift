import SwiftUI

struct RegionEditorView: View {
    let image: CGImage
    @Binding var selections: [ManualSelection]
    @State private var tool = 0
    @State private var selectedID: UUID?
    @State private var draft: [CGPoint] = []
    @State private var rectangleStart: CGPoint?
    @State private var rectangleEnd: CGPoint?
    @State private var editSnapshot: ManualSelection?
    @State private var editVertex: Int? // nil moves the entire region.

    private var instruction: String {
        switch tool {
        case 0: return "拖动创建矩形，可连续添加多个区域。"
        case 1: return "点选顶点后完成多边形，可连续添加多个区域。"
        default: return "点击选区或列表选中；拖动内部移动，拖动圆点调整形状。"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("选区工具", selection: $tool) {
                Text("矩形").tag(0)
                Text("多边形").tag(1)
                Text("调整").tag(2)
            }.pickerStyle(.segmented)
            Text(instruction).font(.caption).foregroundStyle(.secondary)
            GeometryReader { geometry in
                let size = geometry.size
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .overlay {
                        Canvas { context, canvas in
                            for region in selections {
                                let outline = path(region.vertices, in: canvas, closed: true)
                                let color: Color = region.id == selectedID ? .orange : .cyan
                                context.fill(outline, with: .color(color.opacity(0.18)), style: FillStyle(eoFill: true))
                                context.stroke(outline, with: .color(color), lineWidth: region.id == selectedID ? 3 : 2)
                                if tool == 2 && region.id == selectedID {
                                    for vertex in region.vertices {
                                        let dot = CGRect(x: vertex.x * canvas.width - 6, y: vertex.y * canvas.height - 6, width: 12, height: 12)
                                        context.fill(Path(ellipseIn: dot), with: .color(.white))
                                        context.stroke(Path(ellipseIn: dot), with: .color(.orange), lineWidth: 2)
                                    }
                                }
                            }
                            context.stroke(path(draft, in: canvas, closed: false), with: .color(.yellow), lineWidth: 2)
                            for point in draft {
                                context.fill(Path(ellipseIn: CGRect(x: point.x * canvas.width - 3, y: point.y * canvas.height - 3, width: 6, height: 6)), with: .color(.yellow))
                            }
                            if let a = rectangleStart, let b = rectangleEnd {
                                context.stroke(path(ManualSelection.rectangle(from: a, to: b).vertices, in: canvas, closed: true), with: .color(.yellow), lineWidth: 2)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
                        if tool == 0 {
                            rectangleStart = normalize(value.startLocation, in: size)
                            rectangleEnd = normalize(value.location, in: size)
                        } else if tool == 2 {
                            if editSnapshot == nil { beginEdit(at: normalize(value.startLocation, in: size), canvas: size) }
                            updateEdit(from: normalize(value.startLocation, in: size), to: normalize(value.location, in: size))
                        }
                    }.onEnded { value in
                        if tool == 0 {
                            let region = ManualSelection.rectangle(from: normalize(value.startLocation, in: size), to: normalize(value.location, in: size))
                            if region.isValid { selections.append(region); selectedID = region.id }
                        } else if tool == 1 && draft.count < 64 {
                            draft.append(normalize(value.location, in: size))
                        }
                        rectangleStart = nil; rectangleEnd = nil; editSnapshot = nil; editVertex = nil
                    })
            }.aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
            if tool == 1 {
                HStack {
                    Button("撤销顶点") { if !draft.isEmpty { draft.removeLast() } }.disabled(draft.isEmpty)
                    Button("完成多边形") {
                        let region = ManualSelection(vertices: draft)
                        if region.isValid { selections.append(region); selectedID = region.id; draft = [] }
                    }.disabled(!ManualSelection(vertices: draft).isValid)
                }
                Text("已添加 \(draft.count) / 64 个顶点").font(.caption)
            }
            ForEach(Array(selections.enumerated()), id: \.element.id) { index, selection in
                HStack {
                    Button {
                        selectedID = selection.id; tool = 2
                    } label: {
                        Label("选区 \(index + 1) · \(selection.isRectangle ? "矩形" : "多边形")", systemImage: selectedID == selection.id ? "checkmark.circle.fill" : "circle")
                    }
                    Spacer()
                    Button("删除", role: .destructive) {
                        selections.removeAll { $0.id == selection.id }
                        if selectedID == selection.id { selectedID = nil }
                    }
                }.font(.caption)
            }
            if !selections.isEmpty {
                Button("清除全部选区", role: .destructive) { selections = []; selectedID = nil; draft = [] }
            }
            Text("不选区域时分析全图；多个选区按并集限制分析范围。调整后请重新分析。")
                .font(.caption).foregroundStyle(.secondary)
        }.onChange(of: tool) { _, _ in
            draft = []; rectangleStart = nil; rectangleEnd = nil; editSnapshot = nil; editVertex = nil
        }
    }

    private func beginEdit(at point: CGPoint, canvas: CGSize) {
        // Handles of the current region win over overlapping region interiors.
        if let selected = selections.first(where: { $0.id == selectedID }) {
            let candidates = selected.vertices.enumerated().map { index, vertex in
                (index, hypot((vertex.x - point.x) * canvas.width, (vertex.y - point.y) * canvas.height))
            }
            if let closest = candidates.min(by: { $0.1 < $1.1 }), closest.1 <= 22 {
                editSnapshot = selected; editVertex = closest.0; return
            }
        }
        if let region = selections.reversed().first(where: { $0.contains(point) }) {
            selectedID = region.id; editSnapshot = region; editVertex = nil
        } else { selectedID = nil }
    }

    private func updateEdit(from start: CGPoint, to end: CGPoint) {
        guard let snapshot = editSnapshot, let index = selections.firstIndex(where: { $0.id == snapshot.id }) else { return }
        var updated = snapshot
        if let vertex = editVertex {
            if snapshot.isRectangle {
                let opposite = snapshot.vertices[(vertex + 2) % 4]
                updated.vertices = ManualSelection.rectangle(from: opposite, to: end).vertices
            } else { updated.vertices[vertex] = end }
        } else {
            let xs = snapshot.vertices.map(\.x), ys = snapshot.vertices.map(\.y)
            let dx = min(1 - xs.max()!, max(-xs.min()!, end.x - start.x))
            let dy = min(1 - ys.max()!, max(-ys.min()!, end.y - start.y))
            updated.vertices = snapshot.vertices.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        }
        if updated.isValid { selections[index] = updated }
    }

    private func normalize(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, point.x / max(1, size.width))), y: min(1, max(0, point.y / max(1, size.height))))
    }

    private func path(_ vertices: [CGPoint], in size: CGSize, closed: Bool) -> Path {
        Path { path in
            guard let first = vertices.first else { return }
            path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
            for point in vertices.dropFirst() { path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height)) }
            if closed { path.closeSubpath() }
        }
    }
}
