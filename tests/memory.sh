#!/usr/bin/env bash
# shellcheck disable=SC2016 # Stub commands expand variables inside the chroot.
# Run on Linux with user namespaces. The scripts see a disposable chroot with
# no real /boot, /proc, /dev or swap tools, even when the test is run as root.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf -- "$box"' EXIT
mkdir -p "$box"/{bin,etc/default/grub.d,boot/grub,dev,proc,sys/kernel,run,var/tmp}
cp scripts/{kdump,swap}.sh "$box/"
for cmd in bash awk grep cmp chmod chown cp dd flock mkdir mktemp mv readlink rm rmdir stat uname cat; do
  cp -L "$(type -P "$cmd")" "$box/bin/$cmd"
done
ldd "$box"/bin/* | awk '/=> \// {print $3} $1 ~ /^\// && $1 !~ /:$/ {print $1}' | sort -u |
  while read -r lib; do cp -L --parents "$lib" "$box"; done

run() { unshare -Ur chroot "$box" /bin/bash "$@"; }
fails() { if run "$@" > "$box/output" 2>&1; then echo "Unexpected success: $*"; exit 1; fi; }
stub() {
  printf '#!/bin/bash\nset -eu\n%s\n' "$2" > "$box/bin/$1"
  chmod +x "$box/bin/$1"
}
cd "$box"
touch dev/{null,zero} proc/version
echo 'PRETTY_NAME="Test Linux"' > etc/os-release
echo 'root=/dev/vda crashkernel=2G-16G:512M,16G-:768M' > proc/cmdline
echo 536870912 > sys/kernel/kexec_crash_size
cat > etc/default/grub <<'EOF'
# GRUB_CMDLINE_LINUX="crashkernel=512M"
GRUB_CMDLINE_LINUX="console=ttyS0,115200 crashkernel=2G-16G:512M,16G-:768M panic=5" # keep
GRUB_CMDLINE_LINUX_DEFAULT='crashkernel=64M,low crashkernel=128M,high quiet'
EOF
echo 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT crashkernel=auto"' > etc/default/grub.d/kdump.cfg
echo 'linux /kernel crashkernel=512M' > boot/grub/grub.cfg
cp etc/default/grub before
cp boot/grub/grub.cfg menu
stub grub-mkconfig 'echo "linux /kernel crashkernel=512M" > "$2"'
run /kdump.sh --check | grep '512 MiB'
run /kdump.sh <<< n
cmp before etc/default/grub
fails /kdump.sh -y
cmp before etc/default/grub
cmp menu boot/grub/grub.cfg
grep -q 'crashkernel=auto' etc/default/grub.d/kdump.cfg
stub grub-mkconfig 'echo "linux /kernel" > "$2"'
run /kdump.sh -y
grep -Fx '# GRUB_CMDLINE_LINUX="crashkernel=512M"' etc/default/grub
grep -Fx 'GRUB_CMDLINE_LINUX="console=ttyS0,115200 panic=5" # keep' etc/default/grub
grep -Fx "GRUB_CMDLINE_LINUX_DEFAULT='quiet'" etc/default/grub
grep -Fx 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT"' etc/default/grub.d/kdump.cfg
stub grub-mkconfig 'exit 1'
run /kdump.sh -y

mkdir -p boot/loader/entries sys/firmware/efi etc/kernel
entry=boot/loader/entries/test.conf
echo 'options root=/dev/vda crashkernel=auto' > "$entry"
fails /kdump.sh -y
stub grubby 'if [[ $1 == --info=ALL ]]; then echo "args=\"$(cat /boot/loader/entries/test.conf)\""
  else echo broken > /boot/loader/entries/test.conf; exit 1; fi'
fails /kdump.sh -y
grep -q 'crashkernel=auto' "$entry"
stub grubby 'if [[ $1 == --info=ALL ]]; then echo "args=\"$(cat /boot/loader/entries/test.conf)\""
  else [[ $* == "--update-kernel=ALL --remove-args=crashkernel" ]]
    echo "options root=/dev/vda" > /boot/loader/entries/test.conf; fi'
run /kdump.sh -y
grep -Fx 'options root=/dev/vda' "$entry"

id=1234567890abcdef1234567890abcdef
echo "$id" > etc/machine-id
stub bootctl 'if [[ $1 == -x ]]; then echo /boot; else printf "Current Boot Loader:\n   Product: systemd-boot 258\n"; fi'
echo 'root=UUID=xyz crashkernel=256M' > etc/kernel/cmdline
echo 'options crashkernel=other' > "$entry"
printf 'linux /vmlinuz\noptions root=UUID=xyz crashkernel=256M\n' > "boot/loader/entries/$id-1.conf"
run /kdump.sh -y
grep -Fx 'root=UUID=xyz' etc/kernel/cmdline
grep -Fx 'options root=UUID=xyz' "boot/loader/entries/$id-1.conf"
grep -Fx 'options crashkernel=other' "$entry"
mkdir -p boot/EFI/Linux
touch boot/EFI/Linux/kernel.efi
fails /kdump.sh -y

echo '/dev/zram0 partition 524288 0 100' > proc/swaps
echo 'MemAvailable: 102400 kB' > proc/meminfo
echo '/dev/sdb none swap sw 0 0' > etc/fstab
stub findmnt 'echo ext4'
stub df 'printf "disk\nroot 0 0 9999999\n"'
stub blkid 'if [[ $3 == UUID ]]; then echo test-id; else echo swap; fi'
stub mkswap 'exit 0'
stub swapon 'exit 1'
stub swapoff 'exit 1'
run /swap.sh <<< 0
fails /swap.sh on 0G -y
fails /swap.sh on 20G -y
fails /swap.sh on 1M -y
[[ ! -e swapfile.script-router ]]
touch swapfile.script-router
fails /swap.sh on -y
fails /swap.sh off -y
rm swapfile.script-router
stub swapon 'echo "$1 file 1020 0 -1" >> /proc/swaps'
run /swap.sh on 1M -y
run /swap.sh on -y
[[ $(grep -c script-router etc/fstab) == 1 ]]
fails /swap.sh off -y
[[ -f swapfile.script-router ]]
stub swapoff '[[ $1 == /swapfile.script-router ]]; echo "/dev/zram0 partition 524288 0 100" > /proc/swaps'
run /swap.sh off -y
run /swap.sh off -y
[[ ! -e swapfile.script-router && $(<etc/fstab) == '/dev/sdb none swap sw 0 0' ]]
echo "Memory script tests passed."
