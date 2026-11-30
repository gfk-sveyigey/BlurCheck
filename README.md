# BlurCheck

原生 iPhone 图片效果逆向分析工具。给定同尺寸的 Original 和 Processed，在本机定位变化区域、比较效果候选、估计参数，并模拟重建。

**当前为 `0.1.0-alpha.1` 发布候选准备状态，不是已验证的正式发布。最新工作区尚未经过 Xcode 编译、完整 XCTest 和真机性能验收。** 具体证据见 [检查报告](docs/QUALITY_REPORT.md)。

## 功能

- PhotosPicker 导入、预览、交换；保留原始 Data，独立处理 EXIF 方向、ICC→sRGB 和 Alpha。
- 严格比较方向归一化后的完整像素宽高；不匹配时禁止分析，不自动缩放。
- RGB/Alpha 差异、Sobel 边缘、局部 SSIM、多尺度融合、八邻域区域提取和固定色标热力图。
- 多个矩形/多边形选区，支持整体移动、角点/顶点调整、删除及把检测框转换为可编辑选区。
- 区域级 Gaussian Blur、Solid Mask、Alpha Mask、Pixelation 候选模型，真实模拟与参数搜索。证据不足返回 Unknown，不同解释接近时保留歧义。
- Original / Actual Processed / Reconstructed / Residual 四图切换。支持不同区域不同效果，以及有明确顺序的基础组合；不进行复杂联合优化。
- MAE、MSE、SSIM、边缘、颜色、纹理和 FFT 频带残差；模型匹配分数明确标为非概率。
- 可序列化校准机制：源图去重、独立留出验证、PAV 单调分箱、Brier/ECE 和 Wilson 区间。未内置经过验证的真实照片校准模型，普通图片默认显示“未校准”。

模拟相近只能说明模型解释了这对图片，**不能证明原始处理流程被唯一还原**。

算法正确性优先于 UI 完整度。差异图只辅助定位/评价，不能冒充效果推断；Gaussian 半径来自实际模糊模拟和参数搜索，不由 RGB 差异直接换算。四类 Detector 当前均为“已实现、待验证”，不是已经验证的识别能力。算法依据、Ground Truth、重建/误差与 Unknown 路径及未实现 TODO 见 [算法证据清单](docs/ALGORITHM_EVIDENCE.md)。

## 技术与结构

Swift 5 language mode / SwiftUI，最低 iOS 17，iPhone。使用 Core Image、ImageIO、CoreGraphics、Accelerate/vImage/vDSP 和 XCTest，无第三方运行时依赖。当前没有需要 SwiftData 的持久化需求。

```text
BlurCheck/
├── App/                         # App 入口与隐私清单
├── Features/                    # 导入、对比、分析、选区、候选、重建 UI
├── Models/                      # 图像、区域、效果、重建结果
├── Core/
│   ├── Execution/               # 任务取消/结果生命周期、内存估算
│   ├── ImageValidation/          # 严格像素尺寸检查
│   ├── ImageNormalization/       # 解码、方向、色彩空间
│   ├── DifferenceEngine/         # 分块特征、多尺度、热力图
│   ├── RegionEngine/             # 连通区域与框合并
│   ├── ReverseEngine/            # 搜索、评价、模拟、统计校准
│   └── ReconstructionEngine/     # 有序区域合成、全图重建和残差
├── Detectors/                    # Gaussian / Solid / Alpha / Pixelation
├── Persistence/                  # 预留，未启用存储
└── Export/                       # 预留，未实现导出
BlurCheckTests/                   # 保留全部算法、导入、性能和取消测试
scripts/                         # 工程生成、静态验证、显式 iOS 测试
.github/workflows/                # IPA 构建、按需 XCTest、手动发布草稿
```

算法模块不依赖 SwiftUI。模块边界目前通过目录和协议组织，尚未拆为独立 Swift Package。Xcode 工程已提交，无需安装 XcodeGen；增加源文件后运行 `python3 scripts/generate_project.py` 再提交工程变更。

## 本地运行与测试

在 macOS / Xcode（CI 固定 Xcode 26.6）安装 iPhone Simulator runtime：

1. 打开 `BlurCheck.xcodeproj`，选择 `BlurCheck` Scheme 和 iPhone Simulator，⌘R。
2. 向 Simulator 相册拖入测试图片，导入同尺寸图片，进入对比、差异分析、效果候选和重建。
3. ⌘U 执行全部测试，或运行 `bash scripts/test_ios.sh`。脚本不跳过测试；结果保存在本地 `build/*.xcresult`。
4. 真机需自行设置签名 Team。仓库输出的无签名 IPA 必须另行签名，不能直接视为可安装/App Store 包。

```sh
python3 scripts/validate_project.py
xcodebuild -project BlurCheck.xcodeproj -scheme BlurCheck \
  -sdk iphoneos -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
bash scripts/test_ios.sh
```

普通 GitHub workflow 使用 `macos-26` + Xcode `26.6`，只编译、打包和上传 IPA，工件保留 14 天，日志在 Actions 页面查看。全套 XCTest 为独立显式操作：手动触发，或提交说明包含 `[run-tests]`。不会因为普通 push 自动启动测试 Simulator。

发布准备使用单独手动 workflow：对同一提交执行全套测试和 Release 编译，成功后才创建 GitHub **草稿 alpha prerelease**，仍只附 IPA，不自动公开发布。详见 [发布检查](docs/RELEASE_CHECKLIST.md) 和 [候选发布说明](docs/releases/0.1.0-alpha.1.md)。

## 大图、取消和资源

分析不限制最长边，基础层保留原图像素；辅助金字塔仅用于多尺度特征。导入仍限制单张 ≤2400 万像素、单帧静态图。

差异特征按 256×256 核心块计算，带 3px 重叠边界；SSIM 使用滑动列矩而非全图 Double 积分图。区域提取使用扫描线填充。完整输入、输出和多个特征图仍常驻内存，因此不保证所有可导入图片都能完成全图分析。

任务前按缓冲区字节估算检查，设备预算为 `min(768 MiB, 物理内存/4)`；差异/重建估算 80 bytes/pixel、拟合区域 64 bytes/pixel，外围输入另估算。超预算明确报错，不自动降低分辨率。估算没有计入所有 OS/GPU/原始压缩 Data 或其他视图开销，不是 OOM 保证或实测峰值。

有显式取消按钮；父任务取消、离开页面、App 非活动及系统内存警告也会取消分析。过期结果不会显示，取消任务结束前不启动替代分配。Core Image、ImageIO、vImage 的单次系统调用通常无法中途打断，取消会在调用前后及像素循环检查，不能保证瞬时结束。

## 已知限制

- 最新版本未编译/测试；尚无 iPhone Release 模式峰值内存、耗时和泄漏实测，暂不应正式发布。
- 需要同尺寸、已对齐图片；无配准。JPEG、噪声、色偏、复杂边缘可能影响区域和参数结果。
- 自动区域是阈值外接框，不是精确分割；超过 1024 个有效碎片会报错。框合并最坏复杂度仍较高。
- Gaussian/Alpha 局部搜索不是全局最优保证。Alpha 假设均匀颜色和透明度、encoded sRGB 合成；效果模型只支持不透明输入。
- Pixelation 仅支持轴对齐方形整数块均值及网格偏移；其他采样算法可能 Unknown。FFT 为有限局部采样。
- 基础组合参数来自单效果拟合，不会自动优化原始效果顺序；框包含未变化像素时重建会暴露范围误差。
- 没有经过独立真实照片数据集验证的统计置信度。没有导出、历史、持久化、快照遮挡、完整 VoiceOver/UI 自动化或 App Store 发布资源。

## 隐私、贡献与下一步

图片处理在本机，无自建联网、AI API、遥测或用户图像磁盘缓存。PhotosPicker 系统提供器可能下载用户选中的 iCloud 图片。清除入口解除本会话引用，不承诺系统零残留或安全擦除。详见 [PRIVACY.md](PRIVACY.md)。

优先完成同一候选提交的 Release 编译与全部测试，修复真实失败项；随后在低内存 iPhone 上测量大图、取消和连续运行，再建立独立真实照片/压缩测试集，最后改善分割、参数搜索和可访问性。

参与开发见 [CONTRIBUTING.md](CONTRIBUTING.md)，许可为 [MIT](LICENSE)。历史阶段说明在 [PHASE_NOTES.md](docs/PHASE_NOTES.md)，不作为当前验证结果。
