import SwiftUI

struct RegionEditorView: View {
    let image: CGImage
    @Binding var selections: [ManualSelection]
    @State private var tool = 0
    @State private var draft: [CGPoint] = []
    @State private var rectangleStart: CGPoint?
    @State private var rectangleEnd: CGPoint?

    var body: some View {
        VStack(spacing: 12) {
            Picker("选区工具", selection: $tool) {
                Text("矩形拖动").tag(0)
                Text("多边形点选").tag(1)
            }.pickerStyle(.segmented)
            Text(tool == 0 ? "在图片上拖动创建矩形" : "依次点选顶点，然后点击完成多边形")
                .font(.caption).foregroundStyle(.secondary)
            GeometryReader { geometry in
                let size = geometry.size
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .overlay {
                        Canvas { context, canvas in
                            for region in selections {
                                let path = path(region.vertices, in: canvas, closed: true)
                                context.fill(path, with: .color(.cyan.opacity(0.18)))
                                context.stroke(path, with: .color(.cyan), lineWidth: 2)
                            }
                            context.stroke(path(draft, in: canvas, closed: false), with: .color(.yellow), lineWidth: 2)
                            if let a = rectangleStart, let b = rectangleEnd {
                                context.stroke(path(ManualSelection.rectangle(from: a, to: b).vertices, in: canvas, closed: true), with: .color(.yellow), lineWidth: 2)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        guard tool == 0 else { return }
                        rectangleStart = normalize(value.startLocation, in: size)
                        rectangleEnd = normalize(value.location, in: size)
                    }.onEnded { value in
                        if tool == 0 {
                            let selection = ManualSelection.rectangle(from: normalize(value.startLocation, in: size), to: normalize(value.location, in: size))
                            if selection.isValid { selections.append(selection) }
                        } else if draft.count < 64 {
                            draft.append(normalize(value.location, in: size))
                        }
                        rectangleStart = nil; rectangleEnd = nil
                    })
            }.aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
            if tool == 1 {
                HStack {
                    Button("撤销顶点") { if !draft.isEmpty { draft.removeLast() } }.disabled(draft.isEmpty)
                    Button("完成多边形") {
                        let selection = ManualSelection(vertices: draft)
                        if selection.isValid { selections.append(selection); draft = [] }
                    }.disabled(!ManualSelection(vertices: draft).isValid)
                }
            }
            ForEach(Array(selections.enumerated()), id: \.element.id) { index, selection in
                HStack {
                    Text("选区 \(index + 1) · \(selection.vertices.count) 个顶点")
                    Spacer()
                    Button("删除", role: .destructive) { selections.removeAll { $0.id == selection.id } }
                }.font(.caption)
            }
            if !selections.isEmpty { Button("清除全部选区", role: .destructive) { selections = []; draft = [] } }
            Text("不选区域时分析全图；多个手动选区按并集限制分析范围。")
                .font(.caption).foregroundStyle(.secondary)
        }.onChange(of: tool) { _, _ in draft = []; rectangleStart = nil; rectangleEnd = nil }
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
