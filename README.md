# 写作台 iOS

VPS 上「写作台」（`vps-novel-studio/new/server.js`）的原生 iOS 客户端。SwiftUI，iOS 26，界面大量使用液态玻璃，并适配灵动岛与锁屏实时活动。

服务器不用改。App 直接调用现有接口：`/api/login`、`/api/bootstrap`、`/api/poll` 长轮询、`/api/chats`、`/api/tasks`、`/api/books`、`/api/chapters`、`/api/files`、`/api/file`、`/api/upload`。

## 功能

- **聊天**：原创 / 二创筛选，置顶、重命名、删除；对话页提供快捷命令胶囊、发送和停止，可切换工作 / 聊剧情模式，可改模型和思考强度，可开新对话。讨论模式支持「按这条建议修改」。
- **任务**：任务列表显示排队位置、当前步骤、写章进度和拆解阶段。可以发起写章节、润色、审查、规划、拆原著等固定任务；拆原著可以直接从「文件」App 上传 txt。
- **作品**：书架按长篇 / 短篇 / 拆文库分组；作品页可以一键写下一章、聊天或聊剧情；章节阅读器支持字号、宋体 / 黑体切换和上一章 / 下一章。文件浏览可以编辑、上传、新建文件夹。保存前会做修改时间冲突检测。
- **搜索**：搜索标签页可以查聊天、任务和作品。
- **液态玻璃**：标签栏下滑时自动收起，并带底部配件（显示正在跑的 AI 和计时）。卡片、筛选胶囊（选中态在胶囊间流动）、输入栏、发送和停止按钮的切换、信息条、阅读控制条都使用玻璃效果。
- **灵动岛 / 锁屏**：AI 运行时会自动出现。紧凑视图显示状态图标和计时；展开后显示标题、当前步骤、写手阶段和步数，并带「停止」按钮。点击可以直接跳到对应聊天。运行结束后显示完成、出错或已停止，15 分钟后消失。
- **通知**：AI 跑完时推送本地通知，点通知可以打开对应聊天。

## 1.1：缓存与动效

**不卡顿**（跨境网络一个来回几百毫秒，所以尽量不等网络）：

- **本机缓存**：聊天列表、聊天记录、书架、章节目录、章节正文、文件列表都存在 `Library/Application Support/StudioCache`（不进 iCloud 备份，系统空间紧张时也不会被 iOS 清掉）。打开任何页面先显示缓存，后台再同步；同步时导航栏有转圈，断网时显示「离线，显示的是本机缓存」，内容照样能看。不设大小上限，只在手动清除或退出登录时删除。
- **聊天增量加载**：服务器没变化时只回几百字节；有变化只拉最后 40 条，和本机缓存拼起来（400 KB 的长聊天从 159 KB 压缩传输降到 1 KB 以内）。需要服务器 `GET /api/chats/:id` 支持 `tail` / `since` 参数（见下）；旧服务器会自动退回全量。
- **启动预载**：连上后在后台拉最近 20 个聊天和两边书架，点开就是最新的（设置里可关）。
- **所有作品自动离线**：后台把每本书的章节都下到本机，之后按服务器上的修改时间只下新章和改过的章；AI 写完新章（服务器推 `books` 事件）几秒后自动下好（设置里可关）。
- **阅读器**：先显示缓存，同时预读前后章，翻页不等网络；作品页可「缓存全部章节」离线读；记住每章读到哪一段。
- **渲染**：Markdown 解析结果缓存，AI 输出时只有正在写的那条重新解析；消息行做了等值比较，其余消息不重绘；往上翻看历史时不会被新输出拽回底部。
- 同一地址同时只发一个请求；连接复用，省掉重复的 TLS 握手。

**模型与写手（和网页版一致）**：

- 主任务引擎可选 **Claude Code** 或 **Antigravity CLI**（Antigravity 模型列表来自服务器的 `agyModels`，「账户默认」= 不指定）。Claude 引擎下可选账号、模型、思考强度。
- 正文写手：沿用工作区默认 / Claude Code / Antigravity CLI / Google AI Studio 网页，各自的模型与思考等级；手动润色写手同理。
- 用在四个地方：聊天里点顶部的模型标签（或右上角菜单「模型与写手」）、新聊天、发起任务、设置里的「工作区默认」。工作区默认写到服务器的 `/api/settings/workspace-main` 和 `workspace-writer`，网页版同步生效。

**和网页版功能对齐**：

- 聊天：输入「/」弹出命令；聊剧情 / 工作切换；压缩上下文（点上下文标签）；绑定作品；开新对话；AI 回复里的文件路径可点开；复制回复；多选批量删除。
- 作品：分页 章节 · 版本 · 参考原文 · 文件（拆文库原著是 拆解 · 文件）；永久删除作品（输入书名确认）。
- 章节资料：写手记录（发稿提示词、材料、原始输出、回执）、清空记录、手工编辑、修改与润色对比。
- 书稿版本：逐段对比（段内逐字标增删）、左右对照、各稿全文、对比当前正文或其他记录；采用某稿、基于某稿编辑、下载整本、删除。
- 文件：修改备注、预览改动、修改记录与恢复、在新聊天里引用。
- 参考原文：上传、删除、注入上限；二创拆解：阶段与分批进度、产物、继续拆解 / 建文风索引、上传要拆的书。
- 设置：连接与账号（服务商账号、测试、默认账号）、写手服务（AI Studio 检查、输出格式、Antigravity 模型刷新）、原创 / 二创检索、写手提示词、润色提示词、工作区默认模型与写手、外观。
- 阅读器：AI 朗读（分段 / 整章、语速、跟读、角色与音色、朗读密钥、锁屏播放）、写润色规则。

**液态玻璃与动效**：

- 卡片点开时**缩放过渡**成详情页（聊天、任务、作品），返回时缩回卡片。
- 背景网格缓缓流动（24 帧；设置里可关，系统「减弱动态效果」时静止）。
- 运行中的聊天 / 任务卡片边缘有流光描边；状态文字淡入淡出；符号呼吸、旋转、弹跳。
- 列表卡片滚到边缘轻微缩小变淡；新消息从下方弹起；AI 输出时显示跳动的点。
- 聊天里往上翻时出现玻璃「回到最新」按钮，带新消息数。
- 阅读器往下读时控制条收成一颗显示进度的玻璃胶囊，往回滑展开（玻璃形变过渡）。
- 输入框按模式变色（聊剧情偏青色、AI 运行时偏主题色），发送 / 停止按钮玻璃形变；发送、完成、切换时有触感反馈。
- 标签栏下的配件在标签栏收起时自动精简。

### 服务器端改动（已在 VPS 上改好）

`server.js` 里 `GET /api/chats/:id` 增加两个可选参数，网页版不带参数，行为不变：

- `since=<updated>`：聊天的 `updated` 没变且没在运行 → 回 `{chat: 元数据, messages: [], unchanged: true}`。
- `tail=N`：只回最后 N 条消息，另附 `total`（总条数）和 `offset`（第一条的下标）。

`GET /api/chapters` 的每一章多了 `mtime`（正文文件修改时间），App 用它判断本机缓存的章节是不是最新。

## 安装

1. 下载未签名 IPA：每次构建都会发一个 Release，固定链接 `https://github.com/zhuansi0307/novel-studio-ios-glass/releases/latest/download/NovelStudio-unsigned.ipa`（手机上可以直接把这个链接填进 ESign / 全能签之类的「从网址导入」）。用你常用的工具重签安装（Sideloadly、AltStore、爱思、ESign、TrollStore 等）。
   - 包里带一个 Widget 扩展 `PlugIns/StudioWidget.appex`（灵动岛需要它）。重签时保留扩展，扩展的 Bundle ID 需要以主 App 的 Bundle ID 为前缀。主流工具会自动处理。
   - 默认 Bundle ID：`com.norval.novelstudio` / `com.norval.novelstudio.widget`
2. 打开 App，填服务器地址（例如 `https://你的域名` 或 `http://IP:8850`，HTTP 也可以），密码和网页版一样（AI 管理台密码）。

## 关于灵动岛的刷新

iOS 只允许 App 在前台，或刚切到后台的大约 30 秒内更新实时活动。之后：

- 计时由系统自己走，不需要 App 刷新。
- 系统给后台刷新机会时，App 会拉一次进度。
- 回到 App 时立刻补上最新步骤。运行结束后，灵动岛会在下次刷新时变成完成状态。

要在锁屏久了以后仍然实时更新，需要服务器通过 APNs 推送，这需要付费开发者账号的推送密钥。目前没有实现。

## 构建

需要 Xcode 26（iOS 26 SDK）。仓库里只有源码和 `project.yml`，工程用 XcodeGen 生成：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project NovelStudio.xcodeproj -scheme NovelStudio -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/NovelStudio.app Payload/
zip -qry NovelStudio-unsigned.ipa Payload
```

`.github/workflows/build-ipa.yml` 在 GitHub Actions 的 macOS 机器上执行这套流程，产物就是未签名 IPA。

## 目录

```
project.yml                     XcodeGen 工程描述
NovelStudio/App                 入口、标签页、底部配件
NovelStudio/Core                接口、数据模型、长轮询、实时活动同步
NovelStudio/Features            各页面
NovelStudio/UI                  玻璃组件、Markdown 渲染
Shared/                         App 与 Widget 共用：活动属性、停止按钮 Intent、钥匙串
StudioWidget/                   灵动岛与锁屏实时活动
```
