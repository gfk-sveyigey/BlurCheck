# BlurCheck

原生 iPhone 图像效果逆向分析工具。Swift / SwiftUI，最低 iOS 17.0，所有图片仅在本地处理。

## 当前阶段：工程、导入与基础对比

已实现：

- 可直接打开的 `BlurCheck.xcodeproj`，App、XCTest target 和共享 `BlurCheck` Scheme。
- 系统 PhotosPicker 分别选择 Original / Processed，预览、像素尺寸和交换功能。使用系统选择器，无需申请整个相册访问权限。
- ImageIO 解码，保留原始 Data 和编码尺寸；单独生成方向归一化、ICC 色彩管理后的 sRGB RGBA8 图像，保留 Alpha。
- 严格比较应用 EXIF 方向后的完整像素宽高。宽高不一致时显示原因并禁止进入对比，不执行缩放。暂未开放分析入口。
- Before / After 双图模式及滑动分界对比。
- 后台解码、串行导入、防止加载期间交换或重复操作；失败时保留之前成功导入的图片。

当前只接受单帧静态图像，超过 2400 万像素明确报错。这是资源限制，不是尺寸校验的替代方案。源文件、两张全尺寸 RGBA 图像和 Core Image 临时缓冲区可能占用较多内存；24MP 上限尚未在设备上通过性能验证，后续需基于实测调整。图片退出 App 后不持久化。不联网，不包含分析结果占位数据。

## 目录

```text
BlurCheck.xcodeproj/             # 工程与共享 Scheme
BlurCheck/
├── App/                        # SwiftUI 入口
├── Features/
│   ├── Home/                   # 导入流程入口
│   ├── ImageImport/            # PhotosPicker 与导入状态
│   ├── Comparison/             # 双图、滑动对比
│   ├── RegionEditor/           # 后续阶段，空目录
│   ├── Analysis/               # 后续阶段，空目录
│   ├── EffectDetails/          # 后续阶段，空目录
│   └── Reconstruction/         # 后续阶段，空目录
├── Core/
│   ├── ImageValidation/        # 严格尺寸验证
│   ├── ImageNormalization/     # ImageIO / Core Image
│   ├── DifferenceEngine/       # 后续阶段，空目录
│   ├── RegionEngine/           # 后续阶段，空目录
│   └── ReverseEngine/          # 后续阶段，空目录
├── Detectors/                  # 四类 Detector 预留目录，无算法实现
│   ├── GaussianBlur/
│   ├── SolidMask/
│   ├── AlphaMask/
│   └── Pixelation/
├── Models/                     # 导入图像及像素尺寸模型
├── Persistence/                # 预留，尚无持久化需求
└── Export/                     # 预留
BlurCheckTests/                  # XCTest
```

空目录通过 `.gitkeep` 纳入版本控制；Xcode 中源文件引用以仓库相对路径组织，物理目录是模块边界。

## GitHub Actions 验证

`.github/workflows/ios.yml` 在 push、PR 或手动触发时使用 `macos-26` + Xcode 26.6，仅执行工程结构检查、项目配置检查及 Release 配置的 iPhone 真机目标无签名编译，并打包 `BlurCheck-unsigned.ipa`。在对应 Actions 运行页面的 Artifacts 下载 `BlurCheck-unsigned-<运行编号>`，解压后仅包含 IPA，工件保留 14 天；编译日志直接在 Actions 步骤中查看，不单独上传。无签名 IPA 需要另行签名后才能安装到真机。不启动模拟器、不运行 XCTest、不安装 App 或截图。XCTest 保留在工程中，可在本地按需运行。

## 构建与测试

在装有 iOS 17+ Simulator runtime 的 macOS / Xcode 15+ 上：

1. 打开 `BlurCheck.xcodeproj`，选择 `BlurCheck` Scheme 和已安装的 iPhone Simulator，运行（⌘R）。模拟器相册可通过拖入图片填充。
2. 执行 XCTest（⌘U）。真机运行时需设置自己的签名 Team。
3. CLI 验证（把设备名替换成本机实际存在的 Simulator）：

```sh
xcodebuild -list -project BlurCheck.xcodeproj
xcodebuild -showdestinations -project BlurCheck.xcodeproj -scheme BlurCheck
xcodebuild -project BlurCheck.xcodeproj -scheme BlurCheck -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project BlurCheck.xcodeproj -scheme BlurCheck -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO test
```

XCTest 包含：缺少输入、相同尺寸、单边尺寸不同、宽高交换、无效文件、全部 EXIF 方向、旋转后像素位置、源数据保留，以及 Display P3 fixture 的 sRGB 输出与半透明 Alpha。测试 fixture 使用已知图像数据生成，不用于冒充效果识别结果。

### 历史验证记录

本地开发环境为 Linux，无 Xcode；已通过 GitHub Actions 的 macOS runner 完成真实 Simulator 编译和 XCTest。验证提交为 `33d59b0`，执行记录：[iOS build and test #1](https://github.com/gfk-sveyigey/BlurCheck/actions/runs/46338785398)。工程结构、Xcode Simulator 编译、6 项 XCTest（0 失败），以及模拟器安装、启动和截图检查全部通过。日志与测试结果已上传到该次运行的 Artifacts。实际使用 Xcode 26.6，启动检查约耗时 4 分钟。

性能只完成静态检查：后台解码、限制像素总量、关闭 CI 中间缓存、避免重复保存预览缓冲区。实际峰值内存、长图显示、连续重新导入和旧机性能需使用 Instruments Allocations / Leaks / Time Profiler 验证。建议以 12MP、24MP、带 Alpha PNG 和广色域照片分别测试导入与反复交换，并记录峰值。

人工验收：导入同尺寸图片进入两种对比模式；导入不同尺寸图片确认入口消失；交换图片确认标签和图像同步；导入旋转照片核对方向；取消选择或导入无效数据确认之前状态不丢失。对比阶段不提供热力图、区域高亮或效果参数。

## 下一阶段

1. 持续通过 Actions 执行编译检查；XCTest 按需在本地运行，补充图片导入交互验收与真机内存性能验证。
2. 建立可重复的 Ground Truth 生成器和误差指标；定义独立 Detector 协议、候选参数和未经校准的匹配评分模型。
3. 分阶段实现多特征差异提取与区域定位，再实现四类效果的参数搜索、重建和残差评估。
4. 后续加入人工区域编辑、多效果组合、报告、局部放大和导出。

尚未实现任何效果检测、参数反推、置信度、热力图或重建算法。不能唯一识别时后续应返回 Unknown 或多个候选，不将模型误差表述为统计置信度。
