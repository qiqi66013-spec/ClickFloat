#!/system/bin/sh
if ! command -v ui_print >/dev/null 2>&1; then
    ui_print() { echo "$1"; }
fi
ui_print "SSQ v5.8.10 已安装，重启手机后生效。"
ui_print "重启后在 KernelSU 管理器 → 模块 → SSQ → WebUI 里设置订阅链接和节点。"
# 升级后清掉旧的国内域名规则副本，让 service.sh 重新从模块目录拷入 v5.8.7 的新规则（+.域名 后缀匹配）
rm -f /data/adb/tgproxy/cn-domains.txt 2>/dev/null
chmod 755 "$MODPATH/bin/mihomo" "$MODPATH/service.sh" "$MODPATH/build-config.sh" "$MODPATH/webui.sh" "$MODPATH/customize.sh" "$MODPATH/uninstall.sh" "$MODPATH/apply-watch.sh" "$MODPATH/service-ctl.sh" "$MODPATH/legacy-clean.sh" 2>/dev/null
