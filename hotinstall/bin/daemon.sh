#!/system/bin/sh
# 守护进程：轮询 /data/adb/modules_update，安装结束后自动热应用。
# 关闭自动模式：创建 /data/adb/modules/hot_install_helper/no_auto 文件即可（无需重启）。

BASE=${0%/*}
. "$BASE/common.sh"

# 防止重复启动
if [ -f "$PID_FILE" ]; then
    _old=$(cat "$PID_FILE" 2>/dev/null)
    if [ -n "$_old" ] && [ "$_old" != "$$" ] && kill -0 "$_old" 2>/dev/null; then
        exit 0
    fi
fi
echo $$ > "$PID_FILE"
trap 'rm -f "$PID_FILE"; exit 0' TERM INT

# 守护进程运行在 init 挂载命名空间（由 service.sh / hotinstall.sh 启动）
HOT_APPLY_IN_INIT_NS=1
export HOT_APPLY_IN_INIT_NS

say "热安装守护进程已启动（PID $$）"
rotate_log

while true; do
    [ -f "$HELPER_DIR/stop" ] && break
    [ -f "$MODULE_DIR/no_auto" ] && { sleep 3; continue; }

    if install_running; then
        # 安装进行中：清掉首次发现时间，等安装结束后重新计时
        rm -f "$STATE_DIR"/* 2>/dev/null
        sleep 2
        continue
    fi

    for _d in "$UPDATE_DIR"/*; do
        [ -d "$_d" ] || continue
        _id=${_d##*/}

        # 已被自身流程/用户排除的模块不在守护进程里反复尝试
        [ "$_id" = "$MODULE_ID" ] && continue
        [ -f "$_d/.ksu_hot_install" ] && continue
        [ -f "$SKIP_DIR/$_id" ] && continue
        [ -f "$_d/module.prop" ] || continue
        is_metamodule_dir "$_d" && continue

        _stamp="$STATE_DIR/$_id"
        if [ ! -f "$_stamp" ]; then
            # 首次发现，等待 4 秒确认安装已彻底结束
            : > "$_stamp"
            continue
        fi

        _now=$(date +%s)
        _seen=$("$BB" stat -c %Y "$_stamp" 2>/dev/null)
        [ -z "$_seen" ] && _seen=$_now
        if [ $((_now - _seen)) -lt 4 ]; then
            continue
        fi

        # 二次确认：安装进程没在跑，也没有 KernelSU 热安装标记
        if install_running || [ -f "$_d/.ksu_hot_install" ]; then
            continue
        fi

        "$BB" sh "$APPLY" "$_id" </dev/null >/dev/null 2>&1
        _rc=$?
        if [ "$_rc" = "0" ]; then
            rm -f "$_stamp" "$STATE_DIR/$_id.fail" 2>/dev/null
        else
            _count=$(cat "$STATE_DIR/$_id.fail" 2>/dev/null)
            case "$_count" in ''|*[!0-9]*) _count=0 ;; esac
            _count=$((_count + 1))
            echo "$_count" > "$STATE_DIR/$_id.fail"
            # 稍后再试；连续失败 3 次后加入跳过列表，避免刷日志
            touch "$_stamp"
            if [ "$_count" -ge 3 ]; then
                : > "$SKIP_DIR/$_id"
                say "模块 $_id 连续 $_count 次应用失败，已加入跳过列表（$SKIP_DIR/$_id）"
            fi
        fi
    done

    sleep 2
done

say "热安装守护进程已停止"
rm -f "$PID_FILE"
