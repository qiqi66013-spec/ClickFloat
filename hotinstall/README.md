# SSQ免重启热安装（KernelSU 模块）

安装一个模块，之后在 KernelSU 管理器里新装/更新的模块**不用重启**就能生效。

## 怎么用

1. 在 KernelSU 管理器里刷入 `SSQ免重启热安装-v1.0.zip`。
   - 新版 KernelSU（支持热安装）会直接生效；
   - 旧版 KernelSU 请重启一次，让本模块启动守护进程。
2. 之后照常安装别的模块，**不要点重启**：
   - 守护进程发现 `/data/adb/modules_update/<模块>` 后，等安装结束约 4 秒自动应用；
   - 也可以到 模块 → 免重启热安装 → 「操作」点一下立即应用。
3. 应用到什么程度：
   - 立即生效：模块文件、WebUI、action.sh、`sepolicy.rule`、`post-fs-data.sh`、`post-mount.sh`、`system.prop`、`service.sh`、`boot-completed.sh`。
   - `system/`、`vendor/` 等分区文件：默认仍要重启。装了 meta-overlayfs 后，可创建空文件
     `/data/adb/modules/hot_install_helper/mount_system`，让守护进程重跑元模块挂载（实验性，建议重启）。
   - `preinit/`、`initrc/`、以及需要注入 zygote 的模块（Zygisk、LSPosed 一类）：仍需重启，或手动执行
     `su -c 'setprop ctl.restart zygote'`（会重启所有应用界面，不是整机重启）。

## 开关

- 关闭自动模式（保留「操作」按钮）：创建文件
  `/data/adb/modules/hot_install_helper/no_auto`
- 排除某个模块（不自动处理）：创建文件
  `/data/adb/modules/hot_install_helper/skip/<模块ID>`
- 重新启用被排除的模块：删除对应 skip 文件。
- 日志：`/data/adb/hot_install_helper/hot_apply.log`

## 说明

- 元模块（如 meta-overlayfs）不能热安装，会被自动跳过，请重启。
- 更新一个带常驻进程的模块时，旧进程不会被自动停止（与 KernelSU 官方热安装的限制相同），必要时手动重启 zygote / 对应服务。
- 更新失败连续 3 次的模块会被自动加入 skip 列表，避免反复刷日志；处理后删掉 skip 文件即可。
