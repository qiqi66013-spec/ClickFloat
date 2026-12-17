#!/system/bin/sh
# 把 /data/adb/modules_update 中待生效的模块立即应用。
# 用法：
#   hot_apply.sh            应用全部待生效模块（“操作”按钮 / WebUI 用）
#   hot_apply.sh <模块ID>   只应用指定模块（守护进程用，可一次传多个）

BASE=${0%/*}
. "$BASE/common.sh"

# 让脚本里的挂载操作落在 init 的挂载命名空间（与 KernelSU 自带热安装一致）。
# 守护进程本来就运行在该命名空间，因此会带上 HOT_APPLY_IN_INIT_NS=1 跳过这一步。
if [ "$HOT_APPLY_IN_INIT_NS" != "1" ] && [ -x /system/bin/nsenter ]; then
    if /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
        HOT_APPLY_IN_INIT_NS=1
        export HOT_APPLY_IN_INIT_NS
        exec /system/bin/nsenter -t 1 -m -- "$BB" sh "$0" "$@"
    fi
fi

rotate_log

# 加锁，避免守护进程与“操作”/WebUI 同时写模块目录
_acquired=0
for _try in 1 2 3; do
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        _acquired=1
        echo $$ > "$LOCK_DIR/pid"
        break
    fi
    _old=$(cat "$LOCK_DIR/pid" 2>/dev/null)
    if [ -n "$_old" ] && ! kill -0 "$_old" 2>/dev/null; then
        rm -rf "$LOCK_DIR"
        continue
    fi
    break
done
if [ "$_acquired" != "1" ]; then
    say "另一个热安装任务正在运行，稍后再试"
    exit 1
fi
trap 'rm -rf "$LOCK_DIR"' EXIT

FAILED=0
APPLIED=0
NEED_ZYGOTE=0

# 运行模块内的某个阶段脚本。
# 参数：模块目录 脚本阶段 wait|bg
run_stage() {
    _dir=$1
    _stage=$2
    _mode=$3
    _f="$_dir/$_stage.sh"
    [ -f "$_f" ] || return 0
    say "  执行 $_stage.sh"
    (
        cd "$_dir" || exit 1
        export MODDIR="$_dir"
        export KSU=true
        export KSU_MODULE="${_dir##*/}"
        export ASH_STANDALONE=1
        export PATH="$PATH:$KSU_WORK_DIR/bin"
        if [ "$_mode" = wait ]; then
            "$BB" timeout 10 "$BB" sh "$_f" </dev/null >>"$LOG_FILE" 2>&1
        else
            # 后台阶段脚本：脱离会话，安装器/操作窗口关闭后继续运行
            "$BB" setsid "$BB" sh "$_f" </dev/null >>"$LOG_FILE" 2>&1 &
        fi
    )
}

# 新版本 system.prop 里已经删掉的属性：还原成第一次写入前的原始值
restore_removed_props() {
    _rdir=$1
    _rid=$2
    _sp="$PROPS_DIR/$_rid"
    [ -d "$_sp" ] || return 0
    _rpropfile="$_rdir/system.prop"
    for _rf in "$_sp"/*; do
        [ -f "$_rf" ] || continue
        _rname=${_rf##*/}
        case "$_rname" in
            *.unset) _rkey=${_rname%.unset} ;;
            *) _rkey=$_rname ;;
        esac
        [ -n "$_rkey" ] || continue
        # 新版本仍定义该属性则保留
        if [ -f "$_rpropfile" ] && awk -F= -v k="$_rkey" '$1==k {found=1} END{exit !found}' "$_rpropfile" 2>/dev/null; then
            continue
        fi
        say "  还原 system.prop: $_rkey"
        if [ -f "$_sp/$_rkey.unset" ]; then
            "$KSUD" resetprop --delete "$_rkey" >>"$LOG_FILE" 2>&1 || \
                "$KSUD" resetprop -n "$_rkey" "" >>"$LOG_FILE" 2>&1
        else
            _rold=$(cat "$_sp/$_rkey" 2>/dev/null)
            "$KSUD" resetprop -n "$_rkey" "$_rold" >>"$LOG_FILE" 2>&1
        fi
        rm -f "$_sp/$_rkey" "$_sp/$_rkey.unset" 2>/dev/null
    done
}

# 加载模块的 system.prop，并记录每个属性在首次写入前的原始值，便于后续热更新还原
load_props() {
    _ldir=$1
    _lid=$2
    _lf="$_ldir/system.prop"
    [ -f "$_lf" ] || return 0
    say "  加载 system.prop"
    _lsp="$PROPS_DIR/$_lid"
    mkdir -p "$_lsp" 2>/dev/null
    sed 's/\r$//' "$_lf" 2>/dev/null | while IFS= read -r _line; do
        case "$_line" in
            ''|'#'*) continue ;;
        esac
        case "$_line" in
            *=*) ;;
            *) continue ;;
        esac
        _key=${_line%%=*}
        _val=${_line#*=}
        [ -n "$_key" ] || continue
        if [ ! -f "$_lsp/$_key" ] && [ ! -f "$_lsp/$_key.unset" ]; then
            _old=$(getprop "$_key" 2>/dev/null)
            if [ -z "$_old" ]; then
                : > "$_lsp/$_key.unset" 2>/dev/null
            else
                printf '%s' "$_old" > "$_lsp/$_key" 2>/dev/null
            fi
        fi
        "$KSUD" resetprop -n "$_key" "$_val" >>"$LOG_FILE" 2>&1 || \
            say "  ! resetprop 失败: $_key"
    done
}

apply_one() {
    _id=$1
    _staged="$UPDATE_DIR/$_id"
    _live="$MODULES_DIR/$_id"

    [ -d "$_staged" ] || return 0
    rm -f "$STATE_DIR/$_id.result" 2>/dev/null

    case "$_id" in
        ''|*[!A-Za-z0-9._-]*|.*)
            say "跳过无效模块目录：$_id"
            printf 'skip' > "$STATE_DIR/$_id.result"
            return 0
            ;;
    esac

    if [ "$_id" = "$MODULE_ID" ]; then
        say "跳过自身：$_id"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ -f "$_staged/.ksu_hot_install" ]; then
        say "跳过 $_id：KernelSU 将自行热安装"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ -f "$SKIP_DIR/$_id" ]; then
        say "跳过 $_id：在跳过列表中"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ ! -f "$_staged/module.prop" ]; then
        say "跳过 $_id：缺少 module.prop"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if is_metamodule_dir "$_staged"; then
        say "跳过 $_id：元模块只能重启生效"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    if [ -f "$_staged/remove" ] || { [ -d "$_live" ] && [ -f "$_live/remove" ]; }; then
        say "跳过 $_id：待卸载模块请用管理器卸载后重启"
        printf 'skip' > "$STATE_DIR/$_id.result"
        return 0
    fi

    _had_disable=0
    [ -f "$_live/disable" ] && _had_disable=1

    _has_partition=0
    for _p in system vendor product system_ext odm oem; do
        [ -d "$_staged/$_p" ] && _has_partition=1
    done

    say "应用模块：$_id"

    # 旧版本先挪走（不立即删除，正在运行的进程/挂载可能还在引用它）
    _old=""
    if [ -d "$_live" ]; then
        _old="$TRASH_DIR/$_id.$(date +%s).$$"
        if ! mv "$_live" "$_old" 2>/dev/null; then
            say "  ! 无法移走旧版本，跳过 $_id"
            printf 'fail' > "$STATE_DIR/$_id.result"
            FAILED=$((FAILED + 1))
            return 1
        fi
    fi

    if ! mv "$_staged" "$_live" 2>/dev/null; then
        say "  ! 替换模块目录失败"
        [ -n "$_old" ] && mv "$_old" "$_live" 2>/dev/null
        printf 'fail' > "$STATE_DIR/$_id.result"
        FAILED=$((FAILED + 1))
        return 1
    fi

    rm -f "$_live/update" "$_live/.ksu_hot_install" 2>/dev/null

    # 旧版处于禁用状态时保持禁用（与 KernelSU 更新逻辑一致）
    if [ "$_had_disable" = "1" ]; then
        : > "$_live/disable"
        say "  旧版本为禁用状态，新版本保持禁用"
        printf 'ok' > "$STATE_DIR/$_id.result"
        APPLIED=$((APPLIED + 1))
        return 0
    fi

    # 1. SELinux 规则（只增不减，重启后自动清理旧规则）
    if [ -f "$_live/sepolicy.rule" ]; then
        say "  加载 sepolicy.rule"
        "$KSUD" sepolicy apply "$_live/sepolicy.rule" >>"$LOG_FILE" 2>&1 || \
            say "  ! sepolicy.rule 加载失败"
    fi

    # 2. post-fs-data 阶段
    run_stage "$_live" post-fs-data wait

    # 3. 还原新版本已删除的 system.prop，再加载新属性
    restore_removed_props "$_live" "$_id"
    load_props "$_live" "$_id"

    # 4. post-mount 阶段
    run_stage "$_live" post-mount wait

    # 5. 后台服务阶段
    run_stage "$_live" service bg

    # 6. boot-completed 阶段（系统已经启动完成，直接运行）
    run_stage "$_live" boot-completed bg

    # 7. 分区文件（system/vendor/...）自动通过元模块重挂载
    if [ "$_has_partition" = "1" ]; then
        if [ -f "$NO_MOUNT_FILE" ]; then
            say "  含分区文件，已关闭自动重挂载（$NO_MOUNT_FILE），重启后生效"
        elif [ -f "$METAMODULE_DIR/metamount.sh" ]; then
            say "  含分区文件，自动重新执行元模块挂载"
            ( export ASH_STANDALONE=1 KSU=true PATH="$PATH:$KSU_WORK_DIR/bin"; \
              "$BB" sh "$METAMODULE_DIR/metamount.sh" </dev/null >>"$LOG_FILE" 2>&1 ) || \
                say "  ! 元模块重新挂载失败，分区文件将在下次重启生效"
        else
            say "  注意：含 system/ 等分区文件，未检测到 meta-overlayfs，重启后生效"
        fi
    fi

    # 8. 是否需要注入 Zygote（Zygisk / LSPosed 一类）
    if is_zygote_module "$_live"; then
        NEED_ZYGOTE=1
        if [ -f "$AUTO_ZYGOTE_FILE" ]; then
            say "  需要 Zygote 注入：本批应用完成后自动重启 Zygote"
        else
            say "  注意：需要 Zygote 注入，重启或执行 setprop ctl.restart zygote 后生效（可在 WebUI 开启自动重启 Zygote）"
        fi
    fi

    # 清理该模块的失败计数
    rm -f "$STATE_DIR/$_id.fail" "$SKIP_DIR/$_id" 2>/dev/null
    printf 'ok' > "$STATE_DIR/$_id.result"
    APPLIED=$((APPLIED + 1))
    say "  ✓ $_id 已应用"
    return 0
}

# 参数：指定模块 ID 列表；无参数则处理全部
if [ "$#" -gt 0 ]; then
    for _id in "$@"; do
        apply_one "$_id" || true
    done
else
    say "=== 扫描待生效模块 ==="
    _any=0
    for _d in "$UPDATE_DIR"/*; do
        [ -d "$_d" ] || continue
        _any=1
        apply_one "${_d##*/}" || true
    done
    [ "$_any" = "0" ] && say "没有待生效的模块"
fi

# 本批里只要有一个模块需要 Zygote，且开关打开，就统一重启一次 Zygote
if [ "$NEED_ZYGOTE" = "1" ] && [ -f "$AUTO_ZYGOTE_FILE" ]; then
    say "=== 自动重启 Zygote（应用界面会短暂重启） ==="
    notify "正在重启 Zygote，使注入类模块生效"
    /system/bin/setprop ctl.restart zygote >>"$LOG_FILE" 2>&1 || \
        "$KSUD" resetprop ctl.restart zygote >>"$LOG_FILE" 2>&1 || \
        say "  ! 重启 Zygote 失败，请手动重启"
    sleep 1
fi

refresh_status
if [ $((APPLIED + FAILED)) -gt 0 ]; then
    notify "热安装完成：成功 $APPLIED 个，失败 $FAILED 个"
fi

say "=== 完成：成功 $APPLIED 个，失败 $FAILED 个 ==="
[ "$FAILED" = "0" ]
