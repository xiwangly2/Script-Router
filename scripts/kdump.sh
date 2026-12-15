#!/usr/bin/env bash
# Remove the boot-time reservation. Never unload a live crash kernel or reboot.
set -euo pipefail
export LC_ALL=C
shopt -s nullglob

die() { echo "$*" >&2; exit 1; }
case "${1:-}" in
  --check|-y|--yes|'') mode=${1:-ask} ;;
  *) echo "用法：bash kdump.sh [--check | -y]"; exit 2 ;;
esac
(( $# <= 1 )) || die "参数过多"
[[ $(uname -s) == Linux ]] || die "仅支持 Linux"

firmware=非UEFI
case $(uname -m) in x86_64|i?86) firmware=BIOS ;; esac
[[ ! -d /sys/firmware/efi ]] || firmware=UEFI
echo "系统：$(uname -m) / $firmware / $(awk -F '"' '/^PRETTY_NAME=/{print $2}' /etc/os-release 2>/dev/null || true)"
running=$(awk '{for(i=1;i<=NF;i++) if ($i ~ /^crashkernel=/) print $i}' /proc/cmdline)
echo "本次启动：${running:-无 crashkernel 参数}"
reserved=unknown
for size in /sys/kernel/kexec_crash_size /sys/kernel/kexec/crash_size; do
  if [[ -r $size ]]; then reserved=$(<"$size"); break; fi
done
if [[ $reserved =~ ^[0-9]+$ ]]; then
  echo "内核报告的 kdump 预留：$((reserved / 1048576)) MiB（$reserved 字节）"
else
  echo "内核未提供预留量，无法估算可回收内存。"
fi

unsupported() {
  echo "仅检测，未修改。$*" >&2
  [[ $mode == --check ]] && exit 0
  exit 1
}
if [[ -f /.dockerenv || -f /run/.containerenv ]] || grep -qi microsoft /proc/version ||
    (command -v systemd-detect-virt >/dev/null && systemd-detect-virt -qc); then
  unsupported "请在实际启动内核的主机上运行。"
fi
[[ $(uname -m) != s390* ]] || unsupported "不自动修改 zipl。"
if [[ $mode != --check ]]; then
  (( EUID == 0 )) || die "请用 root 运行，或传入 --check 仅检测。"
  exec 9>/run/script-router-kdump.lock
  flock -n 9 || die "无法锁定配置，请确认已安装 flock 且没有其他操作正在进行。"
fi

# Only remove complete, literal tokens. Do not source GRUB defaults or edit comments.
filter_args() {
  local kind
  case "$1" in
    */loader/entries/*) kind=options ;;
    /etc/kernel/cmdline) kind=cmdline ;;
    *) kind=grub ;;
  esac
  awk -v kind="$kind" '
    function clean(value,   token,out) {
      if (value ~ /[\\()\140"\047]/) return value
      while (match(value,/[^ \t]+/)) {
        token=substr(value,RSTART,RLENGTH)
        if (token !~ /^crashkernel=[a-zA-Z0-9,:@.-]+$/)
          out=out substr(value,1,RSTART+RLENGTH-1)
        value=substr(value,RSTART+RLENGTH)
      }
      sub(/^[ \t]+/,"",out)
      return out value
    }
    /crashkernel=/ && !/^[ \t]*#/ {
      if (kind=="grub" && match($0,/^[ \t]*(export[ \t]+)?GRUB_CMDLINE_LINUX(_DEFAULT)?=/)) {
        key=substr($0,1,RLENGTH)
        rhs=substr($0,RLENGTH+1)
        if (match(rhs,/^("[^"]*"|\047[^\047]*\047|[^ \t\047"]+)[ \t]*(#.*)?$/)) {
          q=substr(rhs,1,1)
          if (q=="\"" || q=="\047") {
            end=index(substr(rhs,2),q)+1
            value=substr(rhs,2,end-2)
            tail=substr(rhs,end+1)
          } else {
            match(rhs,/^[^ \t]+/)
            value=substr(rhs,1,RLENGTH)
            tail=substr(rhs,RLENGTH+1)
            q="\""
          }
          if (value ~ /(^|[ \t])crashkernel=/ && clean(value)!=value)
            $0=key q clean(value) q tail
        }
      } else if (kind=="options" && $1=="options") $0=clean($0)
      else if (kind=="cmdline") $0=clean($0)
    }
    {print}
  ' "$1"
}

has_arg() { grep -E '(^|[[:space:]"])crashkernel=' >/dev/null; }
linux_line='^[[:space:]]*(linux|linux16|linuxefi)[[:space:]]+'
inputs=()
entries=(/boot/loader/entries/*.conf)
# bootctl status also lists installed loaders. Only inspect the current one.
loader=$(bootctl --no-pager status 2>/dev/null |
  awk '/^Current Boot Loader:/ {current=1; next} /^[^ ]/ {current=0}
       current && /Product:/ {print $2}' || true)
uki=(/boot/EFI/Linux/*.efi /boot/efi/EFI/Linux/*.efi /efi/EFI/Linux/*.efi)
(( ! ${#uki[@]} )) || unsupported "检测到统一内核镜像（UKI），请使用发行版的镜像工具。"
if [[ $loader == systemd-boot ]]; then
  backend=systemd-boot
  boot=$(bootctl -x) || unsupported "无法确定 systemd-boot 启动分区。"
  [[ $boot == /boot || $boot == /efi || $boot == /boot/efi ]] || unsupported "非标准启动分区。"
  [[ -r /etc/machine-id ]] || unsupported "缺少 machine-id。"
  id=$(</etc/machine-id)
  [[ $id =~ ^[a-f0-9]{32}$ ]] || unsupported "无法确认本机启动项。"
  entries=("$boot"/loader/entries/"$id"-*.conf)
  (( ${#entries[@]} )) || unsupported "没有本机的 Type #1 启动项，无法修改 UKI。"
  for f in "${entries[@]}"; do
    grep -Eq '^[[:space:]]*linux[[:space:]]+' "$f" || unsupported "无法确认启动项 $f。"
    inputs+=("$f")
  done
elif (( ${#entries[@]} )); then
  backend=grubby
  command -v grubby >/dev/null || unsupported "发现 BLS 启动项，但没有 grubby。"
  before=$(grubby --info=ALL) || unsupported "grubby 无法读取启动项。"
  grep -q '^args=' <<< "$before" || unsupported "grubby 没有返回内核参数。"
else
  backend=GRUB
  cfg=/boot/grub/grub.cfg
  mkconfig=grub-mkconfig
  if [[ -f /boot/grub2/grub.cfg ]]; then
    [[ ! -f $cfg ]] || unsupported "发现多份 GRUB 配置，无法确定实际启动路径。"
    cfg=/boot/grub2/grub.cfg
    mkconfig=grub2-mkconfig
  fi
  if [[ $firmware == UEFI && -L /etc/grub2-efi.cfg ]]; then
    cfg=$(readlink -e /etc/grub2-efi.cfg) || unsupported "GRUB EFI 链接失效。"
    mkconfig=grub2-mkconfig
  fi
  [[ $cfg == /boot/*/grub.cfg && -f $cfg && ! -L $cfg ]] || unsupported "找不到明确的 GRUB 配置。"
  grep -Eq "$linux_line" "$cfg" || unsupported "没有可验证的 Linux 启动项，跳过 EFI 跳转文件。"
  command -v "$mkconfig" >/dev/null || unsupported "未安装 $mkconfig。"
  echo "目标：$cfg"
fi
echo "引导方式：$backend"
if [[ $backend != systemd-boot ]]; then
  inputs+=(/etc/default/grub /etc/default/grub.d/*.cfg)
fi
if [[ $backend != GRUB ]]; then inputs+=(/etc/kernel/cmdline); fi

changes=()
for f in "${inputs[@]}"; do
  [[ -f $f ]] || continue
  filtered=$(filter_args "$f")
  if [[ $filtered != "$(<"$f")" ]]; then
    [[ ! -L $f ]] || unsupported "跳过符号链接 $f。"
    changes+=("$f")
    echo "将移除 crashkernel 参数：$f"
  fi
done

if [[ $backend == grubby ]] && has_arg <<< "$before"; then
  echo "将更新 grubby 管理的所有内核启动项。"
elif (( ! ${#changes[@]} )); then
  if [[ $backend == GRUB ]] && grep -E "$linux_line" "$cfg" | has_arg; then
    unsupported "启动项仍含 crashkernel，未找到可安全修改的静态参数。"
  fi
  echo "未找到需要修改的预留参数。若当前仍有预留，请核对实际启动项和是否已重启。"
  exit 0
fi
echo "下次启动后将无法用 kdump 保存内核崩溃转储。不会自动重启。"
[[ $mode != --check ]] || exit 0
if [[ $mode == ask ]]; then
  read -r -p "确认备份并关闭 kdump 预留？[y/N] " answer || exit 1
  [[ $answer == y || $answer == Y ]] || exit 0
fi

# Keep original paths under a private directory. grubby may change grubenv and
# defaults as well as the BLS snippets, depending on the distribution.
umask 077
backup=$(mktemp -d /var/tmp/script-router-kdump.XXXXXXXX)
echo "原始配置备份：$backup"
files=()
# Bash before 4.4 treats "${array[@]}" as unset for an empty array under -u.
if (( ${#changes[@]} )); then files+=("${changes[@]}"); fi
if [[ $backend == GRUB ]]; then
  files+=("$cfg")
elif [[ $backend == grubby ]]; then
  files+=("${entries[@]}" /etc/default/grub /etc/kernel/cmdline /boot/grub2/grubenv /boot/efi/EFI/*/grubenv)
fi
saved=()
for f in "${files[@]}"; do
  [[ -f $f ]] || continue
  f=$(readlink -e "$f")
  [[ ! -f $backup$f ]] || continue
  mkdir -p "$backup${f%/*}"
  cp -p "$f" "$backup$f"
  saved+=("$f")
done

tmp=
rollback() {
  local status=$? file
  trap - EXIT
  [[ -z $tmp ]] || rm -f -- "$tmp" "$tmp.new"
  echo "引导更新失败，正在还原。请核对配置后再重启。" >&2
  for file in "${saved[@]}"; do
    cmp -s "$backup$file" "$file" && continue
    cp -p "$backup$file" "$file" || echo "恢复失败：$file，原件在 $backup$file" >&2
  done
  exit "$status"
}
trap rollback EXIT
trap 'exit 1' HUP INT TERM
for ((i=0; i<${#changes[@]}; i++)); do
  f=${changes[i]}
  tmp=$(mktemp "$f.XXXXXXXX")
  cp -a "$f" "$tmp"
  filter_args "$f" > "$tmp"
  if [[ $f == /etc/default/grub* ]]; then bash -n "$tmp"; fi
  mv -f "$tmp" "$f"
  tmp=
done

case $backend in
  GRUB)
    # Never let a failed generator truncate a working grub.cfg.
    tmp=$(mktemp "$cfg.XXXXXXXX")
    "$mkconfig" -o "$tmp"
    grep -Eq "$linux_line" "$tmp" || die "新 GRUB 配置没有 Linux 启动项。"
    if (( $(grep -Ec "$linux_line" "$tmp") < $(grep -Ec "$linux_line" "$cfg") )); then
      die "新 GRUB 配置的 Linux 启动项减少，请手动核对。"
    fi
    if grep -E "$linux_line" "$tmp" | has_arg; then die "新启动项仍包含 crashkernel。"; fi
    if command -v grub-script-check >/dev/null; then grub-script-check "$tmp"; fi
    chmod --reference="$cfg" "$tmp"
    chown --reference="$cfg" "$tmp"
    mv -f "$tmp" "$cfg"
    ;;
  grubby)
    grubby --update-kernel=ALL --remove-args=crashkernel
    after=$(grubby --info=ALL)
    [[ $(grep -c '^args=' <<< "$after") == "$(grep -c '^args=' <<< "$before")" ]] ||
      die "grubby 启动项数量异常。"
    if has_arg <<< "$after"; then die "grubby 启动项仍包含 crashkernel。"; fi
    ;;
  systemd-boot)
    if grep -hE '^[[:space:]]*options[[:space:]]' "${entries[@]}" | has_arg; then
      die "systemd-boot 仍包含 crashkernel。"
    fi
    ;;
esac
trap - EXIT HUP INT TERM
echo "已更新启动参数。请择时手动重启，再运行 --check 确认预留量。"
