# BlurCheck

原生 iPhone 图像效果逆向分析工具。Swift / SwiftUI，最低 iOS 17.0，所有图片仅在本地处理。

## 当前阶段：Phase 2 差异分析与手动选区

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

人工验收：导入同尺寸图片进入两种对比模式；导入不同尺寸图片确认入口消失；交换图片确认标签和图像同步；导入旋转照片核对方向；取消选择或导入无效数据确认之前状态不丢失。差异分析页面提供热力图、区域边界和差异强度，不提供效果参数。

## 下一阶段

1. 持续通过 Actions 执行编译检查；XCTest 按需在本地运行，补充图片导入交互验收与真机内存性能验证。
2. 建立可重复的 Ground Truth 生成器和误差指标；定义独立 Detector 协议、候选参数和未经校准的匹配评分模型。
3. 差异提取与初步区域定位已落地；下一阶段再实现四类效果的候选搜索、重建和残差评估。
4. 后续加入人工区域编辑、多效果组合、报告、局部放大和导出。

尚未实现任何效果检测、参数反推、置信度校准或重建算法。不能唯一识别时后续应返回 Unknown 或多个候选，不将模型误差表述为统计置信度。


## Phase 2 实现说明

从双图对比页进入「差异分析与选区」。可拖动矩形、点选多边形顶点并完成选区；支持撤销未完成顶点、删除和清空选区，重新绘制后重新分析。空选区表示分析全图，多个选区按并集裁切特征图；选区修改后旧结果失效。当前不支持顶点拖动、自交多边形的专门修复或自动边界轮廓编辑。

算法与 SwiftUI 分离：

- `AnalysisRaster`：独立 RGBA8 premultiplied sRGB 栅格，处理 Alpha；通过 Accelerate/vImage 构建缩小的图像金字塔。
- `FeatureExtractor`：RGB MAE 与 Alpha 差异取最大值；亮度 Sobel 梯度幅值差异；7×7 均匀窗口 SSIM，积分矩计算均值、方差和协方差，边界使用截断窗口。SSIM 差异为 `(1-SSIM)/2`。
- `DifferenceEngine`：默认三层尺度（1、1/2、1/4），权重 1、1/2、1/4 归一化；每层融合 0.5 Pixel + 0.2 Edge + 0.3 SSIM。输出各基础特征及融合图。不是简单 RGB 相减，也不推断效果类型。
- `RegionExtractor`：默认阈值 0.06，八邻域连通分量，过滤小于 8 分析像素的组件，再合并边界间隔不超过 2 分析像素的组件。输出原图左上角坐标系中的外接矩形、分析像素计数及平均差异强度。强度未经校准，不是置信度。
- `HeatmapRenderer`：固定 [0,1] 色标，黑→红→黄→白，不把小噪声自动拉伸成强烈差异。

原图必须完整像素尺寸一致才允许分析；此后默认最长边 1024 生成独立分析栅格，不修改原始数据。区域外接矩形向外取整映射回原图，坐标定位精度受分析分辨率、SSIM 窗口和多尺度边缘扩张影响。细小变化可能丢失，外接框也可能包含未变化像素；不是逐像素准确分割。JPEG、轻微色偏可能形成残差，目前只通过特征融合和固定阈值降低弱变化影响，没有完成真实照片数据集上的阈值校准或配准补偿。

内存/性能静态检查：后台计算；单层 1024² 时五张 Double 积分矩约 42MB；各特征图、输入栅格和临时数组另外占用内存，原始图像仍在内存。主要特征计算为 O(N×尺度数)，组件合并最坏 O(K³)，超过 1024 个有效组件时明确报错，避免无界碎片合并；允许用手动选区缩小分析范围。循环支持取消。尚未做真机 Instruments 测量，不能声称性能已达标。

### Phase 2 测试与运行

`DifferenceEngineTests` 使用确定性合成栅格，覆盖相同纹理零差异、已知矩形定位 IoU、多区域定位、平均颜色相同的结构变化、矩形/多边形选区并集、Alpha-only、轻微噪声、组件过滤/合并/图像边缘、奇数尺寸多尺度、错误输入、热力图方向及取消。原有 6 项导入测试保留。

主 `ios.yml` 仍然只构建和上传 IPA。新增独立的 `tests.yml`，仅手动触发或提交说明显式包含 `[run-tests]` 时运行 Simulator XCTest，不上传测试或日志工件。普通提交不会启动测试 runner。本阶段按用户要求显式执行测试，编译和测试的真实结果待 CI 完成后报告。
