import Foundation

enum ResidualMethod: String, CaseIterable, Identifiable, Sendable {
    case rgbaMAE, rgbMAE, rgbMSE, maximumChannel, luminance, edge, structural, combined
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rgbaMAE: return "颜色与透明度平均绝对误差"
        case .rgbMAE: return "颜色平均绝对误差"
        case .rgbMSE: return "颜色均方误差"
        case .maximumChannel: return "最大颜色通道差"
        case .luminance: return "亮度差"
        case .edge: return "边缘差"
        case .structural: return "结构差"
        case .combined: return "综合差异"
        }
    }
    var explanation: String {
        switch self {
        case .rgbaMAE: return "红、绿、蓝与透明度的绝对差均值；不透明输入的透明度差为零。"
        case .rgbMAE: return "红、绿、蓝三通道绝对差的平均值，不计透明度。"
        case .rgbMSE: return "红、绿、蓝三通道归一化差值的平方均值，数值通常比绝对误差小。"
        case .maximumChannel: return "红、绿、蓝三个通道中最大的绝对差。"
        case .luminance: return "标准色域编码值按 0.2126 红＋0.7152 绿＋0.0722 蓝加权后的差；不是线性光或感知色差。"
        case .edge: return "两图 Sobel 边缘强度的绝对差。"
        case .structural: return "局部 7×7 结构相似度转换为 (1−相似度)/2，边缘窗口裁切。"
        case .combined: return "单尺度综合：50% 像素差＋20% 边缘差＋30% 结构差；像素差为颜色均值与透明度差的较大值。"
        }
    }
}
