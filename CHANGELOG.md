## v5.9.10 热修 patch 38

- 恢复外观入口显示：取消 p37 对「背景图片 / 卡片颜色 / 按钮颜色 / 透明度」整行以及颜色选择弹窗、透明度弹窗（透明度/模糊/悬浮力度滑条）的隐藏，界面回到 p36 之前的样子。
- 仅修改 webroot/index.html，reload=0 不重启内核；两版同步，热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 37

- 回退 p36 的全扁平化（恢复原有渐变/阴影观感，画面变化最小；毛玻璃仍保持关闭）。
- 删掉没用的外观特效入口：「背景图片 / 卡片颜色 / 按钮颜色 / 透明度」整行隐藏，颜色选择弹窗与透明度弹窗（透明度/模糊/悬浮力度等滑条）一并隐藏。
- 仅修改 webroot/index.html，reload=0 不重启内核；两版同步，热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 36

- 删除全部视觉特效：去掉渐变背景（卡片/按钮/弹窗的 linear-gradient / radial-gradient）、所有 box-shadow / text-shadow、filter 模糊、动画与过渡；背景层 wallpaper / #bgLayer 隐藏。
- 外观特效入口一并移除：隐藏「背景图片 / 卡片颜色 / 按钮颜色 / 透明度」按钮与透明度弹窗，applyThemeState 置空（不再写内联背景图/透明度变量）。
- 仅修改 webroot/index.html，reload=0 不重启内核；两版同步，热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 35

- 缓解打开 WebUI 卡顿：首屏只发必要 root 命令，`event-watch-start`、`post-update-cleanup`、`loadLanInfo`、`requestHotfixAuto` 分别延后 0.6–2.4 秒错峰执行，避免打开瞬间把 ksu.exec 串行队列塞满导致点按钮没反应。
- 「检查更新」轮询由 20 次 x 500ms 改为 8 次 x 900ms，并推迟到 2.6 秒后再发起；首屏连接状态检测由 50ms 推迟到 1.5 秒。
- 仅修改 webroot/index.html，reload=0 不重启内核；两版同步，热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 34

- 修复界面卡顿：patch 11 的 `html #app *{backdrop-filter:none!important}` 优先级低于后面的 `#app .card{blur(28px)!important}`、`#app .modal-card{blur(6px)!important}`、`#app .pill{blur(20px)!important}`，卡片、弹窗、气泡仍在对整屏做 backdrop 模糊；p34 用更高优先级选择器（3 个 id）强制关闭全部 backdrop-filter（含伪元素），并收掉卡片大阴影。
- 仅修改 webroot/index.html，reload=0 不重启内核；两版同步，热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 33

- 清理白名单加入规则设置：rule_direct.txt、rule_proxy.txt、rule_reject.txt、rule_cn_direct、dns_safe 与已有订阅／代理应用设置一起保留；热更新、热修、重装、卸载都不再清掉「规则设置」里保存的自定义直连／代理／拒绝域名与两个开关。
- cleanup-data.sh 的安装／卸载保留列表同步更新，.cleanup_rev 升到 31（webui.sh post-update-cleanup 按 31 判断），两版同步。
- 仅修改 cleanup-data.sh 与 webui.sh，reload=0，不重启内核；热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 32

- 修复「规则设置」输入域名后点「保存并应用」卡顿：后端 set-rules / set-rule-switch 写完规则文件立刻返回，重建配置 + 内核热重载交给后台 apply-rules-async（与「代理应用」保存同一模式），前端不再同步等 rebuild + reload。
- 规则写入 rule_write_list 改为整文件 tr+awk 一趟规范化与校验（去空白、去 +./*./ 前缀与尾部点、非法字符仍报 invalid 且整体不落盘），不再逐行 fork tr/sed，规则多时也快。
- 前端保存/开关后先显示「正在应用…」，再轮询 rules-apply-result：成功显示「已生效」，失败提示后台重试中。
- 仅修改 webui.sh 与 webroot/index.html，reload=0，不重启内核；两版同步，热修包为累计脚本全量覆盖。

## v5.9.10 热修 patch 31

- 修复点开「运行日志」卡顿：get-events 不再对 core.log 做多轮全量 tail/grep/awk，改为仅取最近日志切片并单趟 awk 解析；状态读取减少子进程。
- 前端打开日志弹窗立即显示加载态，再延迟执行 get-events；日志列表改用 DocumentFragment 一次插入并最多显示最近 400 条，关闭弹窗会丢弃过期读取结果。
- 仅修改 webui.sh 与 webroot/index.html，reload=0，两版同步，包含累计热修脚本全量覆盖。

## v5.9.10 热修 patch 30

- 每次热更新 / 自动更新 / 安装重装 / 卸载都彻底清理旧模块残留，模块文件与运行状态恢复首次安装般干净；只保留订阅配置和“代理应用”设置（订阅地址/列表/名称/UA，tun_apps、app_proxy、app_direct、rule_apps），其他旧设置、配置、缓存、日志、备份、临时文件、旧锁/pid/状态全部清除。
- 模块目录每次按当前渠道白名单清理：删除旧页面备份（index.html.p*bak）、错版内核/规则、未知旧文件、空目录与失效软链；卸载脚本自动更新。
- 数据目录：安装/重装保留上述设置并清空其他；热更新保留上述设置+热修账本/运行锁后清空其他并重启服务，重新生成 config、拉取订阅；卸载保留上述设置并清空其他数据、进程与模块残留。
- 修复 p30 回归：service.sh 启动调用的 service-ctl cleanup 现在只停后台进程，不再误删 hotfix_state/hotfix_result；卸载改用 stop-all 停全部进程并清数据；旧订阅清理并入 cleanup-data 且不再写 .legacy_sub_cleaned 残留；清理版本标记移入模块目录，数据目录只保留订阅、代理应用设置与必要热修账本/运行状态。
- 两版同步，改动 cleanup-data.sh、service-ctl.sh、uninstall.sh、service.sh、legacy-clean.sh、webui.sh、webroot/index.html。

## v5.9.10 热修 patch 29

- 去掉 WebUI 设置里的「切换版本」按钮，普通版 / eBPF 版不再显示或触发版本切换入口。
- 后端 request-switch-edition / do-switch-edition 已禁用：直接返回“版本切换功能已移除”，不会创建切换标记、下载或覆盖模块；其他更新（热修、自动更新、代理开关）不受影响；普通版保留 p28 的 TUN PATCH 修复。
- 仅修改 webui.sh 与 webroot/index.html，reload=0，不重启内核。两版同步。

## v5.9.10 热修 patch 28

- 修复「保存应用规则后断网」：保存/切换应用名单只改 TUN 的 include-package，原来走整份 PUT /configs?force=true 热重载，会把代理组全部重建，「♻️ 自动选择」url-test 组掉回列表第一个节点（当前是不可用的英国-AI），十几秒后健康检查才切回可用节点。
- 改为：保存应用名单（set-app-modes / save-app-modes / remove-app-now）重建 config 后先用 PATCH /configs 只更新 tun（include-package），只重建 TUN listener，不重建代理组、不重置当前节点选择；PATCH 失败才回退原来的整份热重载 / 后台重试。
- 仅修改 webui.sh（普通版，mihomo 内核）；eBPF 版（sing-box）无此 API，沿用原逻辑不改，热修补丁只发普通版 p28。

## v5.9.10 热修 patch 27

- 把「重启代理」按钮改为代理打开/关闭开关：运行中显示「关闭代理」，点击后停止内核并保持停止；已关闭显示「打开代理」，点击后重新启动代理。
- 新增 proxy-status / start-now / stop-now 命令和持久标记 proxy_enabled；关闭后 service 循环不再自动拉起 mihomo/sing-box，watchdog 也不会误重启，配置保存/应用不会偷偷恢复内核；打开后服务循环自动启动内核。
- 关闭代理时运行日志记录“代理关闭”，打开后记录内核重启/代理重启；cleanup-data 保留 proxy_enabled，切换版本/重装后保持开关状态。仅改 webui.sh、webroot/index.html、service.sh、cleanup-data.sh，两版同步。

## v5.9.10 热修 patch 26

- 修复切换到 eBPF 版后功能异常：do-switch-edition 下载发行包会覆盖 webui/build-config/apply-watch/service 等文件，且 cleanup-data 保留 hotfix_state，导致热修误判“已是最新”不再补回，切到 eBPF 后丢失全部累计修复。
- p26：切版落地发行包后清除 hotfix_state/hotfix_result，立即调用 hotfix_run force 套用目标渠道 p26 全量覆盖包（webui.sh、webroot/index.html、service.sh、service-ctl.sh、build-config.sh、apply-watch.sh、cleanup-data.sh），成功后再重启目标服务；失败则写入 .hotfix_pending 并重启，页面/守护会自动补装。
- p26：cleanup-data.sh 不再保留 hotfix_state，重装/升级/切版后热修状态会正确归零；不改订阅、规则与设置，仅修切版流程，两版同步。

## v5.9.10 热修 patch 25

- 修复运行日志窗口“没有记录日志”：之前 get-events 只在内核日志里筛错误/启动等少数事件，正常 TCP/UDP 访问记录被过滤掉，清空日志后窗口只剩状态卡。
- get-events 新增解析 core.log 中的访问记录（mihomo 的 `[TCP]/[UDP] ... --> 域名 ... match 规则 using 节点`，兼容 sing-box 带时间戳的 inbound/outbound 行），显示为“连接记录：来源 → 目标；规则 X；节点 Y”。
- 仍只读取 .log_clear_base 基线之后的新记录，清空日志后旧记录不回弹；仅修改 webui.sh 与 webroot/index.html，两版同步。

## v5.9.10 热修 patch 24

- 修复每次进入页面“检查更新”卡顿：进入页面会触发自动更新/热修/版本检查，原先 apply-watch 同步执行 do-auto-update / check-update，且 fetch_latest_ver、hf_fetch 先走本地代理隧道（proxy_fetch），代理节点异常时 ssl_client 最长挂 120 秒，阻塞整个 apply-watch 循环，页面只能持续轮询 get-auto-update / get-update-check，出现明显卡顿。
- 元数据（latest.json、hotfix.json/热修包）改为直连 wget 优先（实测约 0.7 秒），失败再走代理/隧道并全部加 5–8 秒超时；check-update / do-auto-update 命令自身改为后台子进程立即返回，不再阻塞 apply-watch。
- 页面启动时不重复跑普通检查：自动更新开启时只走自动更新检查，关闭时只做版本红点检查；检查延后 1.2 秒启动、热修检查延后 2.2 秒启动，自动更新结果轮询前 20 次缩短为 1 秒；更新锁记录 PID，进程不存在自动清理。
- 不改网络分流/内核/服务，不重启内核与服务；仅修改 webui.sh 与 webroot/index.html，两版同步。

## v5.9.10 热修 patch 23

- 修复运行日志窗口“清空日志没效果”：清空时除截断 events.log 外，记录 hotfix.log / core.log 当前行数基线到 .log_clear_base，之后 get-events 只输出基线之后的新记录；点击清空后窗口立即清空（只保留顶部状态卡），后续新事件照常显示。
- 不改动 core.log / hotfix.log 原文件，不影响日志/内核/服务；清空命令仅 1 次截断 + 2 次 wc -l，约几十毫秒，不卡顿。
- 仅修改 webui.sh，两版同步。

## v5.9.10 热修 patch 22

- 修复点击“测速”卡顿：原来同步调用 /group/<分组>/delay（72 个节点整体测速，约 1.5 秒）会让 ksu.exec 阻塞 WebView 界面；现在改为 delay-start 立即返回 + 后台 setsid delay-worker 测速写入结果，页面每 ~260ms 短轮询 delay-status（每次约 20–35ms）读取结果后刷新节点延迟，点击秒响应不冻屏。
- 后台测速 worker 自带 cgroup 逃逸；wget/nc 均有 12 秒超时；结果文件与完成标记只放 $DATA，不重启/杀内核与服务，不改网络分流逻辑。
- 仅修改 webui.sh 与 webroot/index.html；两版同步。

## v5.9.10 热修 patch 21

- 快捷区新增「运行日志」按钮，点开弹窗（全中文）显示全部可用记录：顶部状态卡（统计时间/内核状态/当前版本/热修状态/代理端口/订阅状态/记录条数），下方按时间倒序展示：代理关闭 / 代理重启 / 代理断网 / 内核关闭 / 内核重启，以及热修更新、配置应用、规则/订阅更新、操作记录、配置加载、网络切换、节点检测、服务守护、应用清理、电话保护、异常等；支持刷新、清空。
- webui.sh 新增后台轻量日志守护（event-watch-daemon，2 秒轮询内核 PID 与现有 node_watch 日志/默认网络，不改动网络与内核）：PID 消失记“内核关闭”，内核重启后记“内核重启 + 代理重启”，内核退出且无订阅记“代理关闭”，有订阅但内核退出/节点检测连续失败/设备无默认网络记“代理断网”，模块停用记“代理关闭”；daemon 自带 cgroup 逃逸，页面打开自动确保启动，不重启内核与服务。
- 新增事件文件 /data/adb/tgproxy/events.log 与命令 get-events / clear-events / event-watch-start。
- 仅修改 webui.sh 与 webroot/index.html，不改网络分流/订阅/内核逻辑；两版同步。

## v5.9.10 热修 patch 20

- 保持默认 Liquid Glass 外观：未选背景图且背景色为默认值时 bgLayer 保持透明（显示原壁纸），卡片为默认白色且无图片时保持透明叠加原玻璃渐变，不再默认变白/变实心。
- loadThemeColors 读取已保存的 ssqBgColor；选卡片颜色、卡片图片、背景图片、按钮颜色、开关颜色、透明度后仍正常生效。
- 仅修改 webroot/index.html 的 JS 判断，两版同步；不改网络/应用规则/热重载逻辑。

## v5.9.10 热修 patch 19

- 修复设置页外观 4 按钮（背景图片/卡片颜色/按钮颜色/透明度）失效：Liquid Glass 的 :root 颜色变量去掉 !important，允许 JS 主题写入的 --btn-rgb/--switch-rgb/--text-alpha/--bg 等生效。
- 卡片背景渐变的透明度跟随 --card-alpha，applyThemeState 用内联 !important 写入背景色/卡片色/卡片图片/背景图片，压过 Liquid Glass 的 !important 渐变，卡片颜色、卡片图片、背景颜色、卡片透明度现在都可见生效。
- 去掉重复的全局点击委托（背景图片按钮之前直绑 + 委托各触发一次文件选择）；颜色弹窗归一化 4 张卡片数据并在缺失时兜底，防止换卡片标签或保存时报错。
- 同步修复 Liquid Glass 固定蓝色：小号绿色按钮/开关选中态改用 --btn-rgb/--switch-rgb/--btn-text-rgb，卡片标题与说明文字透明度跟随 --text-alpha。
- 仅修改 webroot/index.html 的 CSS/JS，不改网络/应用规则/热重载逻辑；两版同步。

## v5.9.10 热修 patch 18

- 点击“直连/代理/规则”（应用列表与已选应用弹窗）及“全部取消”不再立即生效、不再调用任何 shell：只更新当前行按钮高亮、已选数量和提示“已修改，点‘保存并应用’后生效”。
- 点“保存并应用”改为调用新增的 save-app-modes：整文件 tr+awk 快速写名单（几十毫秒），写完立刻后台 apply-async 异步 rebuild + mihomo 热重载，UI 不再等待重建/重载，不卡顿。
- 后台 apply-async 自带 cgroup 逃逸（防止退出 WebUI 后被 ColorOS 冻结）；失败只写 .apply_pending 交给现有 watcher 重试，不新增重启/杀内核/杀模块代码。
- 修改 webui.sh 与 webroot/index.html；两版同步。

## v5.9.10 热修 patch 17

- 修复「代理应用」里点 直连/代理/规则 时整张应用列表重绘、全部应用图标重新加载造成的卡顿：现在点击只更新当前这一行的三个按钮高亮与已选数量，不再重建列表、不重载图标。
- 「已选应用」里点 直连/代理/规则 同样只更新当前行与主列表对应行按钮，不再同时重建两张列表。
- 打开代理应用弹窗时合并为一次列表渲染（等模式读取完成后统一渲染）。
- 仅修改 webroot/index.html；不改任何网络、规则应用或热重载逻辑，不重启内核与服务。

## v5.9.10 热修 patch 16

- 新增轻量节点检测 node_watch：内核启动 60 秒后首次、之后每 3 分钟经 127.0.0.1:7890 访问 cp.cloudflare.com/generate_204（失败回退 www.google.com/generate_204）；连续 2 次失败且手机有网时自动重启内核，10 分钟内最多触发一次，成功一次即清零。
- 仅修改 service.sh；两版同步。

## v5.9.10 热修 patch 15

- 修复热修后双重重启：热修包含 service.sh / apply-watch.sh / build-config.sh 时，直接单次重启服务让新脚本生效，不再额外 reload + `.restart_pending` 第二次重启。
- 仅修改 webui.sh；两版同步。

## v5.9.10 热修 patch 14

- 精简：删除 service.sh 的 watch_core 后台巡检（连带 health_ok / provider_has_nodes），不再定时做代理 HTTP 探测或自动杀内核重启；内核进程退出时仍由主循环自动重启，网络切换重启（net_watch）保留。
- 仅修改 service.sh；两版同步。

## v5.9.10 热修 patch 13

- 设置弹窗删除「过渡动画」按钮及弹窗（三条动画缩放滑条、相关 JS / CSS 变量一并移除），外观行剩余 4 个按钮改为 4 列铺满。
- 「切换到 eBPF 版」按钮移到「加入频道」后面（同一行）。
- 删除页头「本地代理 · KernelSU」、订阅卡右上「本地代理」徽标、订阅卡下方流量/到期小字（subMeta 及相关 JS 清理）。
- 底部提示（正在检查更新… 等）去掉蓝底胶囊 / 阴影 / 模糊，改为透明背景纯文字（深色模式同步适配）。
- 仅修改 webroot/index.html；两版同步。

## v5.9.10 热修 patch 12

- 过渡动画全部取消并归零：全局所有元素 `animation:none!important; transition:none!important`，`--anim-window/--anim-scale/--anim-program` 固定为 0。
- 普通版「过渡动画」设置里窗口动画缩放/过渡动画缩放/动画程序时长缩放都改为 0x（默认值与初始值均为 0），关闭弹窗不再等待动画计时。
- 仅修改 webroot/index.html；两版同步。

## v5.9.10 热修 patch 11

- 流畅度优化：全站关闭 backdrop-filter 背景模糊（普通版 68 处 / eBPF 46 处），去掉 wallpaper 的 filter 与 #bgLayer 的 will-change/translateZ 合成层；取消按钮等重阴影与全部过渡/动画；页面不再在打开 6 秒后自动跑诊断。
- 精简：彻底删除 `api_ok` 函数及看门狗里无用的 `core_alive` / `api_ok_wd`；`webui.sh` 去掉每次 UI 调用都执行的 cgroup 写入（service.sh / service-ctl.sh / apply-watch.sh 保留）。
- 移除 WebUI「一键修复问题」（按钮/诊断面板/修复轮询 JS）与「桌面快捷」（按钮/创建快捷方式 JS）。
- 修复健康检查走 DIRECT 的 bug：`health_ok` 探测改为 `cp.cloudflare.com/generate_204` / `www.google.com/generate_204`，确实经本地代理验证连通性。

## v5.9.10 热修 patch 10

- 新增「跟随系统主题」开关（设置弹窗内）：开启后 WebUI 随手机系统浅色/深色模式实时切换，关闭后保持原 Liquid Glass 浅色主题；选择保存在本机 localStorage（ssqFollowSystem），不需要重启代理。
- 普通版增加深色主题覆盖样式（卡片/弹窗/输入框/按钮/标签），eBPF 版同步加入开关与深色适配。
- 仅修改 webroot/index.html；其余脚本与 patch 9 一致。

## v5.9.10 热修 patch 9

- 对齐 5.9.8 网络行为：ipv6_enable 缺失时默认关闭 IPv6（普通版 ipv6: false、eBPF dns.strategy: ipv4_only；WebUI get-flags 同步），避免移动网络下 IPv6 解析导致节点超时、Telegram 断网。
- watch_core 恢复 5.9.8 逻辑：只看网络可用与实际连通性，移除 API 检查造成的误重启；p8 看门狗只在 service.sh 主循环缺失时拉起服务，不再因 API/内核短时抖动重启。
- net_watch 网卡切换增加二次确认（16 秒）+ 60 秒冷却，wlan 与移动数据抖动不再每次重启内核。

## v5.9.10 热修 patch 8

- 修复重启代理后过一会儿又内核未响应：apply-watch.sh 增加看门狗，约每 20 秒检查 service.sh、内核进程与 9095 接口，连续两次异常自动 service-ctl restart（90 秒冷却）。
- build-config.sh 按已安装应用过滤 include-package/include_package；apply-watch.sh 启动时清理 tun_apps.txt 中未安装包并触发应用。
- 普通版 WebUI 排版同 patch 7；两版同步。

## v5.9.10 热修 patch 7

- 普通版 WebUI 落地 Liquid Glass 排版布局：标题区改为品牌组 + "本地代理 · KernelSU" 副标题；订阅卡片改为"订阅 / 本地代理"卡片头 + 88px 圆环流量进度 + 已用流量/剩余流量/到期时间三行统计 + 双列胶囊按钮（重启代理主按钮 + 管理订阅玻璃按钮）；快捷区三枚胶囊按钮加入图标。
- `renderSubMeta` 在保留原有 `#subMeta` 文案的同时，同步更新 `#ringPct`、`#ringFg` 与三行统计；全部 187 个原元素 ID 与其余 JS 保持不变，快捷按钮点击、注入文案等交互沿用原逻辑。
- 正文 CSS（`liquid_glass.css` 同步追加 layout 段落并内联）。eBPF 版同步补丁号（内容同 patch 6）。

## v5.9.10 热修 patch 6

- 合并 Liquid Glass UI（雾蓝紫/暖粉壁纸、28px 液态玻璃卡片、蓝色渐变胶囊主按钮、玻璃快捷胶囊、玻璃弹窗/开关/输入框、30px 标题）到 patch 5 之后的最新页面，保留 patch 4（隐藏底部版本号）与 patch 5（更新小红点按模块真实版本判断）修改。
- 打开 WebUI 触发的热修检查改为强制检查，不再被 10 分钟节流跳过；后台定时检查仍保持 10 分钟节流。
- eBPF 版同步补丁号并保留其 patch 4/5 页面修改。

## v5.9.10 热修 patch 4

- WebUI 换肤：SSQ 普通版应用 Liquid Glass 主题（雾蓝紫/暖粉渐变壁纸、28px 液态玻璃卡片与高光边、蓝色渐变胶囊主按钮、玻璃次级按钮、玻璃胶囊快捷按钮、玻璃弹窗/开关/输入框、玻璃状态胶囊、30px iOS 大标题）。
- 仅新增覆盖样式与壁纸层，不改任何 JS 与元素 ID，订阅/节点/规则/应用/设置/热修/自动重试等功能保持不变；自定义背景图片仍可显示在壁纸之上。
- eBPF 版本补丁仅同步热修通道补丁号（内容同 patch 3）。

## v5.9.10 热修 patch 3

- 修复 patch 2 引入的问题：`exclude-package`/`exclude-uid` 里未安装的兜底包名会让 mihomo 在 TUN 初始化时报 `package to exclude not found` 并卡住、不监听 9095 API；现已移除普通版 `exclude-package`/`exclude-uid` 与 eBPF `exclude_package`。
- 保留电话保护有效部分：`build-config.sh` 按模式过滤各品牌电话/短信/IMS 包（不进入 `include-package`/`include_package`）、WebUI 写名单过滤 `strip_phone_file`、`apply-watch.sh` 启动清理 `tun_apps.txt`/`app_proxy.txt`/`rule_apps.txt` 并触发重建。
- patch 3 首次生效自动重启一次（`.p3_restart_done` 标记）。
- 普通版与 eBPF 版同步更新。

## v5.9.10 热修 patch 2

- 修复其他用户升级新版后拨号未接通就自动结束/无法通话：`build-config.sh` 现在按模式匹配（不区分大小写，覆盖各品牌 `*dialer*`、`*phone*`、`*telecom*`、`*telephony*`、`*incallui*`、`*callservice*`、`*calllog*`、`*mms*`、`*ims*`、`*contacts*`、`*simapp*`、`*simtoolkit*`、`*volte*`、`*vonr*`、`com.android.stk`、`*voicemanager*`、`*aicall*`、`*newcall*` 等），把电话/短信/IMS 应用从普通版 TUN `include-package` 与 eBPF `include_package` 中强制剔除。
- 双重保险：普通版 TUN 动态输出本机已安装电话/IMS 包的 `exclude-package` 并加 `exclude-uid: [1001]`；eBPF `ebpf` 入站动态输出 `exclude_package`（两版内核二进制均支持这些字段）。
- WebUI 保存应用名单/模式时自动剔除电话类包；`apply-watch.sh` 启动时清理 `tun_apps.txt`、`app_proxy.txt`、`rule_apps.txt` 中已存在的电话类包并触发重建。
- patch 2 首次生效时自动重启一次服务，确保新名单立即加载。
- 普通版与 eBPF 版同步更新。

## v5.9.10 热修 patch 1

- 修复锁屏/后台数小时后代理失联：`escape_app_cgroup` 真正脱离 Android v1 App cgroup（`/dev/memcg`、`/dev/cpuset`、`/dev/cpuctl`、`/dev/blkio`、`/dev/freezer`）与 v2，并设置 `oom_score_adj=-1000`；service/watcher/内核不再被 ColorOS 当 App 后台冻结或回收。
- 守护巡检新增本地 Clash API `/version` 检查：API 连续两次无响应即重启内核（不再只看 ping/外网连通）。
- WebUI 在内核无响应时显示明确提示并每 10 秒自动重试，恢复后自动刷新节点，不再永远停在「读取订阅状态… / 当前节点：读取中…」。
- 热修生效：`apply-watch.sh` 启动自愈（检测旧内核仍在 App cgroup 时自动触发一次服务重启）；后续包含 `service.sh` / `apply-watch.sh` 的热修会自动写入重启标记。

## v5.9.10

- 新增自动后台热修：WebUI 初始化与后台 watcher 定时（约 30 分钟一次）检查官网 `hotfix.json`；命中当前版本（base=版本号，patch 大于已应用值）时通过本地代理下载补丁包，校验 SHA-256，只允许替换白名单内的自有脚本/模板/页面（`module.prop`、`bin/*` 永不替换），先备份再原子替换，失败自动回滚；不改模块版本号，记录 `hotfix_state`，需要时自动重载内核；WebUI 热修页面后自动刷新一次。
- 修复 IPv6 开关打开后退出软件又变回关闭：`ipv6_enable` 缺失时沿用 5.9.5 语义默认开启（普通版 `ipv6: true`、eBPF `dns.strategy: prefer_ipv4`，`get-flags` 同步）；`set-ipv6` 改为临时文件 + mv 原子写入并回读校验；WebUI 开关写入期间不再因 busy 被弹回，旧的 `loadFlags` 响应不会覆盖刚切换的状态，重新打开设置/回到页面会刷新开关状态。
- 电话保护：生成 TUN（普通版 `include-package`）与 eBPF `include_package` 名单时强制跳过电话/短信/IMS 相关包（`com.android.contacts`、`com.android.phone`、`com.android.server.telecom`、`com.android.incallui`、`com.android.mms*`、`com.android.providers.telephony`、`com.mediatek.ims/telephony`、`com.oplus.ovoicemanager*`、`com.os.callservice`、`com.newcall` 等），即使被勾选也不会接管通话相关流量。
- `cleanup-data.sh` 升级/切换清理时保留 `hotfix_state`，避免重装后重复应用旧补丁。
- 普通版与 eBPF 版同步更新。

## v5.9.8

- 修复重启代理 / 切换版本 / 更新模块时偶发卡死耗电：清理旧进程时用 `tr` 读取 `/proc/<pid>/cmdline`，目标进程刚好退出后 `tr` 会死循环占满一个 CPU 核心（负载飙到 20、电量快速下降）。改为 `timeout 1 dd ... bs=512 count=1 | tr` 的有界读取，进程已消失时立即跳过。
- 同款读取在 apply-watch.sh、service.sh、webui.sh、uninstall.sh 一并改为有界读取；service-ctl.sh 读 `/proc/<pid>/status` 取父进程也加 1 秒超时。判断条件与清理逻辑不变。
- 普通版与 eBPF 版同步更新。

## v5.9.7

- 修复 eBPF 版代理应用连不上网：5.9.6 清理逻辑误删了 5.9.5 的规则设置（dns_safe=1、rule_cn_direct=1、ipv6_enable=0），导致 DNS 走本地被污染、IPv6 重新开启。
- 重装/升级/切换版本的自动清理改为保留全部用户规则与设置（订阅、应用名单、分流规则、国内直连、DNS 防泄漏、IPv6、广告拦截、热点、自动更新等），只删除缓存、日志、临时标记与未知旧文件。
- 缺少规则文件时默认沿用 5.9.5 的有效规则：DNS 防泄漏开启、国内直连开启、IPv6 关闭；WebUI 开关显示同步。
- 修复热安装绕过 customize 时普通版/eBPF 版互转残留旧文件：service.sh 启动时自动删除另一版本模块文件。
- 性能优化：后台健康检测由“整组节点并发测速”改为经本地代理的单次轻量 HTTP 请求，避免每 2 分钟全员测速造成卡顿；网络切换检测改用 ip route，去掉高频 dumpsys。
- 性能优化：两版 WebUI 去掉高开销 backdrop-filter 实时模糊、水波动画、全局 filter 与重阴影，缩短过渡时间，错开启动诊断并降低状态轮询频率，操作更接近系统应用流畅度。
- 普通版与 eBPF 版同步以上修复。

## v5.9.6

- 修复后台巡检（watch_core）从未启动的问题：开机连续两次实际连接检测与每 2 分钟巡检真正生效；断网时跳过检测，避免误杀内核导致反复重启。
- 修复普通版与 eBPF 版互转/覆盖更新后旧内核（mihomo / sing-box）残留、出现双内核同时运行和端口/TUN 冲突的问题；重启、切换、卸载时统一清理两种内核。
- 修复一键互转/自动更新不会清除旧模块文件的问题：升级后删除新包中不存在的旧文件（旧版 index.html、另一版本二进制与规则文件等）。
- 每次重装/升级/切换版本后自动清理旧版数据残留，仅保留订阅相关文件（订阅链接、列表、名称、UA），无需按钮。
- 移除主页「刷新节点」按钮和相关逻辑；添加、保存、更新订阅或保存 UA 后自动刷新订阅与节点并立即显示。
- eBPF 版补齐标题「eBPF版」标签并去掉头部重复的「设置」按钮；修复诊断把自身内核误报为其他 VPN；修复官网版本号不一致。
- 普通版与 eBPF 版同步以上修复。

## v5.9.5

- 普通版新界面：标题按版本显示「SSQ 普通版 / SSQ eBPF版」、去掉头部设置按钮（保留设置卡片入口）；全部按钮毛玻璃质感（颜色跟随「按钮颜色」、含管理订阅），悬停/按压弹性缩放；「按钮颜色」弹窗新增「按钮颜色 / 开关颜色」页签共用色板；测速延迟数字 0–200 绿 / 201–400 黄 / >400 红。
- 透明度弹窗调整：字体透明度→全局透明度（测速延迟数字除外）、按钮透明度→按钮/开关透明度、去掉「弹窗按钮透明度」、新增悬浮文字/按钮/卡片/弹窗力度滑条、去掉字体模糊；「模糊程度」→「卡片模糊程度」，「弹窗模糊」→「全局弹窗模糊」。
- 「透明度」「过渡动画」改为弹窗（不再向下展开）：过渡动画弹窗含 窗口动画缩放 / 过渡动画缩放 / 动画程序时长缩放（0×–10×，模块独立、不改系统）；弹窗打开/关闭动画均受窗口动画缩放控制；修复弹窗关闭卡界面的问题。
- 点击音效 + 振动（无开关，跟随系统）；设置项介绍小字改为长按项目弹出；容差与新装应用策略选中「沉下去」且不弹提示；整个 UI 禁止长按选字/复制（输入框除外）。
- 流畅度优化：去掉按钮 backdrop-filter、transition 只保留 transform、弹窗模糊 10px→6px、网络重启轮询 8s→20s。
- eBPF 版保持原 UI，仅同步功能：延迟分色（200/400）、点击音效 + 振动、去掉容差与新装应用策略的 toast 提示。
## v5.9.4

- 修复 eBPF 版 sing-box 1.14 启动报错 `start dns/udp[dns]: detour to an empty direct outbound makes no sense`：build-config.sh 里本地 DNS 服务器去掉 `"detour": "direct"`。
- 普通版与 eBPF 版同步更新。

## v5.9.3

- 修复 v5.9.2 引入的下载回归：mksh 用 fd 10 保存脚本自身，proxy_fetch 里 `exec 10<raw` 会卡住；改用 fd 6。
- 修复 ssl_client 拿不到 fd 8/9（Bad file descriptor）：把 `8>in 9<out` 直接挂在 ssl_client 命令行上。
- 修复版本互转方向判断：current_channel 只认 `bin/sing-box` 或 module.prop 的 `name=` 行（此前被 description 里的 “eBPF” 字样误判成总是切换成普通版）。
- 普通版与 eBPF 版同步更新。

## v5.9.2

- 修复「自动更新 / 切换到 eBPF 版」下载卡住：busybox wget 不支持 HTTPS 走 http 代理（会把请求发成绝对 URI，mihomo 回 502），改为用 nc + ssl_client 通过本地 mihomo 的 HTTP CONNECT 隧道下载（实测 22MB 约 6 秒），失败再回退旧 wget 方式。
- 自动更新与版本互转加入互斥锁，重复点击不会再起多个下载任务共写同一个临时文件。
- 普通版与 eBPF 版同步更新。

## v5.9.1

- 设置收纳：主页设置卡片折叠为「打开设置」入口（头部也加了「设置」按钮），点击弹出设置弹窗，包含全部设置项。
- 「导出配置」「导入配置」按钮移到设置弹窗底部「版本更新 / 桌面快捷」同一行的后两个位置；订阅卡片恢复「重启代理 / 管理订阅」两按钮。
- 普通版与 eBPF 版同步更新。

## v5.9.0

- 主页「节点选择」卡片右上角新增「刷新节点」按钮（从快捷卡片移过来）：一键重新下载订阅并刷新节点。
- 订阅卡片新增「导出配置」「导入配置」按钮，与「重启代理」「管理订阅」同一行 x 轴对齐：导出/导入订阅与规则等配置（与备份文本格式相同）。
- 设置新增：自动更新（进页面自动检查，有新版自动下载并安装）、自动更新有效订阅、IPv6、广告拦截、充电/省电时降低测速频率、自动选择容差（50/100/200ms 弹窗选择）、新装应用默认策略（直连/代理/规则）、eBPF↔普通版一键互转（保留 /data/adb/tgproxy 数据直接切换内核）。
- 普通版与 eBPF 版同步更新。

## v5.8.10

- 主页「快捷」卡片新增「刷新节点」按钮：点击即重新下载当前订阅并刷新节点列表，按钮样式与其他快捷按钮一致。
- 「刷新节点」的进度与结果通过底部状态条提示（正在刷新 / 刷新完成共 N 个节点 / 失败原因）。
- WebUI 流畅优化：去掉卡片/按钮/输入框/开关上的逐元素实时背景模糊，仅保留弹窗轻量玻璃；停掉水面位移无限动画；背景层不再使用 background-attachment: fixed；网络重启状态轮询由 3 秒一次放宽到 8 秒一次。
- 后台 apply-watch 轮询由 1 秒一次放宽到 2 秒一次，减少无意义的每秒唤醒。
- 普通版与 eBPF 版同步更新。

## v5.8.7

- 修复「国内直连」规则集不匹配子域名的问题：cn-domains 列表改为 `+.域名` 后缀匹配，www.baidu.com、t10.baidu.com 这类子域名现在会正确命中 RULE-SET(cn-domains) 走 DIRECT，不再兜底落到代理节点（同时清掉 7 条单标签无效条目）。
- WebUI「订阅管理」里添加订阅后自动设为当前订阅并刷新：自动重新下载订阅，等新节点出现后直接刷新节点列表，不用再点一次「使用」。
- 「保存并应用 / 使用」切换订阅时同样会等新订阅的节点刷新完成后再关闭弹窗。
- 普通版与 eBPF 版同步更新。

## v5.8.5

- 优化「一键修复问题」的后台超时控制：缩短备用订阅探测与等待时间上限，WebUI 轮询延长到 120 秒，弱网/无节点场景也不会提前误报超时。
- 修复完成后自动复检，无问题恢复按钮正常颜色，仍有问题保持红色并展示剩余原因。

## v5.8.4

- 将「一键检测问题」改为「一键修复问题」：点击后从底层自动清理残留锁/中断状态、修复文件权限、恢复订阅地址、重建运行配置、重启内核并重新拉取订阅节点。
- 修复逻辑在后台执行并轮询结果，避免 WebUI 命令超时；修复完成后自动复查，全部正常恢复按钮正常颜色，仍有问题保持红色并显示剩余原因。
- 检测到问题后按钮变红，问题不存在或修复完成后恢复绿色。
- 普通版与 eBPF 版同步更新。

# 更新日志

## v5.8.3

- 内容与 v5.8.2 相同（应用模式立即生效 + WebUI 重启防冻结修复）。

## v5.8.2

- 修复从 WebUI 点「重启代理」后前几秒有网、随后断网的问题：新启动的 service / watcher / mihomo 会继承 KernelSU 应用的 cgroup，被 ColorOS 的后台冻结机制连带冻结，API 和 TUN 一起卡死。现在这些进程启动时会主动脱离应用 cgroup、移到根 cgroup，不再被冻结。
- WebUI 里执行的命令也先脱离应用 cgroup，切换应用模式后立刻切到别的 App 也不会把热重载命令冻在半路。

## v5.8.1

- 应用列表里的「直连 / 代理 / 规则」点一下立即生效：自动保存并热重载 mihomo 配置（约 0.3 秒），不需要再点「保存并应用」，也不用重启应用或重连代理；旧连接会立刻断开，按新模式重新分流。
- 「已选应用」弹窗里的三态切换、「全部取消」同样立即生效。
- 规则设置（国内直连 / 自定义规则 / 应用强制直连）和设置页的「国内直连」「DNS 防泄漏」开关保存后改为立即热重载生效。
- 修复 `apply-watch.sh`、`service-ctl.sh` 安装后没有执行权限，导致后台待处理任务（`.apply_pending` / `.restart_pending`）无人处理、保存后不生效的问题。
- 修复重启服务时逐个读取 `/proc/[0-9]*/cmdline` 导致 shell 偶发卡死、旧 mihomo/TUN 残留的问题，改用 pgrep 清理。

## v5.0

- UI 全新改版：浅灰高级背景、白色微透明卡片、玻璃按钮、玻璃输入框、水珠弹窗
- 卡片、按钮、字体、弹窗透明度与模糊可调，支持弹窗独立透明度
- 背景图片、卡片 1-4 独立颜色和图片、按钮颜色可自定义
- 订阅管理改版：订阅命名、UA 自定义选择、复制、删除、当前订阅高亮
- 已命名订阅不再显示订阅链接
- 节点弹窗 3 列滚动排列，无订阅自动清空节点
- 应用列表修复，支持直连/代理/规则三态，规则仅对单个应用生效
- 检测提示改为底部玻璃面板，无问题时透明提示并 3 秒雾化消失
- 新增模块内「桌面快捷」按钮与轻量桌面启动器
- 设置卡片右下角显示当前版本号

## 热安装 v2.5

- WebUI 改为 SSQ 普通版 5.9.5 同款界面：状态卡片、待生效模块、快捷操作与设置弹窗，保留并支持背景图片、卡片/按钮/开关颜色、透明度、模糊、悬浮强度与自动跟随系统模式。
- 新增「版本自动更新」开关与「检查更新」按钮：打开 WebUI 自动检查最新版，自动下载、校验并原子替换模块文件，随后重启守护进程。
- 修复服务启动检查误判：改为校验 `service.sh` 退出码与运行状态，SSQ小窗热更新后不再被误回滚，旧进程也不会被误判为新服务已启动；验证记录带 `boot_id`，跨重启残留自动丢弃。
- 修复全部重新生效与热应用锁冲突、停止守护误删热应用锁、`reload.lock` 残留与 PID 文件竞态；版本号统一读取 `module.prop`（修复显示 2.3）。
- 修复快照对比把哈希当文件大小显示、快照占用总显示 0 KB；热回滚/热卸载含分区文件的模块后重新执行元模块挂载；共享 `system.prop` 不再覆盖其他模块的值。
- 发布地址：https://github.com/qiqi66013-spec/SSQ-HotInstall/releases/tag/hotinstall-v2.5.0

## 热安装 v2.2

- 修复装热安装后其他模块装不上：救砖不再禁用元模块，自动恢复旧版本误禁用的元模块，改进安装进程检测。

## 热安装 v2.1

- 修复「全部重新生效」卡屏：改为后台执行并显示进度。
- 「同时重启 Zygote」改为显式勾选，默认不勾选。

## 热安装 v2.0

- WebUI 模块卡片新增「热卸载」按钮，确认后立即执行卸载脚本并删除模块目录，不用重启。
- 保留 v1.9.1 神仙救砖等全部功能。

## 热安装 v1.9.1

- 新增「神仙救砖」：连续 3 次开机未正常完成时自动禁用所有非白名单模块并通知重启。
- 白名单默认保留 SSQ（tgproxy）和热安装自身，可用 rescue_whitelist 追加。
- WebUI 新增「神仙救砖」分区：一键救砖、恢复救砖禁用、重置失败计数。
- 修复 GitHub immutable tag 冲突：重新发布为 v1.9.1。
- 包含 v1.8 的「全部重新生效」功能。

## 热安装 v1.8

- WebUI 新增「全部重新生效」按钮：重新加载所有已启用模块的 sepolicy.rule、system.prop，重跑 post-mount/service/boot-completed 脚本，并重新挂载 meta-overlayfs。
- 可选择同时重启 Zygote，让 Zygisk / LSPosed 等注入模块重新加载。
- preinit/initrc/内核模块仍需重启。

## 热安装 v1.7

- 新增免重启热卸载：KernelSU 里点了卸载（写入 remove 标记）后，自动执行 uninstall.sh、还原 system.prop 并删除模块目录，模块页刷新后不再显示。
- 模块页「操作」按钮也会立即处理待卸载模块并提示卸载完成。
- 卸载前自动生成快照，可在 WebUI 回滚。

## 热安装 v1.6

- WebUI 背景改为纯黑。
- 状态区说明文字上移，优化底部留白。
- 删除底部「加入频道」「版本更新」按钮下方的提示文字。

## 热安装 v1.5

- WebUI 功能分区全部可折叠：状态与操作、待生效模块、跳过列表、快照与回滚、导入与导出、错误日志、最近日志。
- 快照区的模块卡片默认收纳，只显示名称、版本、快照数、占用空间；点开才显示快照列表和回滚/加锁/标签/导出/删除。
- 底部固定「加入频道」和「版本更新」：分别打开 Telegram 频道 t.me/SSQDL 与官网 https://qiqi66013-spec.github.io/ClickFloat/。

## 热安装 v1.4

- 更新前自动快照旧模块目录（含 module.prop/sepolicy.rule/system.prop）、版本、时间、大小与 SHA-256 校验和。
- WebUI 一键回滚任意历史快照，自动重跑 sepolicy.rule、system.prop 与模块 service.sh；回滚前再保存当前版本。
- 每个模块默认保留最近 3 版，总大小上限 200MB 自动清理最旧版本；快照支持加锁不被清理。
- 热应用失败自动还原上一版；模块服务在超时时间内未启动自动回滚或禁用；开机 boot_completed 超时回滚最近变更并提示重启。
- 关键模块（SSQ、热安装自身等）永不自动回滚，手动回滚需确认；支持快照黑名单。
- 快照对比（版本、文件新增/删除/大小变化）、快照导出/导入（WebUI 下载入口与分块上传）。
- 失败错误日志保留、各模块快照占用显示与一键清理、手动快照与标签。
- 回滚可选是否删除新版本新增的文件；提供「清空全部快照记录」一键回到干净状态；回滚前检查与其他模块的 system.prop 键和 system/ 文件路径冲突/重复并提示。

## 热安装 v1.3

- 新增 WebUI：查看守护进程/待生效模块/版本、立即应用、启动/停止守护进程、开关自动模式与自动重启 Zygote、跳过列表管理、日志查看与清空。
- 新增「自动重启 Zygote」开关（默认关闭）：Zygisk / LSPosed 等注入类模块装完自动执行 `setprop ctl.restart zygote`。
- `system/` 等分区文件检测到 meta-overlayfs 时自动重挂载，不再需要手动创建 `mount_system`。
- 热更新时还原新版本已删除的 `system.prop` 属性，避免旧值残留。
- 触发更快（约 2 秒）、应用成功/失败发系统通知；旧版 KernelSU 可在模块页点「操作」启动守护进程。
- 自动清理 7 天前的旧模块目录；守护进程启动时输出 busybox/ksud/命名空间/元模块自检。

## 热安装 v1.0

- 新增配套模块「SSQ热安装」（`hot_install_helper`，作者声声柒）：自动把待生效的 KernelSU 模块热应用，无需重启即可运行模块脚本、`system.prop` 与 `sepolicy`。
- 发布地址：https://github.com/qiqi66013-spec/ClickFloat/releases/tag/hotinstall-v1.0.2

## v3.6
- 新增「代理规则」：国内直连/国外代理开关，自定义直连、代理、拒绝域名/IP，域名规则测试
- 设置页四按钮统一绿色：代理应用、代理规则、加入频道、版本更新
- 放大「管理订阅」按钮并改为绿色字体
- 整个 WebUI 背景改为纯黑
- 移除设置页底部版本号页脚

## v3.5

- 「注入 Telegram」从顶部移到主页快捷卡片，与「TikTok 切换运营商」「机场地址」同色。
- 「版本更新」按钮改为打开官网：https://qiqi66013-spec.github.io/ClickFloat/。
- 作者显示名改为「声声柒」。

## v3.4

- TikTok 切换运营商不再修改系统时区；之前切换国家导致时间不对的用户，可在「TikTok 切换运营商」里点「恢复北京时间」。

## v3.3

- 「机场地址」按钮改为与上方「TikTok 切换运营商」相同的主题蓝色。

## v3.2

- TikTok 改为「TikTok 切换运营商」：主页日志上方按钮，打开国家/运营商选择（40 个国家，美国、英国、日本、德国等），选中后写入对应系统地区、语言、时区、SIM/运营商属性并重启 TikTok。
- 主页日志上方新增「机场地址」按钮，右侧标注「2元一月速度杠杠的」；点击用浏览器打开用户提供的地址。
- 正在使用的订阅现在可以删除；删除当前订阅会停止代理并清空当前订阅。
- 设置页去掉「第二页」字样；「代理应用」「加入频道」「版本更新」直接放进设置卡片的热点共享下方，不再单独成卡片。
- TikTok 开机恢复改为 tiktok-reapply，只恢复上次选中的运营商属性，不重新打开 TikTok。

## v3.1

- 新增底部第二页「设置」：切换网络自动重启代理、热点共享代理两个开关，以及代理应用 / 加入频道 / 版本更新按钮。
- 新增切换网络自动重启代理：Wi-Fi / 移动数据切换后自动重启 mihomo。
- 新增热点共享代理：开启后 mihomo 监听局域网 7890（HTTP/SOCKS5），连接本机热点的设备可设置代理使用；仅允许内网地址。
- 优化订阅：增加订阅请求 User-Agent 切换（默认 ClashMetaForAndroid）、保留已缓存的订阅、订阅错误提示（403 时给出失效/UA 提示）、provider 拉取失败重试间隔从约 40 秒放宽到约 2 分钟，避免频繁重试。
- 说明：如果订阅接口返回 `token is error` / 403，说明订阅链接本身已失效，需要在机场后台重新复制订阅链接，不是模块问题。

## v3.0

- 新增「TikTok 美国」：一键把 TikTok 的地区设为美国、运营商设为 AT&T（写入系统属性并重启 TikTok）。
- WebUI 顶部新增「TikTok 美国」按钮；模块版本更新到 v3.0（versionCode 12）。
- 需要保持 SSQ 代理在线；此功能会修改系统属性，可能影响其他应用，谨慎使用。

## v2.9

- 开机启动后连续检测两次实际连接，两次都失败就自动重启代理；之后每 2 分钟巡检一次，连续两次失败也会重启。
- 通过当前代理分组实际请求网络（`generate_204` / Telegram API）判断连通性，而不再只检查进程是否在运行。
- 模块显示名改为 SSQ（模块 ID 仍为 `tgproxy`），并同步更新 WebUI 版本号。

## v2.8 及更早

历史版本不再单独提供；v2.5 起已移除内置订阅链接。请使用 v2.9 或更高版本。
