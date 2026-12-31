# Gemini 原生桌面应用登录失败排查与解决

> 适用版本：Antigravity Proxy Launcher 3.0.1+，Gemini 桌面应用 `1.159.5.1849`（arm64），macOS 26.3
> 记录日期：2026-12-31
> 一句话结论：**原生 Gemini 的登录换票走的是内嵌 argo（libcurl）网络栈，它默认不读 `HTTPS_PROXY`/`HTTP_PROXY`。必须先在 Gemini 自己的 `sys_preferences.json` 里启用 argo 的代理开关，它才会走系统 HTTP 代理完成登录；不需要 TUN。**

---

## 1. 结论摘要

| 项目 | 结论 |
|---|---|
| 现象 | 浏览器跳转 Google 授权成功、回调也回到 App，但 Gemini 一直卡在登录，最终超时 |
| 根因 | 登录的授权码换 token 由 argo 内嵌 libcurl 发出；argo 的 proxy resolver 默认关闭，直接把连接标成 `DIRECT`，绕过 `HTTPS_PROXY`/`HTTP_PROXY` 和系统代理，直连 `www.googleapis.com:443`，在国内网络下 SYN 超时 |
| 为什么只注入环境变量没用 | `ps eww` 证明变量确实在 Gemini 进程里，但 argo 给 libcurl 显式设置了代理（`DIRECT`），环境变量优先级低于显式设置，所以被忽略 |
| 解决 | Launcher 启动 Gemini 前，往 `~/Library/Application Support/com.google.GeminiMacOS/sys_preferences.json` 合并写入 `EnableProxyResolver: true`、`DirectConnection: false`；不向 Gemini 注入网关环境变量，也不要求网关在线 |
| 生效条件 | macOS **系统 HTTP/HTTPS 代理**指向一个可用的代理（本机为 Clash Verge 系统代理 `127.0.0.1:7897`，`HTTPEnable=1`、`HTTPSEnable=1`）；不需要开 TUN |
| 流量走向（重要） | 启用后 argo 解析到的是**系统代理**，Gemini 的登录、gRPC 聊天和日常流量实际是 `Gemini → 127.0.0.1:7897 → Google`，**不经过**本地网关 `18081`。Launcher 不注入网关环境变量，原生 Gemini 完全不参与网关的模型映射/MITM |

---

## 2. 问题现象

1. Gemini 原生桌面应用（`/Applications/Gemini.app`，bundle id `com.google.GeminiMacOS`）点登录后，浏览器 OAuth 页面正常打开并能完成授权，`googlegemini://auth-complete` 回调成功。
2. 桌面端随后卡住，最终提示登录失败。诊断日志（`~/Library/Caches/com.google.GeminiMacOS/Logs/diagnostic*.log`）里的关键序列：

```text
Exchanging authorization code
Remapped curl code 28 to 86
Failed to exchange auth code. Transport error: 86
DEADLINE_EXCEEDED ... TIMEOUT_EXCEEDED
```

`curl code 28` 是 `CURLE_OPERATION_TIMEDOUT`；从打印 `Exchanging authorization code` 到超时约 6 秒。

3. 这不是浏览器的问题，也不是回调协议的问题：浏览器走系统代理可以正常完成 OAuth，失败只发生在 App 进程内部**用授权码换 token / 刷新 token** 的服务端请求上。

---

## 3. 定位过程与证据

| 步骤 | 做法 | 观察到的结果 | 说明 |
|---|---|---|---|
| 1 | `ps eww -p <Gemini pid>` | 进程环境里确实有 `HTTPS_PROXY=http://127.0.0.1:18081`、`HTTP_PROXY=...`、`NO_PROXY=...`、`SSL_CERT_FILE=...` | 排除"变量没注入进去" |
| 2 | 观察网关日志 `~/.config/antigravity/mitm_proxy.log` | 登录时间窗内没有任何来自 Gemini 的连接 | 变量在，但请求没走 18081 |
| 3 | 用系统 `curl` 带同样变量访问 `https://oauth2.googleapis.com/token`、`https://www.googleapis.com/oauth2/v4/token` | 通过 18081 约 0.9–1 秒返回 HTTP 400（预期业务错误，链路是通的） | 排除网关、CA、NO_PROXY 写错 |
| 4 | 抓 socket（轮询 `lsof`/`netstat` 记日志） | Gemini 进程直接 `SYN_SENT` 到 `www.googleapis.com` 的 A 记录 IP `:443`，没有本地代理连接 | 实锤：token 请求是直连 |
| 5 | 分析 Gemini 可执行文件字符串与反汇编 | 它静态链接了 libcurl + nghttp2 + grpc + Google argo（`JanusLibWrapper`）；argo 自带代理层，默认 `DIRECT` | 解释了为什么环境变量无效 |

补充：早前按"给 Gemini 也注入代理环境变量"的方向接入 Launcher，但**单独注入环境变量不足以覆盖 argo**，这是本次踩坑的核心。最终方案已把 Gemini 的网关环境变量去掉，改为只启用 argo 代理、走系统代理。

---

## 4. 根因细节（argo 逆向要点）

以下基于 `/Applications/Gemini.app/Contents/MacOS/Gemini`（1.159.5.1849）的字符串与 arm64 反汇编，只列与本次修复相关的部分。

### 4.1 argo 的配置目录与文件

- Gemini 启动时由 `JanusLibWrapper` 组装 argo 初始化参数，配置目录由
  `NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask)` + `CFBundleIdentifier`
  拼出，即：

```text
~/Library/Application Support/com.google.GeminiMacOS
```

- argo 从这个目录读取 `sys_preferences.json`（日志字符串 `sys_preferences.json`、`Failed to read user preferences from '...'`）。
- 该文件是普通 JSON 对象，相关键：`TrustedRootCertsFile`、`TrustSystemRootCerts`、`DisableSSLValidation`、`DisableCRLCheck`、`StrictCRLCheck`、`DirectConnection`、`EnableProxyResolver`。

### 4.2 代理开关的判定逻辑

`argo_lib.cc` 的初始化日志是 `ArgoLib::Initialize: SysConfig{...}, Params{...}`。反汇编里启用代理解析器的条件等价于：

```text
if (SysConfig.DirectConnection == true)       不启用
else if (Params.enable_proxy_resolver)        启用
else if (SysConfig.EnableProxyResolver)        启用
else                                          不启用
```

启用时打印 `Enabling proxy resolver`，并创建 argo 自己的代理 resolver。实测日志：

```text
# 写入 sys_preferences.json 之前
ArgoLib::Initialize: SysConfig{release_channel=PROD}, Params{}
# 写入 {"EnableProxyResolver": true} 之后
ArgoLib::Initialize: SysConfig{release_channel=PROD, enable_proxy_resolver=1}, Params{}
Enabling proxy resolver
```

这也解释了为什么改 Phenotype 实验、只看环境变量、或者改启动参数都走不通：**开关在 argo 自己的 sys_preferences 里**，并且 `DirectConnection` 为真时会一票否决。

### 4.3 启用之后走哪个代理

- argo 的 resolver 读取的是 **macOS 系统代理设置**（`CFNetworkCopySystemProxySettings` / `proxy_mac.mm`，支持在日志里看到 `Proxy type resolved to ...`），不是环境变量。
- 本机 Clash Verge 已开启系统代理（mixed-port `7897`）：

```text
scutil --proxy
  HTTPEnable  : 1      HTTPProxy  : 127.0.0.1   HTTPPort  : 7897
  HTTPSEnable : 1      HTTPSProxy : 127.0.0.1   HTTPSPort : 7897
  SOCKSEnable : 1      SOCKSProxy : 127.0.0.1   SOCKSPort : 7897
```

- 登录成功那次的日志（2026-12-31 10:37:22–10:37:37）：

```text
[proxy.cc :165] Proxy type resolved to FIXED
[proxy.cc :167] Proxy "[REDACTED]" with exceptions "[REDACTED]"
[oauth_credential.cc :389] Received refresh token for 'user2', fst=1
[oauth_credential.cc :720] Refreshing access token
[unauthenticated_transport.cc :157] Request ...: 200 ... transport: 1
[oauth_credential.cc :412] Received access token for 'user2', fst=1 ...
[account_manager.cc :562] Active account set to 'user2'
[account_manager.cc :507] Wrote updated account config file
[oauth_credential.cc :981] Exchanged sign-in cookies, expires in ...
[AuthCoordinator.swift ...] AuthCoordinator: User status fetched on auth success
```

- 同一时刻 Gemini 进程的 socket 是 `127.0.0.1:* -> 127.0.0.1:7897`，网关日志 `10:37:15–10:37:39` 没有任何 `CONNECT` 记录。
- 登录成功后 Gemini 目录出现 `account_config`，`Data/` 被更新。

### 4.4 为什么不需要 TUN

故障的本质是"argo 直连 Google 被墙"，不是"某个域名必须写进路由表"。只要让 argo 愿意走**已有的系统 HTTP 代理**（Clash 的 `7897`）就够了；Clash 的 HTTP 代理端口能正常到达 Google，登录即通。TUN 只是另一条把流量强行接管进 Clash 的路，本方案完全绕开了它。

---

## 5. 最终方案

### 5.1 Launcher 侧改动

1. `TargetApp` 新增 `gemini` 目标（bundle id `com.google.GeminiMacOS`，路径 `/Applications/Gemini.app`，helper `com.google.GeminiMacOS.launcher`），`environmentVariables` 为空：不再注入 `HTTPS_PROXY`/`HTTP_PROXY=http://127.0.0.1:18081`（argo 不读它们，原生 Gemini 也不参与模型路由）。

2. `LaunchService.launchOriginalAppWithGatewayEnvironment` 在启动前调用 `prepareGeminiArgoPreferences()`（仅 `.gemini` 生效）：
   - 目标文件：`~/Library/Application Support/com.google.GeminiMacOS/sys_preferences.json`
   - 读取已有 JSON 对象并合并，保留其它字段，写入：

```json
{
  "DirectConnection": false,
  "EnableProxyResolver": true
}
```

   - 使用 `.atomic` 原子写入；目录不存在则创建。
   - 若已有文件存在、非空、但不是 JSON 对象，**不覆盖**，只记警告日志（避免破坏用户其它配置）。
   - 写入失败不阻塞启动，但在 Launcher 日志里记录原因（`Gemini argo 代理配置写入失败：...`）。

3. Gemini 启动时**跳过网关健康检查**、**不注入** `HTTPS_PROXY`/`HTTP_PROXY`/`NO_PROXY`/`SSL_CERT_FILE`/`NODE_EXTRA_CA_CERTS`，沿用系统环境；`18081` 不在 Gemini 的启动链路上。启动提示改为"Gemini 已启用 argo 代理解析，走系统代理（不依赖本地网关）"。

### 5.2 前置条件：Clash 系统代理必须是开着的

- Clash Verge 里打开"系统代理"（`enable_system_proxy: true`）即可，**不要开 TUN**。
- 可用 `scutil --proxy | grep -E "HTTPEnable|HTTPPort|HTTPSEnable|HTTPSPort"` 确认系统代理已启用并记下端口（本机是 `7897`）。
- 系统代理关闭时，argo 即使启用了 resolver 也解析不到可用代理，仍会失败。

### 5.3 生效时机

- `sys_preferences.json` 只在 Gemini 进程启动时读取一次，所以必须**退出 Gemini 后从 Launcher 重新启动**。
- 同一 bundle 已有实例在运行时，Launcher 会拒绝启动并提示先关闭，这是既有行为。
- 配置是持久化的：Launcher 每次启动 Gemini 都会合并写入，Gemini 自身不会删改它（登录后只会新增 `account_config`、更新 `Data/`）。

---

## 6. 验证方法（排障清单）

```bash
# 1) 配置是否就位
cat "$HOME/Library/Application Support/com.google.GeminiMacOS/sys_preferences.json"

# 2) 系统代理是否开启（应看到 HTTPEnable/HTTPSEnable = 1）
scutil --proxy | grep -E "HTTPEnable|HTTPPort|HTTPProxy|HTTPSEnable|HTTPSPort|HTTPSProxy"

# 3) 取最新诊断日志，确认 argo 开关生效
L=$(ls -t ~/Library/Caches/com.google.GeminiMacOS/Logs/diagnostic*.log | head -1)
grep -nE "SysConfig|Enabling proxy resolver|Proxy type resolved|Received refresh token|Received access token|Exchanged sign-in cookies|User status fetched on auth success|OAuth flow failed" "$L"

# 4) 登录过程中 Gemini 应连的是系统代理端口（本机 7897），而不是直连 Google 或网关 18081
PID=$(pgrep -f "^/Applications/Gemini.app/Contents/MacOS/Gemini" | head -1)
lsof -nP -a -p "$PID" -i | grep -E "7897|18081"
```

正常应看到：

| 检查项 | 期望 |
|---|---|
| 启动日志 | `SysConfig{... enable_proxy_resolver=1}` 且 `Enabling proxy resolver` |
| 点登录后 | `Proxy type resolved to FIXED`（本机系统代理场景） |
| 换票 | `Received refresh token` / `Received access token`，HTTP 200 |
| 收尾 | `Exchanged sign-in cookies`、`User status fetched on auth success`，界面进入已登录 |
| socket | Gemini 连接 `127.0.0.1:7897`，无到 Google 公网 IP 的 `SYN_SENT` |

### 登录正常但发消息没反应（gRPC 长连接卡死）

2026-12-31 实测到一次独立故障：冷启动登录已成功，但发消息一直没回复，所有 RPC 报 `domain=com.google.iRPC.Error code=4`（30 秒超时）。日志里 `Network status changed, resetting proxy to UNKNOWN` 之后，旧的 gRPC-2 长连接变成"半死"状态。

证据：

- 旧进程有一条到 `robinfrontend-pa.googleapis.com` 的 gRPC 连接：Clash 里显示 Gemini 进程 `CONNECT 142.251.155.1:443`（10:47:38 建立）
- 该连接上传量持续增加（36KB → 38KB），下载量一直停在 6.6KB；之后所有 RPC 超时
- 同一时段 `diagnostic*.log` 里有多次 `proxy.cc :97 Network status changed, resetting proxy to UNKNOWN`（10:50:02–03）
- `curl -x http://127.0.0.1:7897 https://robinfrontend-pa.googleapis.com/` 返回 HTTP 404（TLS 正常，说明代理和域名本身没问题，是旧连接卡死）

处理：完全退出并重开 Gemini。重启后新建的 gRPC 连接换到另一个 IP（`142.251.150.1`），下载量恢复增长（约 200KB），`ListConversations` 等 RPC 正常完成；发消息流式响应 `RECV#1..#25` 约 3.9 秒完成，日志中 `code=4` 数量为 0。这是 Gemini 自身长连接健康检测的问题，与 Launcher 的代理配置无关；若再遇到，重开 Gemini 即可。

### 常见失败分支

| 日志/现象 | 原因 | 处理 |
|---|---|---|
| `SysConfig{release_channel=PROD}, Params{}`，没有 `Enabling proxy resolver` | `sys_preferences.json` 未写入/路径不对，或 `DirectConnection` 为 true | 检查文件位置与内容，删除 `DirectConnection: true` 或设 false 后重启 Gemini |
| `Enabling proxy resolver` 有，但仍直连超时 | 系统代理未开启，或系统代理指向的端口不可用 | 打开 Clash 系统代理（不用 TUN），用 `scutil --proxy` 确认端口；`curl -x http://127.0.0.1:<port> -I https://www.googleapis.com` 验证 |
| 仍报 `curl code 28` | 可能仍在直连（resolver 没生效或被旧进程沿用） | 确认完全退出 Gemini（`pgrep -f /Applications/Gemini.app/Contents/MacOS/Gemini`）后由 Launcher 重开，再看日志第 1、2 项 |
| 登录成功后仍想核对 | 登录态在 `account_config` + `Data/`；token 刷新间隔约 50 分钟，仍有流量走系统代理即可 | 看 `lsof` 是否有到 `7897` 的连接 |
| 登录成功、能看历史会话，但发消息无回复，日志大量 `com.google.iRPC.Error code=4` / `ListConversations timed out` | `robinfrontend-pa.googleapis.com` 的 gRPC-2 长连接卡死（常见于网络状态切换后）；Clash 里该连接只有上传增长、下载不涨 | 完全退出 Gemini 再重开，让 GRPC2 重新建连；新连接应出现新的目标 IP 且下载量增长 |

---

## 7. 边界与维护注意事项

1. **不要用网关日志判断 Gemini 是否登录成功**：本方案下 argo 不走 `18081`，网关看不到 Gemini 的登录流量是正常的。
2. **原生 Gemini 不走模型路由**：argo 流量出口是系统代理（Clash `7897`）；网关的模型映射、翻译、MITM 对它不生效。若未来要求原生 Gemini 也强制进 `18081`，需要改变系统代理或另做 argo 层代理注入，那是另一个需求，不在本方案内。
3. **不依赖 TUN**：Clash 保持系统代理模式即可；`verge.yaml` 中 `enable_tun_mode` 保持关闭。
4. **版本敏感**：本结论在 Gemini `1.159.5.1849` 验证。Gemini 自动更新后若登录再次卡住，先按第 6 节看新版本日志里是否还有 `Enabling proxy resolver` / `Proxy type resolved to`；若键名或路径变化，需要按新版本二进制重新确认 `sys_preferences.json` 的键。
5. **配置合并安全**：Launcher 只合并设置两个键，不删除已有字段；对非 JSON 对象的已有文件不覆盖并告警。若文件损坏导致无法解析，可先备份再删除该文件，由 Launcher 重新生成。
6. **不修改 Gemini.app 本体**：所有改动都在用户配置目录和 Launcher 内，不改签名、不注入 dylib。

---

## 8. 本次相关改动清单

| 位置 | 改动 |
|---|---|
| `launcher/Sources/Models/TargetApp.swift` | 新增 `.gemini` 目标：bundle id、默认路径、helper bundle id、图标与显示名；`environmentVariables` 为空（不注入网关 env） |
| `launcher/Sources/Models/ProxyDeliveryMode.swift` | `.gemini` 支持免修复直启 |
| `launcher/Sources/Utilities/FileSystemPaths.swift` | `.gemini` 用户配置根目录指向 `~/Library/Application Support/com.google.GeminiMacOS` |
| `launcher/Sources/Services/ProxyConfigService.swift` | `.gemini` 的旧配置路径与其它 CLI 目标一致 |
| `launcher/Sources/Views/HomeView.swift` | `.gemini` 的免修复直启说明文案 |
| `launcher/Sources/Services/LaunchService.swift` | 新增 `prepareGeminiArgoPreferences()` 并在启动前调用；`.gemini` 跳过网关健康检查、不注入网关环境变量，启动提示改为走系统代理（见 5.1） |
| `README.md` | 支持矩阵新增 Gemini 桌面应用一行（注明只写 sys_preferences、不注入 env、不依赖/不经过网关） |
| 用户目录 `~/Library/Application Support/com.google.GeminiMacOS/sys_preferences.json` | 运行时由 Launcher 写入 `EnableProxyResolver: true`、`DirectConnection: false` |

> 另：排查过程中还修复了网关 `tools/mitm_proxy/handler/passthrough_retry.go` 的一个独立问题——控制 RPC 的响应体未读完就取消 attempt context，导致偶发 502 `context canceled`。它不是 Gemini 登录失败的原因（Gemini 登录请求根本没到网关），两者不要混淆。
