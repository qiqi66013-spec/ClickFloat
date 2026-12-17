#!/system/bin/sh
# 安装脚本（KernelSU 会 source 本文件）
ui_print "- 设置模块文件权限"

set_perm_recursive "$MODPATH" 0 0 0755 0644
for _f in action.sh service.sh hotinstall.sh uninstall.sh customize.sh; do
    [ -f "$MODPATH/$_f" ] && set_perm "$MODPATH/$_f" 0 0 0755
done
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755

# 较新的 KernelSU 支持安装时热应用：装完不用重启就能启动守护进程
if [ "$KSU_HAS_HOT_INSTALL" = "true" ]; then
    export MODULE_HOT_INSTALL_REQUEST=true
    export MODULE_HOT_RUN_SCRIPT=hotinstall.sh
    ui_print "- 当前 KernelSU 支持热安装，安装完成后立即生效"
else
    ui_print "- 当前 KernelSU 不支持热安装，请重启一次后再使用本模块"
fi

ui_print "- 安装完成：之后新装的模块会在约 4 秒内自动生效，无需重启"
