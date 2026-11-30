# Algorithm evidence and acceptance criteria

核心目标是区域级效果逆向推断、参数估计与模拟验证。差异显示本身不是完成效果分析的证据。

## Status vocabulary

- **已实现、待验证**：存在真实输入驱动的模型代码、模拟器和测试，但未完成当前版本实际编译/测试。
- **TODO 未实现**：缺少算法能力，不得显示成功结果、占位参数或虚构置信度。
- **经验证**：必须指向同一候选提交的完整编译和测试证据；测试文件存在不算通过。

当前六类 Detector 均为“已实现、待验证”。不能以本表宣称准确率、参数误差或 JPEG 鲁棒性已经达标。当前尚未运行完整 XCTest，详见 QUALITY_REPORT.md。

## Current evidence matrix

| Detector | 算法依据与参数估计 | Ground Truth 与测试入口 | 模拟与评价 | 弃权 |
| --- | --- | --- | --- | --- |
| Gaussian Blur | Gaussian 平滑导致纹理、边缘和高频衰减；粗网格和局部黄金分割搜索 Core Image radius | `EffectGroundTruth.gaussian`；`EffectDetectorTests.testKnownGaussianRadiiAndModelReconstruction`；`ReverseOptimizationTests.testOffGridGaussianAcrossContentsAndStrengths`、JPEG 案例 | `EffectRenderer` 在原图上下文应用 `CIGaussianBlur`；按实际模拟误差选择半径，非 RGB 差异直接换算半径 | 纹理/高频不足时无候选；多特征及残差不满足时无支持候选，ReverseEngine 返回 Unknown；与 Alpha 等解释接近时保留歧义 |
| Solid Mask | 不透明填充的颜色聚集、纹理/边缘/高频下降；均值、中位数种子及 RGB 坐标优化 | `EffectGroundTruth.overlay(alpha: 1)`；黑/白/彩色测试与压缩颜色测试 | 真实颜色填充，比较全套残差 | 特征或残差不符则不确认；平坦原图无法唯一识别，返回 Unknown |
| Alpha Mask | `P[c]=(1-alpha)O[c]+alpha*C[c]`，共享 RGB 斜率回归、颜色反解、alpha 和颜色局部优化 | 独立 overlay 公式；不同颜色/alpha/内容/JPEG、非均匀 alpha 案例 | encoded sRGB source-over，比较模拟输出与 Processed | 回归退化、相关性不足、非均匀模型不符、透明输入或多指标不通过则不确认 |
| Pixelation | 横纵周期边界与块内平坦性；整数块大小及二维网格偏移搜索 | `ReconstructionTests` 的独立块分组均值生成器；块大小/偏移/区域/JPEG 测试 | 全图网格对齐的块均值模拟；最多 16 个真实模拟候选 | 周期证据不足、超出网格模型或残差不通过则不确认 |
| 渐变遮罩 | 线性方向/起止位置及径向中心/半径搜索；固定几何后八参数共享不透明度与预乘颜色回归，局部几何细化 | `GradientAndLayerTests`：独立端点公式、线性/径向、同层组合与图层不透明度样例源码，未执行 | 预乘端点渐变、真实全分辨率合成、多指标评价 | 方程退化、纹理不足、近透明颜色不可辨识、均匀模型更合适或模拟不匹配时不确认 |

实现文件位于 `BlurCheck/Detectors/<Effect>/`。统一入口为 `Core/ReverseEngine/ReverseEngine.swift`，共同评价器为 `ModelEvaluator`。

每个候选必须实际生成预测，再计算 MAE、MSE、SSIM/结构残差、边缘、颜色、纹理与 FFT 频带残差；不得用任一单指标直接宣布效果类型。颜色/透明度/半径/网格参数只来自真实搜索和拟合。搜索网格中的常量是候选种子，不是预设答案。

Gaussian 的 Ground Truth 和生产模拟目前都基于 Core Image Gaussian API，生成器未调用生产模拟器，但二者并非跨实现的物理独立验证。测试可以验证搜索、裁剪/上下文和参数恢复行为，不能证明能匹配所有第三方 Gaussian 实现或它们的 sigma/radius 定义。mask Ground Truth 独立使用显式合成公式；Pixelation Ground Truth 独立分组计算。

重建 `ReconstructionEngine.render` 不接收 Actual；只有评价阶段读取 Actual。拟合像素范围由实测变化辅助确定，但完整重建按显式几何执行，不允许把目标图像复制进重建来压低误差。

## Explicit algorithm TODOs

- TODO：执行当前版本完整 Ground Truth 测试与 Release 编译，先修复真实失败；目前任何“已验证识别能力”说法都缺证据。
- TODO：增加独立离散 Gaussian 卷积和外部实现样本，明确各实现 radius/sigma、边缘、色彩空间差别，避免只验证同一 Core Image 模型。
- TODO：真实照片、不同 JPEG/噪声/颜色变换下的独立测试集，以及数据驱动阈值验证。当前常量阈值只代表未校准工程判据。
- TODO：真实域统计校准模型及有效性验证；现有分箱/PAV/Wilson 机制没有适用真实照片的训练结果，UI 必须显示未校准。
- TODO：超出线性/径向双端点渐变的非均匀不透明度、羽化边界、透明像素合成、线性色彩空间等额外模型。当前明确限制或 Unknown，不用均匀模型冒充这些能力。
- TODO：中心/其他采样 Pixelation、旋转/非整数网格。当前只有块均值方形整数网格模型。
- 已实现、待验证：最多三层、层内多个效果的结构/顺序/参数、整体不透明度及内部矩形范围的联合搜索；真实渲染、单效果基线、复杂度惩罚和逐层消融。TODO：三层以上、任意软 mask/羽化、未知操作及全局最优保证。
- TODO：精确边界分割与几何配准。变化外接框不是精确处理 mask，也不代表效果类型。

## Release acceptance

准确性证据优先于 UI 完整度。发布/合并算法变更应提供同一提交的参数误差、分类/弃权、区域定位和重建误差报告，不得以漂亮热力图、低 RGB 差或能生成图片代替。不得删除/跳过已有失败测试或悄悄放宽阈值掩盖问题。


## Joint inference evidence (implemented, not validated)

`JointInferenceEngine`、`JointEvaluation`、`JointHypotheses`、`JointParameterOptimizer` 分别负责结构搜索、真实渲染评分、模型/几何提议和整链交替优化。Gaussian/Solid/Alpha/Pixelation 的数学/模拟定义与上表一致。额外常量仅作为待评价种子，所有候选先渲染再按多指标选择，不把 RGB 残差换算为模糊半径。

联合参数来自顺序组合的完整评价目标，优化每层时保留其他层，但更新后重新渲染全链。局部回归仅提供试探更新，后置效果可能使回归假设不成立；只有整链误差下降才接受。范围提议由多特征残差连通框生成，不用于直接宣布效果类别。

`JointInferenceTests` 源码用独立 fixture 组合生成已知 Gaussian→Alpha、局部 Solid→Gaussian 和 JPEG 图；包括自动搜索恢复、模型重建、顺序残差、是否读取目标、缓存和覆盖隐藏效果案例。这些新增测试没有执行，不构成识别能力证明。

联合结果附拟合/空间复核/完整区域误差、相对单效果改进、复杂度惩罚和最小逐层消融收益。空间复核不是独立验证集（初始化可看全图），不能校准概率。顺序/范围接近保留歧义；未通过检查的组合只作明确标注的候选，不覆盖 Unknown。


## 图层内多个效果的证据链

一个推断图层持有完整效果列表，不再用一个参数对象代表整层。`JointLayerProposals` 提议新增层或在已有层中追加效果；`JointParameterOptimizer` 逐层、逐效果交替细化，回归只提供提议，按整条处理链的真实误差决定是否接受。移除检验同时覆盖整个层和层内每个效果。

`ReconstructionEngine` 先执行层内所有效果，再按图层整体不透明度与层输入合成，因此图层边界具有真实计算意义。相同范围且所有图层不透明度为 1 时，部分分组仍等价，不能声称实际分层唯一。仅支持正常合成与共享图层范围，其他混合模式或每效果独立软遮罩仍为 TODO。

渐变几何初值是待评分的搜索候选，不是识别答案；8 参数解受方程秩、物理范围和多特征残差约束，拒绝奇异解而非用固定值补齐。低不透明度端点的颜色可能不可辨识，不能把任意补值描述为测得的颜色。


## 新增渐变模糊：已实现、待编译及验证

- 参数：线性/径向几何 + 两端非负高斯半径。模拟按固定高斯尺度空间的方差权重插值，完整原图邻域，独立于实际处理图。
- 估计：方向/径向起点及强度候选 → 两端半径和几何局部搜索 → 多指标模拟残差排序。要求优于已搜索均匀高斯、存在可辨识半径变化，且通过边缘/高频和多特征检查；否则不支持候选或 Unknown。
- 联合引擎：接入种子、层内参数变体、完整链渲染、复杂度惩罚和现有消融；没有新增任意层数承诺。
- `GradientBlurTests`：独立按列/行直接 CI 可变半径数据、参数误差、重建近似误差、JPEG、均匀模型负例、无纹理弃权。源码保留但未编译执行；径向和复杂联合 Ground Truth 覆盖仍待完善。
- TODO：非线性半径曲线、多节点、任意形状软边、精确逐像素变量核、大图设备性能验证和独立置信度校准。不得用尺度插值近似宣称原始处理流程唯一恢复。

## 最新重构覆盖说明

高斯及渐变模糊的初始化已由 `BlurScaleProfile` / `BlurFieldEstimator` 替代固定强度起点；自动区域改用完整几何支持，联合入口集中检查效果开关，细化预算分配及新图层家族顺序已调整。详见 [反向引擎重构](REVERSE_ENGINE_REFACTOR.md)，其中旧高斯“固定粗网格直接全域搜索”和渐变“固定 4/12/32 起点”的描述仅为历史行为。统一接受阈值仍未校准，新增拒绝原因诊断；没有宣称真实图准确率达标。`ReverseRefactorTests` 仅为待运行源码；Python 独立原型的数值结果不等同 App 验证。

## 渐变曲线参数增补（本地未编译）

`GradientCurve` 定义线性、平方缓入/缓出、smoothstep 与有界幂曲线，位置映射只应用一次。遮罩在同一曲线进度上插值预乘颜色和不透明度，模糊在曲线进度上插值两端半径。旧模型默认线性不变。

渐变遮罩先按线性曲线求初步几何，在最多四个优选几何上尝试曲线种子后重新回归端点；曲线失败时仍应拒绝候选，非穷举。渐变半径场在各候选几何/曲线上拟合端点并进行完整模拟评价。自动幂曲线初值有限（0.5），进入局部优化时可调整指数；不声明任意指数全局识别。联合回归/追加保留曲线，校准参数匹配增加曲线采样比较，版本签名更新使旧校准不兼容。

`GradientCurveTests`：端点/单调性、非线性半径、预乘 Alpha、无效指数；测试源码未运行。UI 支持滑块与手动数值输入及曲线预览；不因此声称反推精度已验证。
