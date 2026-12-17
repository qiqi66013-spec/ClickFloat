#!/system/bin/sh
if ! command -v ui_print >/dev/null 2>&1; then
    ui_print() { echo "$1"; }
fi
ui_print "SSQ eBPF v3.5 已安装，重启手机后生效。"
ui_print "重启后在 KernelSU 管理器 → 模块 → SSQ → WebUI 里设置订阅链接和节点。"
chmod 755 "$MODPATH/bin/sing-box" "$MODPATH/service.sh" "$MODPATH/service-ctl.sh" "$MODPATH/build-config.sh" "$MODPATH/webui.sh" "$MODPATH/customize.sh" "$MODPATH/uninstall.sh" "$MODPATH/legacy-clean.sh" 2>/dev/null
chmod 755 "$MODPATH/bin" 2>/dev/null
