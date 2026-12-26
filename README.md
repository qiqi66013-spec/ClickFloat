# 声声柒代理（SSQ）

一个 KernelSU 模块：开机后以 root 运行 [mihomo](https://github.com/MetaCubeX/mihomo)，提供本地 SOCKS5 代理，以及按应用分流的 TUN 代理。

- 当前版本：v5.9.10
- 适用环境：KernelSU + arm64-v8a 设备
- 模块 ID：`tgproxy`
- 许可证：[GPL-3.0-only](LICENSE)
- 频道：[t.me/SSQDL](https://t.me/SSQDL)
- 在线说明与教程：[qiqi66013-spec.github.io/ClickFloat](https://qiqi66013-spec.github.io/ClickFloat/)

> 本模块不提供订阅、节点或网络服务，需要你自行准备订阅链接。请遵守所在地区的法律法规。

## 配套模块：SSQ热安装

单独发布在 [SSQ-HotInstall 仓库](https://github.com/qiqi66013-spec/SSQ-HotInstall)（Releases：[hotinstall-v2.8.1](https://github.com/qiqi66013-spec/SSQ-HotInstall/releases/tag/hotinstall-v2.8.1)），本仓库 `hotinstall/` 保留镜像源码。

安装后会在后台自动监视 `/data/adb/modules_update`，新装或更新的 KernelSU 模块数秒内自动应用，无需重启；自带 WebUI，可查看状态和日志、立即应用、管理跳过列表、开关自动模式和自动重启 Zygote。v1.4 新增更新前自动快照、一键回滚、快照保留策略与加锁、服务启动超时自动回滚、开机失败兜底、关键模块保护、快照对比、导出导入、错误日志与存储管理；v1.5 收纳 WebUI 分区与模块卡片，底部新增「加入频道」「版本更新」入口；v1.6 WebUI 纯黑背景并精简底部提示文字；v1.7 新增免重启热卸载模块；v1.8 新增全部重新生效；v1.9/1.9.1 新增神仙救砖；v2.0–v2.4 的更新见 CHANGELOG；v2.5 WebUI 改为 SSQ 普通版 5.9.5 同款界面，新增「版本自动更新」开关与检查更新，并修复服务启动检查误判、验证记录跨重启残留、锁冲突、属性覆盖与快照对比显示等问题；v2.6 守护进程省电优化；v2.7 精简 WebUI 与清理策略、优化轮询耗时并修复锁冲突/回滚快照保护/服务校验竞态/开机兜底/残留清理等问题；v2.8.1 修复热重载/LSPosed 状态误显示；v2.8 内置 meta-overlayfs 热重载元模块，自动安装 LSPosed 模块 APK 并按目标应用配置强停重开，UI 重新排版并新增热重载与 LSPosed 设置区。详细说明见 [hotinstall/README.md](hotinstall/README.md)。

## 功能

- **本地 SOCKS5 代理**：监听 `127.0.0.1:7890`，Telegram 等应用可手动启用；WebUI 支持一键「注入 Telegram」。
- **按应用分流**：在「代理应用」里勾选应用，只有勾选的应用通过 root TUN 走代理，其余应用直连。
- **自动热修**：打开 WebUI 或后台定时检查官网 `hotfix.json` 补丁清单，校验 SHA-256 后只替换白名单内的脚本/页面，失败自动回滚，不改模块版本号。
- **订阅管理**：可保存多个订阅链接，支持添加 / 使用 / 删除（当前使用中的订阅也可以删除，删除后代理停止）；添加、保存或更新订阅成功后自动刷新订阅与节点并立即显示，每 6 小时自动更新。订阅请求可切换 User-Agent，保留已下载缓存，拉取失败时会显示 403 等错误提示。
- **节点管理**：节点列表默认收起，点「展开」查看；点「测速」测当前分组的全部节点并显示延迟；点节点即可切换，默认自动选择。
- **状态显示**：只有当前节点实际连接成功时才显示「代理在线」。
- **开机自启**：重启后等待网络可用再启动代理；订阅还没拉到节点时自动重试。
- **后台巡检**：开机后连续两次实际连接检测，两次都失败就自动重启代理；之后每 2 分钟巡检一次，连续两次失败也会自动重启。
- **WebUI 本地提供**：由 KernelSU 管理器本地托管，代理异常时也能打开操作。
- **TikTok 切换运营商**：主页日志上方按钮，可选 40 个国家/运营商（美国 AT&T、英国 Vodafone、日本 NTT Docomo 等）；写入对应地区/语言/SIM 运营商属性并重启 TikTok，不再修改系统时区；如果当前时间不对，可在切换界面点「恢复北京时间」。需要保持 SSQ 代理在线并选择对应地区节点。
- **机场地址**：主页日志上方按钮，右侧标注「2元一月速度杠杠的」，点击用浏览器打开。
- **切换网络自动重启代理**：设置页开关；Wi-Fi / 移动数据切换后自动重启 mihomo。
- **热点共享代理**：设置页开关；开启后 mihomo 在局域网监听 7890，连接本机热点的设备把 HTTP/SOCKS5 代理设为「热点网关地址:7890」即可。
- **重装自动清理**：每次安装、升级或切换普通版/eBPF 版后自动清理旧版残留缓存、日志与旧模块文件，保留订阅、应用名单、分流规则与全部设置，无需按钮；切换时同时停止旧内核。
- **一键修复问题**：检测到模块/接口/配置/订阅缓存异常时按钮变红，点击自动从底层清理残留、重建配置、重启内核并重拉节点；无问题或修复完成后恢复绿色。
- **设置页**：底部「代理 / 设置」两个标签；「代理应用」「加入频道」「版本更新」和上面的网络开关都在同一张「设置」卡片里。

## 安装

1. 在 [Releases](https://github.com/qiqi66013-spec/ClickFloat/releases) 下载最新的 `SSQ-*.zip`。
2. 在 KernelSU 管理器中安装（模块 → 从本地安装），然后重启手机。
3. 打开 KernelSU 管理器 → 模块 → SSQ → WebUI。
4. 在「订阅管理」中添加订阅链接并保存。
5. 需要 Telegram 走代理时点「注入 Telegram」；需要按应用分流时，在底部「设置」页 →「代理应用」里勾选应用，再点「应用」。

> **v2.5 起模块不再内置任何订阅链接。** 首次安装或升级后请自行添加订阅。
> 升级时会按 SHA-256 识别并移除旧版本内置的那一条订阅链接，你自己另外添加的订阅会保留。旧版本的 zip 中仍然带有链接，请不要转发。

## WebUI 使用说明

> **订阅 403 / token is error**：如果日志里出现 `403 Forbidden`、`token is error`，通常表示订阅链接本身已过期、被重置或流量用完，需要到机场后台重新复制订阅链接。模块里的 User-Agent 切换只处理“机场按客户端 UA 拒绝”的情况；链接 token 失效时必须换新链接。

### 订阅管理

- 可以保存多个订阅链接；点「使用」切换，点「删除」移除。
- 当前正在使用的订阅也可以删除；删除当前订阅会清空当前链接、停止代理并移除缓存。
- 保存后会重新生成配置并重启代理，立即生效。
- 订阅由内核每 6 小时自动更新，也可以点「更新订阅」立即拉取。

### 节点

- 节点列表默认收起，点「展开」查看。
- 点「测速」测试当前分组的全部节点，节点右侧显示延迟（ms），失效显示「超时」。
- 点节点即可切换，默认自动选择。

### 注入 Telegram

标题右侧的「注入 Telegram」按钮会把 `127.0.0.1:7890` 注入 Telegram 并打开 Telegram，同时检测当前节点是否连得通。

### 代理应用

- 在底部「设置」页里点「代理应用」，每个应用后面有「直连 / 代理 / 规则」三个按钮，点一下立即保存并热重载生效（约 0.3 秒），不需要再点「保存并应用」，也不用重启应用或重连代理。
- 「已选应用」里给应用切换「直连 / 代理 / 规则」、以及「全部取消」同样立即生效。
- 应用分为「用户应用 / 系统应用」两组；「已选应用」可查看当前勾选列表，每个已选应用后可单独点「取消」，立即保存并重启 TUN，不需要再点「应用」。
- 未勾选的应用直连；全部取消并应用即可关闭 TUN 分流。
- KernelSU 管理器和 DSH 已自动从列表中隐藏。
- 这是 TUN 模式，**不要和 MinClash Root 之类的其他 TUN 模块同时启用**。

## 注意事项

- 仅支持 **arm64-v8a** 设备；需要 **KernelSU Root**。
- 不要同时运行 DSH 里的 `tgproxy.sh`、旧版「TG 代理」App 或其他占用 `7890` 端口的程序，否则会互相抢占端口。
- 如果开启某个应用的代理后该应用或网络异常，重新打开「代理应用」，取消勾选再点「应用」即可恢复。
- 订阅链接里可能包含 token，请勿把 `/data/adb/tgproxy/sub_url.txt` 发给别人。
- 不同机型和系统的 TUN/网络行为可能存在差异；如果遇到问题，先查看下面的日志文件。
- 本项目只提供代理内核的封装与 WebUI，不提供任何网络服务；使用本模块产生的任何网络行为由使用者自行负责。

## 文件位置

| 路径 | 说明 |
| --- | --- |
| `/data/adb/tgproxy/sub_url.txt` | 当前订阅链接 |
| `/data/adb/tgproxy/sub_list.txt` | 保存的订阅列表 |
| `/data/adb/tgproxy/sub_ua.txt` | 订阅请求 User-Agent |
| `/data/adb/tgproxy/hotspot` | 热点共享开关（1 开启） |
| `/data/adb/tgproxy/net_auto_restart` | 切换网络自动重启开关（0 关闭，默认开启） |
| `/data/adb/tgproxy/tun_apps.txt` | 勾选走代理的应用包名 |
| `/data/adb/tgproxy/tiktok.props` | 当前 TikTok 运营商属性 |
| `/data/adb/tgproxy/tiktok.country` | 当前 TikTok 国家代码 |
| `/data/adb/tgproxy/config.yaml` | 当前生成的配置 |
| `/data/adb/tgproxy/core.log` | 内核日志 |
| `/sdcard/Download/DSH-Go/tgproxy-status.txt` | 每次启动时的状态快照 |

## 停用与卸载

- 停用：在 KernelSU 里禁用该模块并重启。
- 卸载：在 KernelSU 里卸载模块；`uninstall.sh` 会清理数据和进程。

## 更新

新版本发布在 GitHub Releases。WebUI 的「版本更新」按钮现在直接打开官网：https://qiqi66013-spec.github.io/ClickFloat/

## 从源码打包

仓库根目录即模块文件。`README.md`、`module.yaml`、`LICENSE`、`THIRD-PARTY-NOTICES.md`、`.gitignore` 是仓库资料，打包模块时可以排除；其余模块文件按原目录结构压缩即可。

## 许可证与第三方组件

- 本仓库代码以 **GPL-3.0-only** 许可发布，见 [LICENSE](LICENSE)。
- 模块内置的 `bin/mihomo` 是 [mihomo](https://github.com/MetaCubeX/mihomo) 的 arm64 构建产物，按 GPL-3.0 分发。本模块以独立进程方式调用 mihomo，不修改其源码。详见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

## 作者

声声柒 · 频道：[t.me/SSQDL](https://t.me/SSQDL)

## 仓库说明

仓库根目录中的 `build.gradle` 和 `ClickFloat_Android源码.zip` 是作者早期的「悬浮连点器」项目文件，与本模块无关，保留原样。
