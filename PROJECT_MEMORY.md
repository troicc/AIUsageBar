# AIUsageBar（原 CodexBar Monterey）项目记忆 / Agent Handoff

> ⚠️ **记忆漂移提醒：本文件只是 2026-08-01 的人工快照，不是事实源。** 分支、HEAD、工作树、上游能力、依赖版本、CI 和发布状态都可能在下一次对话前改变。每次开始分析、修改、发布或接手任务时，必须先读取本文件，再用 `git status --short --branch`、`git log -5 --oneline --decorate`、`git branch -vv` 和当前代码/测试重新验证。发生冲突时，以工作树、代码、测试、CI 和 Git 历史为准，并在同一轮改动中同步修正本文件；不得仅凭模型记忆或本文件里的旧结论继续操作。

## 2026-12-22 额度规模改为实测绝对量、预测改为概率区间、全项目审查（已安装 build 202612221553，已提交到 main 并推送）

- 现象（用户反馈）：Claude 官方说额度翻倍，自己也觉得更耐用，但“一周约等于几个满 5 小时额度”一直不变；预测曲线太随便；要求全面审查。
- **根因**：那个数是“5 小时点数 ÷ 周点数”，只反映两个上限之比。官方假日活动（[说明](https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion)）是 2026-12-21 11:00 PT 到 2027-01-03 16:00 PT（北京 12/22 03:00 到 1/4 08:00）用量按一半同时计入两个上限，比值当然不变（本机活动前后都约 7.4）。比值没算错，是选错了指标。
- **绝对量 `QuotaAllowance`**（`QuotaAllowance.swift`，界面 `ClaudeQuotaAllowanceView.swift`）：每天本机 Claude Code 的 API 等价费用（Token 账本的 `modelBreakdowns`，`LocalTokenHistoryStore.dailyModelCosts`）按模型家族折算成“平时该用多少 5 小时点数”，除以实际点数 = 耐用度 `reach`（1 = 平时）。
  - 家族单价取“最密集处”（`crowded`，±12.5% 内权重最大），不取平均：网页和其他设备只会增加点数、拉低耐用度。本机：满 5 小时窗口 Opus 约 $201、Fable 约 $83、Sonnet 约 $143（Sonnet 只有 1 天样本）；没有大量外部用量的日子稳定在 0.94–1.05。活动后实测约 1.7–1.8 倍，低于官方 2 倍（其他设备用量，且主力模型同时换成 Opus 5.6，两者分不开）。
  - 变化只从实测判断（`QuotaAllowance.runs`）：两天 ≥1.3 倍，或一天 ≥1.5 倍且用了 ≥60 点，记为变大；中间夹一天偏低不算结束（可能是别处的用量），连续两天回到平时、或最后一天已知基本是本机用量，才算结束；连续 5 天 ≤0.7 且集中在同一水平记为变小。至少 6 天互相吻合才算有“平时”，否则不下结论（10 月刚开始记录时不加这条会误报）。用真实历史逐日回放 80 天：只有 12-22 一次。
  - `DashboardStore.allowance` 只在本机费用变化时重算：刷新时额度先到、费用要等扫描，中间重算会短暂偏低。
  - 比值图保留在下方，并注明两个上限同步变化时它不变。
- **硬性规则（用户 2026-12-22 明确要求）：官方宣传不得影响真实数据的显示和统计。** 公告 `QuotaPromotion` 只放在界面文件 `ClaudeQuotaAllowanceView.swift`，只在“订阅额度”标题旁显示一个“官方公告 2× · 至 …”的提示，按时间自动消失（北京 2027-01-04 08:00；官方若提前结束不会自动知道）。统计、预测、存储的源码里不得出现它：回归测试编译时不含该文件，`test_ui_contract.py` 也会检查。
  - 预测只用实测水平折算（`QuotaMeter.levels` 来自 `QuotaAllowance.levels`），不知道活动何时结束，结束后要等新读数显示出来才会跟着变；“与上周相比”就是额度点数本身，不折算。
  - 第一版（提交 f9c045b）曾用公告的起止时间和 2 倍参与基准、预测与比较，已去掉。
- **预测 `QuotaForecaster`**：每周用近 28 天的实际日子逐小时拼出 320 条走法（近的、前一天用量相近的权重高；50% 接着用下一天；整条有强度波动；种子固定，读数不变曲线就不变），5 小时参照过往窗口同一时刻之后的走势。额度用尽的时段不再当成“不用”（以前会把预测压低，用户几乎每周都用满）。历史不足时退回原来的单线。
  - 回测 `Scripts/quota_forecast_backtest.swift`（本机 3 个月，编译方式同 `quota_trend_facts_regression`，约 5 秒）：**中位线的误差与旧算法差异都在约一个标准误内，算持平**；提升在区间与概率：80% 区间实际覆盖 85%/76%/87%（24 h/48 h/重置），撑到重置的 Brier 0.326（旧的是/否）→ 0.214，5 小时 0.090 → 0.039。改参数前先跑它。
- **界面**：扇形区间（深色一半、浅色八成）、点线最可能走势、100% 线上的红色为届时已用完的比例、上周同期细线、落点刻度、悬停未来看预计值；大数字旁加“撑到重置”概率和一句话说明（含今天还可用多少）。顶部额度条实色为预计重置时剩余、竖线为匀速位置，与图表用同一份预测（以前重置卡后两处互相矛盾）。
- **审查修复**：
  - 设置窗口 ⌘V/⌘C/⌘A/⌘W 无效（主菜单没有编辑菜单）；菜单里按住一行滑到别处松开会打开原来那行；“设置…”会把给 A 服务商输入的密钥带到 B 的表单；第二个密钥用默认标签会覆盖第一个。
  - 面板的“刚刚更新”在解析时写死，改为显示时计算（`ProviderDashboard.freshness`）；整体刷新失败在面板里有提示。失败的读数沿用原账号 ID（`ProviderSnapshot.keepingIdentity`）。
  - 重置动画误报：同长度的多个窗口互相比较（按本机 Antigravity 历史回放 496 次里 481 次是误报）；额度提醒会被一次失败刷新吞掉；`usageKnown: false` 的窗口被当成真实额度；用满的窗口重置后，另一个窗口的旧用量被算成新用量。
  - 切换 Claude 账号后读数和官方用量会记到前一个账号（身份缓存 10 分钟 → 60 秒，官方用量按账号缓存；失败也计入 15 分钟限频）。
  - Token 历史“全部账号”重复计算同一份本机日志（本机 Codex 13.03B → 5.03B，只在读取时去重，账本不删）；换时区后近 30 天翻倍；不完整扫描覆盖完整的一天；订阅日为 29–31 号时周期起点错误；余额历史平稳段只留首尾读数。
  - Antigravity 价格表补上 Gemini 4 Carbon/Neon/Hydrogen 与 Claude 5.x（均核对过官方价格页；Gemini 4 Argon 官方页没有价格，仍不计价），并支持 `-medium`/`-high`。
  - 中文界面里的英文日期、时长和汇率错误；合并图标模式下无效的开关；菜单栏预览与真实图标不是同一个账号。
- 验证：`test_cost_history_parser.sh` 全部 16 块（新增 `quota_forecast_regression.swift`，并给额度历史、趋势、Token 账本、余额历史、Antigravity 回归补了用例）、UI/发布/冒烟契约、provider auth、patcher、视觉检查通过；`quota_trend_bench` 滑动平均约 7 ms、悬停约 2 ms；画廊中英文、浅深色人工检查。安装后首次刷新：两份额度历史的旧读数全部保留，Token 账本 1828 行无丢失，余额历史 8472 → 2 条且余额不变。旧版备份 `/private/tmp/aiusagebar-install-backup.CbvFGA/AIUsageBar.app`。菜单按住滑开、设置里的 ⌘V 没有在本机实测。
  - 之后去掉公告影响的版本是 build 202612221421，上一版备份 `/private/tmp/aiusagebar-install-backup.JanVjn/AIUsageBar.app`。CI run 50990220321（提交 75086ab）全部通过，含 SwiftPM 测试和双架构打包；第一次（48b7e7e）失败是 `CoreBehaviorTests` 还认定 Gemini 4 Carbon 无价格，改价格表时要同时查 `Tests/`。
  - 安装后 21 分钟用了 19 s CPU，`sample` 确认是用户在弹窗里滚动，空闲时约 0；不是后台空转。
  - 装好之后又把按天汇总改为每天只查一次日历（`ClaudeQuotaSeries.dailyPoints`）：`QuotaAllowance.make` 从约 200 ms 降到约 10 ms。已随 build 202612221553 安装，上一版备份 `/private/tmp/aiusagebar-install-backup.RmeYnV/AIUsageBar.app`；CI run 50995135086（提交 83edc58）全部通过。
- **没有采纳**：给 `cost` 加 `--days 32`（修 31 天周期最后一天少算第一天）。本机首次扫描 32 天约 8 分钟，超过 App 的 180 秒超时，会导致费用取不到。Antigravity 扫描上限（按目前增速约 2027-07 触到）也还没处理。

## 2026-12-19 Antigravity 显示账号、订阅档次与修复闲置窗口重复行（已安装 build 202612192041，已提交到 main 并推送）

- 现象（用户反馈）：Antigravity（`agy`）只显示额度，无法显示账号、订阅档次和日期等。
- 根因：
  1. 引擎对 `agy 1.2.2+` 走 `agy -p /usage --output-format json`（`agy 1.6.1` 的 `agy usage --json` 结构相同），该输出只包含额度分组和窗口，不含邮箱和套餐档次；`CLIClient` 此前只对 Claude 做了本地 CLI 身份补充（`claude auth status --json`），没有对 Antigravity 做同类补充。
  2. `ProviderSnapshot.planDisplayName` 只允许 `["claude", "codex"]` 读取 `usage.identity.loginMethod`，即使引擎或 CLI 提供 Antigravity 套餐名也会被丢弃。
  3. `agy 1.6.1` 对未开启的闲置窗口（如 100% 剩余的 `Claude/GPT 5-hour`）省略了 `reset_time`；`DashboardParser.isSameWindow` 要求两侧 `resetsAt` 均非空，导致 `secondary` 与 `extraRateWindows` 中的 `Claude/GPT 5-hour` 未能去重，详情面板多出一行通用的“5 小时”。
  4. `ProviderCatalog.statusURL` 未登记 `antigravity`，引擎省略 `status.url` 时详情头部不显示状态页按钮。
  5. 关于**订阅日期**：经核实 `agy usage --json`、`agy login --status`、`agy -p /credits --output-format json`、`agy` 的 `statusLine` JSON 以及 Google Cloud Code Assist（`GetUserStatus`/`loadCodeAssist`）均不返回 Google One 订阅的续费/到期/起始日期（计费日期归 Google One / Google Payments 管理）；App 不编造日期，继续在详情「订阅日期」中提供按账号保存、每月自动顺延的手动设置入口。
- 修改（纯 App 侧，无需重编引擎）：
  - 新增 `Sources/AIUsageBar/AntigravityCLIIdentity.swift`：`AntigravityCLIIdentityProbe` 优先在 `0700` 临时空目录里通过 `openpty` 运行 `agy --no-server --settings <inline statusLine>`（屏蔽 `open`/`xdg-open`/`BROWSER`、设 `AGY_CLI_DISABLE_AUTO_UPDATE=true`，绝不读取凭据或改写用户的 `settings.json`），从官方 `statusLine` JSON 一次性读取 `email` 和 `plan_tier`（如 `Google AI Pro`），拿到后立即通过进程树清理退出；失败或缺少邮箱时自动回退到 `agy login --status`（解析 `Signed in as <email> (<method>).`）。
  - `Models.swift`：新增 `AntigravityCLIAccountStatus`（与 `ClaudeCLIAccountStatus` 相同的 display-only 隔离设计，不改动 `snapshot.id` 和 `antigravityQuotaAccountKey`，保留既有 734 KB 额度历史、Token 账本和月费配置）；`ProviderSnapshot.accountDisplayName` 回退读取 `antigravityCLIAccountStatus?.email`；`planDisplayName` 支持 `antigravity` 并过滤认证方式字样（如 `Google OAuth`）；`ProviderCatalog.statusURL` 补上 Google Workspace Antigravity 状态页链接。
  - `CLIClient.swift`：`fetchEnabled` 在单账号、本地来源且缺少邮箱或档次时并发调用 `antigravityIdentityStatus()`（完整结果缓存 30 分钟、部分 5 分钟、失败 2 分钟，不触发多账号/OAuth/Admin）。
  - `DashboardParser.swift`：`isSameWindow` 支持两侧 `resetsAt` 均为 `nil` 的窗口匹配，消除闲置 `Claude/GPT 5-hour` 导致的重复通用行。
  - `DashboardViews.swift`、`NativeMenuViews.swift`：头部套餐标签加 `.lineLimit(1)` 与 `.minimumScaleFactor(0.8)`；`Scripts/ui_gallery.swift` 同步对 `antigravityCLIAccountStatus` 做邮箱脱敏。
  - 顺带修复 `Scripts/antigravity_local_usage_regression.swift` 中两处 `payload.last30DaysCostEstimate` 依赖真实系统时间导致满 31 天（12-19 相对固定样本 11-18）漂移的问题，改为显式传入 `now: fixedNow, calendar: utcCalendar`。
- 验证：
  - 新增 `antigravity_local_usage_regression.swift` 第 9 段（`statusLine`/`login --status` 解析、合并防串号、display-only 不改历史 key、OAuth/Admin/多账号/邮箱冲突隔离、套餐过滤、闲置窗口去重、伪 `agy` 脚本端到端 PTY + 回退测试）与 `CoreBehaviorTests` 用例；`test_ui_contract.py` 增加对应断言。
  - 在干净 `env -i` 环境（模拟 launchd）下实测编译版 `AntigravityCLIIdentityProbe`：6.14s 读取到真实账号与 `Google AI Pro`（`agy 1.6.1`），退出后无残留进程与临时目录。
  - 全套回归（`test_cost_history_parser.sh`、`test_provider_auth.sh`）、全部 contract（UI / release / Monterey patcher / smoke / 66-provider catalog）、`test_visual_model_attribution.sh`、Swift 5.6 双架构 macOS 12 typecheck、`git diff --check` 全部通过。
  - `ui_gallery.swift` 使用真实实时数据渲染中文浅/深色截图并人工检查：详情头部显示 `Antigravity GOOGLE AI PRO` + 账号邮箱 + 状态页按钮、额度精准显示 4 行无重复、既有 4 周额度趋势与洞察完整保留、菜单栏列表与“所有服务商”卡片同步显示邮箱和套餐。
  - `build_local_validation.sh`（0.10.0 / build 202612192041、Universal 2、macOS 12、65-provider offline smoke、实时 UI smoke `PASS | snapshots=3 overviewItems=13`）通过，已通过 `install_local.sh` 安装到 `/Applications/AIUsageBar.app` 并启动（旧版备份 `/private/tmp/aiusagebar-install-backup.tbNBde/AIUsageBar.app`；helper 与 Sparkle 仍来自模板）。

## 2026-12-11 Claude Code 2.1.345 改了重置行格式，5 小时和每周又没有重置时间（已安装 build 202612110947，含 CI 构建的新引擎；提交 b325541，2026-12-11 已快进合入 main 并推送）

- 现象（用户反馈）：5 小时视图又不显示什么时候重置。额度历史里 12-10 20:12 起 5 小时读数全部没有 `resetsAt`（之前一段时有时无），12-11 08:58 起每周也没有。
- 根因：Claude Code 2.1.345 在 `/usage` 的重置时间后面加了窗口进度：`Resets 1:30pm (Asia/Shanghai) · 37m of 5h`、`Resets Dec 18, 7am (Asia/Shanghai) · day 1 of 7`。屏幕模型读得完整（`resetDescription` 就是这两行），但引擎 `ClaudeStatusProbe.normalizeResetInput` 只去掉 `Resets` 和 `(时区)`，剩下 `1:30pm · 37m of 5h` 匹配不上任何日期格式，`parseResetDate` 返回 nil。只针对模型的每周行（`Fable only`）没有这个后缀，所以它的重置时间一直正常。把引擎的这几个函数抽出来用本机 Swift 5.6 编译，改前对两种新格式都返回 nil，改后分别为 13:30 和 12/18 07:00，旧格式结果不变。
- **App 侧兜底（不依赖引擎，已安装）**：`Models.swift` 新增 `ResetDescriptionParser`，`RateWindow` 改为在 extension 里自定义 `init(from:)`（保留逐成员构造器）：引擎给了 `resetsAt` 就用它；没给就从 `resetDescription` 读。规则：去掉 `Resets`，取出 `(时区)`（标识符或缩写），`·`/`•`/`|` 之后算附注；支持 `h:mma`/`ha`/`HH:mm`、`MMM d, …`、带年份、`in 4h 21m`；没有日期或没有年份的，在“当前时间 ± 一个窗口长度”里取下一次出现，没有就取刚过去一个窗口内的（与引擎 `expectedWindow` 的处理一致），都没有则 nil。时间读不出时才用附注 `37m of 5h` 推算（窗口长度必须对上，精确到分钟）；`day 1 of 7` 不用。`RateWindow` 同时保留 `resetDescription`。App 只在引擎刚退出时解码快照，所以“现在”就是读到这行字的时间。
  - 这层兜底对所有服务商生效，但只处理含 `reset(s)` 字样的文字，且结果必须落在一个窗口长度之内（不知道窗口长度时 31 天），否则仍是 nil。
- **以后再改格式能马上看到**：`RefreshDiagnosticsLog` 在 Claude 的 5 小时或每周窗口“有用量但没有重置时间”（App 兜底之后）时写一行 `WARN reset time unreadable: 5-hour <CLI 原文>`，恢复时写 `reset times read again`，只在状态变化时写。下次再出现，先看 `refresh-diagnostics.log` 里的原文。
- **引擎补丁**：`Patches/EngineClaudeResetNote.patch`（已登记到 `patch_upstream.py`，排在 `EngineClaudeUsageScreen.patch` 之后），`normalizeResetInput` 取出时区后把 `·`/`•`/`|` 及之后的内容去掉。在干净的 v0.46.0（`git archive` 出 Vendor 三个仓库）上按 `patch_upstream.py` 全流程跑通，结果与手改的文件逐字节相同。引擎要 Swift 6.2，本机编不了：用户同意后推送 `fix/claude-reset-note`（提交 b325541），workflow_dispatch run 48690068303 成功，日志确认 `EngineClaudeResetNote.patch` 已应用、`Reset description regression` 和 23 个 SwiftPM 测试通过。artifact 用 `gh run download` 下载（外层 zip 里还有一层 `AIUsageBar-0.1.0.zip`，用 `ditto -x -k` 解开；`gh api …/zip` 会直接跟随跳转吐二进制，拿不到 Location）。
  - 同一时刻新旧引擎各跑一次 `usage --provider claude`：旧引擎 primary/secondary 的 `resetsAt` 都是空，新引擎为 05:30Z / 12-17 23:00Z，原文都是 `… · 1h 16m of 5h` / `… · day 1 of 7`。新引擎第一次跑时 CLI 给的原文是 `resets Dec 11, 1:30pm (Asia/Shanghai)`（带日期、小写、无附注），原因没查；两层解析都能读。
  - 以该 artifact 作 `AIUSAGEBAR_LOCAL_TEMPLATE_APP` 跑 `build_local_validation.sh`，安装 build 202612110947（09:50:07 启动），旧版备份 `/private/tmp/aiusagebar-install-backup.4KapNY/AIUsageBar.app`。第一次刷新（09:50:26）记下：5 小时 42%、重置 13:30，每周 6%、重置 12/18 07:00，诊断日志无警告。
  - main 已快进到这个分支并推送（用户同意），`fix/claude-reset-note` 本地和远端分支都还在，可以删。
- 验证：新增 `Scripts/reset_description_regression.swift`（已挂进 `test_cost_history_parser.sh`：新旧格式、挤在一起的写法、年份跨越、过午夜、刚过的重置、窗口外、时区缩写、附注推算及其拒绝条件、解码时引擎日期优先、坏日期仍报错），`refresh_diagnostics_regression.swift` 新增未读到重置时间的警告/恢复用例；全套回归、`test_ui_contract.py`、`test_release_contract.py`、`test_monterey_patcher.py`、`test_smoke_contract.py`、`test_provider_auth.sh`、`git diff --check` 通过。用现装引擎的真实输出解码：5 小时 13:30、每周 12/18 07:00。`build_local_validation.sh` 通过，已安装 build 202612110919（09:22:55 启动），旧版备份 `/private/tmp/aiusagebar-install-backup.ertG5q/AIUsageBar.app`。新版第一次刷新（09:23:14）记下的读数：5 小时 35%、重置 13:30，每周 5%、重置 12/18 07:00；诊断日志没有新警告。
- 12-10 20:12 到安装前那些没有重置时间的读数留在历史里，不补（`sameWindow` 会把有用量、无重置时间的读数归到相邻窗口）。

## 2026-12-02（下午）5 小时没有重置时间和预测、重置卡后 5 小时窗口条重叠（已安装 build 202612021401，含 CI 构建的新引擎；2026-12-02 已提交到 main，**提交时尚未推送**）

- 现象（用户截图）：5 小时视图不显示重置时间、没有预测曲线；每周视图下面的“5 小时窗口”条在 12/1 互相重叠。
- **5 小时没有重置时间：根因在引擎读 `/usage` 的方式**。12-02 07:07 起所有 five-hour 读数 `resetsAt == nil`（每周的正常），而 `claude /usage` 屏幕上明明有 “Resets 4:50pm (时区)”。
  - Claude Code 的界面只重画变化的格子，遇到屏幕上已有的相同字符就用光标跳转（`ESC[6G`）跳过。引擎把输出流剥掉控制码当文本读，于是丢字：用包装脚本录下引擎自己的会话，“Current session” 落在 “⚠ Your login expires in 3 days” 那一行上（第 6 列都是 r）→ `Curent session`；重置行落在输入的 “❯ /usage” 那一行上（第 5 列都是 s）→ `Reets4:50pm(时区)`，不匹配 `\bresets?\b`，会话重置时间就没了。会话百分比靠“按出现顺序取第一个百分比”的兜底才没丢。
  - 附带后果：停止条件要在流里看到 `currentsession…N%`，现在永远等不到，每次刷新都把 `/usage` 跑满 20 秒超时（期间每 0.8 秒按一次回车），加上 `/status` 的 12 秒，一次刷新约 38 秒。
  - 为什么今天才坏：登录到期提醒这一行今天出现，把屏幕内容挤下去才对上的（推断；时间吻合，没有单独验证）。续登录（`/login`）后提醒消失，很可能自行恢复，但这类丢字随时可能再出现在别的行（包括数字）。
  - 改法：`Patches/EngineClaudeUsageScreen.patch`（已登记到 `patch_upstream.py`，排在 `EngineAntigravityPrintUsage.patch` 之后）。新增 `ClaudeTerminalScreen`（50×160 的终端屏幕模型：光标移动、擦除、换行滚动、插删行/字符、宽字符、OSC、备用屏幕），`ClaudeCLISession.readChunk()` 把从 PTY 读到的每个字节都喂给它（必须从进程启动起喂全，只喂一次抓取的片段没用）；`ClaudeStatusProbe.capture` 对 `/usage` 在屏幕上有会话百分比时返回屏幕文本，否则仍返回原始流；停止条件在本次抓取已经画出过 `%` 后也拿屏幕判断。`/status` 路径没动。
  - 本机验证（引擎需要 Swift 6.2，本机编不了）：屏幕模型用本机 Swift 5.6 编译，回放 5 份真实录制（含引擎那次读丢的会话）都读出完整的 `Current session / 24% / Resets 4:49pm (时区)`，与另写的 Python 模型逐行一致，任意切分读入结果不变；`Scripts/claude_terminal_screen_regression.swift`（从补丁里取出模型编译，已挂进 `test_cost_history_parser.sh`）用合成流重现 `Curent session` / `Reets4:50pm`；在干净的 v0.46.0 上按 `patch_upstream.py` 全流程跑通，结果与工作副本逐字节相同，Monterey 扫描通过。补丁里接进 actor 的那几行本机没法编译，由 CI 验证（见下）。
  - CI 与实测（用户同意后推送）：提交 2038341 只含补丁、`patch_upstream.py` 的登记、回归脚本及其在 `test_cost_history_parser.sh` 里的挂载，在 `origin/fix/claude-usage-screen`（本地同名分支指向同一提交；当时 github.com 的 git 通道经代理握手超时，提交和分支是用 `gh api` 的 Git Data 接口建的，blob/tree/commit 哈希与本地对象一致）。workflow_dispatch run 46816691299 成功（20 分钟），日志确认补丁已应用、回归在 CI 上通过。artifact 下载也会中断，用 `curl -C -` 续传，sha256 与 GitHub 给的 digest 一致。
  - CI 引擎实测 `usage --provider claude`：primary 带回 `resetsAt`（16:49）和 `resetDescription`；`/usage` 抓取 26 s → 7 s，整次 38 s → 19.6 s（剩下 12 s 是 `/status`）。屏幕模型本身一次刷新约 10 ms CPU。用该 artifact 作模板（`AIUSAGEBAR_LOCAL_TEMPLATE_APP`）跑 `build_local_validation.sh` 后安装 build 202612021350，旧版备份 `/private/tmp/aiusagebar-install-backup.WG7UHO/AIUsageBar.app`。App 自己的第一次刷新（13:53）记下的 five-hour 读数带重置时间，`QuotaTrendFacts` 给出当前窗口 11:49–16:49 和预测用的 pace；之前的读数全部保留。12-02 07:07–13:09 之间那些没有重置时间的读数留在历史里，不补。
  - 提交：main 已快进到 2038341（与 `origin/fix/claude-usage-screen` 是同一个提交），App 侧的全部改动（含上午那一节）在它后面的一个提交里。提交时 main 还没推送；发版前要先推送，推送后这个分支可以删。
- **5 小时窗口条重叠**：5 小时的重置卡会把重置时间改掉（12/1：13:32 75% 重置 14:09 → 13:37 2% 重置 18:19；16:26 100% → 16:29 0% 重置 21:20）。`cycles()` 只在“重置时间不变”的重置卡处截断旧周期；重置时间变了就让旧窗口画满到自己的重置时间，和新窗口叠在一起，“已用满”的红色区间也跟着伸进新窗口。
  - 改法：重置时间变了、且新窗口的开始（新重置 − 窗口长度）早于旧窗口的重置时间时，旧周期在 `min(旧重置, max(最后一条旧读数, 新窗口开始))` 结束，新周期从那里开始。只对用过的窗口这样做：Antigravity 闲置时重置时间每次读数都往后滚（全历史 500 多次 0→0），这些保持原样。
  - 真实数据：12/1 变成 09:09–13:32、13:32–16:26、16:26–21:20 三条相邻的条；Antigravity 各额度线用过的窗口无重叠。Claude 历史里剩 11 处相邻周期重叠 60 秒（同一窗口内重置时间 ±1 分钟抖动，周期取组内最后一条读数的重置时间），没处理。
- **重置时间读回来后，5 小时线在“现在”处归零重来**（用户截图）：07:07–13:42 的读数有用量但没有重置时间，13:53 起有了。`sameWindow(nil, 日期)` 为假，`reset(before:)` 就当成换了窗口：线掉到 0 再拉回 67%，`windowConsumptions()` 也把 67 点当新消耗又算了一遍（今天 5 小时消耗约 235 点，实际 170）。原设计默认“没有重置时间 = 账号闲置（0%）”。
  - 改法：新增按读数判断的 `sameWindow(previous, next, duration:)`：有用量却没有重置时间的读数是“没读到”，归到相邻读数的窗口；除非相邻读数的窗口那时已经结束，或（知道窗口长度时）还没开始。`connects`、`restartedEarly`、`handedBack`、`reset(before:)` 改用它；窗口内只有回落 ≥25 点才算重置。闲置读数（0%、无重置时间）行为不变。`hasReset(before:)` 对“前一条有用量但没读到重置时间”的真重置也标“重置”（今天 11:54 的 100%→8%）。`cycles()` 只看有重置时间的读数，没变。
  - 用真实历史渲染了 5 小时图：线连续到当前值，11:54 标了重置，预测正常。安装 build 202612021401（旧版备份 `/private/tmp/aiusagebar-install-backup.6co0jc/AIUsageBar.app`），读数全部保留，14:04 的新读数带重置时间。
- 上午遗留的实测补上了：build 202612021151 运行 1 小时 14 分、弹窗开关 7 次后，`heap` 里 `NSHostingController<` 为 0，20 秒只用 0.03 s CPU，累计 20.6 s。
- 验证：`test_cost_history_parser.sh`（新增 5 小时重置卡、闲置滚动窗口、终端屏幕用例）、`test_ui_contract.py`、`test_release_contract.py`、`test_monterey_patcher.py`、`test_smoke_contract.py`、`test_provider_auth.sh`、`bash -n`、`git diff --check` 均通过；`build_local_validation.sh` 通过，先装了只含 App 侧修复的 build 202612021305（旧版备份 `/private/tmp/aiusagebar-install-backup.YlnLYN/AIUsageBar.app`），随后换成带新引擎的 202612021350。
- 看到但没动的：这个版本的 Claude Code 在用量面板打开时再输入 `/status` 不会切换面板，引擎那 12 秒的 `/status` 抓取大概已经拿不到东西（身份来自 `claude auth status`）；没验证，没改。

## 2026-12-02 重置卡后“每周”图变宽、后台空转占 CPU、历史文件读写提速（已安装 build 202612021151；2026-12-02 与下午的改动一起提交到 main）

- 现象（用户截图）：用了重置卡后，洞察版“每周”趋势只显示 3 天、每天的列特别宽。另要求查性能。
- 每周图变宽的原因：12/1 13:32→13:37 周额度 100%→0%、重置时间不变（重置卡）。`cycles()` 按 10/16 的设计在卡处切出新周期，而洞察版每周视图把“最后一个周期的 interval”当显示范围，于是只剩卡到重置的 65.5 小时。
  - 改法：`ClaudeQuotaSeries.Cycle` 新增 `window`（服务器的整个窗口）和 `evenPercentAtEnd`；`QuotaTrendFacts` 的每周范围改用 `cycle.window`，节奏/预测仍按新额度（卡→重置）算；`QuotaPaceOverlay.drawGuide` 被卡截断的周期匀速线停在当时应到的位置（本例 61%），不再画到 100%。
- 同一天 16:26→16:29 周额度 14%→2%（重置时间不变、5 小时窗口重开）：低于 25 点的重置卡阈值，被当抖动，之后 12 个点的消耗藏在高水位下，预测偏乐观。新增 `refundDrop = 5` / `handedBack`：同窗口内回落 ≥5 点，之后从较低读数起算（`windowConsumptions()` 和 `ProviderActivityStore.rise` 都改了）。真实数据上“重置时剩余”约 54% → 约 33%。全历史里其余同窗口回落只有 1 点抖动。
- **后台 CPU 的根因（已现场抓到）**：安装版进程累计 CPU 964 分钟（约 6% 核的长期平均）。详情弹窗关闭后 `NSPopover` 仍持有内容控制器，SwiftUI 视图留在隐藏窗口里继续观察 store；10:36:57 一次后台刷新后它进入逐帧重绘（`NSHostingView.layout → ViewRendererHost.render`，采样里唯一随时间变化的规则是 `TimelineView.UpdateFilter`），约 20% 核，持续 15.5 分钟，直到用户再次打开弹窗（内容被替换）才停。SwiftUI 内部的确切触发条件没复现出来（最小程序、真实面板、`heap` 挂起都试过），不要再从这里猜。
  - 改法：`StatusPopoverPresenter.popoverDidClose` 里 `contentViewController = nil`（两个弹窗共用）。探针验证：关闭后控制器已销毁，再次显示正常，隐藏状态下每次刷新开销 0.08 s → ≈0。
  - 没动：设置窗口关闭后内容仍在（`isReleasedWhenClosed = false`，里面没有 TimelineView，未见空转）；菜单行里的 compact `SubscriptionTimingView` 也有 `TimelineView(.periodic(from: Date(), by: 60))`，菜单关闭后不在窗口里。安装后若仍见长时间 15–25% 占用，先 `sample <pid>` 看是不是同一条栈。
- 历史文件读写：`claude-quota-history-v1.json`（1.17 MB、13636 条）用 `JSONDecoder` 读约 1–2 s、`JSONEncoder` 写约 0.2 s，都在主线程（启动、每条新读数），且随历史无限增长。新增 `QuotaHistoryFile`（在 `ClaudeQuotaHistory.swift` 内，两个额度历史 store 共用）：朴素形式直接读写，其余形式（带小数秒/时区偏移、null、非数字等）仍走原 coder，接受/拒绝行为不变。实测读 1115 → 31 ms、写 204 → 4 ms（Antigravity 230 → 8 ms、30 → 3 ms），输出与原文件逐字节相同（小数按 `%.17g`，与 macOS 12 的 coder 一致）。
- `CostHistoryPayload.days(from:)` 每次调用都新建 `DateFormatter` 并重解析所有日期；改为 `CostDayDates` 按日历+时区缓存，90 天数据 2.56 → 0.52 ms/次（打开详情时会调多次）。
- 量过但没动的：`LocalSpendHistoryStore.saveStore` 每次刷新约 45 ms；打开详情约 300 ms 主线程；Antigravity 本地库扫描 0.08 s；引擎 `cost --provider claude` 2.5 s（子进程）。
- 验证：`Scripts/test_cost_history_parser.sh` 全过（新增重置卡整周范围、回落重计、历史文件互读、活动分数回落用例），`test_ui_contract.py`、`test_release_contract.py`、`test_monterey_patcher.py`、`test_provider_auth.sh`、`bash -n`、`git diff --check` 均通过。`Tests/AIUsageBarTests` 未加对应用例（本机跑不了 SwiftPM 测试）。
- 构建与安装：`AIUSAGEBAR_LOCAL_VERSION=0.10.0 Scripts/build_local_validation.sh` 通过（arm64 + x86_64、冒烟测试），`install_local.sh` 已安装 build 202612021151，旧版备份 `/private/tmp/aiusagebar-install-backup.xcVgOv/AIUsageBar.app`（helper 和 Sparkle 仍复制自旧安装）。安装后首次刷新用新写法重写了两个历史文件：之前的读数全部保留且未变；启动加首次刷新共 1.1 s CPU，堆 6.9 MB（旧进程运行 10 天后 31.6 MB）。安装后前 31 分钟（含启动和多次后台刷新，期间没人开过弹窗）进程共用 1.97 s CPU。当时真实进程上“开关一次详情弹窗后不再空转”还没实测到（观察的 28 分钟里弹窗一直没被打开）；下午已实测通过，见上一节。

## 2026-11-21 菜单栏/菜单按“最近用得多”排序，Antigravity 按在用的额度池显示，趋势图去掉假重置（已安装 build 202611211532，2026-11-21 已提交到 main 并推送）

- 现象（用户截图）：菜单栏和 Antigravity 菜单行都显示 0%，来自 Claude/GPT 每周（99.6% 已用），但用户这周主要用 Gemini，这个 0% 没意义；菜单行标签还写成“Gemini · 每周”（按 windowMinutes 匹配到了错的行）。Antigravity 额度趋势图 5 小时视图里堆满几十条“重置”竖线。
- 原因：
  1. 合并图标取所有服务商 `headlineUsedPercent` 的最大值；菜单行按剩余最少排序。Antigravity 的 primary/secondary 都是每周窗口（agy 1.5 报告），`headlineQuotaWindow` 找不到 5 小时就取用量最大的，即已用尽但没在用的 Claude/GPT 每周。
  2. agy 对没开始的窗口照样报告：用量 0、重置时间 = 读取时间 + 整个窗口长度，每次刷新都往后挪。图表把每次挪动当成一次新窗口/重置。
  3. agy 还有第三组 “Gemini 4 Argon”（`gemini-argon-wtu-weekly`，只有每周限额），引擎把标题也写成 “Gemini weekly”，详情里出现两个“Gemini · 每周”，历史里被当成 Gemini 池丢掉。
- 修改：
  - 新增 `ProviderActivity.swift`：按最近消耗的额度点数打分（5 小时窗口优先，指数衰减：6 小时折半，7 天外不计）。Claude 用自己的额度历史，Antigravity 用各池历史，其他服务商用新存储 `ProviderActivityStore`（`provider-activity-v1.json`，0600，账号按哈希，记录 headline 窗口高水位之上的上涨；预付费按余额下降占比）。`DashboardStore.rankedSnapshots`/`primarySnapshot`：最近用过的按分数排前，没用过的再按剩余最少；菜单行、全部服务商、合并图标（含 tooltip、重置动画）都用它。
  - Antigravity：`ProviderSnapshot.preferredQuotaPoolID`（刷新时由各池分数选出），`antigravityHeadline` 取该池的 5 小时窗口（只有每周的池取每周）；没历史时取当前 5 小时用量最大的池，再不行取第一个。详情额度列表把在用的池排在最前。`headlineQuotaLabel` 返回该窗口标题。
  - `AntigravityQuotaNaming`（在 `Models.swift`，和 `antigravityQuotaWindows` 一起从 `ClaudeQuotaHistory.swift` 挪过来，因为多个回归脚本只编 `Models.swift`）：按引擎 id 的 bucket 分组，Argon 独立为 `gemini-argon` 池，标题 “Gemini Argon · 每周”。
  - 趋势图：`AntigravityQuotaHistoryStore.withoutIdleWindows` 在读取时把“用量 < 0.01 且重置时间 ≈ 读取时间 + 窗口长度（±3 分钟）”的样本的 resetsAt 置空（和 Claude 空闲时不报窗口同样处理），旧数据也一起修好；磁盘上的原始样本不改。池切换默认选最近用得最多的池；只有每周限额的池在 5 小时模式下胶囊不显示百分比，每周视图不显示 5 小时窗口条。
- 本机实测打分：Claude 27–28，Antigravity 5.7（Gemini 4.6、Claude/GPT 1.1、Argon 0），因此菜单栏显示 Claude，Antigravity 行显示 “Gemini · 5 小时 96%”。
- 验证：`antigravity_local_usage_regression.swift` 新增第 8 段（Argon 分池/命名、headline 选池、空闲窗口不算重置、衰减打分、排序、活动存储高水位/重置/持久化/权限），`CoreBehaviorTests` 新增一例（未在本机跑 SwiftPM）；`test_ui_contract.py` 增加排序相关断言；全套回归、UI/release/smoke/patcher/provider auth/catalog、visual model attribution 5 项、双架构 typecheck、`git diff --check` 通过；画廊新增 Antigravity 各池 × 两种窗口的趋势图（`agy-trend-*`），中文浅/深色已看过。`build_local_validation.sh` 通过，已安装 build 202611211532。
- 清理（2026-11-21，用户要求）：删除了 `/private/tmp` 下所有旧版安装备份（`aiusagebar-install-backup.*`）和本地验证包（`aiusagebar-local-validation.*`）；之前各条记录里的备份路径都已不存在，回退只能从 Git 重新构建。

## 2026-11-18 调缓 Adaptive 刷新档位并修复打开菜单时的双连刷竞态（已安装 build 202611181714，已提交到 main 并推送）

- 原因：用户反馈 Claude `/usage` 探测每 2 分钟执行一次（中间偶有 25 秒双连刷）。排查发现：
  1. 本机未写入 `refreshMode`，默认走 `Adaptive`，旧档位在打开菜单后 10 分钟内按 **2 分钟** 轮询、活跃期按 **5 分钟** 轮询，且冷启动未打开过菜单时 `lastMenuOpenedAt == nil` 会一直停留在活跃档（不进入空闲档）；
  2. `MenuController.menuWillOpen` 先调用 `scheduleNextRefresh()` 挂起 1 秒定时器，随后又因 `refreshOnMenuOpen` 启动 `Task { await refresh() }`，而 `refresh()` 开头未失效旧定时器，导致 1 秒后定时器重入置位 `DashboardStore.refreshPending = true`，背靠背连跑两轮刷新；详情/全部服务商弹窗里直接点刷新按钮也不会同步重排 `MenuController` 定时器；
  3. 引擎以 CLI 模式运行时 `ClaudeSourcePlanner` 在无浏览器 Cookie 时回退到交互式 PTY `claude` 输入 `/usage`，每轮刷新向 `~/.claude/history.jsonl` 写入一条 `ClaudeProbe` 的 `/usage` 记录（按用户决定，本次暂不处理历史记录清理）。
- 修改（`Preferences.swift`、`MenuController.swift`、`DashboardStore.swift`、`SettingsPanes.swift`、`L10n+Settings.swift`）：
  - 新增 `RefreshSchedulePolicy`：将 `Adaptive` 档位由 `2m / 5m / 15m`（低电量 `30m`）调缓为 **菜单操作后 10 分钟内每 5 分钟、活跃期（60 分钟内或刚启动）每 15 分钟、空闲（≥60 分钟，含冷启动未点菜单满 1 小时）或低电量模式下每 30 分钟**（保持在 `ClaudeQuotaSeries.observedGap = 3600s` 以内，不断开趋势图连续段）。
  - 修复双连刷：`refresh()` 开头立即失效 `refreshTimer`；`menuWillOpen` 在立即触发刷新时不再挂起定时器；`DashboardStore` 记录 `lastRefreshStartedAt` 并通过 `onRefreshStateChanged` 同步失效进行中刷新的定时器、在刷新完成后统一按最新起点重排，覆盖详情弹窗内点刷新的路径。
- 验证：新增 `Scripts/refresh_schedule_regression.swift`（接入 `test_cost_history_parser.sh` 和 `test_ui_contract.py`）与 `CoreBehaviorTests` 用例；UI/release/smoke/Monterey patcher/provider auth/catalog contract、全套回归、双架构 Swift 5.6 typecheck、`git diff --check` 全部通过。`build_local_validation.sh`（0.10.0 / build 202611181714、Universal 2、macOS 12、65-provider offline smoke）通过，已安装到 `/Applications/AIUsageBar.app` 并启动，旧版备份 `/private/tmp/aiusagebar-install-backup.o3GCHd/AIUsageBar.app`。

## 2026-11-18 Antigravity 使用额度趋势曲线与使用洞察（已安装 build 202611181605，已提交到 main 并推送）

- 原因：此前额度趋势图（`ClaudeQuotaHistoryView` + `ClaudeUsageInsightsSection`）与持久化存储（`ClaudeQuotaHistoryStore`）仅对 `claude` 生效，Antigravity（`agy`）虽然已能读取 4 个额度窗口和本地对话 Token，但每次刷新没有保存额度百分比样本，详细面板与“所有服务商”中也未挂载额度趋势曲线。
- 存储与采样（`ClaudeQuotaHistory.swift`、`DashboardModels.swift`、`DashboardStore.swift`）：
  - 新增 `QuotaTrendPool` 与 `AntigravityQuotaHistoryStore`（独立写入 `~/Library/Application Support/AIUsageBar/antigravity-quota-history-v1.json`，0700 目录 / 0600 文件，不触碰既有的 `claude-quota-history-v1.json`，损坏文件原样保留不覆盖）。
  - 从 `extraRateWindows`（兼容旧版 `primary`/`secondary` 回退，忽略 `usageKnown == false` 的仅重置桶）按额度池（`gemini`、`claude-gpt`）× 周期（`five-hour`、`weekly`）分别采样；本机 `agy` CLI 无邮箱身份时使用 `antigravity::local` 哈希隔离，OAuth 账号按邮箱+组织哈希隔离，未识别身份的 OAuth 不落盘。
  - `ClaudeQuotaSeries` 新增窗口内高水位差值计算（`windowConsumptions()`），用于 `consumedPoints`、`consumptionSteps` 与 `QuotaUsageRhythm`，避免 Google 返回的轻微剩余比例回跳（如 `0.990 ↔ 0.9996`）被反复累计成虚假消耗。
- 界面展示（`ClaudeQuotaHistoryView.swift`、`ClaudeQuotaInsightsView.swift`、`DashboardViews.swift`、`AllProvidersView.swift`）：
  - Antigravity 详情面板与全部服务商卡片现已展示完整的“额度趋势 · 24 小时 / 本周额度”与“使用洞察”；新增 `QuotaPoolSwitch` 胶囊切换器（`Gemini` | `Claude/GPT`，附当前周期剩余百分比，选择保存在 `antigravityQuotaPool` 并与下方“使用洞察”联动，首次默认选中当前消耗更高的额度池）。
  - 曲线、填充、记录条、预测虚线、5 小时窗口柱、日期轴与热力图统一跟随当前服务商品牌色（`ProviderBrand.color(for: dashboard.id)`），Claude 保持原有橙色与归因图例不变，Antigravity 不显示仅适用于 Claude Code 的归因图例。
  - 首次仅有 1 个采样点时（`showsWindowLeadIn`），自动从当前窗口起点（`0%`）画灰色的“无记录，直接相连”前导线段至当前读数圆点，避免刚启用时只剩右侧孤立单点。
- 验证：新增 `AntigravityQuotaHistoryStore` 与服务端抖动回归（`Scripts/antigravity_local_usage_regression.swift`、`CoreBehaviorTests.swift`）及中英文深/浅色视觉 QA 截图（`Scripts/visual_model_attribution.swift`）；UI/release/smoke/Monterey patcher/provider auth/catalog contract、全套回归、双架构 Swift 5.6 typecheck、视觉几何断言、`git diff --check` 全部通过。`build_local_validation.sh`（Universal 2、macOS 12、65-provider offline smoke）通过，已安装 build 202611181605 并启动，旧版备份 `/private/tmp/aiusagebar-install-backup.KPav0X/AIUsageBar.app`。

## 2026-11-18 Antigravity 本地对话库 Token 与费用估算（App 内实现，已安装，已提交到 main 并推送）

- 背景：`v0.46.0` 引擎的 `cost` 命令只支持 Claude、Codex、Cursor；用户选择在 App 侧直接参照上游 `CodexBar`（`v0.84.0`）读取本机 Antigravity 对话库，并接入现有本地用量、用量价值、每日图表和长期账本。
- 本地读取（`AntigravityProtoReader.swift`、`AntigravityLocalUsage.swift`、`ProviderConfigStore.swift`）：
  - 只读扫描 `~/.gemini/antigravity/*.db`、`~/.gemini/antigravity/conversations/*.db`、`~/.gemini/antigravity-cli/conversations/*.db`、`GEMINI_CLI_HOME` 及 `config.json` 中 `antigravityAdditionalProfileHomes`；完全没有 `.db` 时才回退到 `~/.config/tokscale/antigravity-cache/sessions/*.jsonl`。
  - 严格 `SQLITE_OPEN_READONLY` + `BEGIN DEFERRED`，先查 `sqlite_master` 与 `PRAGMA main.table_xinfo` 跳过无关库（如 `conversation_summaries.db`）；无 `-wal` 且 header 静止时支持 `immutable=1` 只读回退；绝不读取 `steps.step_payload` 对话正文。
  - `agy 1.2+`（本机 1.5.10）的 `gen_metadata.data` 不再内嵌 `chatModel.#9.#4` 时间戳，通过根字段 `#4`（`stepUUID`）和 `usage.#7`（`botID`）关联 `steps.metadata`（`#1` 时间戳、`#9.#7`、`#12`）恢复精确时间。按 `(session, row)` 与同会话 `(session, responseID)` 去重；遇到冲突或读取不稳定时直接扣留结果，不展示残缺数字。
- 定价与展示（`AntigravityBuiltInPricing`、`DashboardParser.swift`、`ProviderUsageValueView.swift`、`ProviderHistoryCharts.swift`）：
  - 内置有公开 API 定价的模型费率：Claude 全系（含 >200K 分档与 `-thinking`/`-low` 别名）、Vertex MaaS `gpt-oss-120b-medium`（`$0.09/$0.36`/M）、OpenAI GPT 系列、Gemini 2.5 与 3.x 系列；`output + reasoning` 合并计入 `outputTokens` 以同时对齐输出计费与 `LocalTokenHistoryStore` 的分类占比和。
  - Gemini 4 系列（如 `gemini-4-carbon`、`gemini-4-argon`）等无公开价格模型只显示真实 Token 数，不编造美元费用：有已定价模型时显示完整的“本地用量价值 · 30 天 / 本计费周期”（含月费倍数与模型折叠列表），全部为未定价模型时改为简洁的“本地模型 · 30 天 / 本计费周期”（显示各模型 Token 与“暂无公开价格”），每日费用折线图在全无已知费用或部分扫描（`scanIsPartial`）时不补 `$0.00`。
  - `ProviderHistoryBarChart` 单柱最大宽度限制为 28pt，仅 1 天数据时横轴居中显示单个日期标签，避免首日用量的柱状图铺满整行并重复显示同一天。
  - 设置 → 通用 新增 Antigravity 默认月订阅费输入项；`DashboardStore` 刷新后（单账号时）自动写入 `LocalTokenHistoryStore` 长期账本与导出。
- 验证：先对用户本机 6 个真实 `.db` 只读验证通过（`coverage: complete`，解出 `gemini-4-carbon` 当日输入/输出/缓存读取 Token，句柄开闭平衡 6/6）。新增 `Scripts/antigravity_local_usage_regression.swift`（接入 `test_cost_history_parser.sh` 和 `test_ui_contract.py`）与 `CoreBehaviorTests` 用例。UI/release/smoke/Monterey patcher/provider auth/catalog contract、全套回归、双架构 Swift 5.6 typecheck、visual model attribution 5 项、`git diff --check` 全部通过；实机画廊与中英浅/深状态图均已人工检查。`build_local_validation.sh`（Universal 2、macOS 12、65-provider offline smoke、UI smoke）通过，已安装 build 202611181319，旧版备份 `/private/tmp/aiusagebar-install-backup.tzGdHl/AIUsageBar.app`。

## 2026-11-18 Antigravity 额度检测不到：agy 1.2.2+ 本地服务要 CSRF 令牌（已修并安装，已合并到 main 并推送）

- 现象：用户只装了 `agy` CLI（1.5.10，`~/.local/bin/agy`，没有 Antigravity App/IDE），刷新日志一直是 `Antigravity language server not detected`。这句是 auto 模式最后一个策略（IDE 探测）的报错，把真正的失败盖住了。
- 根因：v0.46.0 引擎的 CLI 路径会启动 `agy`，然后不带令牌请求它的本地 HTTPS 服务；agy 1.2.2 起这个服务回 `401 unauthenticated: missing CSRF token`（引擎显示为 “session expired”）。agy 本身登录正常（钥匙串令牌）。上游 CodexBar 已确认同一点（`firstCSRFGatedVersion = 1.2.2`），改用 `agy -p /usage --output-format json`。
- 修复：`Patches/EngineAntigravityPrintUsage.patch`（已登记到 `patch_upstream.py`）。CLI 策略先跑 `agy --version`（约 0.1 s），≥ 1.2.2 就在 0700 临时空目录里跑一次性报告：屏蔽 `open`/`xdg-open`/`BROWSER`，不会弹浏览器登录；设 `AGY_CLI_DISABLE_AUTO_UPDATE=true`；去掉 OAuth 凭据变量；超时 60 s；stderr 不外露，只给固定的报错文案。版本未知或更旧的照旧走原来的启动路径。报告不带账号身份，所以 auto 模式下选了 token 账号或注入了 OAuth 凭据时不用它，直接抛错，让流程落到 OAuth。解析器新增 `parseCLIUsageReport`，并兼容报告里的 `name`/`id` 字段（snake_case）。
- 验证：补丁 `git apply --check` 在原始 v0.46.0 上、以及叠在其他三个引擎补丁之后都通过；Monterey API 扫描、patcher/release/smoke contract 通过；用 Swift 5.6 写了与补丁结构相同的解析小程序，喂真实 agy 输出，4 个窗口（Gemini / Claude and GPT × 周 / 5 小时）都正确，版本判断也正确。提交 34fc36d 只包含补丁和 `patch_upstream.py` 的登记，推到 `origin/fix/antigravity-agy-print-usage`，用 workflow_dispatch 在 CI 上构建（run 44225367824 成功，日志确认补丁已打上）。用干净环境（`env -i`）跑 CI 引擎：source=cli，8.5 s 拿到 4 个窗口，没有残留 agy 进程和临时目录。用该 artifact 作模板跑 `build_local_validation.sh`（UI smoke `PASS | snapshots=3 overviewItems=13`），然后安装 build 202611181057，旧版备份 `/private/tmp/aiusagebar-install-backup.bTPX4s/AIUsageBar.app`。按 App 的调用方式（`CODEXBAR_CONFIG` + `--format json --json-only --status`）实测：antigravity source=cli、无报错，Claude、DeepSeek 正常。helper 的哈希与 CI 产物不同，原因是本地打包时 `codesign --force` 重签；二进制里有新代码的标记字符串。
- 详情重复行（同日，已提交）：引擎把 Gemini 5-hour 作为 primary、Claude/GPT 5-hour 作为 secondary，又在 extraRateWindows 里给出 4 个分组窗口，详情和菜单因此多出两行没写分组的“5 小时”。`DashboardParser.dropGenericDuplicates` 只对 antigravity 生效：通用窗口与某个 scoped 窗口相同（窗口长度相差 <1 分钟、重置时间相差 <60 s、已用相差 <0.5）时去掉通用行。四个分组标题加了中文（“Gemini · 5 小时”等）。画廊中文浅/深色都看过；UI contract、回归、provider auth、`git diff --check` 通过；已安装 build 202611181211，旧版备份 `/private/tmp/aiusagebar-install-backup.kdZ3of/AIUsageBar.app`。“余量 N%”是原有的节奏提示，表示比匀速消耗少用了 N%，不是剩余额度。
- 注意：Gemini 的剩余比例在几次连续读取中来回变（0.990 ↔ 0.9996），直接跑 agy 也一样，是 Google 那边返回的数据，不是换算错误。诊断日志的错误计数只在内存里，App 重启后刷新成功不会写“恢复”行，判断有没有修好不能看这个日志。
- 排查时注意：不要去读 agy 的 discovery 文件或令牌（权限规则会拦）；上游的做法也不需要令牌。

## 2026-11-17 菜单里点服务商行有时打不开详情（第二轮已安装 build 202611171200，未经点击实测；2026-11-21 已提交到 main 并推送）

- 现象：点一下服务商行有时没反应，双击才弹出，之后还要再点一下才响应。11-16 起服务商行改为自定义 `MenuActionRowView`（58f86da）后出现。
- 原因：原生菜单项在菜单关闭后才发 action；自定义行在 `mouseUp` 里 `cancelTracking()` 后立刻 `performActionForItem`，菜单还在 tracking，详情 popover（transient）有时被菜单收尾当成外部点击关掉。“再点一下才响应”是因为先 show 后 activate，第一次点击花在激活上。
- 修复：`MenuActionRowView.mouseUp` 改为 `RunLoop.main.perform(inModes: [.default])` 里执行 action（tracking 结束后才跑）；`ProviderDetailPopoverController` 和 `DetailsWindowController` 先 `NSApp.activate` 再 show，并让 popover 窗口 `makeKey()`。
- 第二轮（同日）：用户反馈仍是“第一次打开要点两次，之后点一次就行”。区别在于 App 是否已激活：第一次弹出后 App 变为激活状态。修复：`MenuActionRowView` 重写 `acceptsFirstMouse` 返回 true 并接管 `mouseDown`（App 未激活时，第一下可能只用于激活菜单窗口，到不了行视图）；新增 `StatusPopoverPresenter`（两个 popover 共用），App 未激活时 0.8 秒内、激活完成后 0.2 秒内拒绝 transient popover 的关闭请求，激活完成后再次 `makeKey`。`close()` 会清掉这个保护。
- 诊断日志：`log show --last 10m --predicate 'category == "MenuClick"' --info`，依次应有 row mouseDown/mouseUp → action fired → provider-detail show → app became active。少哪一步就说明卡在哪里。
- Surge：用户说开着增强模式，但 11-17 本机检查没有 198.18.x.x 虚拟网卡，默认路由和到 160.79.104.10 的路由都走 en0，增强模式实际没生效。

## 2026-11-17 Claude 用量闲置后取不到：根因是 App 不带代理变量（已修并安装；引擎补丁已由 CI 构建，2026-11-17 提交 de5ce99 并推送）

- 现象：11-16 21:19 后 Claude 额度不再记录，日志连续 `subscription notice without session quota data`；从终端跑引擎却总成功。
- 根因 1（主因）：App 由 launchd 启动，环境里没有 `HTTPS_PROXY`（用户的代理变量只在 `~/.zshrc`，Surge 只设系统代理）。Claude Code 不读系统代理，`claude /usage` 直连 `api.anthropic.com` 被按地区拒绝（403 `Request not allowed`）。CLI 只在 `~/.claude.json` 的 `cachedUsageUtilization` 还新鲜时（用户最近用过 Claude Code，那些会话走了代理）能显示额度，否则只打出 “You are currently using your subscription…” 这一行。所以“用着时正常、闲置后（夜里、早上开工前）断档”，与以往“只有夜间断档”一致。Surge 开机自启无关：它不会往别的进程注入环境变量，只有增强模式（虚拟网卡）才能接管命令行工具。
- 修复：`SystemProxyEnvironment.swift`，`CLIClient.loginEnvironment()` 每次启动引擎前，若环境没有任何代理变量，就把当前系统 HTTP/HTTPS 代理写成 `HTTPS_PROXY`/`HTTP_PROXY`（含小写）和 `NO_PROXY`（localhost + 系统例外列表）；已有代理变量时不动；SOCKS 不写成 ALL_PROXY。每次启动都重新读，代理软件晚于 App 启动也能生效。回归 `Scripts/system_proxy_environment_regression.swift`（已接入 test_cost_history_parser.sh）。
- 根因 2：Claude Code 2.1.282+ 的工作区信任对话框（Quick safety check）默认选中 **No, exit**，v0.46.0 引擎看到就回车 → claude 退出，PTY 会话路径每次都失败，只能退回一次性 `claude /usage`（6–8 秒、不重试）。上游 CodexBar 已修（`workspaceTrustKeys`，依赖完整屏幕渲染器）。本地改为 `Patches/EngineClaudeWorkspaceTrust.patch`（已登记到 `patch_upstream.py`）：新启动时先读首屏，标记在 No 上就按 ↓ 再回车，看不到标记就等待，非专用探测目录则按 Esc；删掉了旧的见到对话框就回车的规则。补丁已用 `git apply --check` 对 v0.46.0 原始文件验证，按键逻辑用抓到的真实首屏做过离线测试；引擎需要 Swift 6.2，本机 5.6 编不了：CI run 44009266758 日志确认补丁已应用、构建通过；用该 artifact 作模板跑 `build_local_validation.sh`（`AIUSAGEBAR_LOCAL_TEMPLATE_APP`）后安装，helper 含新逻辑，`--provider claude --source cli` 实测正常。因探测目录已被信任，新版对话框应答逻辑尚未在真实对话框上由引擎跑过（按键序列已由同样的 ↓+回车 手动验证）。
- 临时处置：已用同样的 ↓+回车 在 `~/Library/Application Support/CodexBar/ClaudeProbe` 接受过一次信任，`~/.claude.json` 已记录 `hasTrustDialogAccepted: true`，现装引擎不再遇到对话框。
- 验证：全套回归通过；`build_local_validation.sh` 通过，已安装 build 202611171100（helper 仍复制自旧安装），旧版备份 `/private/tmp/aiusagebar-install-backup.8oDZ7D/AIUsageBar.app`。用干净环境（无代理变量）`open` 启动后，引擎进程带上了系统代理（`NO_PROXY` 含系统例外 151.241.88.168），首次刷新即记录到 Claude 额度。

## 2026-11-15 详细面板重新设计：去掉卡片，一张平面（已安装，已提交到 main 并推送）

- 用户要求：详细面板“框架元素太多”，要更优雅简洁；同时同意去掉菜单里的额度环。仍遵守 10-16 的约定：**不靠删数据改观感**，只去掉外框和重复显示的数字。
- **原则**：一张平面，不用卡片。分区只靠 `DSSectionHeader`（发丝线 + 13pt 标题 + 可选 ⓘ + 右侧控件），数字用细体 rounded 撑起层级，说明文字放到 ⓘ 里。组件自带标题，所以组件为空时不会留下多余的分隔线。新加的详情区块请沿用它，不要再包 `DSCard`。
- **详细面板**（`ProviderDetailPopoverView`）：
  - 头部去掉渐变底和分隔线：36pt 徽章，名称旁是品牌色小号大写套餐名和状态点，下一行是账号（只截断账号）· 更新时间。刷新/网页控制台/状态页/设置改为头部右侧的无边框图标按钮（悬停显示淡圆底），底部按钮栏删除，⌘R、⌘, 仍然有效。
  - 额度：去掉三个大环，改为每个窗口一行（名称、20pt 细体剩余百分比、4pt 细条、重置·节奏小字）。细条用服务商品牌色，剩余 <15% 才变红。Claude 的共用额度说明放进标题的 ⓘ。
  - 额度趋势（`ClaudeQuotaHistoryView`）不再包卡片，图表也没有内嵌底板。新增 `showsHeadline:`，详情和全部服务商传 false：上方额度行已经显示剩余，所以 `QuotaTrendHero(showsRemaining:)` 只保留重置、预测和节奏仪表。画廊和基准测试仍用默认值 true。
  - 使用洞察：没有外卡片，2×2 要点不再有底色，`InsightPanel` 只剩间距；额度规模、使用时段、额度去向的小标题去掉了图标。
  - 本地用量的四个数字、余额、用量价值、订阅日期、历史图都去掉了卡片和描边。用量价值的说明移到 ⓘ；月费输入框只在点“编辑”后（或已输入但不合法时）出现。
  - 高度随内容：面板测量头部和内容高度，最高 560，超出才滚动；通过 `onHeight` 回调设置 `popover.contentSize`。显示前先 `layoutSubtreeIfNeeded()`，让弹窗按内容高度打开。DeepSeek 现在约 413pt 高。宽度仍为 390。
- 这些组件在全部服务商窗口里也是平面的，那里只保留每个服务商外层的一张卡片，不再有卡片套卡片。
- 菜单：额度环删除，`NativeMenuOverviewView` 改成只显示空状态的 `NativeMenuEmptyStateView`。服务商行右侧是百分比加 18pt 的 `AnimatedQuotaRing`，额度重置动画改在这里播放。“概览行数”设置现在限制菜单里列出的服务商行数，多出来的显示“另有 N 个，见“所有服务商详情””。
- 画廊新增 `detail-full-<provider>-<mode>.png`（完整长度，用 `height: 3200`）；`detail-*` 现在是按内容适配后的真实高度。
- 验证：中英文 × 浅/深色逐张看过完整面板、菜单、全部服务商；全部 contract、回归、provider auth、visual model attribution（5 项 PASS）、各脚本 typecheck、`git diff --check` 通过。运行时 smoke 输出 `PASS | snapshots=2 overviewItems=12`。已安装 build 202611151841，旧版备份 `/private/tmp/aiusagebar-install-backup.VimsGd/AIUsageBar.app`。

## 2026-11-15 菜单直接列出服务商，点击即打开详细面板（已安装，已提交到 main 并推送）

- 用户要求：菜单栏弹出菜单里服务商直接写开，详细面板作为二次点击的弹窗。
- 合并菜单去掉了“服务商 ▸”子菜单（以及懒加载的每个服务商子菜单卡片）。电池式额度环保留在上方，下面按剩余额度升序列出全部服务商（不受 overviewProviderLimit 限制），每行是 `NativeMenuProviderRowView`：品牌徽章、名称 + 账号、额度窗口 · 重置倒计时（或余额/连接错误）、右侧百分比加细条。点击一行就关闭菜单并在状态栏图标下打开该服务商的 `ProviderDetailPopoverController`。原环形区下方“另有 N 个，见服务商”的提示随之删除。
- 行是自定义视图菜单项，宿主 `MenuActionRowView`：自己用 `.selection` 材质（emphasized、左右内缩 5pt、圆角 4）画系统高亮，`MenuController.menu(_:willHighlight:)` 把鼠标/方向键高亮同步给它；`hitTest` 吃掉所有点击，`mouseUp` 里 `cancelTracking()` 后 `performActionForItem`，走和标准菜单项相同的 `openProviderDetailsMenuItem`。打开菜单期间随刷新 live 更新数值，但不重新排序。
- 分开图标模式下单个服务商的菜单（卡片 + “打开详细面板…”）不变。
- 运行时 smoke 改为检查：服务商行数等于账号数、每行 action 指向详情 popover、尺寸有效。画廊的 MenuMock 渲染这些行，第一行画成高亮态。
- 验证：画廊中英文 × 浅/深人工看图；UI/release/smoke contract、Monterey patcher、全部回归、provider auth、`git diff --check` 通过；`AIUSAGEBAR_LOCAL_RUN_UI_SMOKE=1 build_local_validation.sh` 输出 `PASS | snapshots=2 overviewItems=13`。已安装 build 202611151805，旧版备份 `/private/tmp/aiusagebar-install-backup.ZtLSX2/AIUsageBar.app`。真实 NSMenu 无法截图，高亮与点击需在实机上确认。

## 2026-11-14 额度趋势图滑动/悬停卡顿：测量与修复（已安装，2026-11-15 已提交到 main 并推送）

- 测量：`Scripts/quota_trend_bench.swift`（构建方式同 ui_gallery，读真实额度历史副本，约 5.5k 条/通道）。修复前洞察样式每周视图每帧滑动 198 ms、悬停 187 ms，5 小时 38/31 ms；修复后 5.5/1.3 ms（p95 10/2 ms）。
- 根因：`range` 等计算属性每次读取都重跑 `cycles()`（全量扫描），每帧几十次；`pace`（含作息预测）每帧算 4 次；悬停的 pointer 是视图 @State，鼠标一动整张卡片重算。
- 修复：`ClaudeQuotaTrendFacts.swift` 的 `QuotaTrendFacts`/`QuotaTrendCache`（按历史、窗口、样式、订阅日期缓存，now 容差 30 s）；悬停改为 `QuotaPointer` ObservableObject，只有 `QuotaHoverLayer` 订阅；曲线 `ClaudeQuotaPlot` 改为单个 Canvas；抽稀对整条历史做一次（滑动时形状不再抖动）；洞察卡片 `QuotaInsightsCache`；`DS.dateFormatter`/`DS.moment` 缓存格式化器与提示文字。回归：`Scripts/quota_trend_facts_regression.swift`（已接入 test_cost_history_parser.sh，全部 PASS）。
- 2026-11-15 续：用 `sample` 对单独的滑动循环取样，框架之外最重的是 Canvas 里直接画的文字（每帧重新排版）。百分比刻度、“重置”和作息月亮改为 Canvas `symbols:`；`QuotaRecordedStrip` 的提示文字和 `QuotaDayAxis` 的日期文字按区间/日期缓存。同一时段交替跑新旧版本（机器上另有一个占约 360% CPU 的 Python 进程，测得的绝对值比 11-14 高）：洞察每周滑动 10.0→8.5–9.0 ms（p95 19→15.5–17），5 小时 9.3→8.5–9.3 ms。剩下的时间主要花在 SwiftUI 视图图更新与 Core Animation 提交上。
- 验证：HEAD 与工作树各编一个画廊二进制，渲染额度趋势全部状态，人工看图：曲线、标签、月亮、悬停一致。差异来自两次运行之间的新读数，以及整条历史统一抽稀后悬停吸附点偏移约 2 分钟。全套回归、各项 contract、provider auth、`git diff --check` 通过。`build_local_validation.sh` 通过，已安装 build 202611151051，旧版备份在 `/private/tmp/aiusagebar-install-backup.FYhW4e/AIUsageBar.app`。
- 注意：画廊偶尔会遇到 Claude 快照缺账号身份（应是正赶上 App 刷新），额度趋势会显示“近 24 小时没有采样”，重跑即可，不是回归。

## 2026-11-13 Claude 用量长时间取不到：排查结果与刷新诊断日志

- 现象：Claude 额度记录从 2026-11-12 15:09 到 11-13 10:39 一直没有新增（以往只有夜间断档），之后自己恢复。
- 排查结论：App 刷新没有卡死（10:39 观察到定时刷新正常拉起引擎）；`claude auth status --json`、`oauth/usage` 官方接口、引擎 `--provider claude`（含旧版 Claude Code 2.1.322）事后复现都正常。失败的是引擎的 Claude 命令行探测（source=`claude`，PTY 跑 `claude` 读 `/usage`）。当时 status.claude.com 显示 Partially Degraded Service，具体报错因为当时没有落盘，已经无法追查。期间账号从 Pro 变为 Max（`planTier max_5x`），Claude Code 在 11-13 10:19 自动升级到 2.1.323。
- 用户选择“先只加报错日志”：没有在后台刷新里改用官方 `oauth/usage` 兜底（仍遵守“后台刷新绝不请求”），出错时也不保留旧数据。
- `RefreshDiagnosticsLog.swift`：写入 `~/Library/Application Support/AIUsageBar/refresh-diagnostics.log`（0600，超过 256 KB 时保留较新的一半）。内容包括：每次刷新整体失败（`refresh FAILED #n`）、各服务商报错或无 usage（`ERROR #n`，连续计数）、恢复时一行、Claude 成功但缺账号身份导致额度历史不记录时的 WARN 和恢复。账号只写 hash，报错里的邮箱替换为 `<email>`。出错的结果没有账号，ID 是 `<provider>::default`，恢复时同时按这个 ID 匹配。刷新正常时不写入。
- 下次再出现“Claude 显示不了”：先看这个日志。
- 验证：新增 `Scripts/refresh_diagnostics_regression.swift` 并接入 `test_cost_history_parser.sh`。全套回归、UI/release/smoke/Monterey patcher/provider auth/catalog contract、`bash -n`、`git diff --check` 通过。`build_local_validation.sh` 通过，已安装 build 202611131053，旧版备份在 `/private/tmp/aiusagebar-install-backup.s1LBud/AIUsageBar.app`。安装后第一次刷新正常记录了 Claude 额度，没有产生日志文件。2026-11-15 已提交到 main 并推送。

## 2026-10-28 赠送云端额度计入用量价值

- 用户要求：赠送的 $250 云端额度（oauth/usage 里带 `limit_dollars`/`remaining_dollars` 的代号窗口，`ClaudeIncludedCredit`）的消耗要算进平时的费用，只需标出多少来自云端，在刷新时算差值。云端会话不写本机 Claude Code 日志，所以和本机费用不重复。
- `ClaudeCloudCredit.swift`：`ClaudeCreditHistoryStore` 按账号（`claudeQuotaAccountKey`）把余额存到 `claude-cloud-credit-v1.json`（0600，永久保留），只在余额或额度批次（limit、到期时间 ±300 s）变化时追加。`ClaudeCreditHistory.spent(since:)`：相邻读数的余额下降计入后一次读数的时间；第一次读数时已经用掉的部分计入第一次读数（`untrackedDollars`，悬停提示里说明）；新批次从它自己已用的金额算起，不会出现负数。
- 读取时机不变：仍然只在查看 Claude 时请求，并缓存 15 分钟（`loadClaudeAccountUsageIfNeeded` 里记录）。差值是累计余额之差，所以间隔长不会漏算，只是时间点比较粗。
- 用量价值卡片：有云端记录时，大数字 = 本机 + 云端，下面一行显示“本机 $X · 云端 $Y”，倍数按总额计算，标题去掉“本地”，脚注改为说明云端部分怎么算。范围与本机相同（本订阅周期，或近 30 天）。
- 验证：回归新增云端额度用例（不变不存、旧读数忽略、首次读数、范围、新批次、持久化），全部 contract、provider auth、视觉 5 项 PASS，新增 `claude-cloud-value-cycle-{light,dark}.png` 已人工检查。`build_local_validation.sh`（Universal 2、macOS 12、deep codesign、65-provider offline smoke）通过，已安装 build 202610281137，上一版备份在 `/private/tmp/aiusagebar-install-backup.dMCjof/AIUsageBar.app`。已提交到 main（015ef1b），未推送。

## 2026-10-17 周额度预测避开睡觉时段、每天刻度、可点击某一天

- 用户要求：周额度预测曲线要算上睡觉、不用的时间（从历史推测）；每天刻度更精准；周视图之前完全不能点击。
- **作息节奏** `QuotaUsageRhythm.make(from:now:days:calendar:)`（`ClaudeQuotaInsights.swift`）：近 28 天，每次上涨按两次读数之间的时间平均分到各小时（跨重置从新窗口开始算），除以各“星期×小时”实际经过的时长，得到每小时平均点数；某星期的某小时至少见过 2 小时，就和该小时全周平均各占一半，否则只用全周平均。不足 3 天的记录返回 nil。`isQuiet` = 低于全周平均小时的 15%。数据源优先用 5 小时读数（更细），没有时用周读数。本机数据约 3:00–9:00 几乎为 0。
- **预测**：`pace(now:lookback:rhythm:)` 由作息定形状、由近 24 小时的实际消耗定高度（`rhythmScale` = 实际 ÷ 作息预期；作息预期低于平均水平 30% 时退回直线）；逐小时累加，得到 `forecast` 点列和 `runsOutAt`。`projectedPercent(at:now:)` 在曲线上插值。入口 `ClaudeQuotaInsights.weeklyPace(history:)`，趋势卡片和洞察卡片共用。5 小时窗口的预测仍是直线。
- **视图**：预测虚线沿 `forecast` 折线画（夜里是平的）；从现在到用完/重置，≥3 小时的安静时段加淡灰底和小月亮，图例第二行“已用满 · 通常不用”（英文一行放不下）。周视图（洞察样式）的时间轴换成 `QuotaDayAxis`：每天一列，星期在上、日期在下，午夜处有短刻度，图中有午夜竖线（`QuotaDayColumns`）；今天用品牌色。点击日期或直接点击图表（取指针所在的那天，图表加了 `contentShape`）选中/取消，选中的那天在图中加浅色底，下方 `QuotaDayDetail` 显示：过去/今天是用掉周额度、5 小时窗口数（用满几个）、活跃时段（首末次上涨）；今天和未来显示按预测还会用多少，未来显示该星期通常不用的时段。“看当天 24 小时”切换到 5 小时视图并滚到那一天（`pendingDay`，在 `onChange(of: selected)` 里设置 `pan`）。经典样式没有改。
- 翻译：“Active”已被设置页占用（当前使用），日详情用 “Active hours”。画廊新增 `quota-trend-weekly-day-{past,future}-*.png`（`ClaudeQuotaHistoryView(day:)`）。
- 验证：quota 回归新增作息/预测用例（夜间持平、21:00 用完而非直线的次日 0:00、不足 3 天为 nil、插值），全部 contract、provider auth、视觉 5 项 PASS，画廊中英文、浅/深色截图已人工检查。已安装 build 202610171046，上一版备份在 `/private/tmp/aiusagebar-install-backup.ZGRqKR/AIUsageBar.app`。未提交。

## 2026-10-16 洞察样式视觉精修（数据不删，只提升 UI）

- 用户看了第一版洞察界面，觉得“差点意思、太臃肿”，也不明白“慢于均匀节奏 5 点”是什么意思。我提议删减内容，被用户否定：“这些数据展示还是不错的，就是如何提升 UI”。**以后不要用删数据的方式解决观感问题。**
- 只改洞察样式；经典样式走原来的 `classicLayout`，没有变化。趋势卡片拆成 `classicLayout` / `insightsLayout`，曲线部分抽成共用的 `plotArea(...)`。
- **层级**：`QuotaTrendHero` 是一个 38 pt 的主数字（剩余），右侧两个 16 pt 的次要数字（后重置 | 预计结果：“预计用完 时间”或“重置时剩余 N%”），中间用发丝线分隔。下面是节奏小仪表：填充表示已用，竖线表示按均匀节奏此刻应用到的位置，文字为“比匀速少用/多用 N%”，ⓘ 解释计算方法。原来的节奏标签（`QuotaPaceSummary`）已删除。
- **图表**：`insightChart` 把导航、曲线（140 pt）、记录条、周额度条、时间轴、5 小时窗口柱和图例放在一块 inset 面板里（primary 0.035，圆角 10）。条带名称用 `laneLabel` 放在右侧百分比那一栏（“记录”“周额度”）。
- **说明文字**改为标题旁的 `InfoGlyph`（ⓘ 悬停显示），包括“共用额度”说明和数据来源脚注。
- **5 小时页底部**：`QuotaAllowanceFigures` 用两个数字显示“一周的满 5 小时额度 / 本周还剩”，数值取 `scaleTrend().current`，与“额度规模”一致。原来经典样式的 `fiveHourWindowsPerWeek`（按最近一个周期算，约 4.9）和洞察的 4.6 不一致。来源估算条前加了“额度去向”小标题。
- **洞察卡片**：要点改成 2×2 的数据卡片（标签 + 15 pt 数值 + 说明，每行等高）：本周预测 / 与上周相比（没有数据时显示 “—” 和原因，保持网格完整）/ 常用时段 / 满额 5 小时窗口。额度规模、使用时段各放进一块 `InsightPanel`；变化提示放在额度规模的标题行；前一水平的数值标签放在虚线末端，避免压住数据点。
- 验证：全部 contract、回归、视觉 5 项 PASS，翻译占位符与覆盖检查通过，画廊中英文、浅/深色截图已人工检查。已安装 build 202610161142，上一版备份在 `/private/tmp/aiusagebar-install-backup.oygK0h/AIUsageBar.app`。已提交到 main，未推送。

## 2026-10-16 额度趋势“洞察”样式（节奏预测、额度规模、5 小时窗口、使用习惯）

- 用户要求按建议顺序全部实现，并保留原版、可在设置里切换，所有界面要高级、优雅。设置 → 通用 → “额度趋势 · 显示样式”（`QuotaChartMode`，UserDefaults 键 `quotaChartMode`，默认 `insights`；`classic` 就是之前的图表）。视图通过 `@AppStorage` 读取，`ClaudeQuotaHistoryView(mode:)` 可强制指定（画廊用）。
- 模型在 `ClaudeQuotaInsights.swift`（只依赖 Foundation，回归测试会编译）：
  - `ClaudeQuotaSeries.pace(now:lookback:)`：当前窗口相对均匀节奏的位置；速率取最近 `lookback` 的消耗（每周 24 h，5 小时 1 h），窗口经过的时间不到 lookback/4 时 `isMeasured=false`、不做预测；预计用完时间早于重置时才给出。
  - `scaleTrend`：每天“5 小时额度点数 ÷ 周额度点数”= 一周相当于几个满 5 小时额度（当天周额度 ≥5 点才计入，因为读数是整数）。`shift(in:)` 选取使两侧（对数）偏离中位数之和最小的分割点，每侧至少 3 天、变化 ≥30% 才报告。只比较中位数会出现并列，起点会被选错。本机数据：10/7 起约 4.6 个，之前约 10.3 个（↓56%），无法区分是周额度缩减、5 小时额度扩大，还是套餐或模型组合变化，界面上如实说明。
  - `habits`：近 4 周的 5 小时消耗按星期×小时平均到每周；两个间隔至少 4 小时的高峰时段（按 3 小时平滑）；用量 <2% 的最长连续时段；近两周用满的 5 小时窗口从开始到用满的中位时间（约 2 小时 26 分）。`paceChange`：本周与上一周期每小时消耗的周额度之比（上一周期只算到用满为止）。
  - `ClaudeQuotaSeries.consumed(before:)` / `consumptionSteps(since:)`，`Cycle.peakPercent`，`Cycle.overlaps(_:)`（只碰到范围边缘不算重叠，否则上一周会在左边缘留下一条阴影）。
- 视图在 `ClaudeQuotaInsightsView.swift`（图形用 macOS 12 的 `Canvas` 绘制）：
  - 洞察模式下，每周页的范围是当前周窗口（不是订阅月），叠加每个周窗口的均匀节奏斜线、用满时段的红色斜线阴影、从现在到预计用完时间（或到重置）的虚线预测，下方用 `QuotaWindowBars` 把每个 5 小时窗口画成柱子（宽 = 窗口时长，高 = 峰值，用满的为实色）。
  - 5 小时页的 24 h 范围延伸到当前窗口的重置时刻，留出预测空间。两页大数字下都有 `QuotaPaceSummary`，例如“快于/慢于均匀节奏 N 点 + 预计用完时间”。
  - 趋势卡片下方的 `ClaudeUsageInsightsSection` 依次显示：总结要点（周节奏与预测、与上一周期比较、常用/空闲时段、满额窗口用完时长）→ 额度规模（大号数字、变化提示、每日点 + 前后中位线、说明）→ 使用时段热力图（星期 × 小时，sqrt 色阶）。只有本周 Claude Code 占官方用量 ≥70% 时才显示“每 1% 周额度 ≈ $X”，否则说明参考性低。
  - 重置标记：每次重置都画竖线，但标签距上一个标签不足 30 pt 时省略（重置卡与正常重置挨得很近时会重叠）。
- Swift 5.6 类型检查：`habits` 里的 map 闭包需要标明类型；`costLine` 需要 `@MainActor`（`CurrencySettingsStore.display`）。翻译的占位符必须与英文的顺序一致（CI 测试 `testTranslatedFormatsKeepTheirPlaceholders` 不接受 `%2$d` 这类位置参数）。
- 画廊额外渲染 `quota-trend-*-classic-*.png` 和 `quota-insights-{light,dark}.png`。
- 验证：全部 contract、回归（新增节奏、变化点、每日规模、习惯用例）、视觉 5 项 PASS，画廊浅/深色截图已人工检查。已安装 build 202610161111，上一版备份在 `/private/tmp/aiusagebar-install-backup.Zf5PTP/AIUsageBar.app`。已提交到 main，未推送。

## 2026-10-16 跨重置归零、5 小时为主、周额度叠加、订阅日期自动化、按订阅周期计算用量价值

- **跨重置必须从 0 开始**（用户指出曲线把新窗口和上一窗口直接相连）。根因：服务器在重置后约 25 秒仍返回旧窗口（如 10/14 16:40:25 读数的 `resetsAt` 是 16:40:00、67%），旧的 `reset(between:)` 要求 `resetsAt > previous.timestamp`，因此没识别出重置，画了一条从 67% 斜降到 10% 的线。现在改为 `ClaudeQuotaSeries.reset(before:) -> (end, start)`：只要相邻读数不是同一窗口（`!sameWindow`）就算跨窗口；线保持旧值到 `end`（旧窗口 `resetsAt`，夹在两读数之间），落到 0，保持 0 到 `start`（新窗口开始 = 新 `resetsAt` − 窗口长度），再从 0 升到新读数。“重置”标记用 `hasReset(before:)`：前一读数没有 `resetsAt`（空闲账号，usedPercent 0）时开始新窗口不算重置、不画标记。本机历史里 `resetsAt` 为 nil 的读数约占 12%，都是 0%。
- **概览始终显示 5 小时额度**：`ProviderSnapshot.headlineQuotaWindow` 对所有服务商都优先取 `windowMinutes≈300` 的窗口，没有时才退回用量最高的窗口（z.ai 仍退回 primary）。原先 Claude 取的是用量最高的窗口（常为每周），而倒计时取的是第一条（5 小时），两者不一致。菜单概览行按 `windowMinutes` 匹配倒计时；全部服务商汇总用 `[DashboardQuotaLane].headline`。
- **订阅日期**：`GET https://api.anthropic.com/api/oauth/profile`（同一个 Claude Code token、同样的头）返回 `organization.subscription_created_at`，但没有续费日期。本账号的这个日期和用户手填的续费日不是同一天（大概率是换套餐后周期变了），所以它只作最低优先级的估算：优先级为服务商日期 → 手填 → 按订阅开始日按月推算（标注“按订阅开始日推算”，仍可编辑覆盖）。profile 每 24 小时最多读一次，和 usage 一起只在查看 Claude 时请求。
- **手填日期自动顺延**：账号仍有额度（`!dashboard.quotas.isEmpty`）时，已过的手填日期按整月顺延（从原日期计月，31 号不漂移），标注“手动 · 已顺延到下个月”；没有额度时保持原日期并显示已过期。按需计算，不写回 UserDefaults。入口是 `ProviderDashboard.subscriptionTiming(manual:now:)`。
- **5 小时视图叠加每周额度**（用户要求：看一个周期能用几个 5 小时额度）：同一刻度上画青色（systemTeal）每周用量线，跨周重置同样归零；记录条下方的 `QuotaCycleStrip` 按周期显示每周窗口（相邻周期深浅交替，已过部分加深），红色是用满 100% 的时段（`Cycle.exhausted`）。下方显示“一周约等于 N 个满 5 小时额度 · 本周还剩约 M 个”：`fiveHourWindowsPerWeek` 取最近一个周用量 ≥20 点的周期，比较两条线在该周期内的消耗（`consumedPoints`），两条线是同一时刻采样。本机数据约 4.5 个（近 7 天 4.5、近 21 天 6.5，比值随时间和套餐变化，所以只用最近一个周期）。
- **用量价值按订阅周期**：`ProviderUsageValueCard` 有订阅日期时，从当前订阅月（`billingCycle`，与每周趋势相同）的第一个自然日开始算费用和模型（`CostHistoryPayload.costEstimate(since:)` / `modelUsage(since:)`，日数据存在 `dashboard.usageCostHistory`），标题变为“本订阅周期”，并显示“自 … 起”；没有日期时仍为近 30 天。菜单栏/指标里的 30 天 token 数字未改。
- **重置卡 / 提前重置**（用户纠正）：10/13 10:13（本地时间）周额度从 100% 直接变成 0%，`resetsAt` 不变（仍是 10/16 07:00）。这是用户用了重置卡，不是“服务器把额度降回去”。`ClaudeQuotaSeries.restartedEarly`：同一窗口内用量下降 ≥ `earlyResetDrop`（25 点）就算重置，在最后一个高读数处落到 0；`cycles()` 在这里结束一个周期并开始下一个周期（新周期起点是重置时刻，终点仍是 `resetsAt`）；`consumedPoints` 从 0 重新计算。`ProviderSnapshot.quotaDidReset` 也改为即使 `resetsAt` 不变，用量下降 ≥25 点也播放重置动画。小幅修正（<25 点）仍不算重置。
- 验证：全部 contract、cost/quota/subscription/usage-value 回归（新增跨重置、陈旧读数、空闲后开窗、周期与每周估算、顺延、估算优先级、周期费用用例）、视觉 5 项 PASS，画廊浅/深色截图已人工检查。Swift 5.6 对 `QuotaCycleStrip.body` 会类型检查超时，已拆成 `band`/`usedUp`。`build_local_validation.sh`（Universal 2、macOS 12、deep codesign、65-provider offline smoke）通过，已用 `install_local.sh` 安装为 /Applications/AIUsageBar.app（含重置卡修复的 build 202610161039，引擎和 Sparkle 复用旧安装，ad-hoc 签名），上一版备份在 `/private/tmp/aiusagebar-install-backup.zc554G/AIUsageBar.app`，安装后已重新启动。已提交到 main，未推送。

## 2026-10-12 README 展示截图

- README.md（英文）和 README.zh-CN.md 顶部是展示区：首图为菜单概览和菜单栏额度环，下面是“Highlights / 界面一览”，每节配截图。图片用 `<picture>` 按 GitHub 主题切换浅色/深色。原来的改名提示和技术说明移到“What's included / 交付范围”下面。
- 截图在 `docs/screenshots/{en,zh}/`，共 10 张 × 浅/深 × 2 种语言 = 40 个文件，约 1.6 MB。来源是画廊的发布模式：`AIUSAGEBAR_GALLERY_DEMO=1 ui_gallery <dir> en|zh-Hans`。这个模式不请求服务状态（避免出现临时故障横幅），所有邮箱替换为 you@example.com；额度历史仍用真实身份查找。然后用 PIL 量化为 256 色 PNG（FASTOCTREE + Floyd–Steinberg），文件名小写。
- 仓库是公开的。重新生成截图后，必须逐张检查没有真实邮箱或账号信息。截图里的用量数字是用户的真实数据，用户要求发布时已知情。
- 趋势卡片的日期（悬停气泡、范围文字、记录条提示）用 `L10n.locale`，跟随应用语言。用户系统的 AppleLocale 是 en_US，之前中文界面里显示的是英文日期。来源图例中，“估算”改放在比例条右侧，避免英文图例换行或被截断。

## 2026-10-12 额度趋势图：订阅周期 + 连续曲线

- 用户要求：每周视图显示整个订阅月的趋势；中间缺的直接连上，差距大的换颜色；重点标出有记录的时间点。用户明确否定了“未记录”灰带和文字（已删除），不要再加回来。
- **范围**：5 小时为近 24 h；每周为 `ClaudeQuotaSeries.billingCycle(now:anchor:)`，即包含当前时间的订阅月，锚点取 `SubscriptionTiming.resolve`（账号的 expires/renews，或订阅卡片里手填的日期，按整月滚动）。没有日期时用近 30 天。标题相应显示“额度趋势 · 本订阅周期 / 30 天”。周期在未来结束时画一条“现在”虚线。存储保留期从 30 天改为 `ClaudeQuotaHistoryStore.retention`（35 天），`record` 的 weekly 返回整个保留期，由视图按周期截取。
- **连线**：所有相邻读数都连起来。`connects` 的连续段画成平滑曲线；其余画直线连接器。间隔超过 `longGap(over:)`（max(1 h, 范围/48)：24 h 视图为 1 h，月视图约 15 h）时用灰色（`QuotaTrendStyle.unrecorded`），否则用品牌色。跨重置时（`reset(between:)`，即前一读数的 `resetsAt`）先保持原值到重置时刻，再落到 0，然后连到下一读数。“重置”标记放在这个时刻（未知时退回 `windowStart`）。面积填充是一条整体路径，分段填充会出现竖向接缝。
- **记录时段**：曲线下方的 `QuotaRecordedStrip` 是浅色轨道，有记录的区间（`recordedSpans(maxGap: longGap)`）用品牌色标出，悬停显示起止时间；下面一行图例说明“有记录 / 无记录，直接相连”。时间轴每周视图用 M/d 日期刻度，按优先级放置（起点、现在、终点，然后是刻度），避免重叠。
- 一个月约 1500 个读数，绘制前先用 `thinned(bucket: range/400)` 抽稀（断点两侧和最新读数始终保留）。来源归因 `attributed(activeMinutes:since:)` 只统计近 24 h，因为本机活动日志只覆盖约 26 h。
- **历史永久保存**（用户要求）：去掉了 35 天清理和每条 10000 个样本的上限，`record` 返回全部历史。实测约 15 KB/天（每个读数 86 B，两个窗口），一年约 5.5 MB 磁盘、约 2 MB 内存。
- **左右滚动**：两个窗口都可以滚动。`pan` 是相对当前范围往回的秒数，上限是最早的读数到达左边缘。可以用触控板横向滑动或 shift+滚轮（`HorizontalScrollReader`：本地 scrollWheel 监视器，只吃掉落在图上、横向为主的事件，纵向事件交给外层 ScrollView；视图本身 `hitTest` 返回 nil，不影响悬停提示），也可以用鼠标拖动（向右拖看更早），或点 ‹ › 每次移动一个完整范围。滚动后出现“回到现在”，切换窗口时归零。图上方显示当前可见范围。`within(range)` 用二分查找，并额外带上范围两侧各一个读数，所以线会延伸出边缘，由 `PlotClip` 裁掉。只有最新读数在可见范围内时才画当前值圆点。24 h 视图的 0 点刻度显示日期。
- **悬停读数**：用户说原先的 `.help` 提示“很不灵敏和精准”，现已删除。`ChartPointerReader` 用 NSTrackingArea（`.mouseMoved/.activeAlways/.inVisibleRect`）持续跟踪指针，视图本身 `hitTest` 返回 nil。`QuotaHoverReadout` 吸附到可见范围内时间最近的真实读数（不插值），画蓝色圆点（systemBlue）、竖向引导线和气泡（“已用 N%”加读数时间），气泡靠近顶部时翻到圆点下方。拖动或横向滚动时隐藏。`ClaudeQuotaPlot` 实现 `Equatable` 并用 `.equatable()`，指针移动时不重绘曲线。
- 画廊渲染 `quota-trend-{five-hour,weekly}-{light,dark}.png`，外加 `-scrolled-`（`scrolledBack:`）和 `-hover-`（`pointer:`）两种状态。画廊进程的 UserDefaults 域是 `ui_gallery`，要预览订阅周期，可以先 `defaults write ui_gallery subscriptionDate.claude.<hash> "expires|YYYY-MM-DD"`，用完删除。

## 2026-10-09 额度重置动画

- **判定**：`ProviderSnapshot.quotaDidReset(from:to:)` 按 `windowMinutes` 对齐窗口。`resetsAt` 前移超过 10 分钟且用量下降至少 5 点算重置；没有 `resetsAt` 时用量下降至少 25 点也算。有回归测试（在 `quota_trend_store_regression.swift`）。
- **流程**：`DashboardStore` 在 `performRefresh` 中对比前后快照，回调 `onQuotaReset`，并把待播的重置记入 `pendingResetCelebrations`，`takeResetCelebrations()` 取出后清空，保证每次重置只播一次。
- **菜单**：概览的环改为 `AnimatedQuotaRing`（NSViewRepresentable + CAShapeLayer）。原因是菜单 tracking 期间 SwiftUI 动画可能不刷新，而 Core Animation 由渲染服务器执行。动画顺序：strokeEnd 从 0 填满（1.1 s），然后 shadow 发光、线宽加粗、整圈光晕淡入淡出（1.3 s）。`.id(row.id-celebrating)` 让菜单开着时到来的重置也能重播。四周留了 `glowMargin` 并用负 padding，避免光晕被裁掉。
- **菜单栏**：`animateStatusRing` 用 60fps 的 Timer（加入 common modes）逐帧生成 `ringImage(..., celebration:)`。动画期间用状态色的非模板图，结束后 `renderStatusItems()` 恢复模板图；providerIcon 样式不播放。
- **预览**：设置 → 菜单栏页有“预览重置动画”按钮，发送 `.previewResetAnimation` 通知。
- 子菜单的大环和详情 popover 的环暂不播放动画。

## 2026-10-09 官方服务商 Logo

- 用户要求把各服务商图标换成官方 Logo。素材来自上游 CodexBar 的 `Sources/CodexBar/Resources/ProviderIcon-*.svg`（61 个）。macOS 12 的 NSImage 不能读 SVG，所以用 `Scripts/convert_provider_icons.swift`（WebKit `createPDF`）转成矢量 PDF，提交在 `Resources/ProviderIcons/<id>.pdf`（约 436KB）。上游更新 Logo 时重新运行这个脚本即可。
- `build_app.sh` 和 `build_local_validation.sh` 会把它们 `ditto` 到 `Contents/Resources/ProviderIcons`；smoke test 检查 `claude.pdf` 是否存在；release contract 也断言了这一点。
- `ProviderLogo`：别名 openai/azureopenai→codex、moonshot→kimi、alibabatokenplan→alibaba。单色 Logo 作为模板蒙版使用，codebuff、doubao、sub2api、zoommate 保留原色；找不到 Logo 时回退到 SF Symbol。源码环境（画廊、视觉测试）通过 `AIUSAGEBAR_PROVIDER_ICONS=<repo>/Resources/ProviderIcons` 加载。
- `ProviderBadge` 改为“品牌官方色底 + 白色官方 Logo”（`ProviderBrand.tileColor`：Claude #D97757、DeepSeek #4D6BFE，黑白品牌用近黑色）。菜单概览环中心使用 `ProviderLogoView` + `logoTint`；菜单栏 providerIcon 样式和 Providers 子菜单项使用 `ProviderLogo.templateImage`。DeepSeek 的品牌色从生成的橙褐色改为官方蓝。
- `THIRD_PARTY.md` 已注明这些 Logo 是各自所有者的商标，仅用于标识服务商。

## 2026-10-09 第三轮：官方按产品用量、电池小组件式概览

- 用户指出本机估算（Claude Code 83% / 其他 17%）和 claude.ai 设置页差很多。官方是 Cowork 74%、Claude Code 24%、Chats 2%。Cowork 不写本机 Claude Code 日志，所以估算必然偏差。
- **官方数据来源**：`https://api.anthropic.com/api/oauth/usage`（`anthropic-beta: oauth-2025-04-20`）。返回中：
  - `seven_day_breakdown.rows[{key, display_name, percent}]` 加 `window_started_at`/`as_of`，就是网页的“This week's usage by product”；
  - 带 `limit_dollars`/`remaining_dollars` 的代号窗口（当前叫 `iguana_necktie`）是“Included credit”。
  - 引擎对这位用户走 CLI 数据源，不请求这个接口，引擎也不输出这些字段。
- **实现**：`ClaudeAccountUsageClient`（actor）通过 `/usr/bin/security find-generic-password -s "Claude Code-credentials" -w` 读取钥匙串里 Claude Code 自己的登录凭据。只读，token 只发往 api.anthropic.com；15 分钟缓存；token 过期就跳过；`security` 非 0 且非 44（未找到）时视为用户拒绝，本次运行不再询问。（2026-10-11 由 `SecItemCopyMatching` 改来：Claude Code 刷新 token 会重写该条目、清掉用户“总是允许”的 app，ad-hoc 签名每次重建也会失效，导致反复弹窗；Claude Code 自己就用 `security` 写入，所以它本就受信任。）只有在恰好启用 1 个 Claude 账号时才附加到 dashboard。
- **展示**：趋势卡片有官方数据时显示官方的 `ClaudeProductBreakdownView`，曲线不再按来源上色；没有官方数据时才退回本机估算。Claude 子菜单显示紧凑的分布条和附赠额度。
- **概览**：同心双环被用户评价为“low、不清晰”，改为类似 macOS 电池小组件：每个服务商一个独立实色环（按剩余量变色、中性灰底），环中是品牌图标，下方是细字号百分比、名称和倒计时。`UsageRing` 改为实色加中性底，`ConcentricQuotaRings` 已删除。
- **用户决定（2026-10-09）**：
  - User-Agent 固定为 `claude-code/2.1.295`（2026-10-09 本机安装的 Claude Code 最新版）。之后不要自动或手动更新版本号，也不要改成 AIUsageBar。实测接口接受任意名字，这是用户的偏好，不是技术限制。
  - 降低频率：后台刷新绝不请求，只在打开 Claude 子菜单、Claude 详情 popover 或“全部服务商”时调用 `DashboardStore.loadClaudeAccountUsageIfNeeded()`，并按 15 分钟缓存。
  - 该接口是 Anthropic 的未公开内部接口，用户已知情。
  - 用户的网络经过 Surge（系统代理 127.0.0.1:6152）；URLSession 遵守系统代理。
- 画廊：`AIUSAGEBAR_GALLERY_CLAUDE_USAGE=<保存的接口 JSON>` 用来注入官方数据。画廊本身不读钥匙串，避免在用户屏幕上弹窗。

## 2026-10-09 第二轮：更克制的高级感、网页端额度估算、趋势图与设置滚动卡顿

- **设置页滚动卡顿（已测量并修复）**：
  - 用 `Scripts/settings_scroll_bench.swift` 在真实窗口里程序化滚动。修复前服务商列表平均 15.3 ms/帧、p95 24.7 ms，超过 16.7 ms 预算；修复后平均 3.0 ms、p95 5.8 ms。
  - 根因：65 行列表放在 `LazyVStack` 里，滚动时才创建行和 AppKit 开关；`ProviderBadge` 每个带两层阴影，造成离屏渲染。
  - 修复：列表改为普通 `VStack`；去掉徽章、行图标和卡片上的阴影；`SettingsRootView` 不再 `@ObservedObject` DashboardStore，只有菜单栏页通过 `LiveMenuBarSettingsView` 订阅，其他页自己按需订阅。
  - 不要在会滚动的列表里给每行加 `.shadow`。
- **菜单视觉**：
  - 概览改为 Activity 风格同心圆环（`ConcentricQuotaRings`，品牌色），右侧图例为名称、“窗口 · 倒计时”和细字号大数字；去掉卡片底和灰色胶囊。
  - 状态改成“点 + 文字”。
  - 子菜单为品牌色细环（`UsageRing` 的 `tint`/`numeralWeight`）、3pt 进度细条、无框数字网格，分区用发丝线。
- **网页端用量**：
  - Anthropic 不提供网页聊天的 Token 和费用明细；共享额度的百分比本身已包含网页、桌面和 Claude Code。
  - 新增估算：`ClaudeCodeActivityLog`（actor）增量读取 `~/.claude/projects/**/*.jsonl`（另含 `~/.config/claude/projects`、`$CLAUDE_CONFIG_DIR/projects`），得到按分钟的本机活动。首次扫描约 0.5 s，之后约 4 ms，与引擎请求并行执行。
  - `ClaudeQuotaSeries.attributed(activeMinutes:)`：额度在本机有活动的区间（前后各放宽 3 分钟）上涨算 Claude Code，否则算网页/其他设备；两者重叠时归给 Claude Code，所以“其他设备”是下限。界面会标注“估算”。
- **额度采样连线修复**：服务器返回的 `resetsAt` 每次有几秒漂移，`connects` 原先要求严格相等，导致曲线碎成很多段。现在用 `sameWindow` 容许 300 s 误差；有回归测试。
- **趋势图**：
  - 常驻卡片，上方是“剩余 % / 多久后重置”两个大数字；下方是平滑 Catmull-Rom 曲线加渐变面积，网页段用靛蓝叠加。
  - 有重置标记和整点刻度，并显示来源占比条和图例。
  - 体积太大时 Swift 5.6 会类型检查超时，所以拆成多个 `@ViewBuilder` 子函数。
- `DS.countdown` 改为手工格式的紧凑写法（“1小时8分”“6天10小时”“1h 8m”）。

## 2026-10-09 UI 全面重做：macOS 原生风格 + 高级展示（提交状态以 Git 为准）

用户看了上一版说“UI 完全没变化”，要求全部重做并亲自检查界面。本轮做法和约定：

- **先看再改**：`Scripts/ui_gallery.swift` 用已安装引擎的真实数据（只读，不写历史存储）把菜单、子菜单、详情 popover、全部服务商、设置各页和菜单栏图标渲染成浅色/深色 PNG。改 UI 后必须渲染、亲自看图再交付。构建方法见文件头；需要 `-parse-as-library`，并排除 `AIUsageBarApp.swift`。系统没有给辅助功能/屏幕录制权限，无法截取真实的 NSMenu。
- **设计系统** `DesignSystem.swift`：`DS.tone`（按剩余量取绿/黄/橙/红）、`DSCard`（半透明 + 0.5pt 发丝边）、`DSChip`、`ProviderBadge`（类似系统设置的品牌色圆角方块图标）、`UsageRing`（渐变环，颜色跟随剩余量）、`UsageBar`、`Sparkline`、`DS.countdown`（中文“3小时14分”）、`DS.isPlaceholder`（隐藏“不可用/未提供/—”这类占位指标）。只用 macOS 12 API。
- **菜单栏图标**：`MenuController.ringImage` 画额度环。平时是模板图，剩余 <15% 时变红（类似电池）；百分比样式显示“环 + 数字”。设置里的样式名改为“额度环”（Quota ring）。
- **菜单**：宽 340。
  - 概览行按剩余额度升序排列，每行有品牌图标、账号、额度窗口和重置倒计时标签、额度环；预付费服务商显示余额。
  - 子菜单顶部是大号额度环卡片（带倒计时和速率提示），其余窗口用渐变条，指标用数字卡片；故障显示横幅，此时头部不再重复显示状态标签。
- **详情 popover**：仍为 390×560（视觉测试固定这个尺寸）。品牌色渐变头部，最多 3 个窗口用额度环，DeepSeek 等显示余额主卡片；订阅日期移到下方；按钮为 bordered 样式。
- **全部服务商**：顶部是汇总环条，卡片带品牌色晕染；卡片内的额度行用 `framed: false`，避免卡片套卡片。
- **图表**：卡片化，显示大号最新值，加淡网格线；柱状图用渐变并高亮最新一根，折线图带渐变填充且断点保持为空缺。
- **设置窗口**（子代理完成）：仿 Ventura 系统设置。
  - 侧栏有彩色图标，标题栏透明。各页是大标题加分组卡片和开关。
  - Providers 页分“已启用/可添加”两组，每行带状态标签和开关；详情区有大头部、认证方式卡片、编号步骤和彩色结果横幅。
  - 用量数据页有统计卡片和渐变柱状图；菜单栏页带实时预览。
  - `SettingsStore` 新增状态色调。
- 新增翻译表 `L10n+Design.swift`，已加入 `L10n.simplifiedChinese` 的合并列表。
- 验证：typecheck、全部 contract、全部回归、视觉 5 项 PASS，并逐一检查了画廊截图。

## 2026-10-09 审查问题全量修复、中文界面与文件拆分（提交状态以 Git 为准）

用户要求“全都修，然后改名”。本轮修复了审查列出的问题；新功能建议（余额可用天数、额度重置提醒、导出扩展、全局快捷键）**未做**。

- 正确性：
  - z.ai 五小时趋势在 <5 分钟刷新时只会滑动一个点 → 保留锚点、只刷新末点（`LocalQuotaTrendStore`）。
  - 花费账本读失败会被单样本覆盖 → 损坏文件先备份为 `*.unreadable-<ts>.json`；读不到或版本更新时不写（`LocalSpendHistoryStore`），只在变化时写，并改为紧凑 JSON。
  - 同 ID 快照让 `Dictionary(uniqueKeysWithValues:)` 崩溃 → 改为后者覆盖（`ProviderAlertController`）。
  - 键名大小写混用（`input_tokens`/`inputTokens`）导致崩溃 → 新增 `JSONHelpers.swift` 的 `JSONKeys.normalizedDictionary`（按原键排序后取第一个），三个解析器统一使用。
  - 打开菜单会推迟自动刷新 → 下次刷新以 `lastRefreshStartedAt` 为锚点计算；新增唤醒后刷新。
  - CLI 超时只发 SIGTERM → `ProcessTree` 用 sysctl 枚举子孙进程，先 SIGTERM，3 秒后 SIGKILL，并支持 Task 取消。
- 性能：
  - `cost` 扫描在菜单交互时有 5 分钟、刷新后有 90 秒的缓存；同账号的扫描去重（`scansInFlight`）。扫描不再阻塞刷新，刷新完成后并发执行，下一次刷新也不会取消它。
  - 每次刷新历史存储只记录一次（`recordLocalHistory`）。
  - 日期 formatter 缓存在 `FlexibleDate`。
  - Providers 子菜单改为懒加载（`menuNeedsUpdate`）。
  - `claude auth status` 缓存 10 分钟。
  - 历史存储仍在主线程执行，只是减少了重复工作。
- UX：
  - 打开中的菜单会通过 `liveUpdaters` 随 store 变化实时刷新。
  - 首次启动没有服务商时自动打开设置 → Providers，菜单里也有“Set Up Providers…”；“showing saved data”只在确实有旧数据时显示。
  - 额度通知按窗口标题分别判断阈值，新窗口只建立基线。
  - 图表 VoiceOver 摘要包含范围、最新值和峰值。
- 删除了无人引用的约 700 行固定深色 `DashboardPopoverView` 及其组件；详情 popover 补上 ⌘R/⌘,。
- 拆分文件：
  - Settings 拆为 `SettingsWindowController`/`SettingsStore`/`SettingsPanes`/`ProviderSettingsView`/`TokenHistorySettingsView`。
  - 视图拆为 `DashboardViews`/`ProviderHistoryCharts`/`AllProvidersView`。
  - 拆分时顶层 `private` 类型改为 internal。
- 中文界面：
  - `L10n.swift` 提供 `L()` 和 `L(fmt, args…)`；英文原文是键，四张表 `L10n+Menu/Settings/Dashboard/Data.swift` 共约 520 条。
  - 语言设置在通用设置里（跟随系统 / English / 简体中文），存于 `appLanguage`。
  - “跟随系统”只在 `.app` 内生效；命令行回归测试始终输出英文，所以英文断言不变。
  - 图表日期标签用 `FlexibleDate.label`（中文为“9月8日”）。
  - Info.plist 声明 `CFBundleLocalizations` en/zh-Hans 和 `CFBundleAllowMixedLocalizations`。
  - `test_ui_contract.py` 会检查翻译表没有重复键，且每个 `L("…")` 都有译文；`CostHistoryPayload.swift` 和 `CurrencyDisplay.swift` 在测试里单独编译，不得调用 `L()`。
- 验证：
  - 通过：Swift 5.6/macOS 12 typecheck、全部 contract、cost/history/spend/token/quota/auth 回归（含新增的频繁刷新、损坏文件、混合键名、配置迁移用例）、视觉渲染 5 项 PASS、双架构本地验证包加离线 smoke。
  - 中文界面用 `defaults write visual-qa appLanguage zh-Hans` 渲染并人工检查了浅色和深色截图。
  - `CoreBehaviorTests` 新增的 JSONKeys/FlexibleDate/L10n/占位符一致性测试只在 CI 上跑。
  - UI smoke 没有运行，因为它会迁移真实数据。
- GitHub 仓库已由用户亲自改名为 `troicc/AIUsageBar`（2026-10-09），本地 origin 已指向 `https://github.com/troicc/AIUsageBar.git`。旧地址由 GitHub 自动跳转；appcast URL 由 CI 的 `github.repository` 生成，会自动跟随。

## 2026-10-09 应用彻底改名为 AIUsageBar（含迁移；提交状态以 Git 为准）

- 用户要求彻底去掉 “codex” 字样并接受迁移。已改：显示名/包名 `AIUsageBar.app`、可执行文件 `AIUsageBar`、SwiftPM target/模块 `AIUsageBar`（`Sources/AIUsageBar`、`Tests/AIUsageBarTests`）、默认 Bundle ID `io.github.troicc.aiusagebar`（GitHub 未配置 `vars.BUNDLE_ID`；旧安装是 `com.example.codexbar.monterey`）、数据目录 `~/Library/{Application Support,Caches}/AIUsageBar`、通知/frame/状态项 autosave 名、环境变量前缀 `AIUSAGEBAR_*`、release zip `AIUsageBar-<version>.zip`、CI artifact、Release 标题、README/LICENSE。
- 内置引擎在包内改名为 `Contents/Helpers/AIUsageEngine`（上游 SwiftPM 产物仍叫 `CodexBarCLI`，`build_app.sh` 复制时改名）。provider 配置从引擎默认 `~/.config/codexbar/config.json` 改为 `~/Library/Application Support/AIUsageBar/config.json`，`CLIClient` 每次通过 `CODEXBAR_CONFIG`（引擎读取的上游变量名，不能改）传给引擎。patch 文件改名为 `Patches/Engine*.patch`，live usage 变量改为 `AIUSAGEBAR_INCLUDE_LIVE_USAGE`；CLIClient 同时传旧变量名，兼容改名前构建的引擎。
- `LegacyMigration.run()` 在 `applicationDidFinishLaunching` 最先执行，每步都只在“旧的存在、新的不存在”时动作：复制旧 Bundle ID 的 UserDefaults（键名里的旧名字也一并改写）后删除旧域；移动/合并旧数据目录；移动旧 config（0600）并删除旧文件；卸载旧 LaunchAgent 并重新开启开机启动；清理旧 Caches/HTTPStorages 和 `Caches/CodexBarCLI`。降级回旧版会找不到这些数据。
- `install_local.sh` 同时停止新旧进程，并把 `/Applications/CodexBar Monterey.app` 一起备份移走；`build_local_validation.sh` 可以用改名前的模板，会转换可执行文件名、引擎名、`CFBundleExecutable` 和 Bundle ID。
- **刻意保留的 codex 字样**：Codex 作为 provider（OpenAI 产品名、provider id `codex`）；上游归属与接口（`steipete/CodexBar`、`Vendor/CodexBar`、`CodexBarCore/CodexBarCLI` 构建产物、`CODEXBAR_CONFIG`、`CODEXBAR_USE_LOCAL_SWEETCOOKIEKIT`、THIRD_PARTY/MIT 声明、provider 文档链接）；`LegacyMigration`/安装脚本里的旧名常量；引擎内部写死的 `~/Library/{Application Support,Caches}/CodexBar` 缓存目录；GitHub 仓库名 `troicc/CodexBarMonterey`（改名属于对外操作，需用户确认；appcast URL 来自 `github.repository`，会跟着变）。
- 本次验证：UI/release/smoke/patcher contract、provider auth（含新增配置迁移回归）、cost history parser、`bash -n`、plist lint、Swift 5.6 macOS 12 typecheck 均通过；以已安装旧版为模板的 `build_local_validation.sh` 双架构构建和离线 bundle smoke 也通过。没有运行 UI smoke，因为它会对真实用户数据执行迁移。完整 SwiftPM 测试只在 CI 上跑。
- 本文件下方历史段落中的旧名称、路径是当时事实，不要批量改写。

## 2026-09-25 最新源码与安装包上传授权

- 用户随后明确选择「两者都上传」，授权把旧备份和最新源码/安装包都上传当前 GitHub 仓库。最新源码范围包括已在本机验证并安装的费用/汇率、订阅日期、Claude 全端共享额度和本地趋势，以及对应测试；原备份清理范围仍未确认，不能据此删除。
- 本轮复核安装包与 `/private/tmp/codexbar-web-quota-build/CodexBar Monterey Local Validation.app` 的主程序、Info.plist 一致，主程序 SHA-256 `52e58bfa6c70e66ff9bc5fc46e70a9352dc18cb9ef81846ec3d9da1856f5b497`。前文的轻量回归、双架构构建、视觉 QA 和真实运行结果仍适用于当前 Swift 源码；源码推送后由 main CI 补跑完整 SwiftPM 和构建检查。
- 功能源码已提交 `dea5ea505f12cb3550574e0fc6ec95e7cf0d0746` 并正常推送 `origin/main`。GitHub CI https://github.com/troicc/CodexBarMonterey/actions/runs/36122254616 全部成功（12m33s），包括完整 SwiftPM tests、menu preflight、Universal 2 构建、macOS 12 和离线 bundle smoke；这是首次本轮完整 CI 通过证据，不能反向把此前仅本机验证说成当时已通过 CI。
- 最新本地验证安装包（0.10.0 / 202609251739）已上传草稿 `local-validation-202609251739`（release ID 396500306；编辑草稿可能改变 untagged 链接）：https://github.com/troicc/CodexBarMonterey/releases/tag/untagged-c32decb18d5ed3c7cff8 。附件为约 22 MiB 的 ZIP、BUILD-METADATA.json、SHA256SUMS，共 3 个；远端 state/size/SHA-256 全部与本地一致，压缩包已实际解压并对比完整 bundle 文件哈希、模式、符号链接和签名。元数据的 32 个 Swift source hashes 逐项匹配功能提交 dea5ea5，主程序/helper hash 与来源说明均保存。
- 本次是源码上传与本地安装包归档，不是正式版本发布：不创建 vX.Y.Z tag、不改 ENGINE_VERSION/appcast、不替换已有正式 Release。草稿安装包仍为此前本机 ad-hoc 包、复用 helper/Sparkle；CI 本次另行完整构建的 artifact 不能与它混为同一字节产物。凭据、Config/build.env、个人设置、用量账本未上传。
- 远端校验后已删除本轮生成的约 22 MiB 临时 ZIP，保留 `/private/tmp/codexbar-current-upload-20260925/{BUILD-METADATA.json,SHA256SUMS,verification.json}` 作为核验记录。8 个原始旧备份及当前安装应用均未删除；用户的「两者都上传」明确回答上传范围，不是对本地 7 份旧备份清理提议的确认。

## 2026-09-25 旧应用备份归档到 GitHub

- 用户因旧备份占空间询问上传 GitHub。本轮盘点 `/Applications/.codex-backup-CodexBar Monterey-*.app` 共 8 个不同主程序，约 609 MiB，build 为 202608291638、202609081850、202609081909、202609121008、202609121022、202609121035、202609142135、202609241042。另有 `/private/tmp/codexbar-expiry-build` 和 `/private/tmp/codexbar-web-quota-build` 两份约 155 MiB 的构建包；未删除。
- 已归档 8 个历史本地验证包到当前 public 仓库 `troicc/CodexBarMonterey` 的 **Release 草稿** `local-backups-2026-09-25`，标题 `Local build backup archive · 2026-09-25`。草稿链接 https://github.com/troicc/CodexBarMonterey/releases/tag/untagged-a869bda690c88cd1181c 。不是正式 app release，不标记 Latest，不改 appcast/ENGINE_VERSION；本轮没有提交或推送最新源码。归档说明明确 grouping tag 不证明每个历史本地包的源码 provenance，当前安装的 202609251739 不在旧备份归档中。
- 每个 ZIP 内统一为 `CodexBar Monterey.app`，打包前原包 deep codesign 通过且无已知凭据文件名。压缩后 8 包共 173.2 MiB，每包已实际解压，逐文件 SHA-256、symlink 和 mode 对照原包，恢复包签名通过。另上传 BACKUPS.json、SHA256SUMS 共 10 个附件；GitHub 返回的每个附件 digest/size/state 已全部与本机核对。
- 校验凭证 `/private/tmp/codexbar-backup-archive-20260925/{BACKUPS.json,SHA256SUMS,verification.json}`；只删除本轮新生成且已远端校验的 8 个临时 ZIP，避免再占 173.2 MiB。原 8 个备份均保留，尚未获具体本地删除范围确认。清理计划 `/private/tmp/codexbar-backup-cleanup-plan.json` 建议保留最近回退版 build 202609241042（db120e858abe4fb6abfe85c13efab5e9），删除其余 7 份可释放约 532 MiB；当前安装应用不在清理范围。
- GitHub 初次只读权限探测受 sandbox proxy 限制，首次提升权限自动审批超时，允许的一次重试成功；直接 API 和 Git transport 均有效，不是 token 失效。

## 2026-09-25 Claude 网页消耗与共享额度呈现

- 用户确认采用「共享额度标识＋额度趋势＋本机统计覆盖说明」。继续保留 main@47c14aa 上费用、汇率、订阅日期的未提交改动；没有 commit/push/tag/Release 请求，ENGINE_VERSION 不变。
- Claude 详情和 All Providers 把共享订阅额度放在前面，标注 `Subscription quota · all devices`，说明同账号网页、桌面和 Claude Code 共用。原生菜单同步标注额度覆盖全端、token/费用仅本机日志；费用卡片改为 `Local usage value · 30d`，历史标题及 Usage Data 说明网页聊天 token/费用未收录。复用既有额度采集，没有新增抓取聊天正文、独立网页 token 推算或百分比到金额换算。
- 新增 `ClaudeQuotaHistoryStore`，独立保存 `~/Library/Application Support/CodexBarMonterey/claude-quota-history-v1.json`，目录 0700、文件 0600、账号+组织 hash 隔离。账号未知不采样，允许已有且受验证条件约束的 Claude CLI display email 作为新额度账本身份，不迁移原 token/cost 账本键。仅记录成功响应的 upstream `usage.updatedAt`；重复/倒序/未来/无时间戳/失败响应不生成观测，亚秒时间归一至秒以支持跨重启去重。
- 仅采集总 5h/weekly 两个窗口，按 windowMinutes 识别，旧字段无 duration 时按 primary/secondary 回退；明确 weekly primary 不冒充 5h，Admin API 来源不采样。独立 typed series 从 DashboardStore 附加，不进入 generic history、token 账本或费用统计；币种重绘保留已有样本而不采样。
- 趋势默认折叠，查看近 24h，可切换 5h/weekly；时间轴按真实时间、纵轴固定 0–100%，点悬停显示时间和比例。reset timestamp 改变/跨 reset、百分比下降、超过 1h 间隔均断线，单样本仍显示点。最多保留 30 天、每账号每窗口 10000 点；首次使用不回填历史。损坏存储不覆盖，保存失败显示说明。
- 新增 `Scripts/claude_quota_history_regression.swift` 并接入 `test_cost_history_parser.sh`。全套轻量回归、认证、UI/release/offline smoke、Monterey patcher、66-provider catalog、diff whitespace 检查通过；亚秒去重补充后独立重跑新回归通过。本机 Swift 5.6.1，不声称 SwiftPM 6.2 全套通过。
- `bash Scripts/test_visual_model_attribution.sh /private/tmp/codexbar-web-quota-visual` 通过；12 张新增 production 浅/深截图已逐张查看，包含 Claude 单 Provider 390×560、All Providers 620×560、趋势有数据/空/存储错误 362×320、本地费用卡 362×460，无裁切/重叠/横向滚动。既有费用、设置和日期视觉回归亦通过。
- `Scripts/build_local_validation.sh` 生成 `/private/tmp/codexbar-web-quota-build/CodexBar Monterey Local Validation.app`（0.10.0 / build 202609251739），Universal 2、macOS 12、deep codesign、65-provider offline smoke 均通过；helper/Sparkle 复用安装模板，属于本地 ad-hoc 验证包，不是正式 Release。提升权限的真实 GUI runtime smoke `/private/tmp/codexbar-web-quota-runtime.txt` 返回 `PASS | snapshots=4 overviewItems=11`。真实 Claude 首次记录 1 个账号、2 个窗口共 2 个样本，落盘权限 0600；没有执行网页发消息前后对照，不声称验证了每条网页聊天的即时增量。
- 已用 `replace_macos_app.py --keep-backup` 安装到 `/Applications/CodexBar Monterey.app`，完整包 fingerprint `f04caa13bba14ca69c93e13164ddb669510b46e259b5aa072489578dbb1b1cff`。备份 `/Applications/.codex-backup-CodexBar Monterey-db120e858abe4fb6abfe85c13efab5e9.app`；源/目标主程序及 Info.plist SHA-256 相同，安装后 deep codesign / 双架构复核通过。安装器关闭精确 bundle 旧实例并确认无残留，未自动重启。代码留在 main 未提交工作树，未 commit/push/tag。

## 2026-09-24 订阅到期与续费日期

- **后续核实纠正**：用户反馈所有订阅日期为空后，实际联网读取上游 `main` 的 `docs/codex.md`，发现其 OpenAI web dashboard 章节已经明确支持订阅续费/到期日期：先 subscription API，再在同账号 ChatGPT 网页会话中捕获 billing 请求的日期和续费标记，需 OpenAI web extras/网页登录态。参考 https://github.com/steipete/CodexBar/blob/main/docs/codex.md 。这与本地 `Vendor/CodexBar` 的 v0.46.0 旧快照不同，不能把“旧引擎 Codex 没返回”说成“最新上游 CodexBar 不支持”。上一轮只增加了已有字段的显示与手动回退，**尚未移植新的 Codex 网页订阅采集链路，也没有真实自动日期成功证据**。最新 Claude 文档/已检查的 Web fetcher 未发现同类日期采集；z.ai 最新文档未声明该能力，不能据此断言服务商接口不提供。此核实未修改引擎、应用或用户登录设置。

- 从 `main@47c14aa` 的既有费用/汇率未提交工作树继续，保留此前变更。用户明确选择“优先自动读取，读不到时允许手动设置”；未要求 commit/push/tag/Release，ENGINE_VERSION 不变。
- `UsageSnapshot` 接入上游明确的 `subscriptionExpiresAt` / `subscriptionRenewsAt`，两个可选日期各自容错，异常日期不丢弃原额度数据；只解析这两个语义明确字段，不从 quota reset、token expiry 或费用周期猜订阅时间。当前本地上游 Codex/Claude 采集路径未设置这两个字段，因此这些来源通常需要手动填写。
- `SubscriptionTiming` 与共享 SwiftUI 卡片用于单 Provider 详情、All Providers 和原生菜单。接口日期优先于手动值，到期字段优先于续费字段；显示来源 Provider/Manual、本地日期（接口包含时间）和剩余日历天数/日期已过提示，不自动滚动续费日期。
- 详情和 All Providers 支持 Set date/Edit、到期/续费选择、日期选择、Save/Cancel/Clear；按 snapshot 身份加显示账号的 hash 隔离 UserDefaults，包含 Claude CLI 补充邮箱，但不改变历史账本 ID。手动值保存为类型+本地 yyyy-MM-dd，未保存时不默认生成日期，无数据明确显示 Not provided。
- 新增 `subscription_timing_regression.swift` 并接入 `test_cost_history_parser.sh`，覆盖 ISO/小数秒日期、无效元数据不破坏额度、自动优先、无数据/非法日期、日历日倒计时、续费不推算、不同账号键与持久化/清除。全套轻量回归、UI/release/offline smoke contracts、Monterey patcher、provider auth 与 66-provider auth catalog 已通过。真实 helper 的 provider catalog 为 65，按正确 stdin 合同校验通过（首次单独无输入调用失败，已修正调用）。
- `test_visual_model_attribution.sh /private/tmp/codexbar-expiry-visual` 通过；新增自动/手动/缺失/编辑四状态的 362×240 浅深色 8 张截图，均人工查看，编辑器和单 Provider 390×560、All Providers 620×560 无重叠或横向溢出，既有费用/历史/设置视觉回归通过。SwiftPM 6.2 完整测试仍需 CI，不能将本机 Swift 5.6 回归记为全套 SwiftPM 通过。
- `Scripts/build_local_validation.sh` 生成 `/private/tmp/codexbar-expiry-build/CodexBar Monterey Local Validation.app`（0.10.0 / build 202609241042），Universal 2、macOS 12、deep codesign 和 65-provider offline smoke 通过。沙箱内 GUI 启动直接中止后，在提升权限的图形会话运行成功；`/private/tmp/codexbar-expiry-runtime.txt` 为 `PASS | snapshots=4 overviewItems=11`。helper/Sparkle 复用安装模板，仍为本地 ad-hoc 验证包，不是正式 Release。
- 已用 `replace_macos_app.py --keep-backup` 安装至 `/Applications/CodexBar Monterey.app`，完整包 fingerprint `9d7190b5217e2289df6a09f8ea4e205c567303fdeaeb165b86f64a81da4a4767`。备份 `/Applications/.codex-backup-CodexBar Monterey-b636557deef447259d2a8dccb6e7a40b.app`；源/目标主程序与 Info.plist SHA-256 相同，安装器关闭精确 bundle 进程并确认无残留，未自动重启。代码留在 main 工作树，未 commit/push/tag。

## 2026-09-14 用量价值、模型费用与 USD/CNY 显示

- 本轮从干净 `main@47c14aa` 开始。用户要求在现有界面加入用量折算费用 / 订阅费、各模型 tokens / 费用，并追加设置内 USD / 人民币切换及自动汇率更新；确认本机 Codex $100/月、Claude $125/月。没有要求 commit、push、tag 或 Release；ENGINE_VERSION 不变。
- 单 Provider 详情和 All Providers 卡片在额度之后、历史之前新增 `Usage value · 30d`。倍数是近 30 个本地日历日的已知 API 折算费用 / 月订阅费，不是实付账单或配额消耗率。Models disclosure 展示所有可归属模型的总 tokens（包括源报告的缓存 tokens）和费用；未知价格显示 Unavailable，同模型跨日部分定价和整体部分费用均保留 `≥`。无法拆分的日期保留 Unattributed usage，不按模型名称平均分配；Claude 继续过滤第三方模型。没有 dated Claude 数据时新卡片不把不可归属聚合当作零费用。
- 订阅费用不从额度或套餐名称猜测。现有 usage/identity contract 没有可靠月实付金额，Claude `providerCost` 是 Extra usage 而非月订阅费。设置 General → Currency & subscriptions 存储 `subscriptionDefaultUSD.codex/claude`；卡片可用 `monthlySubscriptionUSD.<provider>.<snapshot ID hash>` 按账号覆盖或恢复默认。个人 $100/$125 通过本机偏好设置保存，不硬编码为所有用户的产品价格。零月费不做除法，非法/负数金额不参与比较。
- `CurrencyDisplay.swift` 统一格式化原始 USD/CNY 金额；其他币种保留原币。摘要、余额、历史图、订阅及模型费用随选择即时切换；DashboardStore 缓存完整 presentation supplemental JSON，币种/汇率变化只重新解析显示，不重复采集或写入历史。原始账本、导出、定价引擎和模型归属不改变。
- `CurrencySettingsStore` 启动和每小时经 HTTPS 获取 `https://api.frankfurter.dev/v2/rate/USD/CNY`，设置里可手动刷新；15 秒超时、请求合并、1 小时缓存、响应币种/日期/有限正数校验，拒绝倒退的汇率日期。UserDefaults 持久化 quote 和 last checked；失败保留旧汇率和明确错误，首次无汇率时保持原币种，绝不把美元数值直接加人民币符号。Frankfurter 是每日参考汇率而非秒级外汇行情，设置和人民币卡片明确显示来源/汇率日期；2026-09-14 连通性探测返回 6.7065。
- 新增 `usage_value_regression.swift`，接入 `test_cost_history_parser.sh`，覆盖 30d 边界、未知/部分价格、模型归属、订阅比值、USD/CNY 双向换算、缓存重载、HTTP 失败和非法汇率保留旧值；`AIUSAGEBAR_TEST_LIVE_FX=1` 额外验证生产 URLSession 请求。SwiftPM CoreBehaviorTests 增加对应关键行为，完整 SwiftPM 6.2 仍需 CI，本机 Swift 5.6 使用轻量回归。
- 视觉测试扩展生产费用卡片 362/560×460 的 USD/CNY 浅深色矩阵、设置币种区 650×420 浅深色，以及现有 Provider/All Providers/Usage Data 回归；断言单一主滚动视图、视口边界和禁止横向溢出。最终 `bash Scripts/test_visual_model_attribution.sh /private/tmp/codexbar-usage-value-final-qa` 通过，8 张费用卡片、4 张币种设置、单 Provider 与 All Providers 浅深色截图已打开检查；大金额和长模型名不重叠或横向裁切。
- `AIUSAGEBAR_TEST_LIVE_FX=1 bash Scripts/test_cost_history_parser.sh`、UI/release/offline smoke contracts、provider auth、66-provider catalog、Monterey patcher、shell syntax 和 `git diff --check` 通过；生产 URLSession 实测成功返回 `USD/CNY 6.7065, published 2026-09-14`，不是仅 curl 探测。SwiftPM 新测试尚未通过 CI 执行，不能记为 SwiftPM 6.2 全套通过。
- `Scripts/build_local_validation.sh` 最终生成 `/private/tmp/codexbar-usage-value-final-build/CodexBar Monterey Local Validation.app`（0.10.0 / build 202609142135），Universal 2、macOS 12、deep codesign、65-provider offline smoke 均通过；真实运行 `/private/tmp/codexbar-usage-value-runtime.txt` 为 `PASS | snapshots=4 overviewItems=11`。helper/Sparkle 复用安装模板，属于本地 ad-hoc 验证包，不是正式 Release。
- 已通过 `replace_macos_app.py --keep-backup` 安装至 `/Applications/CodexBar Monterey.app`，完整包 fingerprint `d72684bfedb8b86fb30dde3edf0c43db1d14659f0582395036558cbbc5496ed9`。旧版备份 `/Applications/.codex-backup-CodexBar Monterey-2c3e39abcbbf4e129d02332b2a9b2c00.app`；安装时确认无旧进程，安装版未自动重启。已把用户指定的 100/125 写入本机 `com.example.codexbar.monterey` 的两个订阅默认值，并逐项回读验证；显示币种默认 USD，可在设置切换人民币。工作树留在 main，未提交/推送/打 tag。

## 2026-09-12 专属额度与账号/订阅套餐

- 真实 helper 已返回 Claude `extraRateWindows[].{id,title,window}` 的 `Fable only`，Codex 同结构返回 Spark / reserve 等专属额度。旧 generic parser 只递归子 window，把它们重命名为 Weekly / 5 hours 并按标题与总额度去重。现在保留 wrapper ID、标题、独立百分比、重置日期和周期；专属额度按 ID 去重，不与同周期总额度合并，也不从全局比例推算。
- `ProviderSnapshot.planDisplayName` 优先使用明确顶层 plan，兼容 Codex/Claude 在 usage.identity.loginMethod / usage.loginMethod 返回的套餐名称；`prolite` 显示 Pro Lite，认证方式 oauth/api_key/cli 不冒充套餐。详情固定 header、All Providers、原生菜单及设置统一显示套餐。
- 当次 Claude source=claude 的用量返回未提供邮箱/套餐。CLIClient 在同一进程环境下只读执行 `claude auth status --json`（10 秒上限），仅对单个 Claude CLI 来源、成功用量、已登录第一方 claude.ai 且邮箱无冲突时补充显示；OAuth/浏览器来源、多账号、登出、第三方或失败状态均不混用。本次实测 subscriptionType=pro，按源数据显示 Pro，不根据 Fable 存在推断 Max。没有读取/输出 auth token，没有更改 ENGINE_VERSION。
- 补充账号只用于显示，保留原 snapshot ID，防止旧默认账号本地历史被重新分桶。新增回归覆盖总额度与多个同周期 scoped lanes、重复 raw roots、reset metadata、套餐优先级/认证方法过滤、CLI 来源与邮箱冲突隔离以及稳定历史键。
- `bash Scripts/test_cost_history_parser.sh`、UI/release/offline smoke/Monterey patcher/provider auth/catalog contracts 已通过。`bash Scripts/test_visual_model_attribution.sh /private/tmp/codexbar-subscription-evidence` 的 production view 与 geometry 断言通过；新增 Claude/Codex 390×560 浅深色四张截图均已人工检查。首次测试因解析入口 private 无法访问而编译失败，改为 internal 后复跑通过。SwiftPM 6.2 测试仍由推送后的 CI 验证，本机使用 Swift 5.6 回归/构建。
- `Scripts/build_local_validation.sh` 已生成 `/private/tmp/codexbar-subscription-build/CodexBar Monterey Local Validation.app`，Universal 2 / macOS 12 / deep codesign / 65-provider offline smoke 均通过；真实运行 `/private/tmp/codexbar-subscription-runtime.txt` 返回 `PASS | snapshots=4 overviewItems=11`。helper/Sparkle 仍复用安装模板，此包是本地 ad-hoc 验证包，不是正式 Release。
- 延续用户已明确确认的安装与 GitHub 推送授权，已安装到 `/Applications/CodexBar Monterey.app`（0.10.0 / build 202609121035）；源/目标 Info.plist 与主程序逐字节一致，签名与双架构复核通过。完整包 fingerprint `8f66c84550147f3501d3093f36cdbe56439828e00a14fbd0a764ab1e1870e48f`，旧版备份 `/Applications/.codex-backup-CodexBar Monterey-8db4a5537c034f389d5c4542c2eeb246.app`。安装器确认没有旧进程，未自动重启安装版；正常推送 main，不创建 tag/Release，CI 状态须按对应 SHA 查询。

## 2026-09-12 部分费用曲线修复

- 用户发现 Codex 费用图只剩无用量日的零点。真实 CLI 当次 25 个有用量日均有已知 GPT 模型费用，同时含未定价 `codex-auto-review`；原 `resolvedCost` 要求全部模型有价格，导致历史图丢弃整天已知费用。此前摘要卡片已支持部分估算，曲线未同步。
- `DashboardHistoryPoint` 增加 `spendEstimate`，Codex/Claude 日图使用同一 `CostEstimateSummary` 的 `knownCost`，保留已知小计；完整价格 accessor、账本、导出和定价引擎不变。Claude 继续先按模型归属过滤。
- 费用曲线最新部分金额前加 `≥`；只要图中存在已知部分费用，显示 `Partial estimates · known costs only`；悬停显示对应日期金额与未定价模型。完全未知仍为 nil 断点，无用量补日仍为真实零，不误标成部分估算。
- 已增加 Codex/Claude 的已知/部分/全未知/空日混合场景，以及小计与不一致顶层金额隔离、最新金额和 tooltip 断言。`bash Scripts/test_cost_history_parser.sh`、UI/release/offline smoke contracts、`git diff --check` 通过；`bash Scripts/test_visual_model_attribution.sh /private/tmp/codexbar-partial-cost-evidence` 通过，四张 production 390×340 部分费用图（两 provider × 浅深色）已人工检查。
- 使用真实 CLI 数据和 production `CostEstimateSummary` 核对，25 个有用量日均恢复已知价格点，全部标记为部分估算，逐日小计与 CLI 已知费用一致。旧提交 `9e72f06` 的 GitHub Swift package tests 和 menu preflight 已成功；本次新的 SwiftPM 测试仍由推送后的 CI 验证，本机 Swift 5.6 使用轻量回归与双架构优化构建。
- `Scripts/build_local_validation.sh` 生成 `/private/tmp/codexbar-partial-cost-build/CodexBar Monterey Local Validation.app`，Universal 2、macOS 12、deep codesign、65-provider offline smoke 均通过。真实运行输出 `/private/tmp/codexbar-partial-cost-runtime.txt` 为 `PASS | snapshots=4 overviewItems=11`。本机仍为复用 helper/Sparkle 的 ad-hoc 验证包，非正式 Release。
- 延续用户已确认的安装与 GitHub 推送授权，已安装到 `/Applications/CodexBar Monterey.app`（0.10.0 / build 202609121022），源/目标主程序与 Info.plist 完全一致，签名和双架构复核通过；完整包 fingerprint `af32126b654db518e7dc1cb407e9ab2c1491ad074d3cc84ab56bb74b215ee8e4`。旧版备份 `/Applications/.codex-backup-CodexBar Monterey-ba1dc13b148a4799a56aca331f863fcd.app`；安装器确认无旧进程，安装版未自动启动。修复提交推送到 origin/main，GitHub 构建结果须按对应 SHA 查询。

## 2026-09-12 历史图缺失日期修复（接续未提交工作树）

- 用户截图的根因：Dashboard 将稀疏 daily 行直接映射为等间距图点，没有补齐日历；零值柱又被最小 2pt 高度画成有用量。真实 CLI 2026-09-12 扫描中，9 月 9 日没有 Claude 行，9 月 10/11 日仍有 Claude 模型用量；不能按用户印象删改这些记录。
- `DashboardHistoryPoint.dayKey` 保留完整日期作为 ID；`continuousDays` 对严格 yyyy-MM-dd 数据排序、按日历天补位并按天数限制窗口，跨年不会出现短标签 ID 冲突。无日期的小时/额度样本不走日补齐；重复/不规范日期保留原始输入。
- Claude/Codex cost 图补零到扫描 `updatedAt` 对应本地日，不向 stale scan 之后虚构数据。Claude 从首个可归属日开始，后续仅第三方模型日显示零、不可拆分混用日保留未知，已存在的未定价费用继续断线。
- DeepSeek typed daily、Moonshot/MiMo 本地余额差、generic dated history 同样保留缺失日期，但补 nil，因为 API/采样缺失不能证明零消费。z.ai 与 Usage Data 的小时/日/月聚合保持连续时间桶到当前桶，空桶 `hasRecords=false`；占位只用于图表，不写入账本、不加入导出或改变汇总。z.ai supplemental 的空日不带 tokens 字段。
- Provider 与旧 mini 柱图的零值高度为 0；Provider 图和 Usage Data 图增加日期/数值悬停说明，未知采样显示 No data / No recorded data。
- 新增回归覆盖连续两天无用量、扫描日尾部零值、缺失价格、第三方/歧义归属、DeepSeek/Moonshot/MiMo/generic、z.ai 空日与账本记录数、跨年及小时样本不误补天。SwiftPM 中增加同类行为测试；本机仍为 Swift 5.6.1，使用既有轻量回归与本地双架构优化构建，不能记作 SwiftPM 6.2 全套 CI 已通过。
- `bash Scripts/test_cost_history_parser.sh` 全套通过（含新增 z.ai 空日/账本断言）；UI/release/offline smoke/Monterey patcher/provider auth/catalog contracts、shell syntax、`git diff --check` 通过。`bash Scripts/test_visual_model_attribution.sh /private/tmp/codexbar-calendar-gap-evidence` 通过 provider 日历断言和 production view geometry；Claude/Codex 390×340 连续空日图四张浅深截图均已人工检查，并抽查单 Provider、All Providers 和 Usage Data 回归图。
- Swift 5.6 编译设置页新增 tooltip 时出现类型推断长耗时，已将柱视图提取为 `TokenHistoryBar`，最终源码渲染和双架构优化构建均通过。构建产物 `/private/tmp/codexbar-calendar-gap-build/CodexBar Monterey Local Validation.app` 的 Universal 2、macOS 12、ad-hoc deep codesign、65-provider offline smoke 均通过；helper/Sparkle 复用已安装模板，仍不是正式 Release 产物。
- 最终真实 runtime smoke 已通过：`/private/tmp/codexbar-calendar-gap-runtime.txt` 为 `PASS | snapshots=4 overviewItems=11`，测试 App 自动退出。启动验证前已精确退出 `/Applications/CodexBar Monterey.app` 的旧进程。
- 首次安装请求被自动审批以需要明确安装授权拒绝；用户随后明确回复「确认安装」，已用 `replace_macos_app.py --source '/private/tmp/codexbar-calendar-gap-build/CodexBar Monterey Local Validation.app' --destination '/Applications/CodexBar Monterey.app' --keep-backup` 成功安装。完整包 fingerprint 为 `35dda7b80a8e59e3744bd1a6e2e8f49070a7231f3a1da8f97a3dd28065fcca85`；源/目标 Info.plist 和主程序逐字节一致，deep codesign、Universal 2 验证通过，版本 0.10.0、build 202609121008。
- 旧版保留在 `/Applications/.codex-backup-CodexBar Monterey-8956c0c7893e4fc88e014ab44532bee5.app`。安装器两次确认无旧进程；没有自动重启安装版，用户可正常打开应用使用修复。
- 用户在安装完成后明确要求「推送到github吧」，已授权将当前安装版对应的 token 历史、模型归属、原生用量页面和日期修复及测试提交、推送到 `origin/main`。这是源码推送；本次未要求新版本 tag 或 GitHub Release，ENGINE_VERSION 保持不变。推送前已确认远端地址为 `troicc/CodexBarMonterey`，本地已安装包与已验证构建主程序一致。

## 1. 当前状态速览

| 项目 | 当前值 |
| --- | --- |
| GitHub 仓库 | troicc/CodexBarMonterey |
| origin | https://github.com/troicc/CodexBarMonterey.git |
| 分支快照 | 2026-09-12 在 `main@529493a`（`v0.10.0`）基础上整理已安装验证的 token 历史与日期修复，用户已授权提交并推送 main；实际提交须运行 Git 命令确认 |
| 重构基线 | 529493a — Release native menu overhaul for 0.10.0 |
| 工作树期望 | token 历史/导出、z.ai 30d、模型归属/部分费用、原生全部 Provider 弹窗及日期修复作为当前安装版一并提交；接手时必须用 Git 重新确认归属，不能盲目覆盖 |
| 上游引擎常量 | ENGINE_VERSION = v0.46.0 |
| 当前正式 tag | `v0.10.0`，位于 `529493a`；2026-09-12 用户仅要求源码 commit/push，没有要求新 tag/release |
| 下一版本规则 | 尚未指定；应用版本继续来自 tag，仍不得修改 ENGINE_VERSION |
| 最低系统 | macOS 12 Monterey |
| 架构 | Universal 2：arm64 + x86_64 |
| UI 技术 | AppKit 菜单栏壳 + SwiftUI 内容视图 |
| 发布入口 | .github/workflows/release.yml，由 v* tag push 触发 |

v0.7.0 原生 dashboard 重构从 `main@bed623c` 开始并已进入 `main`。本轮更接近上游的原生状态菜单/账号/状态告警重构从 `main@1e5f1b9` 开始；是否已提交、进入分支、通过 CI、打 tag 或正式发布，都必须通过 GitHub/Git 现状确认，不能从本快照推断。

## 2. 项目定位

这是一个面向 macOS 12 Monterey 的 CodexBar 兼容版本/移植版本。核心目标是：

- 在较旧 macOS 上保留菜单栏常驻、原生状态菜单、可选 dashboard、设置、状态页和登录启动能力；
- 复用或打包上游 CodexBarCLI 的 provider 数据引擎，而不是在 UI 中重复实现 provider API；
- 通过 Sparkle 2.9.4 提供整包更新；
- 产出 Apple Silicon 与 Intel 均可运行的 Universal 2 应用。

它不是上游 SwiftUI 产品的逐像素回移植。README 已明确接受以下取舍：不保证完整保留上游的 WidgetKit、全部 provider-specific 登录界面、所有 SwiftUI 设置细节和定制动画。

产品体验可以概括为：本项目偏“多 provider 的财务/用量总览”，上游 steipete/CodexBar 偏“provider 原生配额、状态与账号监控器”。

## 3. 代码架构与数据流

### 主链路

~~~text
菜单栏状态项
  -> MenuController / NativeMenuViews（默认原生 NSMenu）
  -> DashboardStore / CLIClient
  -> bundled CodexBarCLI --format json --json-only --status
  -> DashboardParser / typed provider payloads
  -> NativeMenuViews / DashboardViews
~~~

原则：UI 不直接请求 Codex、DeepSeek、z.ai 等 provider endpoint；所有 provider 访问、认证和状态采集尽量由 CLI 完成。修改数据字段时，优先确认 CLI JSON contract、patch 和 parser 是否同时更新。

### 关键文件

- Sources/CodexBarMonterey/MenuController.swift：菜单栏状态项、原生菜单、刷新调度、动作路由与运行时 UI smoke。
- Sources/CodexBarMonterey/NativeMenuViews.swift：跟随系统外观的菜单内 Overview、Provider 指标/额度/状态 hosted rows。
- Sources/CodexBarMonterey/ProviderAlertController.swift：服务故障/恢复和 quota 阈值的本地通知去重。
- Sources/CodexBarMonterey/DashboardStore.swift：刷新、状态缓存和 dashboard 状态。
- Sources/CodexBarMonterey/CLIClient.swift：启动 bundled CLI、传入 provider/环境变量、读取 JSON/text。
- Sources/CodexBarMonterey/DashboardParser.swift：兼容多种 provider payload，生成 UI 模型。
- Sources/CodexBarMonterey/DashboardViews.swift：popover、provider switcher、summary card、quota lanes、动作行。
- Sources/CodexBarMonterey/SettingsWindowController.swift：AppKit 设置窗口与 SwiftUI 设置内容桥接。
- Sources/CodexBarMonterey/ProviderAuthentication.swift：认证方式与 provider 配置目录。
- Sources/CodexBarMonterey/CodexBarConfigStore.swift：读取/写入 CodexBar 配置；保留未知字段；配置文件权限为 0600。
- Sources/CodexBarMonterey/ProviderFinance.swift：provider 余额、成本和 finance 能力分类。
- Sources/CodexBarMonterey/LocalSpendHistoryStore.swift：按 account hash/currency 保存本地余额变化估算。
- Sources/CodexBarMonterey/LocalQuotaTrendStore.swift：保存 z.ai 五小时 quota 样本并生成本地趋势。
- Patches/CodexBarLiveUsage.patch：为 z.ai、DeepSeek 增加 live JSON payload；由环境变量控制。
- Scripts/build_universal.sh：arm64/x86_64 构建、合并 bundle 内 Mach-O、签名和 zip。
- Scripts/engine_source_fingerprint.py：对 ENGINE_VERSION、fetch/patch 脚本和 patch 文件做确定性指纹，防止本地打包复用旧 provider engine。
- Scripts/generate_appcast.sh：使用 Sparkle 工具生成带签名的 appcast.xml。
- .github/workflows/release.yml：完整 release pipeline，发布 zip、checksum、可选 appcast/notarization。
- Tests/CodexBarMontereyTests/CoreBehaviorTests.swift：SwiftPM 行为测试；CI 以 release 配置运行。

### 当前数据能力

- Codex / Claude：可使用官方 cost/history 数据。
- DeepSeek / Moonshot / MiMo：支持 prepaid balance delta 方式的本地花费估算。
- Kimi、z.ai、Qwen、Qwen Cloud、Alibaba 变体：主要是 quota/balance-only，不能假设有官方历史成本。
- z.ai：live usage payload 优先；没有 live 数据时，可用 LocalQuotaTrendStore 的本地采样回退。
- DeepSeek / z.ai / Moonshot 的 provider dashboard 已包含在当前 v0.6.0 基线中。
- LocalSpendHistoryStore 的数值应标为 estimate；它是余额差估算，不等于 provider 官方账单。
- 本地历史按 snapshot account ID 隔离；长离线间隔或跨午夜余额下降标记为 unassigned，不计入当天/30 天估算。
- provider cost 命令没有 account selector；同一 provider 同时出现多个账号时，DashboardStore 会抑制 provider 级 supplemental cost，避免把同一份账单展示到多个账号。

## 4. 当前 UI 事实

代码对应的主要交互如下：

- 状态项直接绑定原生 `NSMenu`，左键/右键都采用系统菜单跟踪；不再把固定深色 popover 作为默认入口。
- 合并模式：标题行下面直接列出账号的可点击行（数量由“概览行数”3/6/9/12 决定，按剩余额度升序排列），点击即打开该账号的详情 popover。2026-11-15 起不再有 Providers 子菜单，也没有额度环。
- 每个 Provider 子菜单显示服务状态、连接错误、最多四个菜单内指标、最多四条菜单内 quota、已用/剩余百分比、重置时间和 pace；完整指标与 quota 不再在 parser 层截断。
- 原 328×520 多 Provider dashboard 与 All Providers 窗口继续作为可选入口；“Open Detailed Dashboard” 已改为直接锚定状态栏图标、跟随系统外观的单 Provider `NSPopover`，不再新建浮动窗口。
- 状态项可选 usage meter、已用百分比、剩余百分比或 provider 图标；支持合并/每账号分离。
- Settings 改为 General、Menu Bar、Notifications、Providers、Advanced 侧边栏；可控制刷新、菜单信息密度、账号名、状态、quota 表达和通知阈值。
- 刷新支持 Manual、固定间隔与 Adaptive；Adaptive 在最近打开菜单后（10 分钟内）为 5 分钟、warm（60 分钟内或刚启动）为 15 分钟、idle 或低电量模式为 30 分钟，并可打开菜单时刷新。
- Provider status 已进入 dashboard/header/menu/status-item tooltip；incident、恢复和 quota 阈值可发送 opt-in 本地通知，首次刷新只建立 baseline。
- DeepSeek/Venice tokenAccounts 可在设置中新增并事务验证、查看、切换和确认删除；设置还显示真实 snapshot 的账号、来源、套餐、quota 和连接/服务状态。
- DashboardActionRow 继续绑定真实的 ⌘R、⌘,、⌘Q；单 Provider 详情 popover 观察共享 DashboardStore，刷新失败保留旧数据，刷新请求继续 coalesce。

## 5. 与上游 steipete/CodexBar 的对比结论

参考上游仓库及文档：

- CodexBar：https://github.com/steipete/CodexBar
- CHANGELOG：https://github.com/steipete/CodexBar/blob/main/CHANGELOG.md
- Providers：https://github.com/steipete/CodexBar/blob/main/docs/providers.md
- UI：https://github.com/steipete/CodexBar/blob/main/docs/ui.md
- Refresh loop：https://github.com/steipete/CodexBar/blob/main/docs/refresh-loop.md
- Widgets：https://github.com/steipete/CodexBar/blob/main/docs/widgets.md
- Configuration：https://github.com/steipete/CodexBar/blob/main/docs/configuration.md

### 本项目更强的地方

- 支持 macOS 12 Monterey；对旧系统用户是明显的可用性优势。
- 使用固定尺寸、信息密度高的 dashboard，打开后能快速看到今日/30 天 tokens、成本、趋势和 top model。
- 已把 DeepSeek、z.ai、Moonshot 等 provider 的 finance/quota 数据压进统一 dashboard。
- 继续使用上游 CLI 数据引擎，provider 覆盖和认证基础不会完全从零维护。
- 原生 NSMenu 已成为默认交互，同时保留适合财务/趋势查看的独立 dashboard；旧系统不必在两者中二选一。
- Token Account 的 Save & Verify、切换和删除均有完整配置回滚，避免半写入凭据。

### 上游更强的地方

- 上游面向 macOS 14+，provider-specific UI、来源策略和字段呈现更完整。
- 有更丰富的 reset countdown、pace、warning、incident/status polling、账号切换和 provider 原生卡片。
- 有 Manual/固定间隔/Adaptive/Agent-aware Adaptive 刷新策略以及后台 coalescing。
- 有 Switcher、Usage、History、Metric、Burn Down、Combined Burn Down 等 Widget。
- 设置、Keychain access control、storage scan、hooks、账号管理、本地化、更新渠道和安装/升级体验更成熟。
- 上游官方发布渠道（GitHub Release、Homebrew、CLI tarball）更完整；本项目发布依赖自己的 GitHub Actions 配置。

### 选择建议

- macOS 12：优先使用本项目；这是本项目最明确的产品价值。
- macOS 14+ 且追求完整 provider/status/widget/更新体验：优先上游。
- 本项目适合“每天看消费和整体趋势”；上游适合“长期监控配额重置、状态、账号和后台刷新”。

## 6. 2026-08-01 原生体验重构完整记录

这一节记录从 `main@bed623c` 开始的整轮改动。后续若代码与本节不一致，仍以代码、测试和 Git 历史为准，并立即更新本节。

### 6.1 原生 macOS 交互与窗口

- `MenuController` 现在区分左键与右键/Control-click：左键打开 SwiftUI popover，右键显示原生 `NSMenu`；应用主菜单提供 About、Settings、Refresh、Check for Updates 和 Quit，并绑定真实的 ⌘,、⌘R、⌘Q。
- 状态栏项目按 snapshot/account 使用稳定 autosave ID；tooltip、accessibility label/value 包含账号、刷新和错误状态。任何入口触发刷新后都会重建并重绘状态栏项目，避免分离图标模式出现旧账号项目。
- `DashboardViews` 增加 hover/pressed 反馈、真实 keyboard shortcuts、VoiceOver 描述、百分比/负数防御性 clamp、滚动详情，以及刷新失败时“保留旧数据 + 最后成功时间 + Retry”的 stale banner。
- provider switcher 仅在同一 provider 出现多账号时显示账号副标题；header、详情窗和状态栏 tooltip 都显示账号身份。
- `ProviderDetailPanelController` 改为观察共享 `DashboardStore` 的实时详情，不再保存打开瞬间的静态 dashboard；账号被禁用后显示明确空状态。
- Settings、All Providers 和 Provider Detail 窗口均使用 frame autosave；首次详情窗仍定位到屏幕右上方。
- 删除已无调用的 `ProviderMenuView.swift`、`QuotaBarView.swift`，以及旧 text/cost/detail/copy JSON 死代码，避免两套 UI 状态继续漂移。

### 6.2 刷新状态、竞态和多账户隔离

- `ProviderSnapshot.id` 现在综合 provider、usage identity/account email、顶层 account 和 organization，并统一大小写，避免同一 provider 的不同账号共用 dashboard/cache/status item。
- `DashboardStore` 只使用精确 snapshot ID 保存 dashboard，不再写入 provider ID 别名；排序按 provider、账号和稳定 ID 进行。
- 刷新期间的新请求通过 `refreshPending` 合并为下一轮，不再静默丢弃；失败时保留上次成功数据、`lastSuccessfulRefresh` 和错误状态。
- supplemental enrichment 使用 `snapshotGeneration` 与按 generation 标记的 loading 状态，旧异步结果不能覆盖新刷新；富化开始时会重新解析当前代 snapshot，避免旧账号对象进入新代 dashboard。
- 每次刷新会清理已消失账号/provider 的 supplemental cache。上游 `cost --provider` 没有 account selector，因此同一 provider 出现多个账号时主动禁用 provider 级 cost enrichment，防止一份账单复制到多个账号。

### 6.3 本地额度与消费数据可信度

- `LocalQuotaTrendStore` 升级到 `zai-five-hour-trend-v3.json`，按 provider + account hash 隔离；目录/文件权限为 0700/0600，忽略重复或倒序时间，统一排序、30 天清理并限制每账号 240 个样本。
- z.ai 趋势继续只选择语义上的 300 分钟窗口，不会把 MCP/月度或最大百分比误当五小时 quota。
- `LocalSpendHistoryStore` 使用共享稳定 hash 按 provider/account/currency 建账。五分钟内快速刷新不再替换原始基线，因此不会吞掉首次余额下降。
- 超过两小时或跨午夜的余额下降无法诚实归属到某一天，改为 `unattributedIntervals` 并从 today/30-day estimate 排除；UI subtitle 会明确显示 uncertain interval unassigned。
- spend ledger 使用 0700 目录、0600 文件，保留 180 天；余额增加、充值、退款或赠送额度变化继续作为 adjustment 排除，不写成负消费。

### 6.4 Provider 配置事务与设置体验

- `CodexBarConfigStore` 新增完整文件 backup/restore：原文件按原内容原子恢复并设为 0600；事务前不存在的配置在回滚时会删除，未知 root/provider 字段仍保留。
- `CLIClient.saveCredential` 将写入、`config validate`、provider probe 合并为单一事务；任何阶段失败都会恢复旧配置，回滚失败会返回组合错误。日志只记录 provider ID，不输出凭据。
- Settings 的 Save & Verify 只有在整个事务成功后才清空字段和广播刷新；busy 状态在创建 Task 前同步设置，防止双击并发。
- provider reload 做合并保护；清浏览器缓存后会刷新 dashboard；清空凭据时同步关闭 reveal；设置与 provider 控件在操作期间禁用。
- 原本指向不存在日志目录的按钮改为打开 Console.app，并提示搜索 `CodexBarMonterey`；dashboard 刷新失败使用 unified logging/`NSLog` 记录诊断。

### 6.5 构建、Universal 2 与发布链路

- `Scripts/engine_source_fingerprint.py` 对 `ENGINE_VERSION`、自身、fetch/patch 脚本、MontereyCompat 和所有 patch 做确定性 SHA-256 指纹。
- `fetch_engine.sh` 写入 `.engine-version` 和 `.source-fingerprint`；`build_engine.sh` 检测版本/指纹不一致时重新拉取 vendor；`build_app.sh` 每次都运行增量 engine build，不再静默复用陈旧 helper。
- `build_universal.sh` 会检查 arm64/x86_64 两边所有 Mach-O 组件是否一一对应，并在签名前递归验证输出 bundle 的每个 Mach-O 都同时包含 arm64 与 x86_64。
- `smoke_test_app.sh` 同样递归检查全部 framework/XPC/updater/helper，而不只检查主程序和 CLI。
- `appcast.xml` 从 `.gitignore` 移除，确保 Sparkle feed 能提交到 `main`；release workflow 使用 `git add --force` 保证生成产物可追踪。
- release workflow 验证 tag commit 属于 `origin/main`，用 concurrency 串行化 appcast 发布，使用独立 `mktemp` worktree，并在 push appcast 前 rebase 最新 main。
- build/release workflows 均运行 release contract 与 `swift test -c release`；release 仍从 tag 推导应用版本，不能为了 App release 修改 `ENGINE_VERSION`。

### 6.6 新增与扩展的测试、文档

- `Package.swift` 新增 `Tests/CodexBarMontereyTests/CoreBehaviorTests.swift`，覆盖账号身份、快速采样/长间隔不确定性和配置备份恢复。
- 新增 `Scripts/local_spend_history_regression.swift`，覆盖快速刷新基线、多账号隔离、长间隔、跨午夜和 0600 权限。
- quota/provider config 回归扩展到多账号、重载隔离、倒序时间、未知字段保留、旧配置恢复和新配置删除。
- 新增 `Scripts/test_release_contract.py`，约束 appcast、tag/main、release concurrency、Universal 全组件验证以及 engine version/fingerprint。
- Swift 回归 shell 和 patcher 使用临时 ModuleCache，可在本机 Swift 5.6 下运行；README 中英文版已说明本机轻量验证与 GitHub Swift 6.2 完整构建的边界。
- `PROJECT_MEMORY.md` 本身加入本节和顶部防漂移警告；以后任何 materially changed architecture/release behavior 都应与代码在同一提交里更新记忆。

### 6.7 本轮验证基线

- 已通过 UI、release、offline smoke contract；Monterey patcher 完成 38 项变换并通过 Core/CLI semantic regression 与 API 扫描。
- 已通过 typed cost parser、z.ai quota、local spend、provider auth/config 和 66-provider catalog audit。
- 已通过 Shell/Python/YAML/Swift parse、`git diff --check`，以及 Swift 5.6 + macOS 12 SDK 的 dashboard/core typecheck。
- GitHub Actions branch run `30693628097` 已在提交 `b9ad530` 上完整成功，包含 Swift package tests、Universal build、最低系统检查、offline smoke 和 artifact upload；用户随后已自行安装该 branch artifact。
- `v0.7.0` tag 已推送并触发 Release run `30694411624`。用户明确要求本次只记录流程，不继续跟踪该 Release，也不重复下载、替换或启动应用；后续 agent 不得把下面的标准安装 runbook 误当成本次遗留任务。
- 本机没有执行完整 SwiftPM 6.2、Sparkle 依赖解析和双架构 bundle；GitHub Actions 中的 `swift test -c release`、preflight、Universal build、codesign/compat/offline smoke 才是最终构建门禁。

## 7. 已知风险、文档差异和不要误判的地方

1. 图形化详情页只映射 dashboard parser 支持的字段；parser 已不再固定截断 4 metrics/8 quota，但未识别的 provider-specific 语义仍需通过 bundled CLI 查看。
2. release workflow 会验证 tag commit 属于 `origin/main`，并串行化 appcast 发布；`appcast.xml` 必须保持可追踪，不能重新加入 `.gitignore`。
3. 没有 SPARKLE_PUBLIC_KEY / SPARKLE_PRIVATE_KEY 时，zip/checksum 仍可能发布，但不会生成签名 appcast，Sparkle 自动更新链路不完整。本轮用户明确暂缓建立安全自动更新链路；不要把 UI/功能重构误写成已经修复该问题。
4. 没有 Developer ID 签名和 Apple notarization secrets 时，workflow 会使用 ad-hoc signing；公开分发时会遇到 Gatekeeper 信任/安装体验问题。
5. 本机 Swift 5.6 不能读取 `swift-tools-version: 6.2` manifest；轻量 Swift 回归脚本与 patcher 已使用临时 ModuleCache，可本地运行，但完整 App/Sparkle 编译仍以 macOS 26 CI 为 release gate。
6. 原生菜单为保持可读性只预览前四个 metrics/quota，但完整模型和详情页保留全部已解析字段；如果新增 provider 字段，先检查 parser 的 typed path、generic fallback 和菜单/详情两级展示是否都合理。
7. 本地 spend history 是余额差估算，不应在 UI 或 release note 中写成 provider 官方账单。
8. 通知只对刷新后的状态转移/阈值跨越触发，首次成功刷新只建立 baseline；不要改成每次启动重放当前 incident/quota，否则会制造通知风暴。
9. Token Account 删除会先显示确认框；配置变更通过 backup/validate/probe（切换）或 backup/validate（删除）事务执行。不得在 UI 中读取或回显 token 明文。
10. `UpdaterController` 在未链接 Sparkle 的直接本地构建中有明确的手工更新 fallback，正式 SwiftPM bundle 仍使用 Sparkle；这只是为了本机 UI 运行验证，不代表签名 appcast 已完成。
11. `Scripts/build_local_validation.sh` 只直接编译当前 UI shell，并从指定模板 App 复制 helper/Sparkle；它可以证明 UI、双架构主程序和实际菜单/popover 路径，但不能证明 pinned engine、正式 Sparkle linkage、notarization 或 Release archive。

## 8. 验证命令

低成本静态检查：

~~~bash
python3 Scripts/test_ui_contract.py
python3 Scripts/test_release_contract.py
python3 Scripts/test_monterey_patcher.py
Scripts/test_cost_history_parser.sh
Scripts/test_provider_auth.sh
bash -n Scripts/*.sh
~~~

Swift 5.6 本机 UI/交互验证包：

~~~bash
CODEXBAR_LOCAL_TEMPLATE_APP="/Applications/CodexBar Monterey.app" \
CODEXBAR_LOCAL_VERSION="0.10.0" \
Scripts/build_local_validation.sh
~~~

需要运行时菜单/popover smoke 时先退出已运行实例，并增加 `CODEXBAR_LOCAL_RUN_UI_SMOKE=1`。接受产物后使用 `Scripts/install_local.sh "/absolute/path/to/app"`；安装器会保留可恢复的旧 App 备份。

release workflow 还会执行：

~~~bash
python3 Scripts/test_monterey_patcher.py
python3 Scripts/test_smoke_contract.py
python3 Scripts/test_ui_contract.py
python3 Scripts/test_release_contract.py
bash Scripts/test_cost_history_parser.sh
bash Scripts/test_provider_auth.sh
python3 Scripts/validate_provider_auth_catalog.py
swiftc -typecheck -target arm64-apple-macosx12.0 \
  Patches/MontereyCompat.swift
~~~

配置构建后，CI 还会运行 `swift test -c release`、menu target preflight、`Scripts/build_universal.sh`、macOS 12 compatibility/codesign 检查和离线 bundle smoke test。不要只因为某个 Python contract test 通过就认为 Universal app 可运行。

## 9. 下一版本 release runbook

### 9.1 项目版本规则

- Git tag 永远带 `v` 前缀，例如 `v0.7.0`；应用和 GitHub Release 显示版本为 `0.7.0`。
- 小版本优化、修复、测试或文档增强增加个位数（patch）：`0.7.0 → 0.7.1 → 0.7.2`。
- 较大的功能或架构重构增加十位数（minor），并把个位数归零：`0.7.x → 0.8.0`。
- 2026-08-01 这轮原生体验、多账户、数据可信度和发布链路重构命名为 `0.7.0`，对应 tag `v0.7.0`。
- `ENGINE_VERSION` 只代表 bundled upstream provider engine，不能拿它充当 App 版本，也不能为了 App release 修改它。

### 9.2 发布前确认

~~~bash
git status --short --branch
git fetch origin
git log --oneline origin/main..HEAD
git diff --stat origin/main...HEAD
~~~

确认：

- 下一版本代码已经提交并位于 `main` 的目标 release commit；
- 不要为了应用 release 改 `ENGINE_VERSION`；它只代表 bundled upstream engine 版本；
- 不需要把 `Config/build.env.example` 的 `APP_VERSION` 改成 release 版本；workflow 会从 tag 推导，并在 CI 临时替换 build.env；
- 不提交真实的 Config/build.env、Sparkle 私钥或签名证书。

### 9.3 发布型 push 必须完成的闭环

用户明确要求发布时，push 分支不是终点，必须在同一轮完成并核验以下链路：

1. 工作分支提交并 push；
2. 在该分支手动触发 `build.yml`，等待 Swift tests、Universal build、macOS 12 compatibility 和 offline smoke 全部成功；
3. 把验证过的提交合并/快进到 `main` 并 push；
4. 在同一个 main release commit 上创建版本 tag 并 push，立即触发 `release.yml`；
5. 等待 GitHub Release、zip 和 SHA256SUMS 完成；
6. 下载正式 Release 资产、校验、替换 `/Applications` 中的应用并启动验证。

也就是说，对于发布型交付，“push + release + download/install verification”是一项完整任务，不能像普通 WIP 分支那样只推代码就结束。若用户只明确要求保存 WIP 分支，则不要擅自 release。

本次 `v0.7.0` 是明确例外：用户已经自行安装 branch artifact，随后要求只把未来流程写入记忆，并明确不需要继续追踪 Release 或再次安装。因此本次不得执行第 5/6 步；Release run 是否最终成功留待未来有实际需要时再检查。

本次 `v0.10.0` 是另一项明确例外：用户要求完成分支 build、main、tag 和 GitHub Release 核验，但明确“不用下载”Release 资产；本机安装改用精确源码生成并通过 runtime smoke 的本地 Universal 2 验证包。不得在完成后又下载 Release zip 覆盖本机。

以 `v0.7.0` 为例：

~~~bash
git switch main
git pull --ff-only origin main
git merge --ff-only codex/native-experience-refactor
git status --short
git push origin main
git tag -a v0.7.0 -m "CodexBar Monterey 0.7.0"
git push origin v0.7.0
~~~

如果仓库保护规则要求 PR，先合并，再在合并后的 `main` 提交上创建 tag。workflow 会直接拒绝不属于 `origin/main` 的 release tag。

tag 必须以 `v` 开头并符合语义版本，例如 `v0.7.0`，不能只推 `0.7.0`。

### 9.4 GitHub Actions 配置

在仓库 Settings → Secrets and variables → Actions 配置：

必需/推荐：

- Repository variable BUNDLE_ID：正式 bundle identifier，例如 com.yourname.codexbar.monterey；
- Secret SPARKLE_PUBLIC_KEY；
- Secret SPARKLE_PRIVATE_KEY。

公开分发推荐再配置：

- DEVELOPER_ID_P12_BASE64
- DEVELOPER_ID_P12_PASSWORD
- CODE_SIGN_IDENTITY
- APPLE_ID
- APPLE_TEAM_ID
- APPLE_APP_SPECIFIC_PASSWORD

只有前三项会签名，只有后三项会 notarize；六项完整时才是面向普通用户的完整 Developer ID + notarization 路径。没有这些 secrets 时 workflow 仍可能完成 ad-hoc release，但安装时需要用户手动处理 Gatekeeper。

release.yml 会生成：

- releases/CodexBar-Monterey-X.Y.Z.zip
- releases/SHA256SUMS.txt
- 配置完整 Sparkle keys 时额外生成并发布 appcast.xml，然后更新 main 上的 appcast。

### 9.5 下载、校验并替换本机应用

正式安装优先使用 tag workflow 生成的 GitHub Release zip，不要把普通 branch build artifact 当作最终发布包。下载后先校验 checksum 和解压内容，再停止旧进程与删除旧 App；删除目标必须始终是完整、显式路径 `/Applications/CodexBar Monterey.app`。

以下命令是**未来 release 的标准模板，不是本次待执行任务**。本次 `v0.7.0` 用户已直接安装，除非用户再次明确要求，不得重复运行这些安装/删除命令。

以 `v0.7.0` 为例：

~~~bash
INSTALL_TMP="$(mktemp -d /private/tmp/codexbar-release-XXXXXX)"
gh release download v0.7.0 \
  --pattern "CodexBar-Monterey-0.7.0.zip" \
  --pattern "SHA256SUMS.txt" \
  --dir "$INSTALL_TMP"

cd "$INSTALL_TMP"
shasum -a 256 -c SHA256SUMS.txt
mkdir -p "$INSTALL_TMP/unpacked"
ditto -x -k "CodexBar-Monterey-0.7.0.zip" "$INSTALL_TMP/unpacked"
ls -ld "$INSTALL_TMP/unpacked/CodexBar Monterey.app"

pkill -x CodexBarMonterey 2>/dev/null || true
rm -rf "/Applications/CodexBar Monterey.app"
ditto "$INSTALL_TMP/unpacked/CodexBar Monterey.app" "/Applications/CodexBar Monterey.app"
xattr -dr com.apple.quarantine "/Applications/CodexBar Monterey.app"
open "/Applications/CodexBar Monterey.app"
~~~

安装后检查 `/Applications/CodexBar Monterey.app/Contents/Info.plist` 的版本、codesign、arm64/x86_64 slices 和进程状态；确认新版本能打开并刷新 provider 后，临时下载目录才可删除。

### 9.6 发布后验证

~~~bash
git ls-remote --tags origin vX.Y.Z
~~~

然后在 Actions 中确认 Publish GitHub Release 成功，检查 GitHub Release 的 zip/checksum/appcast 资产。下载 zip 后至少验证：

- Apple Silicon 和 Intel 机器均能打开；
- macOS 12 Monterey 能启动菜单栏应用；
- provider 配置、Refresh、Settings、Status Page、Usage Dashboard 正常；
- Codex、DeepSeek、z.ai、Moonshot 的当前 dashboard 数据不崩溃；
- 若配置 Sparkle，appcast URL、签名和升级链路可用；
- 若 ad-hoc，明确在 release note 中说明不是 notarized build。

### 9.7 常见失败处理

- contract/test 失败：先看 Actions 失败步骤；不要跳过测试直接重发。
- build/codesign 失败：确认 bundle 内 arm64/x86_64、Developer ID secrets 和证书密码；没有签名条件时应接受 ad-hoc 或补齐 secrets。
- notarization 失败：检查 Apple ID、Team ID、app-specific password 是否对应同一开发者账号；这不一定意味着编译失败。
- appcast 失败：先确认两个 Sparkle secrets、origin/main 可读写、workflow 的 GitHub token 有 contents write；GitHub Release 资产可能已经存在，修复后优先 rerun workflow，避免盲目重复创建同一 tag。
- 完整本地 SwiftPM 构建失败：先确认 Xcode/Swift 是否达到 6.2；Swift 5.6 只运行轻量回归，完整验证交给 CI。不要用清理整个用户目录等破坏性操作解决。

## 10. 后续 agent 的工作方式

1. 每次都先把本文件视为“可能已漂移”，再读本文件并检查 git status、git log -5、git branch -vv；不要假设快照中的 branch、HEAD、CI、tag 或发布状态仍然成立，也不要仅凭历史对话继续操作。
2. 修改 provider 数据时沿着 CLI → patch/env → CLIClient → parser → view → contract tests 全链路核对。
3. 修改 UI 时优先保持默认原生 NSMenu、可选 fixed-size dashboard、AppKit 生命周期和 accessibility；不要未经确认引入 macOS 14-only API。
4. 修改发布逻辑时先读完整 .github/workflows/release.yml、Scripts/build_universal.sh 和 Scripts/generate_appcast.sh。
5. 任何涉及真实发布、tag push、GitHub Release、证书或 notarization 的操作，都先给出将要触发的外部效果；除非用户明确要求，不要代替用户 push/tag。
6. 架构、数据 contract、关键交互、验证门禁或 release runbook 发生实质变化时，必须在同一提交更新本文件；不能把“以后再补记忆”留给下一次对话。

## 11. 2026-08-01 原生状态菜单与功能完善重构

本节记录从 `main@1e5f1b9` 开始、最终由用户指定为 v0.10.0 的大型重构。用户明确把“可工作的安全自动更新链路”移出本轮范围；本轮完成标准是更接近上游的原生菜单、信息展示、菜单栏、账号认证和状态告警，并证明应用可编译、启动和使用真实 helper 构建菜单。

### 11.1 默认交互与信息展示

- `NSStatusItem.menu` 现在直接挂接动态 `NSMenu`；`MenuController` 实现 `NSMenuDelegate`，菜单打开前按最新 store 状态重建，不再通过左键 action 默认打开 popover。
- 合并模式使用 `NativeMenuHeaderView` + `NativeMenuOverviewView`，默认展示 6 个账号快照，可配置 3/6/9/12；全部账号继续位于 Providers 原生子菜单。
- Provider 子菜单使用 `NativeMenuProviderCardView`，展示账号、来源、连接错误、Provider status、metrics、quota、reset 和 pace，并提供详细 popover、旧多 Provider popover、Usage Dashboard、Status Page、Authentication & Accounts、Refresh、Settings 等原生动作。
- 菜单内 hosted rows 跟随系统明暗外观；旧多 Provider `DashboardViews` 继续固定深色，而单 Provider 详情已改为系统外观 popover。
- `DashboardParser` 不再在模型层执行 metrics `prefix(4)` 或 quota `prefix(8)`；菜单预览前四项，详细 Provider 面板展示完整已解析数组。
- `DashboardQuotaLane` 保留 `resetsAt/windowMinutes`，可计算 remaining、reserve、on pace、over pace 和预计提前耗尽时间。

### 11.2 菜单栏与刷新灵活度

- `MenuBarDisplayStyle`：meter、used percentage、remaining percentage、provider icon；所有样式在 incident/connection error 时显示注意标记。
- `MenuQuotaPresentation`：菜单统一切换 used/remaining；账号名、summary metrics、reset/pace、service status、Overview 行数均可独立开关。
- `RefreshMode`：Manual、Fixed、Adaptive。Adaptive 当前策略为 recent menu 2m、warm 5m、idle 15m、Low Power Mode 30m；`refreshOnMenuOpen` 默认开启且 60 秒内不会重复刷新。
- 旧 `showPercentage` preference 保留兼容迁移，但新代码使用 `menuBarDisplayStyle`。

### 11.3 账号认证和 Provider 设置

- Settings 从顶部分段控件改为 General、Menu Bar、Notifications、Providers、Advanced 左侧导航，并增加 Provider 搜索。
- Providers 的 Connection & service 区域直接观察共享 `DashboardStore`，显示已连接账号、source、plan、quota、错误和 status，不再只显示通用认证说明。
- `CodexBarConfigStore` 能以不暴露 token 的 `ConfiguredProviderAccount` 列出 tokenAccounts，并支持切换 activeIndex、删除指定账号、保持未知字段和 0600 权限。
- `CLIClient.activateConfiguredAccount` 使用 backup → mutate → validate → provider probe → rollback；删除使用 backup → mutate → validate → rollback。UI 删除前必须经 `NSAlert` 确认。
- DeepSeek/Venice 的设置页显示 Saved token accounts，可新增（沿用 Save & Verify）、切换和删除。

### 11.4 Provider 状态与本地通知

- `ProviderServiceHealth` 把 Statuspage 风格的 none/minor/major/critical 和描述归一化为 operational/degraded/outage/unknown。
- status 进入原生菜单 header/Overview/Provider card、旧 dashboard header/incident banner、status-item tooltip/accessibility。
- `ProviderAlertController` 使用 `UNUserNotificationCenter`，支持服务异常、恢复和 quota 阈值；默认关闭，开启时请求系统权限。
- alert 状态以 snapshot ID 隔离；首次刷新只记录 baseline，后续只在状态转移或阈值从下向上跨越时通知。quota 使用完整 parsed dashboard lanes 的最大值，不只看 primary/secondary/tertiary。

### 11.5 本机编译和真实运行验证

- 本机 Apple Swift 5.6.1 已对全部 `Sources/CodexBarMonterey/*.swift` 执行 macOS 12 typecheck，并直接链接 AppKit/SwiftUI/UserNotifications 分别生成 arm64 与 x86_64 可执行文件；两者已用 `lipo` 合成 Universal 2 主程序。仅有既存 AppKit protocol actor warning 和 `@preconcurrency` remark，无 type error。
- `UpdaterController` 使用 `#if canImport(Sparkle)`：SwiftPM 正式构建继续链接 Sparkle；不解析 SwiftPM/Sparkle 的直接本地构建显示“手工更新”提示，从而可以独立验证 UI。本 fallback 不建立或声称建立安全更新链路。
- 临时测试 bundle 复制了当前 `/Applications/CodexBar Monterey.app` 的真实 bundled helper，替换为本轮直接编译的 UI binary 并 ad-hoc 重签。普通启动后进程持续存活，系统日志没有 crash/runtime exception。
- 该临时 bundle 的 helper 来自已安装应用，不是本轮重新从 `ENGINE_VERSION` 构建，因此它打印的 app/helper 版本和 65-provider registry 不能证明当前 vendor engine 构建结果；正式 CI 仍必须重新构建 pinned engine。源码认证 catalog 的独立审计结果为 66 explicit profiles。
- 最终临时 bundle 的主程序、CodexBarCLI 和全部 Sparkle Mach-O 都包含 `x86_64 arm64`，`Scripts/check_macos12_compat.sh` 完整通过，主程序两 slice 的 `minos` 均为 12.0。`Scripts/smoke_test_app.sh` 的 bundle/codesign/architecture/deployment/registry 阶段均通过；最后 live provider probe 因沙箱网络返回 `Operation not permitted` 而退出 1，不能把它记成网络数据验证成功。
- `CODEXBAR_MONTEREY_UI_SMOKE_OUTPUT=/private/tmp/...` 会在应用内等待真实 provider refresh、构建 Overview 和 Provider 原生菜单、检查 hosted row 尺寸、Providers 子菜单、认证动作、状态项 menu 与 Settings hierarchy，然后写一行结果并自动退出。本轮主体实现的真实运行结果：`PASS | snapshots=3 overviewItems=11`。随后只修改了 hosted-row smoke 尺寸断言、alert 最大 quota 取值、状态分类边界、SwiftUI binding 写法和文档；最终精确源码已重新 link 成功，但再次启动请求因外部执行额度限制被环境拒绝，不能把该拒绝写成代码运行失败，也不能声称精确末版完成了第二次 GUI 启动。
- System Events 没有系统辅助功能授权，因此没有通过 AppleScript 模拟点击；应用内 smoke 检查的是同一 `populateOverviewMenu/populateProviderMenu` 生产路径，不是复制的测试实现。

### 11.6 本轮验证基线

- `python3 -B Scripts/test_ui_contract.py`
- `python3 -B Scripts/test_release_contract.py`
- `python3 -B Scripts/validate_provider_auth_catalog.py`（66 explicit providers）
- `bash Scripts/test_provider_auth.sh`（包含多 token account 列出/切换/删除和 status classification）
- `bash Scripts/test_cost_history_parser.sh`
- `xcrun swiftc -typecheck -target arm64-apple-macosx12.0 ... Sources/CodexBarMonterey/*.swift`
- 直接 arm64 AppKit/SwiftUI/UserNotifications link build
- 直接 x86_64 link build、lipo Universal 2、临时 bundle macOS 12/codesign/全 Mach-O architecture validation
- 临时 `.app` 普通启动 + 真实 helper 内置 UI runtime smoke PASS

SwiftPM 6.2 tests、Universal 2、Sparkle framework、Intel slice 和最终 bundle smoke 仍必须由新版 Xcode/GitHub Actions 证明；本机 Swift 5.6 的成功不能替代这些门禁。用户本轮没有授权 push/tag/release，也没有要求覆盖 `/Applications` 中的现有安装，因此不得把临时测试 bundle 误记为正式安装或发布。

### 11.7 2026-08-01 实机反馈修正

- `ProviderSnapshot.headlineQuotaWindow` 为紧凑 UI 定义单一代表额度：z.ai 按 `windowMinutes == 300` 选择 5h 窗口，旧 payload 只回退到 `usage.primary`；MCP/月度即使百分比更高也不会抢占 Overview、状态项、tooltip、Provider 标题或 switcher 的主值。
- z.ai Overview 会明确显示 `5h` 标签；完整 Provider 卡仍展示所有 quota，并把 5h lane 排在前面。通知阈值仍检查所有额度的最大值，避免遗漏 MCP/月度告警。
- `ProviderDetailPopoverController` 以 transient `NSPopover` 锚定最近打开菜单的 `NSStatusBarButton`；详情使用系统明暗外观、完整 metrics/quota、刷新、网页 dashboard、状态页和设置入口，不再创建单独的浮动 `NSPanel`。
- `DashboardHistoryContext` 区分 daily usage、hourly usage、daily estimated spend 和本地 5h quota samples。Codex/DeepSeek 等同时有 tokens/cost 时，上方柱图明确为 `Daily tokens`，下方折线明确为 `Daily cost`，各自独立缩放；只有一种序列时只画一张图，不再重复同一数据。
- 本次反馈修正已通过 Swift 5.6 + macOS 12 arm64 全源码 typecheck、UI/release/provider-auth contract、cost history、z.ai 5h trend、local spend、66-provider catalog audit 和 `git diff --check`。
- 精确末版已分别直接链接 arm64/x86_64 并合成临时包 `/private/tmp/codexbar-zai-popover.ekYC0y/CodexBar Monterey 5h Popover Test.app`；主程序及 bundle 内全部 Mach-O 均为 Universal 2，ad-hoc codesign、macOS 12 compatibility 和 offline smoke 通过。内置 UI runtime smoke 已实际 show/close provider detail popover，并返回 `PASS | snapshots=3 overviewItems=11`。该包仍复用已安装 App 的旧 helper/Sparkle，只适合本机 UI/交互验证，不等同于 CI 正式产物。

### 11.8 v0.10.0 本机构建与发布要求

- 新增 `Scripts/build_local_validation.sh`，把此前手工执行的 Swift 5.6 双架构 UI link、`lipo`、模板 bundle 复制、版本写入、ad-hoc 重签、macOS 12 检查和 offline smoke 固化为可重复入口；可选 `CODEXBAR_LOCAL_RUN_UI_SMOKE=1` 会运行真实菜单和详情 popover smoke。
- `Scripts/install_local.sh` 现在接受任意已验签 App 的绝对路径；替换 `/Applications/CodexBar Monterey.app` 前先把旧 App 移到 `/private/tmp/codexbar-install-backup.*`，复制或验签失败会自动恢复。
- 本地验证包只更新 UI 主程序，helper/Sparkle/Info 基础来自模板，不能作为 release provenance。完整 `v0.10.0` 仍必须经过分支 `build.yml`、main、tag `release.yml` 和 GitHub Release 资产存在性核验。
- `Scripts/build_local_validation.sh` 已从精确工作树生成 `/private/tmp/codexbar-local-validation.hTvb8O/CodexBar Monterey.app`：显示版本 0.10.0、`x86_64 arm64`、ad-hoc codesign、macOS 12/offline smoke 和真实菜单/详情 popover runtime smoke 均通过，后者返回 `PASS | snapshots=3 overviewItems=11`。
- 上述本地包已安装为 `/Applications/CodexBar Monterey.app` 并成功启动（验证时 PID 98661）；被替换的 0.1.0 App 可从 `/private/tmp/codexbar-install-backup.Irp3tx/CodexBar Monterey.app` 恢复。安装包仍继承模板 helper/Sparkle，不能误记为 GitHub Release 资产。
- 用户明确要求发布 `v0.10.0`，本次不下载 GitHub Release 资产。最终 commit、Actions run 和 Release 状态须在完成后补记。

## 12. 2026-08-29 Token 历史、Usage Data 与菜单去重

本节记录从 `main@529493a`（`v0.10.0`）开始的本地工作树改造。用户要求 z.ai 像 Codex 一样显示 30d token，长期保留所有可证明为 token 的数据，在设置中按多个时间范围可视化并导出，同时删除信息重复、固定深色的旧 Dashboard Popover 菜单入口。本轮没有获得 commit、push、tag 或 release 授权。

### 12.1 长期 token 账本与可信度边界

- 新增 `LocalTokenHistoryStore`，默认写入 `~/Library/Application Support/CodexBarMonterey/token-history-v1.json`；目录/文件权限分别为 0700/0600，按 provider + snapshot account hash 隔离。
- 账本按账号、时间桶、来源和模型稳定去重；重叠的滚动响应会更新同一个 bucket，不会重复累计。它不做自动裁剪，因此已保存的小时、天和月历史不会因为 provider API 的滚动窗口消失。
- z.ai 从 live `zaiUsage.modelUsage.xTime + modelDataList[].tokensUsage` 导入逐小时/逐模型 token。官方当前只返回滚动小时数据，首次使用时 30d 指标会明确显示本地覆盖起点；只有积累满 30 天后才是完整 30d 覆盖。
- Codex/Claude 从 typed cost history 导入 daily input/output/cache-read/cache-creation/total token、cost 和 model name 列表；DeepSeek 从 typed daily usage 导入 token/request/cost。其他 provider 只有在 raw payload 含明确命名且带真实日期与 token 字段的 history/daily/hourly 数组时才进入通用回退。
- `LocalQuotaTrendStore` 的 z.ai 5h quota 百分比继续保存在独立文件；不能进入 token 账本，也不能参与 30d token 汇总。
- 无法解码的账本不会被空文件覆盖；设置页会显示持久化错误，优先保留可能可恢复的原文件。
- 为避免数据收集依赖用户当前选中项，每次成功刷新都会主动运行 Codex/Claude 的 dated cost-history enrichment。多账号 provider 因上游 cost 命令没有 account selector，仍继续抑制无法可靠归属的 provider 级数据。

### 12.2 UI、可视化和导出

- z.ai 菜单/dashboard 指标由 Today + 24h 改为 Today + 30d；30d 来自本地去重账本，并在覆盖不足 30 天时显示 `Local coverage since …`。历史图优先使用本地 30d 日聚合，当前模型排名仍来自真实 model usage。
- Settings 侧栏新增 `Usage Data`，支持 All providers 或单账号筛选，以及 24h/7d/30d/90d/1y/All 时间范围。
- Usage Data 展示选定范围总 token、Today、30d、All time、时间序列柱图；来源具备细分时还显示 input/output/cache read/cache creation、模型和 Provider 排名。
- `Export visible CSV…` 导出当前账号/范围的逐 bucket 明细；`Export full JSON…` 导出完整 schema v1 账本，便于用户自行用 pandas、R、Excel 或其他工具可视化。设置页还可直接定位本地原始数据文件。
- 删除 `DashboardPopoverController.swift`、`MenuController` 中的 `Open Dashboard Popover…` 项和动作。跟随系统外观、锚定状态项的单 Provider 详情 popover 以及独立 All Providers 窗口继续保留。

### 12.3 GitHub Actions 重复失败邮件根因

- `.github/workflows/upstream-sync.yml` 每天定时运行。2026-08-28 的 run `33184441504` 成功检查出上游已从本仓库的 `v0.46.0` 更新到 `v0.55.1`，也成功准备/发现 `automated/upstream-codexbar` 分支；失败只发生在 `peter-evans/create-pull-request@v8` 创建 PR 的最后一步。
- GitHub 返回的精确错误是 `GitHub Actions is not permitted to create or approve pull requests`。因为 `main` 仍是 `v0.46.0`，定时任务每天都会重新发现同一差异并再次失败；订阅了 Actions 失败通知的仓库 owner 因此每天收到邮件。
- 正确修复是到 GitHub 仓库 Settings → Actions → General → Workflow permissions，开启 `Allow GitHub Actions to create and approve pull requests`，再 rerun；或者如果不再需要上游跟踪，就禁用该 workflow。仅退订邮件会隐藏症状，不会让自动升级 PR 恢复工作。本轮只诊断，没有授权修改远端仓库设置或关闭 workflow。

### 12.4 新增验证

- `Scripts/token_history_store_regression.swift` 覆盖 z.ai 重叠小时/模型去重、修正 bucket、Today/30d/模型汇总、Codex token components、跨年不裁剪、磁盘重载、CSV/JSON 导出和 0600 权限；已接入 `Scripts/test_cost_history_parser.sh`。
- `CoreBehaviorTests` 新增 z.ai token 账本与 DashboardParser 30d 指标行为测试。
- `Scripts/test_ui_contract.py` 现在约束旧 Dashboard Popover 不得恢复、Usage Data/导出必须存在、token ledger 不得使用 suffix 裁剪，并继续保证 z.ai quota 百分比不冒充 token。
- 全套静态回归已通过：Monterey patcher、smoke/UI/release contracts、typed cost/z.ai quota/local spend/local token history、provider auth、66-provider auth catalog、全部 shell syntax，以及 Swift 5.6/macOS 12 全源码 typecheck。只有项目既存的 AppKit protocol actor warning 与 `@preconcurrency` remark。
- 精确末版由 `Scripts/build_local_validation.sh` 生成 `/private/tmp/codexbar-local-validation.UpyAtt/CodexBar Monterey Local Validation.app`。主程序、helper 与全部 Sparkle Mach-O 均为 `x86_64 arm64`，主程序/helper 最低系统为 macOS 12，deep codesign、offline 65-provider smoke 均通过；真实 AppKit runtime smoke 返回 `PASS | snapshots=3 overviewItems=11`。该包的 helper/Sparkle 仍复制自原安装，只是本机验证/安装包，不是正式 release provenance。
- 使用真实 `SettingsRootView` 与确定性 token fixture 完成了 source-level 浅色/深色视觉检查；两种外观均为 `PASS | viewport=980x680 scrollViews=1`，并人工检查标题、范围选择、摘要、图表、token components、模型/Provider 卡片没有黑底泄漏或可见裁切。证据位于 `/Users/EasyMaker/.codex/visualizations/2026/08/29/01a04c80-fd26-77d2-af63-d660f2c5aeb5/token-history/usage-data-light.png` 和 `usage-data-dark.png`。系统窗口截图因未授予 Screen Recording 权限未重试。
- 末版本地包已通过 `Scripts/install_local.sh` 安装为 `/Applications/CodexBar Monterey.app`；上一版备份在 `/private/tmp/codexbar-install-backup.BZlfmb/CodexBar Monterey.app`。安装后确认版本 0.10.0、bundle ID `com.example.codexbar.monterey`、macOS 12、主程序/helper Universal 2、deep codesign 有效，且源/目标主程序与 Info.plist SHA-256 分别一致。按交付规则未自动重启，结束时没有残留 CodexBarMonterey 进程。
- 本轮仍未获得 commit、push、tag 或 release 授权，因此所有改动保留在工作树中，没有修改远端 workflow 或 GitHub 仓库设置。


## 13. 2026-09-08 Claude 模型归属与原生全部 Provider 弹窗

本轮承接第 12 节未提交工作树，仍在 `main@529493a`，未获 commit/push/tag/release 授权。不要清理或覆盖既有变更；`ENGINE_VERSION` 未修改。

### 13.1 已确认根因与统计边界

- 真实 bundled CLI 的 `cost --provider claude` 扫描 Claude Code 客户端历史，包含 `glm-5.2`、`glm-5.3` 等第三方模型。9 月 3 日、9 月 5 日存在混用，不能按接入日期裁剪。
- 本轮初始诊断样本共 788,060,513 tokens，其中 Claude 模型 281,282,912、GLM 506,777,601。Claude 模型最早日为本地 2026-09-03；这些只是该次采样值，不是长期固定断言。
- CLI 已提供 `daily[].modelBreakdowns[].totalTokens`，旧 `CostModelBreakdown` 却只解码 modelName/cost；旧账本只保存 modelsUsed，因此设置中的模型用量列表为空。
- GLM 原始费用缺失（nil），旧详情图把 nil 映射到零，造成「历史有 token 但费用 0」误导。本地 dollar cost 属于 API 价格估算，不能称作官方账单或订阅额度消耗。

### 13.2 实现与迁移

- `CostHistoryPayload` 解码/编码模型 token 数，只有分模型之和等于日总量时才允许拆分混用日期；单模型旧数据可明确归属，不按名称列表平分混用日。
- Dashboard 的 Claude cost/history 使用 `claudeModelHistory`，排除非 Claude 模型与无法划分的混用日。费用缺失与部分未定价保持 nil；真正返回的零价格仍可显示。详情费用图断开未知点，今日/30d 金额标为 estimated cost。
- `LocalTokenHistoryStore` 保留每日模型明细，Models 列表显示全部模型并支持精确值 tooltip/导出。GLM 等作为 `claude-code-other` / `Claude Code · Other models` 独立来源；无法拆分的旧混用记录作为 `claude-code-unattributed`。不自动归入 z.ai 账号，因为日志模型名无法证明 endpoint/账单账号。
- 第三方/未归属来源可独立筛选，并保留在完整 JSON/CSV 导出；默认跨 provider 汇总及可见范围导出排除它们，避免与 API 来源发生重叠。部分缺失的 token components 不显示为完整汇总。
- 成功刷新时按账号+来源+日期替换旧日桶，避免旧汇总与新拆分重复累计；第一次替换前复制 `token-history-before-model-attribution.json`，备份失败则不执行该次替换。长期历史仍不做时间裁剪。
- `DetailsWindowController` 改为 `.transient` NSPopover，菜单动作待菜单关闭后锚定状态栏 button。`AllProvidersContentView` 使用系统背景/文字、统一卡片与额度条，History 可展开，底部 Refresh/Settings 固定；按屏幕可用高度收缩。账号条目使用 snapshot ID，避免相同 provider 的多账号视图重复 ID。

### 13.3 验证与交付记录

- typed cost、quota、spend、token ledger 与新增 `model_attribution_regression.swift` 已通过；覆盖混用归属、缺失价格、迁移备份、幂等刷新、磁盘重载、模型总和及完整导出。真实账本副本也与 CLI 模型明细逐项核对一致。
- Monterey patcher、offline smoke、UI、release contracts、provider auth 回归已通过。源码由 Swift 5.6 本地 fallback 以 `-O` 编译 arm64/x86_64，不能记为 SwiftPM 6.2 全量测试通过。
- `Scripts/visual_model_attribution.swift` 渲染真实 production views；`bash Scripts/test_visual_model_attribution.sh <output>` 可重现。覆盖 All Providers 620×560 / 620×680、Claude/Codex Usage Data 760×680 的浅色与深色，共 8 张，检查 scroll geometry、模型总量且人工检查文字/卡片/滚动边界。有效证据在 `/private/tmp/codexbar-model-fix-evidence-opaque/`。初次直接渲染设置子视图缺少父容器背景导致透明 PNG，已修正测试宿主背景与 drawing appearance；不要把初次透明图当作 app 的实际外观。
- 构建包：`/private/tmp/codexbar-model-fix-build/CodexBar Monterey Local Validation.app`，版本保持 0.10.0，主程序新构建，helper/Sparkle 复制自已安装模板；Universal 2、macOS 12、deep codesign、65-provider 离线 smoke 通过。这是本地 ad-hoc 验证包，不是 GitHub Release 产物。
- 真实 AppKit runtime smoke 已通过：`PASS | snapshots=4 overviewItems=11`，包含两种 NSPopover 打开/关闭断言。真实 Application Support 账本已按模型修正，Claude 281,282,912 / Other 506,777,601 与诊断明细一致，Claude 两个模型之和等于总量；原账本备份存在且权限 0600。
- 已通过 `replace_macos_app.py --keep-backup` 安装到 `/Applications/CodexBar Monterey.app`；旧 app 备份为 `/Applications/.codex-backup-CodexBar Monterey-fd14c38e076b4c0cb044e376d54f6782.app`。源/安装目标 Info.plist 和主程序 SHA-256 一致，安装 helper 校验完整 bundle fingerprint 为 `23950afdd77b620205961a62bcde40f1218769cf4395e42004faa1ad92e52e7e`。bundle ID `com.example.codexbar.monterey`，版本 0.10.0，build 202609081850，最低 macOS 12。
- 测试应用已自动退出，安装时两次确认没有旧进程；未自动重启已安装 app。所有修改仍留在 main 工作树，未 commit/push/tag/release。

- 2026-09-08 用户随后要求「继续」：复核安装主程序 hash 仍与修复包一致，持久化 Codex/Claude/Other 模型明细与日总量均对齐；已打开 `/Applications/CodexBar Monterey.app`，NSRunningApplication 确认运行路径正确（当次 PID 47998）。此次延续仅做本地启动核对，仍没有 commit/push/tag/release 授权。


## 14. 2026-09-08 已知部分费用与 10d / Today Top model

- 用户发现 Codex 今日估算费用为空，并要求 Top model 分为 10d 和 Today。本轮继续保留既有 main 工作树；没有 commit/push/tag/release 授权。
- 已实际打开官方模型页 `https://developers.openai.com/api/docs/models/gpt-6-astra`，2026-09-08 页面公布标准档每百万 token 输入 $10、缓存输入 $1、输出 $50（长上下文、Fast/Batch/Flex 另有倍率）。未在本项目硬编码价格或修改引擎定价。
- 本机 CLI 当次 Codex 今日返回 `gpt-6-astra` 94,873,949 tokens / $162.680776，以及 `codex-auto-review` 19,966,360 tokens / 未知价格。缺失的是 auto-review 价格，GPT-6 本身已有估算。第 13 节的完整费用 nil 处理隐藏了已知金额，本轮修正呈现方式。
- 新增 `CostEstimateSummary`：完整 `resolvedCost` 与历史曲线继续保留 nil 缺口；今日/30d 卡片单独显示已知价格之和，部分估算前加 `≥`，subtitle/tooltip 列明未定价模型。全未知不显示 0，明确零费用仍可显示；没有根据总 token 数猜测输入/输出价格。
- `CostHistoryPayload.topModel(dayCount:now:calendar:)` 按模型 token 排名；10d 从本地今天零点向前 9 天开始，Today 从本地当天零点开始，排除未来日；同量以模型名排序，无分模型 token 的混用日不猜 winner。`LocalTokenHistoryStore` 为 z.ai 等有日期的模型数据输出同样两个时间窗。
- `ProviderDashboard` 新增 `topModel10Days` / `topModelToday`；单 Provider 详情、全部 Provider 卡片及旧 summary 组件统一显示 `Top model · 10d` 与 `Top model · Today`。单 Provider 把两项放在 Summary 后，便于直接查看。此次诊断样本中 Codex 10d 为 gpt-5.6-sol，Today 为 gpt-6-astra。
- `model_attribution_regression.swift` 增加已知部分/全部未知/完整费用、10d 首尾边界、未来日、本地午夜、同 token 稳定排序、价格不影响排名和 z.ai 账本窗口测试，全部通过。UI/release/offline smoke/provider auth/Monterey patcher contracts 通过。
- Swift 5.6 在给单 Provider metric 的大嵌套 builder 加 tooltip 后出现类型推断耗时；已将其提取为 `ProviderDetailMetricCell`，同时提取 All Provider 的 header/metric 子视图。最终全源码 typecheck 通过，只有原有 AppKit actor warnings / preconcurrency remarks。不要恢复成过大的嵌套表达式。
- 最终本地 Universal 2 构建：`/private/tmp/codexbar-top-model-build-final/CodexBar Monterey Local Validation.app`；`Scripts/build_local_validation.sh` 的 macOS 12 / ad-hoc codesign / 65-provider offline smoke 均通过，helper/Sparkle 继续复用安装模板，不是正式 release provenance。
- `bash Scripts/test_visual_model_attribution.sh /private/tmp/codexbar-top-model-evidence-final` 已通过：生产单 Provider 390×560、All Providers 620×560 / 620×680，均验证浅色/深色，6 张针对性弹窗截图已打开人工检查；同时生成既有 settings 回归图。新 fixture 明确含未定价 auto-review，断言今日卡片 `≥$12.50`、10d=Sol / Today=Astra，且模型明细总量对齐。单 Provider metric 拆分后金额说明与两个排名均可见。
- 真实 CLI JSON 单独通过最终 parser：已知 subtotal $162.680776、未定价 codex-auto-review、10d=Sol、Today=Astra，与独立 Python 按日期/模型汇总一致。
- 最终真实 runtime smoke 返回 `PASS | snapshots=4 overviewItems=11`。已通过 `replace_macos_app.py --keep-backup` 安装到 `/Applications/CodexBar Monterey.app`；源/目标 Info.plist 与主程序 SHA-256 一致，deep codesign 与双架构检查再次通过。版本 0.10.0，build 202609081909，主程序 SHA-256 `0904f52c06b1fbb3269faeec9c5b600eae8dd0235e2ebe9807f46b2b2661bd06`。
- 上一版 app 备份：`/Applications/.codex-backup-CodexBar Monterey-b368e46fca7c4fa9a0957ea65d8f85ba.app`；安装时确认没有旧进程，测试结束自动退出，未自动重启安装版。代码仍留在 main 工作树，没有 commit/push/tag/release。
