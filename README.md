# Script-Router
一个用 Go 语言写的脚本路由器（例如快捷拉取执行自用脚本）

## 开箱即用（Serverless）

选仓库 / 填仓库 URL 就能部署，不用手动复制文件、不用改代码。
路由逻辑在 `src/router.ts`，各平台入口只是换一种读文件的方式，
Go 原服务（`main.go` + `Dockerfile`）完全不动，继续能用。

| 平台 | 怎么选 | 需要填的 |
|---|---|---|
| **Cloudflare Workers（主推）** | Workers → Create → 选这个仓库 | 什么都不用填，`wrangler.toml` 已配好 |
| **Cloudflare Pages** | Pages → Create → 选这个仓库 | Build command：`npm run build`；Output directory：`dist` |
| **Vercel** | Vercel → Add New Project → 选这个仓库 | 什么都不用填，`vercel.json` 已配好 |
| **Netlify** | Netlify → Add new site → 选这个仓库 | 什么都不用填，`netlify.toml` 已配好 |
| **Cloud Run / Docker** | 容器部署 | 原 `Dockerfile`，设 `PORT`，启动参数 `-addr 0.0.0.0:$PORT` |

本地 / 命令行部署：

```bash
npm install
npm run build        # 生成 dist/ + src/generated-assets.ts（Vercel/Netlify 用）
npx wrangler deploy  # Workers
npm run deploy:pages # Pages
```

自动部署：推到 `main` 就自动部署，见 `.github/workflows/deploy-workers.yml`
和 `deploy-pages.yml`，只需在仓库 Secrets 里配 `CLOUDFLARE_API_TOKEN`、
`CLOUDFLARE_ACCOUNT_ID`。

验证（部署后）：

```bash
curl -A "curl/8.0.1" https://k7s.top/ | head
curl -A "wget/1.21" https://k7s.top/arch.sh | head
curl -A "WindowsPowerShell/7.4" https://k7s.top/ | head
curl -A "Mozilla/5.0" https://k7s.top/ | head
```

## 短链接（Workers 专用，根路径）

`k7s.top/aB3x` 这种 4 位短链，印广告、贴海报、口头报都够短。
D1 是真数据（`code, target, expires_at, clicks`），KV 只做跳转缓存，
过期自动清。Pages / Vercel / Netlify 没有 D1/KV，所以短链接只在
Workers 上生效，其他平台还是只走脚本路由。

为什么根路径不跟脚本撞：脚本永远带后缀（`/arch.sh`、`/index.ps1`），
短码永远不带点（单段、3~32 位 `[A-Za-z0-9_-]`）。Worker 先看有没有点，
有点的走脚本，没点的、不是保留词（`arch`、`install`、`index`、`api` 等
脚本名）的就当短码查。查不到返回 404，不回首页；过期返回 410。
随机码默认 4 位，字符集去掉 `0/O、1/l/I`，手动输入不容易看错。

启用（别人 fork 后也不用改 `wrangler.toml`）：

```bash
npx wrangler deploy   # 第一次部署，Wrangler 自动创建 D1 库和 KV 命名空间
npx wrangler d1 migrations apply script-router-links --remote  # 建表，只需一次
npx wrangler secret put SHORT_TOKEN   # 创建用的 token，不写进仓库
```

不用写死 id 的原因：`database_id` / KV 的 `id` 是每个账号自己的资源
编号，写进仓库别人就得改文件、还会跟你的资源撞。Wrangler 支持自动
创建：绑定里只写名字、不写 id，部署时自动建资源【官方文档】。

三层注入要分清，别混用：

| 东西 | 写哪 | 能进仓库吗 |
|---|---|---|
| 非敏感配置，如 Worker 名、域名 | `wrangler.toml` 的 `[vars]` / 顶层字段 | 能，明文 |
| 敏感值，如 `SHORT_TOKEN` | `wrangler secret put SHORT_TOKEN`（线上）或 `.dev.vars`（本地，复制 `.dev.vars.example`） | 不能，加密存 Cloudflare |
| D1/KV 的 id | 不写，部署时自动创建；已有资源想复用时才手动填回 `wrangler.toml` | 自己的 id 可以填，但别人复用时要改 |

另外还有一种 `${VAR}` 写法：Wrangler 会读 `.env` / shell 环境变量
去替换 `wrangler.toml` 里的 `${D1_DATABASE_ID}`，适合本地命令行部署、
已有资源的场景；但 Workers Builds（选仓库自动部署）时 `.env` 不在
仓库里、Dashboard 的构建变量也只在构建时有效，所以这条路不适合
“选仓库即用”，这里不用它，默认走自动创建。

用：

```bash
# 创建：默认 30 天，可改 1h / 7d / 30d / permanent，slug 可自定义
curl -X POST https://k7s.top/api/links \
  -H "Authorization: Bearer <SHORT_TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{"url": "https://example.com/活动页", "expires_in": "permanent"}'
# -> {"code": "aB3x", "short": "https://k7s.top/aB3x", ...}

curl -X POST https://k7s.top/api/links \
  -H "Authorization: Bearer <SHORT_TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{"url": "https://example.com/限时", "slug": "sale", "expires_in": "7d"}'

# 访问：浏览器直接跳，curl 要加 -L 才跟随 302
curl -L https://k7s.top/aB3x
# 查 / 删 / 列表（都要 token）
curl -H "Authorization: Bearer <SHORT_TOKEN>" https://k7s.top/api/links/aB3x
curl -X DELETE -H "Authorization: Bearer <SHORT_TOKEN>" https://k7s.top/api/links/aB3x
curl -H "Authorization: Bearer <SHORT_TOKEN>" "https://k7s.top/api/links?limit=50"
```

目标只允许 `http(s)`，不允许指回本站、不允许内网地址；没配
`SHORT_TOKEN` 时创建接口是开放的，尽快配上，否则任何人都能往你
域名上挂链。

原理：构建时 `tools/build-assets.mjs`（零依赖）把 `index.html` +
主菜单 `scripts/main.bash` 和 `scripts/` 中的 .sh、.ps1 文件生成 `dist/` 和 `src/generated-assets.ts`。
Workers 的 `wrangler.toml` 里 `[build] command = "npm run build"` +
`[assets] directory = "./dist"` + `run_worker_first = true`；
`[assets]` 绝不能指向 `"./"`，否则 Wrangler 会把整个仓库（含
`node_modules/workerd`，155 MiB，超单文件 25 MiB 上限）都当成
assets 上传。Pages 的构建命令在 Dashboard 里填，不用写进
`wrangler.toml`（Pages 会拒绝 `[build]`）。


突然发现用 PHP 顺带路由一下也不错

这个项目是我突发奇想折腾出来的，当时玩的虚拟机实在太多了，一个一个的改东西太麻烦了，于是索性自己手搓了一个Shell

后来发现GitHub上已经有大佬写好现成的了……

不过练练手也不错

> [!NOTE]  
> 怀念`vs8.top`，这个域名被注册局暂停解析了，目前域名托管商也没办法申诉，原因是重定向滥用，所以暂时换成了`k7s.top`

## 开始

快捷菜单需要 Bash。在 Bash 中运行
```bash
bash <(curl -fsSL https://k7s.top)
```
或者使用 wget ：
```bash
bash <(wget -qO- https://k7s.top)
```

对于 sudo 提升的权限
```bash
curl -fsSL https://k7s.top -o main.sh && sudo bash main.sh
```

更通用的方法
```bash
curl -fsSL https://k7s.top -o main.sh
chmod +x main.sh
bash main.sh
```

## 小内存云服务器（穷鬼玩法）

从主菜单选 **0** 进入快捷菜单。选 **9** 检查并关闭 kdump 内存预留，选 **10** 管理 Swap。两项独立使用，默认确认后才修改。也可以单独下载，或在仓库里直接运行 `scripts/` 下的同名文件。

### 9 · 关闭 kdump 预留

```bash
curl -fsSL https://k7s.top/kdump.sh -o kdump.sh && sudo bash kdump.sh --check
sudo bash kdump.sh -y
# 维护窗口手动重启后复查
sudo bash kdump.sh --check
```

先看内核报告的实际预留量。若为 0，当前没有这部分内存可回收。[腾讯云社区示例](https://cloud.tencent.com/developer/article/2381722)中 4 GiB 的机器预留了 512 MiB，具体取决于内核参数和机器配置。

脚本移除启动参数 `crashkernel=`，保留当前内核和服务状态，不卸载软件、不自动重启。**重启后将失去 kdump 内核崩溃转储能力。** 需要排查内核故障的机器请保留预留。操作前请确认有云控制台或救援入口。

| 检测到的引导方式 | 处理范围 |
|---|---|
| GRUB / GRUB2（BIOS、UEFI） | 检查 `/etc/default/grub` 和 `grub.d/*.cfg` 中的静态参数，生成并检查新菜单，跳过 EFI 跳转文件 |
| BLS + grubby（常见于 RHEL 系） | 用 `grubby` 更新所有已安装内核并回读参数 |
| systemd-boot | 仅处理与本机 machine-id 匹配的 Type #1 Linux 条目和已有的 `/etc/kernel/cmdline` |
| UKI、zipl、容器、WSL 或无法识别的布局 | 只提示，不写入引导配置 |

更新失败会尝试还原。备份目录 `/var/tmp/script-router-kdump.*` 保留原路径结构。需要回退时，核对并恢复对应文件，再重启。若期间更新过内核，请用发行版工具重新生成启动项，避免覆盖新菜单。

### 10 · 管理 Swap

```bash
curl -fsSL https://k7s.top/swap.sh -o swap.sh && bash swap.sh --check
sudo bash swap.sh on 1G -y   # 立即启用并写入 fstab，也可指定 512M、2G 等
sudo bash swap.sh off -y     # 仅停用并移除本脚本创建的文件
```

Swap 使用磁盘空间，频繁换页会拖慢系统。默认 1 GiB，创建后至少保留 256 MiB 磁盘空间。支持 ext2/3/4 和 XFS，依赖 Bash、常规 GNU 工具和 util-linux。

Btrfs 需要 `btrfs filesystem mkswapfile` 和支持 swap 的卷布局。本脚本直接在根目录创建文件，[启用期间所在子卷无法创建快照](https://btrfs.readthedocs.io/en/latest/btrfs-man5.html#swapfile-support)，依赖根快照的机器请跳过。

只管理 `/swapfile.script-router`，通过 UUID 和 `/etc/fstab` 标记核对归属，保留已有 swap 分区、文件和 zram。重复开启不会扩容，调整大小请先移除再创建。修改前会备份 `/etc/fstab`，移除时若内存不足会停止操作。

Linux 回归测试可在允许用户命名空间的环境中运行 `bash tests/memory.sh`。测试使用临时 chroot 和模拟的引导、交换工具。

## 功能
```bash
[root@localhost ~] bash <(curl -sL k7s.top)
请输入选项：
0. 执行快捷菜单(一些实用功能)
1. 执行arch.sh脚本(查看架构)
2. 执行install.sh脚本(没写)
3. 执行update.sh脚本(没写)
4. 执行uninstall.sh脚本(没写)
5. 一键换清华源setup_sources.sh(支持多种发行版)
0
请输入选项：
1. 一键关闭SELinux(redhat系Linux需要)
2. 一键允许root用户连接ssh
3. 一键设置vi-tiny可以使用插入(Debian最小化安装可能出现的问题)
9. 关闭 kdump 内存预留（重启后生效）
10. 管理 Swap 文件
1
/usr/sbin/setenforce: SELinux is disabled

[root@localhost ~] bash <(curl -sSL k7s.top)
请输入选项：
0. 执行快捷菜单(一些实用功能)
1. 执行arch.sh脚本(查看架构)
2. 执行install.sh脚本(没写)
3. 执行update.sh脚本(没写)
4. 执行uninstall.sh脚本(没写)
5. 一键换清华源setup_sources.sh(支持多种发行版)
5
Supported Linux distributions:(Only the official original version is supported)
1. Ubuntu 22.04 LTS
2. Debian 12
3. CentOS 7
4. Fedora 30
5. OpenBSD
6. Alpine
7. Arch Linux
8. openSUSE Tumbleweed
9. openSUSE Leap 15.3
Enter your Linux distribution choice: 3
Setting up sources for CentOS 7...
已加载插件：fastestmirror
Determining fastest mirrors
base                                                                                                                                                 | 3.6 kB  00:00:00
extras                                                                                                                                               | 2.9 kB  00:00:00
updates                                                                                                                                              | 2.9 kB  00:00:00
(1/8): extras/7/x86_64/filelists_db                                                                                                                  | 303 kB  00:00:00
(2/8): extras/7/x86_64/primary_db                                                                                                                    | 250 kB  00:00:00
(3/8): extras/7/x86_64/other_db                                                                                                                      | 150 kB  00:00:00
(4/8): base/7/x86_64/other_db                                                                                                                        | 2.6 MB  00:00:01
(5/8): base/7/x86_64/filelists_db                                                                                                                    | 7.2 MB  00:00:01
(6/8): updates/7/x86_64/primary_db                                                                                                                   |  22 MB  00:00:03
(7/8): updates/7/x86_64/other_db                                                                                                                     | 1.4 MB  00:00:00
(8/8): updates/7/x86_64/filelists_db                                                                                                                 |  12 MB  00:00:04
元数据缓存已建立
Source setup completed.


```

### 一键安装 frp

frps
```bash
# token 配置
bash <(curl k7s.top/frps.sh)
# oidc 配置
# bash <(curl k7s.top/frps-oidc.sh)
# 统一配置（实验）
# bash <(curl k7s.top/frps-unified.sh) -y --auth token --mirror ghfast
# auth 可选 token oidc, mirror 可选 ghfast, github, gitee(暂未支持)
```

对于需要加速下载的情况可以替换链接为镜像地址，例如 `https://github.com/fatedier/frp/releases/download/` 替换为 `https://ghfast.top/https://github.com/fatedier/frp/releases/download/` 

frpc
```bash
bash <(curl k7s.top/frpc.sh)
```

卸载 frps
```bash
systemctl stop frps
systemctl disable frps
rm -rf /usr/local/bin/frps
rm -rf /etc/frp/frps.toml
```

卸载 frpc
```bash
systemctl stop frpc
systemctl disable frpc
rm -rf /usr/local/bin/frpc
rm -rf /etc/frp/frpc.toml
```

## 搭建

编译成二进制文件

```bash
go build -o script-router main.go
```

然后运行

```bash
./script-router

# 可以指定地址和端口
./script-router -addr 0.0.0.0:8080
```

可以根据需要配置反向代理

# 部署

使用 systemd 管理脚本路由器

```bash
cat >/etc/systemd/system/Script-Router.service <<EOF
[Unit]
Description=Script-Router service
After=network.target

[Service]
Type=simple
ExecStart=/usr/local/bin/Script-Router -addr 0.0.0.0:28789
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
journalctl -u Script-Router -f
# upload shell script to Workdirectory
curl http://localhost:28789
# 卸载
#systemctl stop Script-Router
#systemctl disable Script-Router
#rm -f /etc/systemd/system/Script-Router.service
```

使用 docker 部署

```bash
docker run -d --restart=always --name script-router -p 28789:8080 ghcr.io/xiwangly2/script-router:main
```

参考
- https://github.com/SuperManito/LinuxMirrors
