#!/usr/bin/env bash
# Only manage our own swap file. Other files, partitions and zram stay untouched.
set -euo pipefail
export LC_ALL=C
umask 077
file=/swapfile.script-router
fstab=/etc/fstab
die() { echo "$*" >&2; exit 1; }
usage() { echo "用法：bash swap.sh [--check | on [大小，如 512M 或 2G] | off] [-y]"; exit 2; }

yes=no
args=()
for arg in "$@"; do
  case $arg in
    -y|--yes) yes=yes ;;
    *) args+=("$arg") ;;
  esac
done
if (( ${#args[@]} )); then set -- "${args[@]}"; else set --; fi
[[ $(uname -s) == Linux && -r /proc/swaps ]] || die "当前系统不支持 Linux swap。"
echo "当前 Swap（大小和已用量单位为 KiB）："
cat /proc/swaps
action=${1:-menu}
if [[ $action == menu ]]; then
  echo "1. 开启专用 Swap 文件   2. 移除专用 Swap 文件   0. 退出"
  read -r -p "请选择：" choice || exit 1
  case $choice in
    1) action=on ;;
    2) action=off ;;
    0) exit 0 ;;
    *) usage ;;
  esac
fi
case $action in
  --check|status) (( $# <= 1 )) || usage; exit 0 ;;
  on) (( $# <= 2 )) || usage ;;
  off) (( $# <= 1 )) || usage ;;
  *) usage ;;
esac
(( EUID == 0 )) || die "请用 root 运行。"
if [[ -f /.dockerenv || -f /run/.containerenv ]] || grep -qi microsoft /proc/version ||
    (command -v systemd-detect-virt >/dev/null && systemd-detect-virt -qc); then
  die "请在 Linux 虚拟机或物理主机上管理 swap。"
fi
[[ -f $fstab && ! -L $fstab ]] || die "无法安全更新 $fstab。"
for cmd in swapon swapoff blkid flock; do
  command -v "$cmd" >/dev/null || die "缺少命令 $cmd，请安装 util-linux。"
done
exec 9>/run/script-router-swap.lock
flock -n 9 || die "另一个 swap 操作正在进行。"

active() { awk -v f="$file" '$1==f {found=1} END{exit !found}' /proc/swaps; }
entry() { echo "$file none swap sw 0 0 # Script-Router:$1"; }
uuid() { blkid -p -s UUID -o value "$file"; }
current=$(awk -v f="$file" '$1==f {print}' "$fstab")
managed=no
if [[ -e $file || -L $file || -n $current ]] || active; then
  [[ -f $file && ! -L $file && $(stat -c '%u:%h:%a' "$file") == 0:1:600 ]] ||
    die "$file 已存在或记录异常，拒绝覆盖或删除。"
  id=$(uuid) || die "无法识别 $file。"
  [[ -n $id && $current == "$(entry "$id")" && $(blkid -p -s TYPE -o value "$file") == swap ]] ||
    die "文件和 fstab 标记不匹配，拒绝操作。"
  managed=yes
fi

if [[ $action == on ]]; then
  if [[ $managed == yes ]]; then
    if [[ -n ${2:-} ]]; then echo "保留已有文件。如需调整大小，请先移除再创建。"; fi
    if active; then echo "$file 已开启。"; exit 0; fi
    echo "将重新启用 $file。"
  else
    size=${2:-}
    if [[ -z $size && $yes == no ]]; then read -r -p "Swap 大小（例如 512M、2G，默认 1G）：" size || exit 1; fi
    size=${size:-1G}
    [[ $size =~ ^([1-9][0-9]{0,6})([MmGg])$ ]] || usage
    mib=${BASH_REMATCH[1]}
    if [[ ${BASH_REMATCH[2]} == [Gg] ]]; then mib=$((mib * 1024)); fi
    fs=$(findmnt -no FSTYPE -T /)
    case $fs in
      ext[234]|xfs) command -v mkswap >/dev/null || die "缺少 mkswap。" ;;
      btrfs)
        command -v btrfs >/dev/null || die "需要 btrfs-progs 的 mkswapfile 命令。"
        echo "注意：启用后 Btrfs 根子卷无法创建快照，依赖根快照的系统请取消。"
        ;;
      *) die "暂不支持在 $fs 上自动创建 swap 文件。" ;;
    esac
    free_kb=$(df -Pk / | awk 'NR==2 {print $4}')
    if [[ ! $free_kb =~ ^[0-9]+$ ]] || (( free_kb < (mib + 256) * 1024 )); then
      die "磁盘空间不足，创建后至少需保留 256 MiB。"
    fi
    echo "将在 $fs 上新增 $mib MiB 的 $file，立即启用并写入 $fstab。"
  fi
else
  if [[ $managed == no ]]; then echo "没有脚本创建的 swap 文件。"; exit 0; fi
  echo "将停用并删除 $file，保留其他 swap。"
fi
if [[ $yes != yes ]]; then
  read -r -p "确认操作？[y/N] " answer || exit 1
  [[ $answer == y || $answer == Y ]] || exit 0
fi

if [[ $action == on && $managed == yes ]]; then
  swapon "$file"
  exit 0
fi
backup=$(mktemp /var/tmp/script-router-fstab.XXXXXXXX)
cp "$fstab" "$backup"
echo "fstab 备份：$backup"
tmp=$(mktemp /etc/.fstab.XXXXXXXX)
created=no
staging=
stopped=no
cleanup() {
  rm -f -- "$tmp"
  if [[ -n $staging ]]; then
    rm -f -- "$staging/swap"
    rmdir "$staging"
  fi
  if [[ $created == yes ]]; then
    if active; then swapoff "$file" || { echo "请手动核对仍在使用的 $file。" >&2; return; }; fi
    rm -f -- "$file"
  elif [[ $stopped == yes ]]; then
    swapon "$file" || echo "请手动重新启用 $file。" >&2
  fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -a "$fstab" "$tmp"
if [[ $action == on ]]; then
  if [[ $fs == btrfs ]]; then
    staging=$(mktemp -d /.script-router-swap.XXXXXXXX)
    btrfs filesystem mkswapfile --size "${mib}M" "$staging/swap"
    mv -nT "$staging/swap" "$file"
    [[ ! -e $staging/swap ]] || die "目标文件已存在。"
    created=yes
    rmdir "$staging"
    staging=
  else
    (set -C; : > "$file")
    created=yes
    dd if=/dev/zero of="$file" bs=1M count="$mib" conv=notrunc
    mkswap "$file"
  fi
  chmod 600 "$file"
  id=$(uuid)
  [[ -n $id ]] || die "无法读取 swap UUID。"
  awk '{print}' "$backup" > "$tmp"
  entry "$id" >> "$tmp"
  swapon "$file"
  active || die "内核未启用 $file。"
else
  awk -v f="$file" '$1!=f' "$backup" > "$tmp"
  if active; then
    used=$(awk -v f="$file" '$1==f {print $4}' /proc/swaps)
    available=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    (( used == 0 || available > used + 65536 )) || die "可用内存不足，已取消移除。"
    swapoff "$file"
    stopped=yes
  fi
fi
cmp -s "$backup" "$fstab" || die "fstab 已被其他进程修改，取消操作。"
mv -f "$tmp" "$fstab"
trap - EXIT HUP INT TERM
if [[ $action == off ]]; then rm -- "$file"; fi
if [[ -d /run/systemd/system ]]; then
  systemctl daemon-reload || echo "请手动执行 systemctl daemon-reload。" >&2
fi
echo "Swap 已更新。"
cat /proc/swaps
