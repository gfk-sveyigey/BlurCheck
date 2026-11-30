# Privacy

BlurCheck 在本机分析用户选择的 Original / Processed。App 不调用外部 AI、云分析服务器、广告、遥测或自建网络 API，没有账户体系。

系统 PhotosPicker 仅提供用户明确选择的图片，不请求整个照片库的读取权限。系统照片服务可能为用户选择的 iCloud 图片下载源文件；这是系统提供器行为，不是 BlurCheck 上传或远程分析。

原始图片 Data（可能含 EXIF/GPS/ICC）、方向归一化图像、选区、结果和重建图保存在进程内存中。App 未实现磁盘图片缓存、SwiftData/UserDefaults 持久化、自动保存相册、结果导出或自动同步；因此也没有分析记录数据库。首页“清除已导入图片与结果”会解除该会话的引用；后台任务取消仍需结束才能释放缓冲区，不承诺立即擦除内存或法证安全删除。系统照片库原文件不受影响。

iOS 自身可能维护 PhotosPicker 临时文件、系统日志、崩溃诊断及 App 切换器快照；App 无法把“不写自有缓存”宣称为系统零残留。当前没有快照遮挡功能，处理敏感图片时需考虑这一限制。

`PrivacyInfo.xcprivacy` 声明无跟踪、无收集数据及当前无 Required Reason API 条目。新增 SDK、磁盘/设备 API 或导出功能时必须重新检查声明。仓库没有第三方运行时依赖。GitHub Actions 仅处理仓库代码和合成 fixture，不上传真实用户图片；工件仅 IPA。
