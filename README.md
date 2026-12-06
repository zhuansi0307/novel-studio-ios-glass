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

## 安装

1. 拿 `dist/NovelStudio-unsigned.ipa`（未签名），用你常用的工具重签安装（Sideloadly、AltStore、爱思、ESign、TrollStore 等）。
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
