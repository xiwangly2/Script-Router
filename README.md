# Script-Router

一条命令打开 Linux 脚本菜单。用浏览器访问 **[k7s.top](https://k7s.top/)** 可以按用途查找命令、切换参数和一键复制。网页只复制命令，执行前请在目标机器的终端里核对内容。

[快速开始](#start) · [菜单速查](#menu) · [kdump 与 Swap](#memory) · [重启排查](#kexec) · [frp](#frp) · [镜像与集群](#images) · [短链接](#links) · [换域名与部署](#deploy)

<a id="start"></a>
## 快速开始

**最简单的用法是打开上方网站，直接复制首页命令。** 网页会使用当前站点的地址。下面的示例共用一个 Bash 变量，使用自建站点时只改这一行。地址不带末尾斜杠。

```bash
ROUTER_URL=https://k7s.top
```

在同一终端任选以下一种方式启动。需要交互时请保留终端输入，不要把脚本通过管道喂给 `bash`。

```bash
bash <(curl -fsSL "${ROUTER_URL:?}")
```

```bash
bash <(wget -qO- "${ROUTER_URL:?}")
```

需要管理员权限时，可先下载、阅读，再用 `sudo` 运行。请在自己可控的目录内操作，`-o` 会覆盖同名文件。

```bash
curl -fsSL "${ROUTER_URL:?}/main.bash" -o main.bash && less main.bash
```

```bash
sudo bash main.bash
```

根路径会根据请求客户端分流。curl 和 wget 拿到 [index.sh](scripts/index.sh)，它会再下载 [main.bash](scripts/main.bash)。浏览器看到命令页，PowerShell 拿到 [index.ps1](scripts/index.ps1)，目前仅输出问候语。查看单个脚本请用下方源码链接或在终端执行 `curl -fsSL "${ROUTER_URL:?}/arch.sh"`。

<a id="menu"></a>
## 菜单速查

每次打开只执行一项，输入选项后按回车。`0 → 9` 表示先输入 `0`，进入快捷菜单后再输入 `9`。除查看架构等只读操作外，多数选项需要管理员权限，部分选项选中后立即修改系统。

| 输入 | 功能 | 用法与限制 |
|---|---|---|
| `1` | [查看架构](scripts/arch.sh) | 输出原始架构和下载包名，例如 `x86_64 → amd64`、`aarch64 → arm64` |
| `2`、`3`、`4` | 安装、更新、卸载 | 占位入口，尚未实现通用软件管理 |
| `5` | [配置软件源](scripts/setup_sources.sh) | 手动选择发行版编号，请先看下方版本说明 |
| `1panel` | 安装 1Panel | 小写输入。按 `/etc/os-release` 选安装器，部分分支会先安装 Docker。仅在准备好安装面板的机器运行 |
| `0 → 1` | SELinux | 修改配置并尝试切换运行模式。会降低系统防护，不建议作为常规初始化步骤 |
| `0 → 1.1` | firewalld | 停止服务并关闭开机自启。操作前核对防火墙规则和云安全组 |
| `0 → 2` | root SSH 登录 | 只替换匹配的 `PermitRootLogin` 示例行并尝试重载 SSH。先保留已有会话，优先使用普通用户和密钥 |
| `0 → 3` | vi-tiny 插入模式 | 对 Debian 系的 `/etc/vim/vimrc.tiny` 设置 `nocompatible` |
| `0 → 4` | 设置系统代理 | 按提示输入可信代理地址，如 `http://127.0.0.1:7890`。会写入并加载 `/etc/profile`，请勿提供密码或 shell 表达式。重新登录后检查 |
| `0 → 5` | 清除系统代理 | 删除 `/etc/profile` 中匹配的三种代理导出行，包括手工添加的同名配置。先备份，再重新登录 |
| `0 → 6` | 安装 Docker | 下载并执行 Docker 安装脚本。完成后用 `docker version` 检查 |
| `0 → 7` | 配置 Docker Buildx | 需要运行中的 Docker 和 Buildx。使用特权容器注册 binfmt，创建并选中 `mybuilder`。用 `docker buildx ls` 检查，同名构建器已存在时不要重复创建 |
| `0 → 8` | 构建 yay | 面向 Arch Linux。`pacman` 安装依赖需要管理员权限，`makepkg` 需要普通用户，建议按下方分步执行 |
| `0 → 9` | 关闭 kdump 预留 | 先查看可回收量，确认后更新启动项，手动重启生效 |
| `0 → 10` | 管理 Swap | 查看状态，再选 `1` 开启、`2` 移除、`0` 退出 |

### 不进菜单查看架构

```bash
bash <(curl -fsSL "${ROUTER_URL:?}/arch.sh")
```

### 软件源

先检查脚本中与你的发行版对应的分支，备份软件源配置。版本编号来自脚本，旧版本镜像可能已下线。

```bash
curl -fsSL "${ROUTER_URL:?}/setup_sources.sh" -o setup_sources.sh && less setup_sources.sh
```

确认后用 `sudo bash setup_sources.sh` 打开选择界面。`1` Ubuntu 22.04 和 `2` Debian 12 目前都把清华镜像域名替换为 `deb.debian.org`，只处理 `/etc/apt/sources.list`。**请跳过 Ubuntu 分支**，Debian 用户也要检查仓库路径和新版 `.sources` 文件。

其他选项为 `3` CentOS 7、`4` Fedora 30、`5` OpenBSD、`6` Alpine、`7` Arch Linux、`8` openSUSE Tumbleweed、`9` openSUSE Leap 15.3、`10` OpenWrt。Arch 分支会升级软件包，openSUSE 分支会先禁用现有仓库。

### 在 Arch Linux 分步安装 yay

使用普通用户执行，只有安装依赖时提权。

```bash
sudo pacman -S --needed git base-devel
git clone https://aur.archlinux.org/yay.git
cd yay && less PKGBUILD
```

核对构建脚本后，在 `yay` 目录执行 `makepkg -si`。

<a id="memory"></a>
## 小内存云服务器（穷鬼玩法）

从主菜单选 **0** 进入快捷菜单。选 **9** 检查并关闭 kdump 内存预留，选 **10** 管理 Swap。两项独立使用，默认确认后才修改。也可以单独下载，或在仓库里直接运行 `scripts/` 下的同名文件。

### 9 · 关闭 kdump 预留

先看内核报告的实际预留量。若为 0，当前没有这部分内存可回收。[腾讯云社区示例](https://cloud.tencent.com/developer/article/2381722)中 4 GiB 的机器预留了 512 MiB，具体取决于内核参数和机器配置。

```bash
curl -fsSL "${ROUTER_URL:?}/kdump.sh" -o kdump.sh && sudo bash kdump.sh --check
```

脚本移除启动参数 `crashkernel=`，保留当前内核和服务状态，不卸载软件、不自动重启。**重启后将失去 kdump 内核崩溃转储能力。** 需要排查内核故障的机器请保留预留。操作前请确认有云控制台或救援入口。

确认不需要内核转储后再执行以下命令，默认会再次询问。已核对配置时可加 `-y` 跳过询问。重启后用 `sudo bash kdump.sh --check` 复查。

```bash
sudo bash kdump.sh
```

| 检测到的引导方式 | 处理范围 |
|---|---|
| GRUB / GRUB2（BIOS、UEFI） | 检查 `/etc/default/grub` 和 `grub.d/*.cfg` 中的静态参数，生成并检查新菜单，跳过 EFI 跳转文件 |
| BLS + grubby（常见于 RHEL 系） | 用 `grubby` 更新所有已安装内核并回读参数 |
| systemd-boot | 仅处理与本机 machine-id 匹配的 Type #1 Linux 条目和已有的 `/etc/kernel/cmdline` |
| UKI、zipl、容器、WSL 或无法识别的布局 | 只提示，不写入引导配置 |

更新失败会尝试还原。备份目录 `/var/tmp/script-router-kdump.*` 保留原路径结构。需要回退时，核对并恢复对应文件，再重启。若期间更新过内核，请用发行版工具重新生成启动项，避免覆盖新菜单。

<a id="kexec"></a>
#### Debian 重启后仍然预留内存怎么办？

如果 GRUB 启动项已经没有 `crashkernel=`，重启后 `/proc/cmdline` 却仍有旧参数，先查是否走了 [kexec 快速重启](https://manpages.debian.org/bookworm/kexec-tools/kexec.8.en.html)。一台 Debian 12 云主机实测就因复用 `crashkernel=384M-:128M` 继续预留 128 MiB。

**第一步，核对运行状态和上次关机日志。** 以下命令只读取信息。在 root 终端运行，日志没有保留时请结合启动配置判断。

```bash
grep -o 'crashkernel=[^ ]*' /proc/cmdline
cat /sys/kernel/kexec_crash_size
grep -nE '^[[:space:]]*linux(16|efi)?[[:space:]].*crashkernel=' /boot/grub/grub.cfg
journalctl -b -1 -u kexec-load.service -u kexec.service --no-pager
```

**第二步，确认这台机器支持一次性跳过 kexec。**

```bash
grep -E '^(LOAD_KEXEC|USE_GRUB_CONFIG|APPEND|NOKEXECFILE)=' /etc/default/kexec /etc/default/kexec.d/* 2>/dev/null
grep -nE 'NOKEXECFILE|/proc/cmdline|kexec_loaded' /etc/init.d/kexec-load
cat /sys/kernel/kexec_loaded
```

典型情况是日志中出现 `Will now restart with kexec`，配置为 `LOAD_KEXEC=true`、`USE_GRUB_CONFIG=false` 且 `APPEND=""`。该版本会复用当前内核命令行。请核对 `/etc/init.d/kexec-load` 明确检查并删除 `/no-kexec-reboot`，配置片段没有覆盖标记路径，且 `kexec_loaded` 为 `0`。其他实现请按各自的引导方式排查。

**第三步，仅在上述条件满足后设置一次性标记。** 确保 GRUB 中的内核和 initrd 仍可用，并准备好云控制台。标记只影响下一次重启，脚本会在处理它时删除该文件。

```bash
sudo touch /no-kexec-reboot
```

维护窗口再单独执行 `sudo reboot`，会中断服务和 SSH。重新连接后用 `sudo bash kdump.sh --check` 复查，确认当前命令行已无 `crashkernel=` 且预留量为 0。不要把创建标记或重启加入日常巡检。

### 10 · 管理 Swap

```bash
curl -fsSL "${ROUTER_URL:?}/swap.sh" -o swap.sh && bash swap.sh --check
```

开启后立即生效并写入 `fstab`，也可指定 `512M`、`2G` 等。开启和移除都可以加 `-y` 跳过确认。

```bash
sudo bash swap.sh on 1G
```

需要移除时单独执行

```bash
sudo bash swap.sh off
```

Swap 使用磁盘空间，频繁换页会拖慢系统。默认 1 GiB，创建后至少保留 256 MiB 磁盘空间。支持 ext2/3/4 和 XFS，依赖 Bash、常规 GNU 工具和 util-linux。

Btrfs 需要 `btrfs filesystem mkswapfile` 和支持 swap 的卷布局。本脚本直接在根目录创建文件，[启用期间所在子卷无法创建快照](https://btrfs.readthedocs.io/en/latest/btrfs-man5.html#swapfile-support)，依赖根快照的机器请跳过。

只管理 `/swapfile.script-router`，通过 UUID 和 `/etc/fstab` 标记核对归属，保留已有 swap 分区、文件和 zram。重复开启不会扩容，调整大小请先移除再创建。修改前会备份 `/etc/fstab`，移除时若内存不足会停止操作。

Linux 回归测试可在允许用户命名空间的环境中运行 `bash tests/memory.sh`。测试使用临时 chroot 和模拟的引导、交换工具。

<a id="frp"></a>
## frp 服务端与客户端

在 Linux 主机上按角色选择一个安装器。它们下载发行包到临时目录，将二进制写入 `/usr/local/bin`，已有的 TOML 配置会保留。重复安装可更新程序，更新后请检查运行版本和服务状态。

> [!WARNING]
> 安装器会尝试启用并启动服务。首次生成的配置含示例凭据，部分管理端口监听所有地址，客户端模板还含 SSH 映射。请先限制网络访问、准备好自己的配置并移除不需要的代理。OIDC 模板中的 issuer 和 audience 也需按自己的身份服务修改。

| 角色 | 安装器 | 配置文件 |
|---|---|---|
| 服务端，Token | [frps.sh](scripts/frps.sh) | `/etc/frp/frps.toml` |
| 服务端，OIDC | [frps-oidc.sh](scripts/frps-oidc.sh) | `/etc/frp/frps.toml` |
| 服务端，交互选择或指定参数 | [frps-unified.sh](scripts/frps-unified.sh)（实验） | `/etc/frp/frps.toml` |
| 客户端 | [frpc.sh](scripts/frpc.sh) | `/etc/frp/frpc.toml` |

先下载并审阅所需的文件。以下示例使用统一服务端安装器。

```bash
curl -fsSL "${ROUTER_URL:?}/frps-unified.sh" -o frps-unified.sh && less frps-unified.sh
```

```bash
sudo bash frps-unified.sh --auth token --mirror official
```

省略参数可交互选择。`--auth` 可用 `token` 或 `oidc`，`--mirror` 可用 `official` 或 `ghfast`，Gitee 选项暂不可用。`-y` 跳过安装确认。切换认证方式时请自行更新已有的 TOML。

单独的服务端和客户端安装器不提供上面的参数选择。下载后只执行对应角色的文件。

```bash
curl -fsSL "${ROUTER_URL:?}/frps.sh" -o frps.sh
curl -fsSL "${ROUTER_URL:?}/frps-oidc.sh" -o frps-oidc.sh
curl -fsSL "${ROUTER_URL:?}/frpc.sh" -o frpc.sh
```

服务端二选一执行 `sudo bash frps.sh` 或 `sudo bash frps-oidc.sh`。客户端先配置好目标服务地址和认证信息，再运行 `sudo bash frpc.sh`。以下 systemd 示例中，客户端请将 `frps` 替换为 `frpc`。

```bash
systemctl status frps --no-pager
sudo journalctl -u frps -n 50 --no-pager
```

更新配置后执行 `sudo systemctl restart frps`。卸载时先备份配置，再逐项处理。以下操作保留 `/etc/frp/frps.toml`。

```bash
sudo systemctl disable --now frps
sudo rm -i /etc/systemd/system/frps.service /usr/local/bin/frps
sudo systemctl daemon-reload
```

使用 OpenRC 或 SysV 的主机请改用对应的服务管理工具，检查 `/etc/init.d/frps` 或 `/etc/init.d/frpc`。

<a id="images"></a>
## 镜像初始化和 Kubernetes

以下文件来自特定测试环境，建议只下载到本地审阅。

```bash
curl -fsSL "${ROUTER_URL:?}/init-once.sh" -o init-once.sh
curl -fsSL "${ROUTER_URL:?}/k8s.sh" -o k8s.sh
```

- [init-once.sh](scripts/init-once.sh) 适用于制作 Debian 测试镜像。在克隆环境核对网络和包管理配置后，用 `sudo bash init-once.sh` 注册 systemd 服务。下次启动时会修改主机名、machine-id 和网络接口地址，更新系统、删除自身并再次重启。不要在依赖固定 MAC 或远程连接的业务机上直接运行。
- [k8s.sh](scripts/k8s.sh) 是手工搭建集群的命令笔记。按控制平面和工作节点分别审阅，使用自己的网络、版本和新生成的加入命令。它会关闭全部 Swap 并修改 fstab，与前面的 Swap 功能冲突。

<a id="links"></a>
## 短链接（仅 Cloudflare Workers）

`/aB3x` 这种 4 位短链，印广告、贴海报、口头报都够短。
D1 是真数据（`code, target, expires_at, clicks`），KV 只做跳转缓存，
过期自动清。Pages / Vercel / Netlify 没有 D1/KV，所以短链接只在
Workers 上生效，其他平台还是只走脚本路由。

为什么根路径不跟脚本撞：脚本永远带后缀（`/arch.sh`、`/index.ps1`），
短码永远不带点（单段、3~32 位 `[A-Za-z0-9_-]`）。Worker 先看有没有点，
有点的走脚本，没点的、不是保留词（`arch`、`install`、`index`、`api` 等
脚本名）的就当短码查。查不到返回 404，不回首页；过期返回 410。
随机码默认 4 位，字符集去掉 `0/O、1/l/I`，手动输入不容易看错。

在仓库根目录操作。`wrangler.toml` 使用 `DB` 和 `SHORT_CACHE` 绑定，按自己的账号配置资源。**未设置 `SHORT_TOKEN` 时管理 API 允许匿名访问**，请在开放访问前设置密钥。首次创建 Worker 时请先限制外部访问。

```bash
npx wrangler deploy
npx wrangler secret put SHORT_TOKEN
npx wrangler d1 migrations apply script-router-links --remote
```

下面示例在 Bash 中使用 `ROUTER_URL` 和 `SHORT_TOKEN` 变量。先输入自己管理的 HTTPS 站点地址（不要以斜杠结尾），确认地址无误后再输入令牌。

```bash
read -rp '站点地址 ' ROUTER_URL
read -rsp 'SHORT_TOKEN ' SHORT_TOKEN && echo
```

创建短链接，返回的 `code` 可用于查询和删除。默认有效期 30 天，可指定 `1h`、`7d`、`permanent` 等。需要自定义短码时在 JSON 中添加 `"slug":"sale"`，重复时返回 409。

```bash
curl -fsS "${ROUTER_URL:?}/api/links" \
  -H "Authorization: Bearer $SHORT_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"url":"https://example.com/event","expires_in":"7d"}'
```

列出最近的短链并查询指定短码。可在浏览器中打开创建接口返回的 `short` 地址。

```bash
curl -fsS -H "Authorization: Bearer $SHORT_TOKEN" "${ROUTER_URL:?}/api/links?limit=20"
read -rp '短码 ' code
curl -fsS -H "Authorization: Bearer $SHORT_TOKEN" "${ROUTER_URL:?}/api/links/${code:?}"
```

确认不再使用该短链后才执行删除。

```bash
curl -fsS -X DELETE -H "Authorization: Bearer $SHORT_TOKEN" "${ROUTER_URL:?}/api/links/${code:?请先指定短码}"
unset SHORT_TOKEN
```

目标只接受 HTTP(S)，会检查本站域名和部分本地地址。敏感值请通过平台密钥或本地 `.dev.vars` 注入，切勿提交到仓库。

<a id="deploy"></a>
## 部署 Script-Router

### 域名切换与反向代理

Cloudflare Workers / Pages、Vercel 和 Netlify 默认按平台路由的请求地址生成首页命令、入口脚本和主菜单。新域名绑定到同一服务后，无需改代码。旧域名和新域名可同时使用，单独请求 `/main.bash` 也会跟随当前域名。浏览器和终端都使用完整的协议、域名与端口。服务忽略客户端传来的 `X-Forwarded-Host` 和 `X-Forwarded-Proto`。

| 使用场景 | 配置 |
|---|---|
| 托管平台自动跟随域名 | 保持 `SCRIPT_ROUTER_ORIGIN` 未设置。绑定新域名并配置 HTTPS，迁移后更新文档顶部的公开站点地址和示例变量 |
| 固定下载地址 | 在服务端设置 `SCRIPT_ROUTER_ORIGIN=https://scripts.example.org`。首页和菜单始终使用此地址。Worker / Pages 使用环境绑定，Vercel / Netlify 使用函数环境变量 |
| Go / Docker 直连 | 默认允许 localhost、回环地址、当前连接的本机 IP，以及与 TLS SNI 匹配的主机名。对外提供域名时请配置下方的允许列表或固定地址 |
| Go / Docker 反向代理 | 让代理保留原始 `Host`（含非默认端口），在后端配置 `SCRIPT_ROUTER_ALLOWED_ORIGINS`。使用配置中的协议，不依赖代理到后端的连接协议。未匹配的首页和菜单请求返回 421 |

地址只接受 HTTP(S) 站点根地址，不带用户名、密码、路径、查询串或锚点。公网建议使用 HTTPS。单一固定地址优先于允许列表。示例中 Go 进程监听本地 HTTP 端口，代理负责 HTTPS。

```bash
SCRIPT_ROUTER_ALLOWED_ORIGINS=https://old.example.org,https://new.example.org:8443 \
  ./script-router -addr 127.0.0.1:28789
```

使用 systemd 时在 `[Service]` 中加入 `Environment="SCRIPT_ROUTER_ORIGIN=https://scripts.example.org"`，或按上例设置允许列表。Docker 在镜像名前加入 `-e SCRIPT_ROUTER_ORIGIN=https://scripts.example.org`。更新设置后重新部署或重启该服务。

直接从源码目录运行原始脚本时，没有服务端生成的站点地址。用下方变量指定可信站点，它也可以覆盖以前下载的入口脚本中保存的地址。旧脚本若来自域名自适应功能上线前，请重新下载。

```bash
SCRIPT_ROUTER_ORIGIN="${ROUTER_URL:?}" bash scripts/index.sh
```

换域名后可执行下方只读检查。两处输出都应指向目标站点。已分享的旧短链仍需要保留旧域名或配置跳转。短链接 API 的返回地址继续跟随访问域名，不受脚本地址覆盖设置影响。

```bash
curl -fsSL "${ROUTER_URL:?}/" | grep '^router_origin='
curl -fsSL "${ROUTER_URL:?}/main.bash" | grep '^router_origin='
```

### 服务部署
Serverless 路由逻辑在 `src/router.ts`，各平台入口提供不同的读文件方式。Go 版入口在 `main.go`。

| 平台 | 怎么选 | 需要填的 |
|---|---|---|
| **Cloudflare Workers（主推）** | Workers → Create → 选这个仓库 | 使用 `wrangler.toml` 构建，短链接需按上节配置 |
| **Cloudflare Pages** | Pages → Create → 选这个仓库 | Build command：`npm run build`；Output directory：`dist` |
| **Vercel** | Vercel → Add New Project → 选这个仓库 | 什么都不用填，`vercel.json` 已配好 |
| **Netlify** | Netlify → Add new site → 选这个仓库 | 什么都不用填，`netlify.toml` 已配好 |
| **Cloud Run / Docker** | 容器部署 | `Dockerfile` 默认监听 8080，其他端口需显式传入 `-addr` |

本地 / 命令行部署：

```bash
npm install
npm run build        # 生成 dist/ + src/generated-assets.ts（Vercel/Netlify 用）
```

选择对应平台执行 `npx wrangler deploy`（Workers）或 `npm run deploy:pages`（Pages）。Workers 静态资源目录为 `dist/`，保留 `run_worker_first = true` 让请求先经过客户端识别。不要把整个仓库作为静态资源目录。

仓库中的 GitHub Actions 负责构建和检查。Cloudflare 自动部署需要在平台连接仓库并选择分支。构建脚本会重新生成 `dist/` 和 `src/generated-assets.ts`，请修改原始 `index.html` 和 `scripts/`。Go 版按文件缓存内容，替换文件后需重启进程。

验证（部署后）：

```bash
curl -A "curl/8.0.1" "${ROUTER_URL:?}/" | head
curl -A "wget/1.21" "${ROUTER_URL:?}/arch.sh" | head
curl -A "WindowsPowerShell/7.4" "${ROUTER_URL:?}/" | head
curl -A "Mozilla/5.0" "${ROUTER_URL:?}/" | head
```

### Go 服务

编译成二进制文件

```bash
go build -o script-router main.go
```

在本机运行。需要对外服务时可在前面配置 HTTPS 反向代理。

```bash
./script-router -addr 127.0.0.1:28789
```

### systemd 或 Docker

在仓库根目录编译后，用 `sudo install -m 755 script-router /usr/local/bin/Script-Router` 安装程序。将下方 `WorkingDirectory` 改为包含 `scripts/` 和 `index.html` 的实际目录，以 root 写入服务配置。

```bash
cat >/etc/systemd/system/Script-Router.service <<EOF
[Unit]
Description=Script-Router service
After=network.target

[Service]
Type=simple
ExecStart=/usr/local/bin/Script-Router -addr 127.0.0.1:28789
Restart=always
WorkingDirectory=/root/Script-Router/

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable Script-Router
systemctl start Script-Router
# 查看状态
systemctl status Script-Router
# 查看日志
journalctl -u Script-Router -n 50 --no-pager
curl -fsS http://127.0.0.1:28789/arch.sh
```

使用 Docker 通过本机回环地址运行已构建的镜像

```bash
docker run -d --restart=always --name script-router -p 127.0.0.1:28789:8080 ghcr.io/xiwangly2/script-router:main
```

## 关于

这个项目是我突发奇想折腾出来的。当时玩的虚拟机实在太多了，一个一个改东西太麻烦，于是索性自己手搓了一个 Shell。后来发现 GitHub 上已经有大佬写好现成的了……不过练练手也不错。

原域名 `vs8.top` 已暂停解析，最新地址见文档顶部。换源工具也可以参考 [LinuxMirrors](https://github.com/SuperManito/LinuxMirrors)。
