import SwiftUI

struct SwipeComparisonImage: View {
    let left: CGImage
    let right: CGImage
    let leftTitle: String
    let rightTitle: String
    @Binding var fraction: Double

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let divider = width * CGFloat(fraction)
            ZStack(alignment: .leading) {
                Image(decorative: right, scale: 1).resizable().scaledToFit()
                Image(decorative: left, scale: 1).resizable().scaledToFit()
                    .mask(alignment: .leading) { Rectangle().frame(width: divider) }
                Rectangle().fill(.white).frame(width: 2).offset(x: divider - 1)
                Image(systemName: "arrow.left.and.right")
                    .font(.caption.bold()).padding(10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .position(x: min(max(20, divider), max(20, width - 20)), y: geometry.size.height / 2)
            }
            .frame(width: width, height: geometry.size.height)
            .background(.quaternary).clipped().contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
                fraction = min(1, max(0, Double(value.location.x / max(1, width))))
            })
        }
        .aspectRatio(CGFloat(left.width) / CGFloat(left.height), contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("滑动对比，左侧\(leftTitle)，右侧\(rightTitle)")
        .accessibilityValue("左侧显示 \(Int(fraction * 100))%")
        .accessibilityHint("在图片上左右拖动；也可上下轻扫调整分界")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: fraction = min(1, fraction + 0.1)
            case .decrement: fraction = max(0, fraction - 0.1)
            @unknown default: break
            }
        }
    }
}
