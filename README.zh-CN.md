# cc-anti-ban

给 Agent 用的 **Claude / Codex 家宽出口与防泄露全闭环** Skill。

支持两种路线：
- **方案 A（推荐首选 / 一站式成品家宽）**：直接使用 **[ZZProxy](https://zzproxy.online/login.html?ref=Freddy)**（邀请码：**`Freddy`**）美国家宽专线订阅，免去自己买 VPS、买静态 ISP、搭 3x-ui 和维护 Tunnel 的门槛；配合本仓库最新防泄露分流规则或 OpenClash 自动覆写脚本即可安全使用。
- **方案 B（进阶自建备选）**：自建中转 VPS + 静态住宅 SOCKS5 + 3x-ui / Xray 双层分流（适合按原视频从零自建，或朋友拼团共享中转 VPS）。

兼容开放 [Agent Skills](https://github.com/anthropics/skills) 格式与 [`skills`](https://www.npmjs.com/package/skills) CLI。

> 本仓库只提供**流程知识**，不含真实 IP、密码、面板 token、订阅 URL。密钥请放在你自己的密码库 / 面板里。

---

## 两种方案的分流结构

### 方案 A：成品家宽订阅（ZZProxy 默认推荐）

| 层 | 在哪里控制 | 行为与防泄露关键点 |
| --- | --- | --- |
| 客户端 / 软路由 | OpenClash / Clash Verge 规则模式 | `Auto` 采用加密 TCP（如 `VLESS REALITY`）优先于 UDP/QUIC 的 `fallback`（剔除明文 `socks5`，配 `empty-fallback: REJECT`）；DNS 仅保留 2 路代理持久 DoH（`#Proxy`），国内与节点域名走 `#DIRECT`；开启 `sniffer.override-destination` + Fake-IP 持久化与首条 `REJECT` 拦截未映射假 IP；顶部 `REJECT` STUN/WebRTC，末尾补 `MATCH,REJECT`，软路由配合 `forward`/`output` 解耦防火墙与 `dnsmasq` `no-resolv` 做到断电/停机/重启全周期零泄露。 |

### 方案 B：自建中转 VPS + 静态住宅 SOCKS5（两层分流）

| 层 | 在哪里选 | 参考配置的行为 |
| --- | --- | --- |
| 家里 → VPS | OpenClash / Clash Verge 的规则模式 | Claude、ChatGPT、Persona 和已收录的 Cloudflare 域名命中 `AI 服务 → 入站协议`。可以自动或手选三条入口，整个选择链里都没有家庭 `DIRECT`。国内和微信按各自规则走家庭直连。 |
| VPS → 网站 | VPS 上的 Xray | 三种入口都按认证账号分流。通过拦截与专项规则后，默认走该账号的住宅出口。YouTube 播放、媒体与专用 API 走 VPS 出口，精确匹配的 `accounts.youtube.com` 仍走该账号家宽。 |

节点名里的 **REALITY 直连** 指家里直接连接 VPS。即使手选这条入口，Claude 也要经过 VPS，再按账号走住宅出口。换到 HY2 或 Cloudflare Tunnel 也沿用同一套账号规则。

---

## 务必结合视频使用 Skill

**只看文字不够。** 一边看油管教程一边让 Agent 按本 Skill 执行：

- 教程视频：https://www.youtube.com/watch?v=0zcKwIWatCE&t=704s
- 频道：https://www.youtube.com/@parhatFreddy
- 图文零基础：https://claude-d5bd.pages.grok.bot/

---

## 安装

需要 [Node.js](https://nodejs.org/) **22.20+**。

```bash
# 当前项目：Claude Code + Codex
npx skills add ferzat0918/cc-anti-ban -a claude-code -a codex

# 全局（所有项目）
npx skills add ferzat0918/cc-anti-ban -g -a claude-code -a codex

# 安装到 CLI 支持的全部 Agent
npx skills add ferzat0918/cc-anti-ban --all
```

装完后开**新的** Agent 会话。用 `/cc-anti-ban` 调用，或直接说「跑家宽出口闭环 / cc anti-ban」。

只查看不安装：

```bash
npx skills add ferzat0918/cc-anti-ban --list
```

### 文件落在哪

| Agent | 参数 | 项目路径 | 全局路径 |
| --- | --- | --- | --- |
| Claude Code | `-a claude-code` | `.claude/skills/` | `~/.claude/skills/` |
| Codex | `-a codex` | `.agents/skills/` | `~/.codex/skills/` |

---

## 仓库结构

```text
cc-anti-ban/
├── README.md
├── README.zh-CN.md
├── LICENSE
└── skills/cc-anti-ban/
    ├── SKILL.md                           # 给 Agent 的配置与验收步骤
    ├── clash-residential-template.yaml    # 含防 DNS/STUN/UDP 回落泄露规则的 Mihomo 模板
    ├── scripts/
    │   └── openclash-anti-leak.rb         # OpenClash 通用防泄露自定义覆写脚本（兼容极简/第三方订阅）
    └── references/
        ├── 80-anti-leak-guard.nft         # OpenWrt fw4 全生命周期 Fail-Closed 通用防火墙参考（不锁订阅 IP）
        ├── 80-stun-guard.nft              # OpenWrt fw4 轻量直连 WAN 防 STUN 规则（不锁单 IP）
        ├── infrastructure.md              # 从新 VPS 部署、全生命周期防泄露架构与恢复手册
        └── xray-routing-tail.json         # VPS 端路由末段示例
```

[Skill 正文（英文）](./skills/cc-anti-ban/SKILL.md) · [Mihomo 模板](./skills/cc-anti-ban/clash-residential-template.yaml) · [OpenClash 防泄露脚本](./skills/cc-anti-ban/scripts/openclash-anti-leak.rb) · [Fail-Closed 防火墙参考](./skills/cc-anti-ban/references/80-anti-leak-guard.nft) · [fw4 轻量防 STUN](./skills/cc-anti-ban/references/80-stun-guard.nft) · [Xray 路由示例](./skills/cc-anti-ban/references/xray-routing-tail.json)

---

## Skill 会带你走完什么

从新 VPS 搭建或迁移时，可依次核对域名与证书、三个入口、面板订阅开关、家庭和 VPS 两侧的防火墙，以及备份恢复。[基建部署与运维手册](./skills/cc-anti-ban/references/infrastructure.md)

### 0. 购物清单（默认推荐成品家宽订阅，自建备选）

#### 方案 A（推荐首选）：成品美国家宽专线订阅 ZZProxy
- **注册 / 购买入口**：**[ZZProxy](https://zzproxy.online/login.html?ref=Freddy)**（推广链接：`https://zzproxy.online/login.html?ref=Freddy`）
- **邀请码**：**`Freddy`**
- **适用人群**：不想折腾 VPS 运维、SSL 证书、Tunnel 和 3x-ui 面板，希望直接拿到 CN2 GIA / 9929 中转 + 美国真实住宅 ISP（如 AT&T 家宽）订阅。
- **使用时必做防泄露加固**：
  - 第三方成品订阅往往没有 `dns:` 段且规则极简（并常见 `udp: false`），直接导入 OpenClash 会混入 `114`/`119` 造成 DNS 泄露、部分 CDN 误命中 `GEOIP,CN,DIRECT`，以及 UDP 回落国内直连。务必配合 [`openclash-anti-leak.rb`](./skills/cc-anti-ban/scripts/openclash-anti-leak.rb) 或下文第 5 节的防泄露规则加固后再打开 `claude.ai`。
  - **手动固定加密的 `VLESS REALITY` 节点**，不要让 `Auto` 在明文 SOCKS5 与加密节点之间来回跳线。

#### 方案 B（进阶自建备选）：自建中转 VPS + 静态住宅 SOCKS5
- 靠近美国、线路优先 CN2 GIA（或同类）的**中转 VPS**（如搬瓦工 LA USCA_9）；城市靠近家宽 ISP；AlmaLinux 9 / Debian；内存 ≥1G；只用 SSH 密钥。
- **ISP / 静态住宅 SOCKS5**（如 IPRoyal 选 **ISP**，不要选轮换 Residential；美国；Zero Fraud Score；白名单**只**放 VPS 公网 IP）。
- 电脑先装 **Clash Verge / Clash Meta**；软路由以后再说。
- 养过的谷歌邮箱、能收验证码的手机、信得过的海外朋友协助绑卡（**不要**商业代付）。

### 1. VPS 加固 + Tunnel

先确认 SSH 密钥可用。参考部署的 REALITY 和 Hysteria2 对应 TCP 443、UDP 8443。启用 HY2 跳端口时，将 UDP 8443–8447 转发到监听端口 8443。Cloudflare Tunnel 经 Nginx 接到本机的 VLESS WebSocket，3x-ui 面板通过私有管理入口访问。

### 2. 3x-ui 入站与共享订阅

给每个订阅账号都绑定 REALITY、Hysteria2 和 Cloudflare Tunnel，后续新增账号也按这三条建立。一个人的三条记录使用自己的同一个 `subId`，并用该账号的凭据认证。按 REALITY、HY2、Cloudflare Tunnel 的顺序发布，核对节点名称、空格和图标。自动组按节点源中的实际顺序选线。

在 3x-ui 开启订阅、Clash 订阅和 Clash 专用的内嵌规则。参考版本 3.11.0 对应 `subEnable`、`subClashEnable` 和 `subClashEnableRouting`。将 DNS、策略组和规则写入共享模板，由面板为每份订阅注入该用户的三个节点。用户导入自己的**完整配置订阅**，以后刷新就能收到共享策略更新。

### 3. 买家宽 SOCKS5

私下保存 host、port 和账号密码。白名单使用 VPS 公网 IP。

### 4. Xray 按账号选出口

Xray 使用第一条命中的规则。先保留既有专项规则与拦截，再按以下顺序布置三种业务入站的路由末段。

1. `full:accounts.youtube.com` 按账号走住宅出口。对分开配置 TCP 和 UDP 的账号，两种流量各走对应出口。
2. 授权账号访问 YouTube 专用域名、播放和 API 时从 VPS 直出，例如 `googlevideo.com`、`ytimg.com`、`yt3.ggpht.com`、`youtubei.googleapis.com`。使用示例中的专用名单，Google 通用 API、共享头像域名继续按账号规则处理。
3. 各已绑定账号的其余流量走自己的住宅出口。最后拒绝从这三种入站进入、却未匹配到账号的流量。

参考部署另有一条账号专属例外，把 TCP/UDP 443 上的 `www.gstatic.com`、`ssl.gstatic.com` 精确送到该账号的住宅出口，排在它的 `geosite:cn` 拦截之前。合并路由末段时要保留前面的规则，同时核对面板保存的模板和 Xray 运行配置。[Xray 路由末段与占位账号](./skills/cc-anti-ban/references/xray-routing-tail.json)

### 5. 客户端策略组与防泄露规则（方案 A / B 通用）

**核心防泄露与抗断连方法论（修复实测踩坑，不锁死具体参数）：**
1. **纯代理 2 路持久 DoH（禁止混跑国内 DNS、`fallback` 与 `:853` 并发竞速）**：默认 `nameserver` 只写 2 路带策略组标签的字面 IP DoH（如 `https://1.1.1.1/dns-query#<组名>`、`https://8.8.8.8/dns-query#<组名>`），删除 `fallback`/`fallback-filter` 以及同源 `:853` DoT（避免多路竞速取消引发大量 `context canceled` 误触健康检查切换与冗余建连脉冲）；在 `nameserver-policy` 中显式把 `+.cn`、`geosite:cn`、`geosite:private`、`geosite:category-public-tracker` 和代理节点域名钉在 `#DIRECT`（不留 `system`）。
2. **`fake-ip-filter` 不放行 STUN 与海外 NTP**：删掉 `stun.*` 与海外 `time.*` / `ntp.*`（仅保留国内 `.cn` 时间域名、`geosite:category-public-tracker` 与局域网域名），避免 STUN 和海外 NTP 绕过代理规则。
3. **Sniffer 目标覆盖自愈 + 持久化与首条 Fake-IP 防漏**：开启 `sniffer.override-destination: true` 与 `force-dns-mapping: true`，使客户端即便在重连瞬间缓存了 GFW 污染黑洞 IP 也能按 TLS SNI/HTTP Host 自动改写并恢复；同时开启 `profile.store-fake-ip: true` 并把 `IP-CIDR,198.18.0.0/15,REJECT,no-resolve` 放在 `rules:` 第一条（**早于** `GEOIP,private,DIRECT,no-resolve`），配合长连接 `keep-alive`，杜绝重启丢映射导致常驻 CLI 落回直连。
4. **AI 全量依赖 + NTP + `Auto` 容灾纪律 + P2P 规则层隔离**：将 Claude/OpenAI/ChatGPT（含 [Net.Coffee](https://ip.net.coffee/claude/site.html)、Persona KYC、遥测、`GEOSITE,category-ntp`、Anthropic 官方网段与 `cloudflare`/`google`/`gfw`/`geolocation-!cn`）置于 `GEOSITE,cn,DIRECT` 之前；`Auto` 采用加密 TCP 优先于 UDP/QUIC 的 `fallback`（剔除明文 `socks5`，设 `empty-fallback: REJECT`）；对 NAS/下载机用静态租约 + **规则层** `SRC-IP-CIDR` / `category-public-tracker` 走 `DIRECT`（Fake-IP 下切勿用防火墙黑名单绕过）。
5. **网络层拦截 STUN / WebRTC（不改浏览器 JS 接口）**：在私有规则后直接 `DOMAIN-KEYWORD,stun,REJECT` 并拦截 UDP `3478/3479/5349/19302` 与 TCP `3478/5349`，软路由配合 [`80-anti-leak-guard.nft`](./skills/cc-anti-ban/references/80-anti-leak-guard.nft)（或轻量 [`80-stun-guard.nft`](./skills/cc-anti-ban/references/80-stun-guard.nft)），外观与企业/家庭严格 NAT 一致且零 JS 指纹篡改。
6. **防止 `udp: false` 节点触发 UDP 回落直连 + OpenClash 自动覆写**：在 `MATCH,<组名>` 后追加 **`MATCH,REJECT`**，把不支持的 UDP 拒绝并促使浏览器自动回退代理 TCP；将 [`openclash-anti-leak.rb`](./skills/cc-anti-ban/scripts/openclash-anti-leak.rb) 挂载在 `/etc/openclash/custom/openclash_custom_overwrite.sh` **第一位**即可在更新或切换订阅时自动完成以上加固。

方案 B 的自建单 VPS 独立模板沿用 Aethersailor 标准版 28 个策略组（取消国家和地区分组）：

| 策略组 | 可选项（首项为新配置默认值） |
| --- | --- |
| 入站协议 | 自动切换、01 REALITY 直连、02 Hysteria2 备用、☁️ Cloudflare Tunnel |
| 自动切换 | REALITY → Hysteria2 → Cloudflare Tunnel，使用最高优先级的健康入口 |
| AI 服务、TikTok、YouTube、Netflix、DisneyPlus、HBO、PrimeVideo、国外媒体、谷歌服务 | 入站协议 |
| 即时通讯、社交媒体、GitHub、AppleTV+、Emby、Spotify、Bahamut、国外电商、谷歌FCM | 入站协议、全球直连 |
| 苹果服务、微软服务、游戏平台、Steam、测速工具 | 全球直连、入站协议 |
| 漏网之鱼 | 入站协议、全球直连、REJECT |
| 非标端口 | 漏网之鱼、全球直连 |
| 全球直连 | DIRECT |

**自动和手动可以共用。** 选「自动切换」时，每 15 秒通过三条入口分别用 `HEAD` 请求探测地址，超时 5 秒，以 HTTP 204 判定健康。首选失效后，新连接使用下一条健康入口。首选恢复后，新连接回到首选。手动点某个协议会一直固定在那里，直到用户重新选「自动切换」。已有连接需要应用重连，订阅刷新后客户端可能记住上次选择。[健康检查地址](https://cp.cloudflare.com/generate_204)

两种配置的组和规则可以共用。面板的两个入口组用 `include-all-proxies: true` 从当前账号的配置取节点。仓库的独立模板用 `use: [vps-sub]` 从节点源取节点，下载节点源走 `DIRECT`，节点源也启用同样的 204 检查。独立使用时需替换示例域名、源站 IP 和节点订阅地址。[独立 Mihomo 模板](./skills/cc-anti-ban/clash-residential-template.yaml)

公开模板含 1,561 条可移植规则（首位拦截未映射 Fake-IP 与 STUN/WebRTC，末尾含 `MATCH,REJECT` 防回落直连；由原 1,571 条基线演进，涵盖与参考部署一致的 AI 规则）。它们合并了 Aethersailor 标准版、Claude 官方文档、CleanIP、Net.Coffee，并保留既有 Cloudflare 规则，覆盖 Persona 的 `withpersona.com` 和 `frompersona.com`。参考部署的完整订阅另外保留现场覆写，共 8,154 条。应用规则优先于通用 UDP 和兜底规则，DNS 保留 Fake-IP、`respect-rules`、2 路纯代理 `#入站协议` DoH 和节点域名的独立 `#DIRECT` 解析。[规则来源与维护说明](./skills/cc-anti-ban/SKILL.md#5-configure-the-client-selectors-and-rule-order)

### 6. 验证两段路由、自愈与 Fail-Closed

1. 用目标客户端的 Mihomo 内核检查完整订阅（如 `clash_meta -t`），确认所有规则与 DNS 语法无误；核对入口策略组顺序与 `empty-fallback: REJECT`。
2. 常态防泄露必过检测：三家检查站（`ip.net.coffee/claude/`、`ipkk.com/claude-ip-check`、`ipinfo.cv/claude-ai-check`）确认 Claude 与 Cloudflare 出口均为同一美国住宅 IP；再请求随机未缓存子域名 `https://<uuid>.edns.ip-api.com/json` 确认 DNS 解析器同样为海外（无国内 DNS），且 Clash 日志中 `doesn't match any rule using DIRECT` 与 `:853` `context canceled` 为 0。
3. 污染 IP 自愈验证：用 `curl --resolve chatgpt.com:443:<任意错误IP> https://chatgpt.com/` 验证核心会按 TLS SNI 覆盖目的地并在 1~2 秒内正常返回（不再卡死重试）。
4. 软路由 Fail-Closed 验收：模拟停止 OpenClash，确认 AI 域名解析返回 `REFUSED`（零国内解析）、路由器冷启动 NTP 域名仍可解析、直连海外/Fake-IP 毫秒级被拒，重启 OpenClash 后客户端无需清缓存自动恢复。[完整两阶段验收手册](./skills/cc-anti-ban/references/infrastructure.md#两阶段实测验收方法论)
5. 将电脑系统时区（关闭自动时区）调整为与家宽 IP 所在城市一致（例如芝加哥 AT&T 家宽对应 `America/Chicago`）。
6. 自建版需额外在隔离测试实例验证 REALITY → HY2 → CF 故障切换与 Xray 按账号出站（含 `accounts.youtube.com` 与 YouTube 播放），并验证国内站点、微信发图与 Google 登录。

### 7. 同一出口注册与支付
干净浏览器；只用 AI 组；中途不换节点；系统时区与账单国家同出口国家一致；尽量在该家宽环境填朋友的卡；不要商业代付；3DS 期间也不要切节点；如未部署路由器 Fail-Closed 防火墙，挂着 Claude Code / Codex 期间不要关闭 OpenClash。

### 软路由（OpenWrt / OpenClash 全生命周期 Fail-Closed 方法论）
例如家用 OpenWrt 软路由 + OpenClash/mihomo。**不要**为了等软路由耽误开户。

为了让路由器在**全家断电冷启动、OpenClash 崩溃/重启、电脑重启、节点偶发抖动及未来自由切换任意订阅**的任意场景下都做到零真实 IP 与国内 DNS 泄露，核心方法论分为三步（不写死硬件/网卡参数，按实际环境适配）：
1. **防火墙 `forward`/`output` 解耦**：通过 [`80-anti-leak-guard.nft`](./skills/cc-anti-ban/references/80-anti-leak-guard.nft) 在系统开机早期对 `forward -> WAN` 实行 Fail-Closed（仅放行扣除 Fake-IP 的私网 + 校验同步后的国内 IPv4 集），对 `output -> WAN` 不锁死单一机场/VPS IP，既保障任意停机/重启窗口零泄漏，又能随时换订阅。
2. **`dnsmasq` 持久 `no-resolv` + 冷启动对时留口**：在 `/etc/dnsmasq.conf` 持久化 `no-resolv`（防止 `revert_dnsmasq` 回退电信 DNS），同时仅针对路由器冷启动必需的 NTP 对时域名与国内 DoH 引导域名保留直连解析，解决无硬件时钟电池路由器断电重启无法校验 TLS 证书的问题；清理强制长缓存配置并开启 `store_fakeip`。
3. **OpenClash 覆写兜底**：在 `/etc/openclash/custom/openclash_custom_overwrite.sh` 最前挂载 [`openclash-anti-leak.rb`](./skills/cc-anti-ban/scripts/openclash-anti-leak.rb)，自动补齐 `sniffer.override-destination`、2 路 DoH、Fake-IP 首条拦截、加密 TCP 优先的 `fallback` 以及 NAS/BT 规则层隔离。

> 注意：以前严格锁死单台自建 VPS IP 的双层白名单（`90-overseas-firewall.nft` + `overseas-guard` + `overseas-endpoint`）在切到新订阅时会直接拦截新机场服务器；除非永久锁定单一自建 VPS，否则更推荐上面的通用 Fail-Closed 方案，若此前已启用旧白名单需先停用并执行 `/etc/init.d/firewall restart` 清理残留链。[全生命周期防泄露架构与切换手册](./skills/cc-anti-ban/references/infrastructure.md#4-家庭防火墙与-openclash)

---

## 常见翻车

| 现象 | 多半原因 |
| --- | --- |
| Codex / Claude Code 在路由器重启后连续报 `Connection failed: error sending request` | 重启瞬间漏到国内 DNS 缓存了 GFW 污染黑洞 IP（且 `sniffer.override-destination: false`），或未开 `store-fake-ip` / `min_cache_ttl` 延长缓存导致旧 Fake-IP 命中 `GEOIP,private,DIRECT`；按架构开启 `dnsmasq` `no-resolv`、`override-destination: true`、`store-fake-ip` 与首条 Fake-IP `REJECT` |
| 晚高峰 Hysteria2 等协议频繁断连超时 | 国内运营商晚高峰对 UDP 443 / QUIC 存在 QoS 限速或黑洞；在 `fallback` 中将加密 TCP（如 `VLESS REALITY`）排在 UDP/QUIC 之前 |
| 日志大量 `:853` `context canceled` 并反复触发 `Auto` 健康检查 | 同时配置了多路 DoH + DoT 并发竞速取消误报失败；只保留 2 路经代理持久 DoH，移除同源 `:853` |
| NAS / BT 下载拖慢代理甚至污染家宽 IP 出口 | P2P 高并发流量进入了代理组；用静态 DHCP + Clash 规则层 `SRC-IP-CIDR` 与 `geosite:category-public-tracker` 走 `DIRECT`（Fake-IP 下不要用防火墙绕过） |
| 新加订阅完全连不上（软路由） | 旧版单 IP 防火墙白名单（`90-overseas-firewall.nft` / `overseas-guard`）仍在拦截新节点 IP；先按手册停用并 `firewall restart` |
| 换上新订阅后提示 DNS 泄露 | 原订阅无 `dns` 段导致 OpenClash 混入 `114`/`119` 与 `8.8.8.8`，或覆写脚本顺序不对；将 `openclash-anti-leak.rb` 放到覆写最前 |
| 日志出现 `doesn't match any rule using DIRECT` | 节点 `udp: false` 导致 UDP 跳过末尾 `MATCH` 回落直连；必须在 `MATCH,<组名>` 后补 `MATCH,REJECT` |
| 检测站仍是机房 | 核对命中的 Clash 规则、所选入口（自建核对 Xray 出站） |
| IPKK 的 CF 卡片不对 | `cloudflare.com` 没走家宽代理 |
| SOCKS 连不上 | 白名单 / 密码空格 |
| 订阅更新失败 | 核对子域名、DNS、provider 拉取路径和源站可达性 |
| 能上网但 Claude 不行 | 检查规则模式下实际命中的 AI 组、选中的入站和账号出口 |
| 自动切换一直显示第一条 | 检查父组选中了「自动切换」、节点名称和 204 探测结果；`Auto` 建议仅保留加密节点且 `empty-fallback: REJECT` |
| 只有 REALITY 连不上 | 手动固定 REALITY，核对 TCP 443、入站凭据、Vision flow 与客户端版本 |
| 新用户只拿到 CF | 在面板补齐该用户在 REALITY、HY2 的绑定，并核对三条记录的 `subId` 和实际订阅内容 |
| WebRTC 显示被拦截/超时 | 属于正常防护（路由器防 STUN 防火墙 + `REJECT` 或家宽上游未开通用 STUN UDP），不要用改 JS 的浏览器插件 |
| 微信发图失败 | 需要进程匹配，不只改域名 |
| 支付风控 | 中途换节点、新邮箱、代付、系统时区或账单国家 ≠ IP 国家 |

---

## 给 Agent 执行时的约定

加载本 skill 时，Agent 应：

1. 对照**现网**面板、生成的 `config.json` 和 Clash 订阅，核对账号、入站、策略组与实际出口。
2. 绝不把真实 IP / 密码 / 订阅 token 写进公开页面；只用占位符。  
3. 用用户的语言辅导；记录用户配置时保留其真实策略组名。  
4. 软路由 / OpenClash 旁支不要塞进主七步，除非用户点名要。

完整可执行清单见 [`skills/cc-anti-ban/SKILL.md`](./skills/cc-anti-ban/SKILL.md)（英文）。

---

## 可选：下一步可加的脚本（尚未入库）

Skill 目录里还可以放脚本，让 Agent 少手敲，例如：

- `scripts/check-socks-exit.sh` — VPS 上经 socks 查出口 IP  
- `scripts/verify-checklist.md` — 人机共用的验收勾选  

需要的话再说一声，我可以加进仓库并在 `SKILL.md` 里引用。

---

## License

仓库原创内容采用 [MIT](./LICENSE)。Mihomo 模板改编自 Aethersailor 的标准版，调整了单 VPS 分组、协议选择和 AI 规则，改编模板沿用 CC BY-SA 4.0。[上游版本](https://github.com/Aethersailor/Custom_OpenClash_Rules/tree/8335eb2b8205ca2e3573cd7267d5b1e423637084) · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
