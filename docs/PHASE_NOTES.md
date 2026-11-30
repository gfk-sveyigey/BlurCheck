# Historical phase notes

以下为开发过程记录，包含后来被替代的配置。当前行为、验证状态及发布范围以根目录 README 和 QUALITY_REPORT 为准。历史成功 CI 不代表最新工作区通过。

# BlurCheck

原生 iPhone 图像效果逆向分析工具。Swift / SwiftUI，最低 iOS 17.0，所有图片仅在本地处理。

## 当前阶段：Phase 5 多区域效果重建（待编译/测试）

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
│   ├── RegionEditor/           # 多区域绘制、移动、角点/顶点编辑
│   ├── Analysis/               # 后台差异分析、热力图和区域结果
│   ├── EffectDetails/          # 后续阶段，空目录
│   └── Reconstruction/         # 后续阶段，空目录
├── Core/
│   ├── ImageValidation/        # 严格尺寸验证
│   ├── ImageNormalization/     # ImageIO / Core Image
│   ├── DifferenceEngine/       # Pixel / Sobel / SSIM / 多尺度 / 热力图
│   ├── RegionEngine/           # 连通区域和邻近区域合并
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

已实现三类单效果候选模型及区域内模拟；已新增 Pixelation 块均值检测与完整重建页面；尚未实现复杂多效果联合优化和经过真实数据集验证的统计置信度。不能唯一识别时后续应返回 Unknown 或多个候选，不将模型误差表述为统计置信度。


## Phase 2 实现说明

从双图对比页进入「差异分析与选区」。支持连续添加多个矩形和多边形。在「调整」模式中点击选区或列表选择目标，拖动内部移动整个区域，拖动矩形角点改变大小，拖动多边形顶点改变形状。矩形保持轴对齐，移动约束在图像内部；退化到无面积的修改不生效。支持撤销未完成顶点、删除和清空选区。自动检测的多个区域可一键转换为可编辑的矩形选区，再进行调整。空选区表示分析全图，多个选区按并集限制分析范围；选区修改后旧结果失效，需要重新分析。自交多边形的专门修复和区域合并编辑尚未实现。

算法与 SwiftUI 分离：

- `AnalysisRaster`：独立 RGBA8 premultiplied sRGB 栅格，处理 Alpha；保留完整分辨率基准层，通过 Accelerate/vImage 构建辅助的多尺度图像金字塔。
- `FeatureExtractor`：RGB MAE 与 Alpha 差异取最大值；亮度 Sobel 梯度幅值差异；7×7 均匀窗口 SSIM，滑动列矩计算均值、方差和协方差，边界使用截断窗口。SSIM 差异为 `(1-SSIM)/2`。
- `DifferenceEngine`：默认三层尺度（1、1/2、1/4），权重 1、1/2、1/4 归一化；每层融合 0.5 Pixel + 0.2 Edge + 0.3 SSIM。输出各基础特征及融合图。不是简单 RGB 相减，也不推断效果类型。
- `RegionExtractor`：默认阈值 0.06，八邻域连通分量，过滤小于 8 分析像素的组件，再合并边界间隔不超过 2 分析像素的组件。输出原图左上角坐标系中的外接矩形、分析像素计数及平均差异强度。强度未经校准，不是置信度。
- `HeatmapRenderer`：固定 [0,1] 色标，黑→红→黄→白，不把小噪声自动拉伸成强烈差异。

原图必须完整像素尺寸一致才允许分析；基准分析层、特征图和热力图均保留完整像素分辨率，不限制最长边，也不执行基准层缩图。辅助尺度仍会缩小以提取大尺度特征。导入阶段原有的 2400 万总像素上限仍保留，与最长边无关。区域精度受 SSIM 窗口和多尺度边缘扩张影响；外接框可能包含未变化像素，不是逐像素精确分割。JPEG、轻微色偏可能形成残差，目前没有完成真实照片数据集上的阈值校准或配准补偿。

内存/性能静态设计：后台计算，特征提取按 256×256 核心块处理，各侧带 3 像素重叠边界，保证局部特征跨块连续。SSIM 使用滑动列矩，避免五张全图 Double 积分矩。区域提取采用扫描线填充，避免整片连通区域逐像素队列。主要特征计算为 O(N×尺度数)，组件合并最坏 O(K³)，超过 1024 个有效组件时明确报错。循环支持取消。完整的四张 Float 差异图仍需约 16×像素数的字节，加上原图、RGBA 栅格及热力图，大图内存开销较高；全分辨率改动尚未进行编译、测试和真机内存测量，不能保证所有支持导入的图片均能在所有 iPhone 上完成分析。

### Phase 2 测试与运行

`DifferenceEngineTests` 使用确定性合成栅格，覆盖相同纹理零差异、已知矩形定位 IoU、多区域定位、平均颜色相同的结构变化、矩形/多边形选区并集、Alpha-only、轻微噪声、组件过滤/合并/图像边缘、奇数尺寸多尺度、错误输入、热力图方向及取消。原有 6 项导入测试保留。

主 `ios.yml` 只构建和上传 IPA。按用户最新要求，已删除独立 XCTest workflow，保留测试源文件但不再执行测试。此前 Phase 2 的旧版本（`e660444`）真机 Release 编译和 IPA 上传成功，旧 XCTest 任务已请求取消，不作为当前版本验证结果。全分辨率及可调多选区改动只在本地工作区，未提交、未推送、未编译；仅执行工程引用与 diff 静态检查。后续提交、推送、构建或运行测试需用户明确指示。


## Phase 3 效果分析

代码已在本地实现，尚未执行真实编译和 XCTest，不能宣称识别能力测试已通过。保留用户“不自行推送”的约束，完成以下工作后等待授权通过 GitHub macOS CI 验证。

### 流程和模型

差异页的「分析各区域效果候选」独立于差异提取。存在手动选区时逐个分析矩形/多边形；否则逐个分析自动检测区域。自动外接框使用实测变化像素（RGBA 最大差值 > 0.015）构造拟合范围，避免把整个外接框都当作处理区域；手动多边形按其实际范围拟合。范围之外保留 Original 上下文，防止其他效果污染边界特征。

统一 `EffectDetector` 协议；`ReverseEngine`、参数模型、模拟器和评价器均不依赖 SwiftUI。

- Gaussian Blur：Core Image `CIGaussianBlur`，候选半径 0.5、1、2、3、4、6、8、12、16、24、32 原图像素，围绕最优候选相邻区间继续细搜，输出最多三个候选。使用原图完整邻域和图像边缘 clamp，而非裁剪后独立模糊。
- Solid Mask：候选颜色来自有效像素的 RGB 均值、中位数；用颜色方差、内部边缘衰减和高频能量约束，再真实模拟不透明填充评估。
- Alpha Mask：拟合 `Processed[c] = transmission × Original[c] + intercept[c]`，共享 RGB 斜率估计 alpha，联合推断颜色，搜索相邻 alpha。模型限定均匀颜色、均匀 alpha、encoded sRGB source-over；alpha 范围 0.02–0.985。相关性、回归残差、边缘、纹理、频率共同检查。

每个模拟候选都与实际 Processed 比较：MAE、MSE、颜色均值残差、Sobel 边缘差、局部 SSIM、RGB 方差比，以及二维 FFT 径向频带残差。二维 FFT 使用 Accelerate/vDSP，最多九个原分辨率 32×32 局部 patch 和 Hann 窗，并未对整张原图限制最长边或下采样。频域采样会遗漏未覆盖的局部特征；这是辅助证据，不单独分类。

综合误差 = 0.35 MAE + 0.10 RMSE + 0.10 颜色 + 0.15 边缘 + 0.15 结构 + 0.075 纹理 + 0.075 频率。模型需相对“不处理”基线改善 >30%，同时通过各项残差阈值和模型特征检查。阈值为未校准的工程判据，绝不是统计置信度；UI 明确显示原始残差、候选参数及检查证据。不通过检查的候选也标明“未满足模型检查，仅供比较”。

当没有支持候选、变化过小、像素不足、原图缺乏纹理或包含透明像素时返回 Unknown。若不同类型候选通过检查且综合残差差距 ≤0.012，返回多个可行候选，避免强行唯一识别。平坦原图无法唯一分离遮罩颜色和 alpha，近不透明 alpha 与 Solid Mask 也可能不可辨识。候选仍可能是其他效果的近似解释，不保证原始实现唯一。

目前未做复杂多效果优化，未实现 Pixelation、空间变化的透明度、羽化边界参数估计或几何配准。JPEG 只作为测试干扰，尚未加入压缩模型或真实照片校准集。透明输入因合成定义不充分明确返回 Unknown。区域模拟用于参数评分，尚无完整 reconstructed/residual 对比页。

### Ground Truth 与验证

新增独立 `EffectGroundTruth` 生成器，不调用 Detector 或候选模拟器生成测试答案。覆盖半径 1/3/7、黑/白/彩色 Solid Mask、alpha 0.25/0.5/0.75、不同区域不同效果、JPEG 干扰、多边形范围、无变化、反色、平坦输入、非均匀 alpha、透明输入和可被 Gaussian/Alpha 同时解释的正弦纹理。断言分类候选、半径/alpha/颜色误差、模型 MAE 及 Unknown/歧义行为。原有导入和差异定位测试全部保留，待实际运行。

按本次“编译并运行所有测试”的要求准备独立 `tests.yml`：手动或提交说明包含 `[run-tests]` 才启动，编译全部测试目标并运行所有套件，不上传测试/日志工件。主 `ios.yml` 仍只编译打包并上传 IPA。当前未触发 CI。

性能静态检查：每个区域顺序执行，候选逐个模拟并释放；频域最多九块，差异评价复用分块特征器；在候选、像素循环和区域切换支持取消。Gaussian 候选最多约 18 次/区域，大区域和多个区域可能耗时很长；仍有完整区域栅格及特征图内存开销，尚未真机实测。不以未执行的测试证明性能或准确率。

下一阶段先完成真实编译与全套测试、修复失败项和验证资源开销，再扩展真实照片/压缩测试集及完整模拟重建展示。


## Phase 4 Effect Reverse Engine

当前工作区已实现，尚未真实编译或执行测试；不以静态检查替代 XCTest 结果。用户此前限制不自行推送，GitHub 验证需要确认后才执行。最新提交仍不包含本地 Phase 2/3/4 修改。

### 参数优化与解释

`ReverseSearchConfiguration` 定义 Gaussian 半径范围（默认 0.25–64 原图像素）、alpha 范围（0.02–0.985）、局部迭代次数和颜色优化开关。范围/配置验证失败时明确报错。

`CandidateSearch` 按真实模拟结果进行有界搜索并缓存重复参数。Gaussian 使用粗网格选相邻区间，再执行最多 10 轮黄金分割（0.025 px 停止阈值）。这是局部细化，不能保证非凸目标全局最优。Solid Mask 使用最小二乘均值与稳健直方图中位数种子。Alpha 使用共享斜率回归初值、两种颜色种子、局部黄金分割（0.0005 alpha 停止阈值）。Solid/Alpha 随后进行两轮 RGB 坐标搜索（2/255、0.5/255 步长）。始终保留最佳已评估候选，不因优化退步丢弃原种子。不进行多效果联合优化。

候选输出：参数及单位、MAE、MSE、SSIM（`1-2*structuralResidual`）、Sobel 边缘残差、颜色/纹理/FFT 残差、相对“不处理”基线改善、参数评估次数、初始/最终模型误差。最优候选位于搜索范围端点时明确提示。近优范围只包含已评估且误差距最优≤0.002 的标量参数，是拟合敏感度说明，不是置信区间。各残差仍使用 Phase 3 的固定加权综合目标，SSIM 本身越高越好，其结构残差越低越好。

### 匹配分数与统计校准严格分开

- 匹配分数 `1/(1+20*combinedError)` 仅为单调的工程分数；其数值不代表正确概率。UI 明确标注“非概率”。
- `CalibrationRecord.measured` 将候选与已知标签比较，正确事件定义为：效果类型正确，Gaussian 半径误差≤max(0.5px,15%)，Alpha 误差≤0.04，RGB 各通道误差≤0.04。不能用模型分数自身生成正确标签。
- `ConfidenceCalibrator.fit` 根据模型类型分箱，用 PAV 合并相邻违序分箱获得单调经验正确率。默认每箱≥20 个独立源图，且留出验证每类≥30 个适用样本、覆盖≥80%、ECE≤0.12 才允许该类输出估计。计算留出 Brier score 和 ECE，训练和验证间不允许复用源图，同一源图生成的多个变体也不能冒充独立样本。
- `CalibrationModel` 可 Codable 序列化，包含数据集/域、时间、参数正确事件定义、引擎/搜索配置签名、分箱统计和留出报告。查询还要求显式确认相同适用域、相同引擎签名及处于已观测分数范围。样本不足、域不符、版本不符或验证未通过返回 nil。
- 统计输出为该数据集/域/分箱上的经验正确率及 95% Wilson 区间、独立图片数和留出验证指标，不是单张图像保证，也不证明原始算法唯一。Wilson 假设图片级结果独立；相关图像会破坏该假设。人工构造校准单元测试只验证机制，不用于发布产品置信度。

没有随 App 打包已通过验证的真实照片校准模型。普通相册输入没有已验证域，默认始终显示“统计置信度：未校准”。机制支持后续注入模型，但不会把合成数据上的结果自动套用于真实照片。

### Phase 4 测试与性能状态

新增 `ReverseOptimizationTests`：三类确定性内容（纹理、块状结构、渐变结构）、半径 0.8/2.7/6.4、alpha 0.15/0.45/0.85、JPEG 质量 0.9/0.65、Solid 颜色、JPEG Gaussian 残差、精确 MAE/MSE/SSIM 定义、优化不退步和边界提示。`ConfidenceCalibrationTests` 验证 Wilson/Brier/ECE、留出与训练源图去重、稀疏分箱、域/版本/范围拒绝、PAV 单调池化、序列化及从真实 Detector 输出生成带标签记录。原有所有测试保留，独立 test workflow 仅显式触发，主构建工件仍仅 IPA。

上述是测试代码覆盖范围，不是已通过结果。当前只完成工程引用和 diff 静态检查。完整搜索增加候选渲染次数与耗时，尚无优化后真机内存/性能实测；只做结构上的顺序评估、重复参数缓存和取消检查。后续须先通过编译与全套测试，再基于独立真实数据集校准，不能声称目前已具备真实照片的统计置信度。


## Phase 5 重建与 Pixelation

本节描述最新本地代码，前述 Phase 3/4 的未实现项以本节为准。尚未真实编译和运行测试，不将测试代码存在当作测试通过。

### 重建引擎与图像

`ReconstructionEngine` / `EffectRenderer` 独立于 SwiftUI。输入 Original、区域几何和参数步骤，不向渲染器提供 Actual Processed。原图全分辨率保留，不限制最长边。Gaussian / Solid / Alpha / Pixelation 共用确定性模拟器。输出 Reconstructed CGImage、Residual DifferenceMap/CGImage、全图 MAE/MSE/SSIM/边缘/频率等指标、Alpha MAE 及“不处理 Original”基线指标。

渲染只按矩形或多边形几何范围写回，每个步骤以当前完整图片作为上下文。多区域按数组顺序执行；同一区域内支持基础有序效果组合，例如 Gaussian → Alpha。重叠区域继续处理前面输出，范围之外保持不变。不进行联合参数优化、自动猜测组合顺序或完整原流程唯一性判断。

Residual 是 Actual 与重建的逐像素 **RGBA MAE**（固定 [0,1] 色标，黑色零残差，不按最大值拉伸）。显示的 MAE/MSE/SSIM 等 ModelResiduals 为全图 RGB 指标，Alpha MAE 单独列出。全图指标包含未处理区域，不能代替区域指标。真实 JPEG 残差保留，不复制 Actual 来填补缺口。重建使用显式几何，不复用检测器从 Actual 测得的拟合 support，因此自动外接框包含未处理像素时，整图重建会如实暴露模型/范围误差。

透明输入合成语义尚未完整建模：非空重建方案遇到透明 Original 或 Actual 时明确拒绝，空方案允许比较原图与 Actual。参数非法、尺寸不一致或区域越界时明确报错。

### Pixelation

`PixelationDetector` 提取横纵颜色跳变，搜索块大小（默认 2…64 整数像素）及二维网格偏移。每个轴至少两条边界支持周期性，结合块内变化与边界变化对比、纹理和真实模拟多指标残差。最多筛选 16 个模型、每个块大小最多 2 个网格，保留三个最优候选；有限筛选不能保证搜索到所有网格。图像缺少纹理、周期性证据不足或模拟无法匹配时不确认类型。

`PixelationSimulator` 按整张直立图像的全局网格计算源块 RGBA 均值，源块在图像边缘截断，在区域边缘不截断。支持非零网格偏移，区域裁剪不会重置网格。仅支持轴对齐方形块均值模型；中心采样、非整数/旋转网格等其他实现不能假装已识别。引擎签名更新为 v5，旧校准模型不会自动复用；Pixelation 的校准正确标签要求块大小和网格偏移都匹配。

### UI

差异分析页进入「重建、组合与残差对比」。无歧义且通过模型检查的候选自动成为初始方案；Unknown 和歧义结果默认跳过，保持 Original。用户可主动添加任何候选，未通过检查的候选有明确标注。支持为每个区域添加多个步骤、移除或上移步骤；修改方案后旧重建失效。参数来自单效果拟合，组合尚未优化。

页面通过四段切换展示 Original、Actual Processed、Reconstructed、Residual，并报告整图基线与重建指标。明确说明：模拟接近只证明该模型能解释当前两张图，不等于唯一还原原始处理流程。

### Phase 5 测试与性能状态

新增 `ReconstructionTests`，独立生成 Ground Truth：四种单效果重建 MAE/SSIM、多个不同区域与外部像素保持、Gaussian+Alpha 组合、步骤顺序不同导致输出不同、多边形范围、重叠层顺序、错误参数的非零残差、改变 Actual 不改变 Reconstructed（防止复制目标）、JPEG 残差、块大小 4/8/12 与非零网格、跨区域全局网格、压缩 Pixelation 候选、Unknown 跳过及非法输入。

这些测试及 Phase 2–4 全套 XCTest 尚待执行。静态工程引用和 diff 检查通过；没有推送、触发编译或声称测试通过。当前 Linux 不具备 Xcode，需要用户确认推送后才能通过 macOS CI 完成用户要求的编译/测试，主构建仍只上传 IPA。

性能静态检查：每个区域/步骤顺序渲染、保留取消点；Pixelation 每个评估只解码当前区域覆盖的网格邻域，频率采样仍有限。重建步骤之间使用完整图像缓冲区，生成残差和多个特征图也需要全分辨率内存，多区域/组合会增加开销；没有真机内存峰值或运行耗时测量，尚不能声称性能达标。
