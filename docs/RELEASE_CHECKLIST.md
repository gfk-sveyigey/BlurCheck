# Release checklist

候选版本：`0.1.0-alpha.1`。当前只准备草稿材料，未创建远程 tag、Release 或发布包。

## Required gates

- [x] 分层目录、Detector 协议、独立渲染/评价路径审查。
- [x] 保留全部已有测试，补充取消、资源、边界与分块 SSIM 回归。
- [x] MIT License、贡献指南、隐私说明和应用隐私清单。
- [x] VERSION、候选说明、手动草稿发布 workflow。
- [ ] 仓库所有者授权将当前全部修改推送到审查分支。
- [ ] 同一提交 Xcode 26.6 真机 Release 编译成功，IPA 结构和隐私清单检查成功。
- [x] 按用户最新指示停止 XCTest 执行；源码全部保留，不声称测试通过。
- [ ] 检查编译警告，特别是 Swift 并发与 SDK 行为。
- [ ] 真机手动验收选图、EXIF、尺寸不匹配、多选区编辑、候选、组合与四图显示。
- [ ] iOS 17 和当前 iOS 的 iPhone 兼容性验证。
- [ ] Release 模式 Instruments：Allocations、Leaks、VM Tracker、Time Profiler；12MP/24MP、长条图、Alpha、大范围及多个区域。
- [ ] 记录取消到后台任务结束延迟；10 次重复运行/重新导入后内存回落；预算报错和内存警告。
- [ ] 签名后的 IPA 真机安装与启动（无签名工件不能证明可直接安装）。
- [ ] 维护者审查并授权公开发布；清晰标为 alpha，不声称原流程唯一或具备未验证置信度。

## Prepared workflow

仅在明确授权后推送。推送后只执行编译和 IPA 打包，等待构建 CI 结束。编译失败时定位原因并修复，不宣称未执行的算法测试通过。

完成真机/编译检查后，在 GitHub Actions 选择 `Prepare draft prerelease` 并手动执行目标分支。流程读取 VERSION，只接受 alpha 版本；拒绝覆盖已有 tag，编译同一提交、打包 IPA，并创建 **draft + prerelease**。该 workflow 不公开发布草稿，不能绕过人工真机和性能验收。

草稿的 Release Notes 使用 `docs/releases/<VERSION>.md`。核对目标 SHA、编译、版本、工件和未执行测试的说明后，再由维护者决定公开；此前不得将“已准备”描述为“已发布”。发布后如需回滚，优先撤回/标记有问题的版本并发布修复，不改写已有标签。
