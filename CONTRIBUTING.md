# Contributing to BlurCheck

欢迎提交有可重复证据的 bug、性能改进和算法贡献。项目使用 MIT License；提交贡献即表示你有权按该许可提供代码。

## Development

- 原生 Swift / SwiftUI，iPhone，iOS 17+；CI 使用 macOS 26 / Xcode 26.6。
- 打开 `BlurCheck.xcodeproj`，Scheme `BlurCheck`。本地需要已安装的 iPhone Simulator runtime。
- 目录或源文件变化后执行 `python3 scripts/generate_project.py`，再执行 `python3 scripts/validate_project.py`。
- 按项目所有者最新要求，不再运行 XCTest；普通和发布 workflow 仅编译、打包 IPA。保留全部测试源码及 Ground Truth，不能把未执行测试称为通过。
- 提交或推送之前遵循仓库所有者在当前协作会话中的授权；不要把“修改代码”当作发布许可。

## Architecture

`Features` 负责展示和任务生命周期；`Models` 为数据模型；`Core` 实现图像、差异、区域、拟合、校准和重建；`Detectors` 遵循 `EffectDetector` 协议。算法层不得 import SwiftUI，不得隐藏网络调用或持久化用户图片。新增模块先使用目录边界；目前没有独立 Swift Package / 二进制模块。

Core Image 参数单位和色彩空间必须写清楚。不要自动缩放图片绕过尺寸校验，也不要偷偷限制分析最长边。需要资源保护时明确报错并给出估算依据。

## Algorithm tests

算法正确性优先于 UI 完整度。新增或修改 Detector 必须同时提供算法依据、输入驱动的参数估计、独立 Ground Truth、真实模拟、多指标误差和 Unknown 路径。RGB 差异不能冒充 Gaussian 半径估计；固定参数只可作为待评价的搜索种子。未实现能力明确标 TODO，不得以 Mock、随机结果或固定参数显示成功。实施/待验证/经验证状态按 [算法证据清单](docs/ALGORITHM_EVIDENCE.md) 区分。

- 每个新效果应有已知参数 Ground Truth；生成器独立于被测 Detector / Simulator。
- 保留全部已有测试源码；不再执行 XCTest 是项目所有者的明确要求，不是测试通过。禁止删除失败测试、放宽阈值或伪报成功来获得绿灯。
- 算法或测试本身存在错误时，说明触发条件、修复依据和有效误差范围，保留回归案例。
- 覆盖不同内容、处理强度、区域边界、JPEG、尺寸/方向、Unknown、歧义、取消和资源拒绝。
- 模型残差/匹配分数不是概率。校准必须保留数据集、适用域、源图去重、留出验证与区间；禁止将合成测试置信度套用于真实照片。
- 不宣称模拟成功证明原处理流程唯一。数据不足时允许 Unknown 或多个候选。

## Performance and privacy

使用不含私人信息的合成图和拥有使用权的图片。不要在 issue、CI、日志或测试 fixture 中加入用户私照、EXIF GPS 或未授权图片。提供问题时注明设备/iOS、像素尺寸、操作、预期、实际错误和可公开的最小复现。

性能改动需记录真机 Release 构建的 Allocations/Leaks/Time Profiler/VM Tracker，包含峰值、连续导入、取消到结束延迟和重复运行后的内存回落。Simulator 计时不等于真机指标；内存估算不等于测量。

## Pull requests and releases

PR 说明具体问题、行为变化、算法假设、测试命令与真实结果，以及尚未验证项。使用自己的功能分支，保持范围可审查。发布前按 `docs/RELEASE_CHECKLIST.md` 检查。同一提交的 Release 构建必须完成，并明确记录 XCTest 未运行；默认只准备 GitHub alpha 草稿，不能称为 App Store 已验收版本。
