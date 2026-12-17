#!/system/bin/sh
# SSQ eBPF test: build sing-box JSON from the current subscription/provider.
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
SUBURL_FILE="$DATA/sub_url.txt"
SUB_UA_FILE="$DATA/sub_ua.txt"
APPS_FILE="$DATA/tun_apps.txt"
CFG="$DATA/config.json"

mkdir -p "$DATA" || exit 1
[ -s "$SUBURL_FILE" ] || { echo "no subscription url" >&2; exit 1; }

URL=$(cat "$SUBURL_FILE" 2>/dev/null | tr -d '\r')
case "$URL" in http://*|https://*) ;; *) echo "invalid subscription url" >&2; exit 1 ;; esac
if printf '%s' "$URL" | grep -q "[[:space:]'\"]"; then echo "invalid subscription url" >&2; exit 1; fi
if printf '%s' "$URL" | grep -q '\\'; then echo "invalid subscription url" >&2; exit 1; fi

SUB_UA=""
[ -f "$SUB_UA_FILE" ] && SUB_UA=$(cat "$SUB_UA_FILE" 2>/dev/null | tr -d '\r\n')
[ -n "$SUB_UA" ] || SUB_UA="ClashMetaForAndroid/2.11.38"
HOTSPOT="0"
[ -f "$DATA/hotspot" ] && HOTSPOT=$(cat "$DATA/hotspot" 2>/dev/null)

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}
JURL=$(json_escape "$URL")
JUA=$(json_escape "$SUB_UA")

# Build include_package JSON and eBPF inbound only when apps are selected.
APPS_JSON=""
if [ -s "$APPS_FILE" ]; then
  APPS_JSON="["
  first=1
  while IFS= read -r pkg; do
    pkg=$(printf '%s' "$pkg" | tr -d '\r')
    [ -n "$pkg" ] || continue
    case "$pkg" in *[!A-Za-z0-9._]*) continue ;; esac
    if [ "$first" = 1 ]; then APPS_JSON="$APPS_JSON\"$pkg\""; first=0; else APPS_JSON="$APPS_JSON,\"$pkg\""; fi
  done < "$APPS_FILE"
  APPS_JSON="$APPS_JSON]"
fi

if [ -n "$APPS_JSON" ] && [ "$APPS_JSON" != "[]" ]; then
  EBPF_INBOUND=$(printf '    {\n      "type": "ebpf",\n      "tag": "ebpf-in",\n      "network": ["tcp", "udp"],\n      "local": {\n        "enabled": true,\n        "data_plane": "cgroup",\n        "dns_mode": "respect_policy",\n        "bypass_private_address": true,\n        "include_package": %s\n      }\n    }' "$APPS_JSON")
else
  EBPF_INBOUND=""
fi

TMP="$CFG.tmp"
{
  printf '{\n'
  printf '  "log": {"level": "info", "timestamp": true},\n'
  printf '  "dns": {\n'
  printf '    "servers": [\n'
  printf '      {"type": "udp", "tag": "dns", "server": "223.5.5.5", "detour": "direct"}\n'
  printf '    ],\n'
  printf '    "final": "dns",\n'
  printf '    "strategy": "prefer_ipv4"\n'
  printf '  },\n'
  printf '  "inbounds": [\n'
  MIXED_LISTEN="127.0.0.1"
  [ "$HOTSPOT" = "1" ] && MIXED_LISTEN="0.0.0.0"
  printf '    {"type": "mixed", "tag": "mixed-in", "listen": "%s", "listen_port": 7890}' "$MIXED_LISTEN"
  if [ -n "$EBPF_INBOUND" ]; then
    printf ',\n%s\n' "$EBPF_INBOUND"
  else
    printf '\n'
  fi
  printf '  ],\n'
  printf '  "providers": [\n'
  printf '    {\n'
  printf '      "type": "remote",\n'
  printf '      "tag": "sub",\n'
  printf '      "url": "%s",\n' "$JURL"
  printf '      "path": "%s/sub.yaml",\n' "$DATA"
  printf '      "user_agent": "%s",\n' "$JUA"
  printf '      "update_interval": "6h"\n'
  printf '    }\n'
  printf '  ],\n'
  printf '  "outbounds": [\n'
  printf '    {"type": "selector", "tag": "🚀 节点选择", "outbounds": ["♻️ 自动选择"], "providers": ["sub"], "use_all_providers": true},\n'
  printf '    {"type": "urltest", "tag": "♻️ 自动选择", "providers": ["sub"], "use_all_providers": true, "url": "https://www.gstatic.com/generate_204", "interval": "5m", "tolerance": 50},\n'
  printf '    {"type": "direct", "tag": "direct"}\n'
  printf '  ],\n'
  printf '  "route": {\n'
  printf '    "rules": [{"action": "route", "ip_is_private": true, "outbound": "direct"}],\n'
  printf '    "final": "🚀 节点选择",\n'
  printf '    "auto_detect_interface": true,\n'
  printf '    "default_domain_resolver": "dns"\n'
  printf '  },\n'
  printf '  "experimental": {\n'
  printf '    "clash_api": {"external_controller": "127.0.0.1:9095", "default_mode": "rule"}\n'
  printf '  }\n'
  printf '}\n'
} > "$TMP" || { rm -f "$TMP"; echo "build config failed" >&2; exit 1; }

if ! mv -f "$TMP" "$CFG"; then rm -f "$TMP"; echo "write config failed" >&2; exit 1; fi
