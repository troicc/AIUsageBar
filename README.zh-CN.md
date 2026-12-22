# AIUsageBar

<p align="center"><a href="README.md">English</a> · 简体中文</p>

<p align="center">
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/menu-overview-dark.png"><img src="docs/screenshots/zh/menu-overview-light.png" alt="AIUsageBar 菜单：Claude、z.ai 和 DeepSeek 的额度环" width="388"></picture>
</p>
<p align="center">
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/status-items-dark.png"><img src="docs/screenshots/zh/status-items-light.png" alt="菜单栏额度环：100%、72%、41%、18%、9%" width="560"></picture>
</p>

<p align="center"><b>所有 AI 额度、重置时间和花费，菜单栏一眼看清。</b><br>
面向 macOS 12 Monterey 及更新系统的原生菜单栏应用，内置 CodexBar 完整 provider 引擎。</p>

## 界面一览

### 额度一眼看清

<p align="center">
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/menu-claude-dark.png"><img src="docs/screenshots/zh/menu-claude-light.png" alt="Claude 子菜单：额度环、各窗口、Token 与费用" width="388"></picture>
</p>

- **每个服务商一个环**，类似电池小组件：颜色随剩余量变化，环中是品牌图标，下方是重置倒计时；剩余最少的排在最前。
- **菜单栏额度环**，剩余低于 15% 变红；也可以改为显示已用或剩余百分比，或服务商图标。
- **用量节奏预测**（「17小时47分后用尽」「进度正常」）；额度重置时还有一段小动画：环重新填满，然后发光。

### 看得懂的额度趋势

<table>
<tr>
<td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/quota-trend-weekly-hover-dark.png"><img src="docs/screenshots/zh/quota-trend-weekly-hover-light.png" alt="每周额度趋势：整个订阅周期，悬停显示读数" width="390"></picture></td>
<td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/quota-trend-five-hour-hover-dark.png"><img src="docs/screenshots/zh/quota-trend-five-hour-hover-light.png" alt="5 小时额度趋势：近 24 小时，悬停显示读数" width="390"></picture></td>
</tr>
</table>

- **整个订阅月一条连续曲线**。Mac 休眠期间的空档用灰线连接，每次重置都在准确的时间点落下。
- **鼠标悬停任意位置**，蓝点吸附到真实读数，显示当时用了多少额度、读数时间。
- **左右滑动、拖动或按 ‹ ›** 回看历史，历史**永久保存**（每天约 15 KB）；曲线下方的色条标出每一段有记录的时间。
- **看得见把握有多大的预测**：根据你自己过去几周的使用推演出几百种走法，画成一片可能范围，并给出撑到重置的概率；鼠标移到未来的时间点，可看到届时预计用掉多少。
- **额度到底有多大**：用本机 Claude Code 的 API 等价费用实测同样的额度能用多久，加倍、缩水或换模型都看得出来，不只是看百分比。只用你自己的实际读数，官方公告不参与计算。
- **额度花在哪**：账号提供时显示 Claude 官方按产品占比（Claude Code、Cowork、聊天）；否则根据本机活动估算 Claude Code 与网页/其他设备的占比。

### 单个服务商详情，或全部一起看

<table>
<tr>
<td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/detail-claude-dark.png"><img src="docs/screenshots/zh/detail-claude-light.png" alt="Claude 详情弹窗：额度环与趋势" width="390"></picture></td>
<td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/all-providers-dark.png"><img src="docs/screenshots/zh/all-providers-light.png" alt="全部服务商总览" width="620"></picture></td>
</tr>
</table>

### 永不清理的用量数据

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/settings-usage-data-dark.png"><img src="docs/screenshots/zh/settings-usage-data-light.png" alt="用量数据设置页：Token 历史、模型与服务商分布" width="980"></picture>

- 本地 Token 账本**从不自动清理**：从 24 小时到全部历史，按模型和服务商拆分，可导出 CSV 和完整 JSON。
- 按 API 价格估算费用；未知价格留空而不是画成 0，部分估算标注 `≥`。

### 60+ 服务商，几步配置完成

<table>
<tr>
<td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/settings-providers-dark.png"><img src="docs/screenshots/zh/settings-providers-light.png" alt="服务商设置：官方 Logo 与配置步骤" width="490"></picture></td>
<td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/zh/settings-menu-bar-dark.png"><img src="docs/screenshots/zh/settings-menu-bar-light.png" alt="菜单栏设置：实时预览" width="490"></picture></td>
</tr>
</table>

- 上游引擎注册的全部服务商，带官方 Logo、分步认证说明；选择菜单栏样式时可实时预览。

<sub>截图由应用自身的界面配合真实用量数据渲染，账号信息已替换为占位内容。</sub>

## 交付范围

> 本项目已改名为 AIUsageBar。首次启动时，应用会把改名前安装留下的设置、用量历史、provider 配置文件和开机启动项自动迁移过来。

AIUsageBar 是面向 **macOS 12 Monterey** 的 AI 用量 / 额度 / 花费菜单栏应用。它内置上游开源项目 [CodexBar](https://github.com/steipete/CodexBar)（MIT）的完整 provider 数据引擎，并采用整包更新架构，UI 层为 Monterey 原生重写。安全自动更新是否可用仍取决于实际签名、密钥和 appcast 配置。

当前固定的上游引擎版本见 `ENGINE_VERSION`。构建时会拉取该 tag 的 `CodexBarCore + CodexBarCLI`，因此 provider 列表、抓取器、解析器、认证来源、状态探针和配置结构都由上游维护，而不是在本项目里手工复制一份 provider 清单。

### 保留

- 上游 tag 注册的全部 provider，以及未来新增 provider 的自动跟进机制。
- Web Cookie、CLI/RPC/PTY、OAuth、本地文件/数据库、API key、云凭据和状态页等上游数据来源。
- 与上游相同的 provider 启用/禁用、配置文件和 API key 存储命令。
- 浏览器 Cookie 刷新和缓存清理入口；刷新失败时由上游保证不覆盖原有有效缓存。
- 合并菜单栏图标或每 provider 独立图标；状态项可显示 meter、已用百分比、剩余百分比或 provider 图标。
- Session/weekly/extra quota、重置时间、credits、状态、账号、套餐和错误信息。
- 紧凑的图形化 provider 总览，以及直接锚定菜单栏图标、跟随系统外观的详情 popover；数据仍来自上游 CLI JSON，原始输出可直接通过内置 helper 查询。
- 删除信息重复且固定深色的旧 Dashboard Popover 菜单入口；单 Provider 详情与全部 Provider 总览均改为锚定菜单栏图标、跟随系统外观的原生弹窗。
- 默认左键直接打开 macOS 原生状态菜单；菜单内包含可配置 Overview、Provider/账号子菜单、指标、额度、重置时间、pace 和服务状态。z.ai 的紧凑主值明确优先显示 5h 额度，MCP/月度窗口仍保留在完整详情中。
- 详情历史图分别标明 tokens、cost、requests 或 5h quota；有两类数据时使用独立图表和刻度，不再用柱图、折线重复表达同一序列。
- 智谱 z.ai 的逐小时/逐模型 token 会按时间戳去重并永久保存在 Application Support，逐步形成真实的 30 天与全时段本地历史；Codex/Claude 的 input、output、cache read、cache creation 和 total 日数据也会长期入账，不把 5h quota 百分比伪装成 token。
- Claude 历史按实际模型归属统计：GLM 等第三方模型保留为独立的「Claude Code · Other models」数据来源，不混入 Claude，也不与 z.ai API 数据重复合并。混用日期只有在模型 token 明细与日总量一致时才拆分；未知归属单独保留。
- Codex/Claude 的模型 token 明细会持久保存并在 Usage Data 中逐项显示。美元金额是本地日志的 API 价格估算，不是订阅账单或官方额度消耗；未知价格留空，图表不再画成零。首次修正旧桶前会保存 `token-history-before-model-attribution.json` 备份。
- 今日/30 天卡片与每日费用曲线均保留已知金额：存在未定价模型时显示 `≥`、部分估算标记和具体模型说明；仅完全未知的费用保留曲线缺口。Top model 分为最近 10 个本地日历日（含今天）和 Today 两项，按 token 数排名，不受价格是否已知影响。
- 设置新增 Usage Data，可查看 24h、7d、30d、90d、1 年和全部历史，以及模型/Provider 分布；可导出当前筛选的 CSV 或包含全部明细的 JSON，账本不会自动清理。
- Manual、固定间隔和 Adaptive 刷新模式、打开菜单刷新、服务故障/恢复与额度阈值通知。
- macOS 原生应用菜单、真实的 ⌘R / ⌘, / ⌘Q、滚动详情和 VoiceOver 描述。
- 账户隔离的本地 quota/余额差历史；无法可靠归属的长间隔不会冒充当天消费。
- Claude、Codex、Cursor 等上游支持的 cost 详情。
- Sparkle 2.9.4 整包更新集成；真正可工作的安全自动更新仍要求仓库配置真实密钥和签名 appcast。
- Universal 2：Intel 与 Apple Silicon。
- LaunchAgent 登录启动，避免依赖 macOS 13 的 `SMAppService`。
- 每日检查 CodexBar 上游 release；自动创建升级 PR 还要求仓库开启“Allow GitHub Actions to create and approve pull requests”。

### 不伪装成已经完全复刻

- 原版 SwiftUI 设置页、confetti、全部专属动画和每个 provider 的专属登录视图没有逐像素搬运。
- WidgetKit 桌面小组件不移植；它属于新系统 target，不是 macOS 12 可实现的同等功能。
- DeepSeek/Venice 的多 Token 账号可在 App 内新增、验证、切换和删除；某些 provider 的复杂 organization、设备流或专属 OAuth 仍需按上游文档在相应 CLI、浏览器或配置文件中完成。

换句话说：**全部 provider 数据能力与整包更新架构是核心兼容目标；签名更新链路需要单独配置，新系统专属视觉组件也不在兼容承诺内。**

## 架构

```text
AIUsageBar.app
├── Contents/MacOS/AIUsageBar             AppKit 菜单栏 shell，最低 macOS 12
├── Contents/Helpers/AIUsageEngine        上游完整 provider 引擎（上游构建产物 CodexBarCLI）
└── Contents/Frameworks/Sparkle.framework 整包自动更新
```

刷新时 AppKit shell 默认执行：

```bash
AIUsageEngine --format json --json-only --status
```

这只查询配置中已启用的 provider，不会用 `--provider all` 强行同时访问几十个未配置服务。App 使用容错 parser 生成图形化 dashboard；如需查看尚未映射到卡片的原始 provider 字段，可直接运行内置 `AIUsageEngine`。

## 最快落地：用 GitHub Actions 构建

你的 Monterey 机器不需要升级，也不需要安装 Swift 6.2。编译发生在 GitHub 的 macOS 26 runner（Swift 6.2+），产物明确设置 `MACOSX_DEPLOYMENT_TARGET=12.0`，并用 `vtool` 检查 app bundle 内每个 Mach-O，包括 Sparkle 的 XPC/updater。

### 1. 建立你自己的公开仓库

默认的 GitHub Raw appcast 与 Release 下载不携带认证，因此仓库必须公开；私有仓库需要改用你自己的公开 HTTPS appcast/下载服务器。

解压后在目录内执行：

```bash
git init
git add .
git commit -m "Initial Monterey compatibility build"
git branch -M main
git remote add origin https://github.com/<你的账号>/<你的仓库>.git
git push -u origin main
```

### 2. 生成 Sparkle EdDSA 密钥

在工程目录直接执行（脚本优先使用 `gh`，没有时自动改用 macOS 自带的 `curl`）：

```bash
Scripts/setup_sparkle_keys.sh
```

脚本会：

1. 下载 Sparkle 2.9.4 官方工具（不依赖 Homebrew）；
2. 在登录钥匙串生成 EdDSA 密钥；
3. 输出 `SUPublicEDKey`；
4. 把私钥导出到 `~/.config/aiusagebar/sparkle-private-key`，权限为 `0600`。

私钥绝不能提交到仓库。

### 3. 配置 GitHub 仓库

在 GitHub 仓库的 **Settings → Secrets and variables → Actions** 中设置：

| 类型 | 名称 | 内容 |
|---|---|---|
| Repository variable | `BUNDLE_ID` | 例如 `com.yourname.aiusagebar` |
| Repository secret | `SPARKLE_PUBLIC_KEY` | `generate_keys` 输出的 `SUPublicEDKey` |
| Repository secret | `SPARKLE_PRIVATE_KEY` | 私钥文件的完整内容 |

没有 Apple Developer 账号也能构建个人使用的 ad-hoc 版本。正式公开分发再添加：

| Secret | 内容 |
|---|---|
| `DEVELOPER_ID_P12_BASE64` | Developer ID Application 证书 P12 的 Base64 |
| `DEVELOPER_ID_P12_PASSWORD` | P12 密码 |
| `CODE_SIGN_IDENTITY` | 完整 Developer ID Application identity |
| `APPLE_ID` | notarization Apple ID |
| `APPLE_TEAM_ID` | Team ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password |

release workflow 在证书齐全时使用 hardened runtime、secure timestamp、notarization 和 stapling；否则明确发布 ad-hoc 构建。手工签名脚本按 Sparkle 官方要求由内到外重签 Installer/Downloader XPC、Autoupdate、Updater.app 和 framework，并保留 Downloader 的 entitlement。

### 4. 取得第一版应用

推送 `main` 后，打开 GitHub **Actions → Build Monterey Compatibility App**。成功后下载 artifact：

```text
AIUsageBar.zip
```

解压并把 `AIUsageBar.app` 放入 `/Applications`。首次打开 ad-hoc 构建时，可能需要在 Finder 中右键 → Open；正式 Developer ID + notarized 版本没有这类自签名摩擦。

### 5. 发布自动更新

在 `main` 上准备好发布提交后，推送一个未使用过的语义版本 tag（例如 `v0.7.0`）。release workflow 会拒绝不属于 `origin/main` 的 tag：

```bash
git tag -a v0.7.0 -m "AIUsageBar 0.7.0"
git push origin v0.7.0
```

`release.yml` 会自动：

1. 构建 arm64 与 x86_64；
2. 递归合并 app 内所有 Mach-O，而不仅是主程序；
3. 验证最低系统版本；
4. 签名，并在凭据齐全时 notarize/staple；
5. 发布 GitHub Release ZIP；
6. 通过 stdin 把 Sparkle 私钥交给 `generate_appcast`；
7. 验证 appcast 中存在 EdDSA 签名；
8. 自动把 `appcast.xml` 提交到 `main`。

以后每次发布只需要在 `main` 的目标提交上提高版本并推送新 tag，例如：

```bash
git tag -a v0.7.1 -m "AIUsageBar 0.7.1"
git push origin v0.7.1
```

应用会按 `SUFeedURL` 自动检查、后台下载并安装完整新 bundle。

## Provider 配置

打开菜单栏 → **Settings → Providers**：

- 勾选或取消任意 provider；
- `Save & Verify` 以 `0600` 权限原子写入上游配置，再执行结构校验和 provider 实际探测；任一步失败都会恢复原配置；
- `Refresh browser session…` 调用上游 Cookie importer，并允许用户主动确认 Keychain 提示；
- `Clear browser cache` 只清理选定 provider 的缓存；
- `Open config file` 打开上游共用配置；
- `Provider docs` 打开上游文档。
- `Connection & service` 显示当前账号、来源、套餐、额度和服务状态；Token Account provider 还可直接切换或删除已保存账号。

在 **Settings → General / Menu Bar / Notifications** 中还可以选择：

- Manual、固定间隔或 Adaptive 刷新，以及是否打开菜单时刷新；
- 合并/分离图标、状态项样式、已用/剩余额度、Overview 行数、账号名、指标、重置时间和服务状态；
- 服务降级/恢复通知、额度阈值通知和阈值百分比。

配置路径：

```text
~/Library/Application Support/AIUsageBar/config.json
```

应用启动引擎时会通过 `CODEXBAR_CONFIG` 指向这个文件。改名前的版本使用引擎默认的 `~/.config/codexbar/config.json`（或 `~/.codexbar/config.json`），首次启动时会自动移动过来。

常用的 base URL、workspace、region、token account 和 manual cookie 可在设置中配置；更复杂的 organization/AWS 等字段继续使用上游 config schema。也可在内置 helper 上直接运行上游 CLI：

```bash
HELPER="/Applications/AIUsageBar.app/Contents/Helpers/AIUsageEngine"
export CODEXBAR_CONFIG="$HOME/Library/Application Support/AIUsageBar/config.json"

"$HELPER" config providers --json --pretty
"$HELPER" config enable --provider grok
"$HELPER" config disable --provider cursor
printf '%s' "$OPENROUTER_API_KEY" | \
  "$HELPER" config set-api-key --provider openrouter --stdin
"$HELPER" config validate --format json --pretty
```

浏览器 provider：

```bash
"$HELPER" cookie refresh --provider cursor --allow-keychain-prompt
"$HELPER" cache clear --cookies --provider cursor
```

## 跟随上游 provider 更新

`ENGINE_VERSION` 固定到一个明确的 CodexBar release tag。`upstream-sync.yml` 每天查询上游最新 release：

- 有新 tag：更新 `ENGINE_VERSION` 并创建 PR；
- PR 自动运行 universal build 与 Monterey deployment-target 检查；
- 只有兼容构建通过才合并；
- 合并后推送你自己的 release tag，即通过 Sparkle 发给 Monterey 用户。

`fetch_engine.sh` 还会读取该 CodexBar tag 实际依赖的 SweetCookieKit 和 Commander 版本，而不是硬编码。Commander 本身在 0.2.1 的 manifest 中声明 macOS 14，因此脚本会把它固定到本地 checkout、改写上游依赖并与 CodexBar、SweetCookieKit 一起降到 macOS 12。脚本支持：

```text
Patches/Engine.patch
Patches/SweetCookieKit.patch
Patches/Commander.patch
```

如果未来上游在 Core/CLI 中引入 macOS 13/14-only API，CI 会直接失败；修复应写进对应版本化 patch，而不是静默发布坏包。

本地增量构建会对 `ENGINE_VERSION`、fetch/patch 脚本和所有兼容 patch 计算指纹。任一输入变化时会重新获取 vendor tree；即使已有 `build/engine/<arch>/CodexBarCLI`，打包也会重新走 Swift 的增量构建并复制当前引擎，避免 UI 与 helper 版本错配。

## 本地构建

完整 App 构建需要新版本 Xcode/Swift 6.2，但目标产物仍是 macOS 12。本机只有 Swift 5.6 时，可把 GitHub Actions 作为正式构建门禁，并先运行不依赖 SwiftPM 6.2 manifest 的轻量回归：

```bash
python3 Scripts/test_monterey_patcher.py
python3 Scripts/test_ui_contract.py
python3 Scripts/test_release_contract.py
Scripts/test_cost_history_parser.sh
Scripts/test_provider_auth.sh
```

### Swift 5.6 本机直接生成临时验证 App

已经安装过一个可用 AIUsageBar（或改名前的旧版）时，可以不解析 SwiftPM 6.2 manifest，直接把当前工作树的 AppKit/SwiftUI UI shell 分别编译为 `arm64`、`x86_64`，再合并为 Universal 2：

```bash
AIUSAGEBAR_LOCAL_TEMPLATE_APP="/Applications/AIUsageBar.app" \
AIUSAGEBAR_LOCAL_DISPLAY_NAME="AIUsageBar Local Validation" \
AIUSAGEBAR_LOCAL_VERSION="0.10.0" \
Scripts/build_local_validation.sh
```

脚本会自动：

1. 为两种架构直接编译当前 `Sources/AIUsageBar/*.swift`；
2. 从模板 App 复制使用量引擎、Sparkle framework、Info.plist 和资源（改名前的模板会被转换成新的可执行文件名、引擎名和 Bundle ID）；
3. 替换 UI 主程序、更新本地显示版本并执行 ad-hoc 签名；
4. 检查全部 Mach-O 的 Universal 2 架构、macOS 12 deployment target、签名和离线 provider registry。

如需让应用自动打开真实菜单、构建 Provider 菜单并实际 show/close 详情 popover 后退出，先关闭正在运行的 AIUsageBar，再增加：

```bash
AIUSAGEBAR_LOCAL_RUN_UI_SMOKE=1 \
AIUSAGEBAR_LOCAL_VERSION="0.10.0" \
Scripts/build_local_validation.sh
```

接受该验证包后，可把脚本最后输出的绝对路径传给安全安装器：

```bash
Scripts/install_local.sh "/private/tmp/.../AIUsageBar Local Validation.app"
```

安装器会先停止旧进程，把原 `/Applications/AIUsageBar.app`（以及改名前的旧版应用，如存在）移到独立的 `/private/tmp/aiusagebar-install-backup.*` 目录，再复制、验签并启动新 App；安装或验签失败时会自动恢复旧 App。

这个路径只用于快速验证当前 UI 和交互，不能冒充正式 Release：使用量引擎与 Sparkle 来自模板 App，直接编译的主程序走无 Sparkle fallback，签名是 ad-hoc，而且不会重新构建 `ENGINE_VERSION` 对应的 provider engine。正式可信结果仍以 GitHub Actions 或 Swift 6.2 完整本地构建为准。

使用 Swift 6.2 的完整本地构建：

```bash
cp Config/build.env.example Config/build.env
# 编辑 BUNDLE_ID、APPCAST_URL、SPARKLE_PUBLIC_KEY

Scripts/fetch_engine.sh
Scripts/build_universal.sh
Scripts/check_macos12_compat.sh "dist/universal/AIUsageBar.app"
Scripts/install_local.sh
```

## Monterey 真机验收

在 Intel 和 Apple Silicon 的 macOS 12.6.x 各执行一次：

```bash
Scripts/smoke_test_app.sh "/Applications/AIUsageBar.app"
```

脚本检查：

- `LSMinimumSystemVersion`；
- app 内全部 Mach-O 的 `minos`；
- app 内每个 Mach-O 都同时包含 Intel/Apple Silicon 架构；
- code signature；
- helper 版本；
- provider registry；
- 默认 enabled-provider JSON probe。

还应手工检查：

- Chrome/Firefox Cookie 解密；
- Safari Full Disk Access；
- Codex/Claude CLI、PTY 与 OAuth；
- Copilot/device-flow 或 token 配置；
- 登录启动；
- 从旧 tag 通过 Sparkle 升级；
- 更新后 config、Keychain cache 和历史数据不丢失。

## 当前验证状态

此交付包已完成：

- 所有 shell 脚本 `bash -n`；
- Python 脚本编译检查；
- GitHub Actions YAML 解析；
- 全部 Swift 文件语法解析，核心模型与 CLI 客户端通过独立类型检查；
- build/release workflow 均执行隔离配置的离线 provider registry/JSON 冒烟测试；
- universal 构建脚本按架构的确定输出路径取二进制；
- 递归合并整个 app bundle 内的 Mach-O；
- release 的 EdDSA appcast、Developer ID、notarization 与 stapling 链路。

最终发布门槛是：GitHub macOS build workflow（Swift 6.2）通过，并在 macOS 12 Intel 与 Apple Silicon 上运行 `smoke_test_app.sh` 和上述认证测试。本机 Swift 5.6 的轻量回归通过不能替代完整 SwiftPM/Sparkle 构建。

## Monterey 源码兼容层

构建脚本不再只是把上游 `Package.swift` 的最低版本改成 macOS 12。下载固定的
CodexBar provider engine 后，`Scripts/patch_upstream.py` 会自动回移植日志中已确认的
macOS 13/14 API，包括 Swift Clock/Duration、现代锁、Swift Regex、新版 URL/String API
和 WebKit data store。随后执行残留 API 扫描；若上游源码仍有已知的不兼容调用，构建会
在 Swift 编译前显示具体文件和模式并终止。

可在本地先运行补丁回归测试：

```bash
python3 Scripts/test_monterey_patcher.py
swiftc -typecheck Patches/MontereyCompat.swift
```
