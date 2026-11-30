# BlurCheck release-readiness report

检查日期：2026-11-30（UTC）。候选：`0.1.0-alpha.1`。审查对象是当前本地工作区，包含尚未提交的 Phase 2–6 修改，**不是 HEAD `e660444` 的已验证二进制**。

## 最新验证策略

用户最新指示：以后不再运行 XCTest。已请求取消本轮测试任务，移除 XCTest workflow 和发布流程中的测试执行，保留全部测试源码。下文的完整测试验收要求是当时审查记录，现由此策略替代；测试不得标记为通过。

`b1fad55` 的 [Release 编译及 IPA](https://github.com/gfk-sveyigey/BlurCheck/actions/runs/46347069644) 已成功，工件仅包含 IPA。已下载检查包完整性、iPhoneOS/iOS 17 元数据及隐私清单。对应 [XCTest 任务](https://github.com/gfk-sveyigey/BlurCheck/actions/runs/46347069622) 在执行中收到用户取消指示，未以测试通过作为结论。当前配置修订的构建结果待 CI 完成。

## Decision

**未达到正式发布条件。** 已完成源码审查、修复和静态检查，尚缺当前版本 Xcode 编译、完整 XCTest、Simulator/真机手动验收及性能测量。不得将历史成功 CI 或静态检查称为本候选编译/测试通过。

## Build and test report

| 项目 | 真实结果 |
| --- | --- |
| 当前候选真机 Release 编译 | 未执行：Linux 无 Xcode，且未获本次推送授权 |
| 当前候选完整 XCTest | 未执行；54 个测试方法已存在，无通过率可报告 |
| 当前候选 IPA | 未生成；旧 IPA 不包含本候选全部功能 |
| Instruments / 真机峰值内存与耗时 | 未测量，不宣称达标 |
| 工程对象/文件/Scheme 检查 | 通过：156 个对象、51 个 Swift 源文件、有效 Scheme XML |
| 算法/UI 依赖边界检查 | 通过：Core / Models / Detectors 不 import SwiftUI |
| 隐私清单与发布文档检查 | 通过：无收集/跟踪声明，清单纳入资源构建 |
| 三条 workflow YAML 语法 | 通过：普通 IPA、显式 XCTest、手动草稿 prerelease |
| Bash 测试脚本语法 | 通过：`bash -n scripts/test_ios.sh` |
| 工程生成器确定性 | 通过：连续生成工程 SHA256 相同 |
| Git diff 空白检查 | 通过：`git diff --check` |
| 已提交测试保留检查 | 通过：原 6 项导入与 11 项差异测试名称全部仍存在；其余本地阶段测试亦保留 |

历史参考：`e660444` 的 [Release 编译及 IPA](https://github.com/gfk-sveyigey/BlurCheck/actions/runs/46342252473) 曾成功；该版本的测试任务因后续指示已请求取消。更早的 `33d59b0` [6 项导入测试](https://github.com/gfk-sveyigey/BlurCheck/actions/runs/46338785398) 曾通过。两者均不验证当前新增 Detector、优化、校准或重建代码。

### Current test inventory (not executed)

| 套件 | 方法数 | 范围 |
| --- | --- | --- |
| ImageImportTests | 6 | 严格尺寸、EXIF 八方向、ICC/Alpha、无效解码 |
| DifferenceEngineTests | 12 | 像素/边缘/SSIM、多尺度、定位 IoU、多区域、选区、分块接缝、性能与取消 |
| EffectDetectorTests | 9 | 已知半径/颜色/alpha、Unknown、歧义、JPEG、透明/不均匀输入 |
| ReverseOptimizationTests | 5 | 内容/强度/压缩矩阵、优化不退步、指标公式、搜索边界 |
| ConfidenceCalibrationTests | 5 | PAV、Wilson、Brier/ECE、去重、防泄漏、适用域与序列化 |
| ReconstructionTests | 9 | 四效果重建、多区域/重叠/组合、目标独立性、残差、网格与 JPEG |
| ExecutionSafetyTests | 4 | 丢弃旧结果、父任务取消、拒绝重叠、错误恢复 |
| ResourceSafetyTests | 4 | 预算、溢出、长边不缩放、预取消及非法坐标 |
| 合计 | 54 | 所有 suite 交给同一 Scheme 执行，无跳过过滤 |

## Architecture review and fixes

- UI、数据、差异/区域/拟合/校准、Detector、重建按目录分层，统一 `EffectDetector`；不把算法藏进 SwiftUI。
- 把 ReconstructionModel 从 View 拆出；共享 `AnalysisWork<Value>` 管理后台任务，不使用随机分数。
- 统一渲染器只接受 Original/参数/几何；Actual 只用于拟合和评价，不用于“补齐”重建。拟合 support 与完整几何重建不同，这一差异明确展示而不隐藏。
- Xcode 使用物理目录对应的可浏览 groups；加入可重复生成脚本，源文件与隐私资源均纳入工程。
- 目前仍是单 App target 的逻辑模块，不虚称独立 package 隔离。

## Memory, performance and cancellation

- 图像基准层完整分辨率，保留现有 24MP 导入限制，不设置最长边上限。辅助金字塔仅为多尺度特征。
- 256×256 核心块及 3px halo、滑动 SSIM 列矩、扫描线区域填充减少临时内存。全图多张 Float/RGBA 图仍常驻内存。
- 新增分配前字节估算与溢出检查；设备预算 `min(768 MiB, physicalMemory/4)`。全图差异/重建按 80 B/px 估计，区域拟合按 64 B/px，外围输入单独估算。约 12MP 的 80 B/px 项为 916 MiB，会超过最高 768 MiB 预算；24MP 导入成功不表示可全图分析。这是明确拒绝而非隐式缩图。
- 估算未包含所有原始压缩 Data、OS/GPU 和其他页面持有内存，不能保证避免系统终止，不能代替测量；后续需要磁贴输出/流式评价进一步支持大图。
- 共享任务控制器转发父任务取消，丢弃过期/非合作结果；取消工作结束前拒绝重叠执行，避免重复大缓冲区分配。
- 页面提供取消按钮，离开页面/进入非活动/内存警告取消分析。导入可取消和清除；解码完成不会把取消前结果重新写回。
- 保留已完成差异结果直到用户修改/离开会话，防止进入重建子页时把导航来源移除。
- ImageIO/Core Image/vImage 单次系统调用仍不可强制中断；不能承诺取消延迟或即时释放。
- 多边形合法性在像素循环前检查，循环使用已验证包含测试，避免每像素重复面积/合法性计算。
- 区域框合并最坏复杂度仍高；碎片上限 1024。完整参数搜索/组合重建可能耗时长，需真机测量。

## Errors and privacy

- 严格尺寸、无效数据/方向、超资源预算、溢出、区域越界、非法参数、透明合成不支持、碎片过多和繁忙任务返回明确错误。
- Unknown 与运行错误分开：证据不足不是算法成功，也不伪造参数。模型分数不是统计概率。
- 源码审查未发现 App 自建网络调用、AI API、遥测、持久化图片或日志输出图片信息。
- PhotosPicker 仅选择项；iCloud 提供器可能联网下载。App 内存保存原始元数据，清除不宣称安全擦除或系统零残留。
- PrivacyInfo.xcprivacy 纳入构建，声明无跟踪、无数据收集及当前无 Required Reason API 使用。需对后续 SDK/API 变化复核。
- MIT License、CONTRIBUTING、PRIVACY、VERSION、发布说明和手动 draft prerelease workflow 已准备，未创建远程 Release/tag。

## Remaining release gates and recommendations

1. 先授权推送候选修改，完成同一提交的 Release 编译和全套 XCTest；逐项修复真实失败，不删/跳过测试掩盖。
2. 对低内存真机和 iOS 17 进行功能、签名安装及性能验收，记录内存峰值、取消延迟和重复运行回落。
3. 建立独立真实照片/压缩测试集与校准模型，保留源图级训练/验证隔离；当前一律未校准。
4. 优先改造全图常驻特征/输出为磁贴或流式处理；再优化区域合并、Pixelation 网格筛选及多效果拟合。
5. 补充可访问性、局部放大/导出和 App Store 图标/签名/资料；当前只准备 GitHub alpha，而非 App Store 生产版本。

当前发布阻塞来自缺少实际编译/测试与设备验证，而不是文档中已声明的成功结果。按 `RELEASE_CHECKLIST.md` 更新证据后再决定公开版本。
