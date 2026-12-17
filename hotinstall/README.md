# SSQ热安装（KernelSU 模块）

安装一个模块，之后在 KernelSU 管理器里新装/更新的模块**不用重启**就能生效。作者：声声柒，模块 ID：`hot_install_helper`。

## 怎么用

1. 在 KernelSU 管理器里刷入 `SSQ热安装-v1.1.zip`。
   - 新版 KernelSU（支持热安装）会直接生效；
   - 旧版 KernelSU 请重启一次，或到 模块 → SSQ热安装 → 「操作」点一下启动守护进程。
2. 之后照常安装别的模块，**不要点重启**：
   - 守护进程发现 `/data/adb/modules_update/<模块>` 后，等安装结束约 2 秒自动应用；
   - 也可以到 模块 → SSQ热安装 → 「操作」点一下立即应用；
   - 也可以打开本模块的 WebUI 查看待生效列表、日志，并点「立即应用」。
3. 应用到什么程度：
   - 立即生效：模块文件、WebUI、action.sh、`sepolicy.rule`、`post-fs-data.sh`、`post-mount.sh`、`system.prop`、`service.sh`、`boot-completed.sh`。
   - `system/`、`vendor/` 等分区文件：检测到 meta-overlayfs 时会自动重跑元模块挂载；没有元模块则仍需重启。创建空文件
     `/data/adb/modules/hot_install_helper/no_mount_system` 可关闭自动重挂载。
   - `preinit/`、`initrc/`、以及需要注入 zygote 的模块（Zygisk、LSPosed 一类）：默认仍需重启；在 WebUI 打开
     「自动重启 Zygote」后，应用这类模块时会自动执行 `setprop ctl.restart zygote`（会重启所有应用界面，不是整机重启）。
   - 更新模块时，新版本删掉的 `system.prop` 属性会还原成首次写入前的原始值。

## WebUI

KernelSU 管理器 → 模块 → SSQ热安装 → WebUI，可以：

- 查看守护进程状态、待生效模块数、当前版本
- 一键「立即应用」、启动/停止守护进程
- 开关「自动模式」和「自动重启 Zygote」
- 查看待生效模块，单独排除/恢复某个模块（跳过列表）
- 查看和清空最近日志

## 开关（也可以手动建文件）

- 关闭自动模式（保留「操作」按钮和 WebUI）：创建文件
  `/data/adb/modules/hot_install_helper/no_auto`
- 开启自动重启 Zygote：创建文件
  `/data/adb/modules/hot_install_helper/auto_zygote`
- 关闭 system/ 分区自动重挂载：创建文件
  `/data/adb/modules/hot_install_helper/no_mount_system`
- 排除某个模块（不自动处理）：创建文件
  `/data/adb/hot_install_helper/skip/<模块ID>`
- 重新启用被排除的模块：删除对应 skip 文件。
- 日志：`/data/adb/hot_install_helper/hot_apply.log`

## 说明

- 元模块（如 meta-overlayfs）不能热安装，会被自动跳过，请重启。
- 更新一个带常驻进程的模块时，旧进程不会被自动停止（与 KernelSU 官方热安装的限制相同），必要时手动重启 zygote / 对应服务。
- 更新失败连续 3 次的模块会被自动加入 skip 列表，避免反复刷日志；处理后删掉 skip 文件即可。
- 自动清理 7 天前挪走的旧模块目录（`/data/adb/hot_install_helper/trash/`）。
- 应用成功/失败会通过系统通知提示；守护进程启动时会把 busybox、ksud、命名空间、元模块等自检信息写入日志。
