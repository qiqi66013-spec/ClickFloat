#!/system/bin/sh
if ! command -v ui_print >/dev/null 2>&1; then
    ui_print() { echo "$1"; }
fi
ui_print "SSQ v5.9.10 已安装，重启手机后生效。"
ui_print "重启后在 KernelSU 管理器 → 模块 → SSQ → WebUI 里设置订阅链接和节点。"
# 安装时自动清理旧版数据（仅保留订阅相关文件），无需手动操作
if [ -f "$MODPATH/cleanup-data.sh" ]; then
    TGPROXY_MODDIR="$MODPATH" TGPROXY_DATA="${TGPROXY_DATA:-/data/adb/tgproxy}" sh "$MODPATH/cleanup-data.sh" >/dev/null 2>&1
fi
# 清掉跨版本/旧包可能残留的文件：普通版只保留 mihomo，不保留 eBPF 的 JSON 规则与旧页面
rm -f "$MODPATH/bin/sing-box" "$MODPATH/cn-domains.json" "$MODPATH/index.html" 2>/dev/null
rm -f /data/adb/tgproxy/cn-domains.txt /data/adb/tgproxy/cn-domains.json 2>/dev/null
chmod 755 "$MODPATH/bin/mihomo" "$MODPATH/service.sh" "$MODPATH/build-config.sh" "$MODPATH/webui.sh" "$MODPATH/customize.sh" "$MODPATH/uninstall.sh" "$MODPATH/apply-watch.sh" "$MODPATH/service-ctl.sh" "$MODPATH/legacy-clean.sh" "$MODPATH/cleanup-data.sh" 2>/dev/null
