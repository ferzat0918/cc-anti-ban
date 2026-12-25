# 从新 VPS 部署和恢复中转服务

这份手册把三个入口、共享订阅、家庭防火墙和 VPS 出口接到一起。域名示例使用 `example.net`，端口号采用参考部署的公网服务端口。

## 1. 准备系统、域名和证书

1. 在 VPS 上用 SSH 密钥登录，确认供应商控制台可用于恢复。安装 Nginx、3x-ui 及其配套 Xray、cloudflared 和证书签发工具。参考面板版本是 3.11.0。记录本机的版本、服务名和配置路径，便于恢复。[3x-ui 参考版本](https://github.com/MHSanaei/3x-ui/releases/tag/v3.11.0) · [cloudflared 官方发行包](https://github.com/cloudflare/cloudflared/releases)
2. 给直达入口使用独立域名，例如 `relay.example.net`。它的 DNS A 记录直接指向 VPS 公网 IPv4，在 Cloudflare DNS 中选「仅 DNS」。给面板和订阅分别使用 `panel.example.net`、`sub.example.net`，将它们关联到同一条 Cloudflare Tunnel。填写 AAAA 前，先确认 IPv6 监听、路由和防火墙都已就绪。
3. 为直达入口准备匹配域名的有效证书和完整证书链。参考部署使用 ACME 自动续期。将证书和私钥部署到 Nginx 的本地 TLS 站点以及 HY2 配置引用的位置。TCP 443 由 REALITY 占用时可用 DNS-01 完成域名验证。续期后让用证书的服务加载新证书，分别检查本地 TLS 站点和 HY2 握手时看到的有效期。

## 2. 接通三个入口和管理面

| 用途 | 从客户端到 VPS 服务的路径 | 核对点 |
| --- | --- | --- |
| REALITY | `relay.example.net:443/TCP` → Xray VLESS + Vision + REALITY | Xray 占用公网 TCP 443。参考部署的 REALITY 目标为同机 Nginx 的回环 TLS 站点，域名、SNI 与证书对应。订阅发布该入口的公钥、short ID 和账号的 VLESS 凭据。 |
| Hysteria2 | 同一入口域名 → VPS 的 UDP 8443–8447 → Xray 的 UDP 8443 | 放行 UDP 8443，把 8444–8447 的 UDP 转到 8443。节点发布相同的跳端口范围，使用该账号的 HY2 凭据，并校验服务端证书。 |
| Cloudflare Tunnel | `sub.example.net:443` → Cloudflare 边缘 → cloudflared → 回环 Nginx → Xray 的 TLS WebSocket 入站 | cloudflared 主动连接 Cloudflare。Nginx 根据 WS 路径转发并传递 HTTP/1.1 Upgrade 与 Connection 头。客户端 Host、路径、服务端路径要一致。 |
| 订阅和面板 | 订阅域名 → 同一 Nginx → 3x-ui 的回环订阅监听。面板域名 → Tunnel → 3x-ui 的回环管理监听 | 配置两个主机名的 Tunnel 源站。Nginx 按订阅路径与 WS 路径分流。为管理入口配置身份验证，验证订阅客户端能收到 YAML。 |

在面板为每种入站填写客户端实际可达的发布地址、端口和 TLS 名称。CF 节点发布订阅域名的公网 443 与约定的 WS 路径，回环地址只作为源站。REALITY 和 HY2 发布直达域名。

在 VPS 用 `ss -lntup` 对照每个监听，用 `nginx -t` 校验配置。参考部署的 Tunnel 由 Cloudflare 远程管理，可在 Tunnel 的已发布应用路由中核对域名、源站协议和端口。VPS 使用 firewalld 时，核对实际网卡所属区域、运行和持久化的端口及转发规则。供应商另设云防火墙时，也要核对相同的公网服务端口。保留管理通道及同机其他业务的规则。最后从客户端分别固定三个入口做认证请求，HY2 按每个公布的端口验证。

## 3. 新增订阅账号

1. 在 3x-ui 创建账号并绑定三种入站。REALITY 使用该账号的 VLESS UUID 和 `xtls-rprx-vision`，WS 使用该账号的 VLESS UUID，HY2 使用该账号的认证值。三个绑定使用同一个人的 `subId`。核对三个入站都已启用、都参与订阅，按 REALITY → HY2 → CF 排序。
2. 在 Xray 建立共用的 `direct`（freedom）、`blocked`（blackhole），以及该账号专用的住宅 `socks` 出口。住宅提供商的来源白名单填写 VPS 的实际出口 IP。在三种 `inboundTag` 上按 Xray 收到的账号标识匹配。为新账号补齐 YouTube 登录例外、专用媒体直出名单和住宅兜底。有独立 UDP 出口的账号还要分别匹配 TCP 和 UDP。三种入站的最后一条规则拒绝未匹配身份。[路由顺序和示例](xray-routing-tail.json)
3. 面板 3.11.0 的 Clash 完整订阅用到 `subEnable`、`subClashEnable`、`subClashEnableRouting` 和共享 YAML `subClashRules`。在面板开启订阅、Clash 格式和 **Clash 专用**的内嵌路由。名称相近的 `subEnableRouting` 是独立设置，参考部署将它关闭。Xray 的持久化配置来自 `xrayTemplateConfig`，面板据此生成运行配置。
4. 用该账号的私人订阅地址重新下载完整 YAML，确认 HTTP 响应内容、三个节点名称与顺序、28 个策略组、`AI 服务 → 入站协议` 以及该账号的节点凭据。分别固定三个入口，新建请求，核对入口与账号出口。撤销账号时同时停用入站凭据和旧订阅，再用旧节点验证新连接被拒绝。只更换订阅地址时，客户端可能仍缓存有效凭据。

新设备首次拉取也要验证。独立模板通过 `vps-sub` 的 `DIRECT` 下载节点。如果家庭防火墙限制该下载路径，可从已有的授权路径取得本账号的完整配置，私下导入后再测试刷新。

三个入口共用该账号在 VPS 上的出口策略。若三条入口都能认证，但住宅路径均失败，从 VPS 单独测试该账号的 SOCKS5 认证和 TCP 出口。需要 UDP 时，用支持 UDP 的客户端单独测试映射。这样可以定位入站切换能处理的故障范围。

## 4. 家庭防火墙与 OpenClash

OpenClash 决定已接管的请求走家庭直连、经代理节点出站，还是拒绝连接。家庭防火墙检查实际要出 WAN 的报文。

### 全场景通用架构方法论：不锁死订阅 + 全生命周期 Fail-Closed 防泄露

当用户希望兼顾「自由新增或切换订阅（如 [ZZProxy](https://zzproxy.online/login.html?ref=Freddy)，邀请码 `Freddy`）」与「在全家断电、软路由冷启动、OpenClash 崩溃/重启、电脑重启或节点偶发抖动时，均不出现任何真实 IP 与国内 DNS 泄露」，不应使用只放行单一 VPS IP 的旧式锁死方案，而应采用以下**四层纵深架构方法论**（不写死具体网卡名、节点名、LAN 网段或端口，按各自设备实际情况适配）：

#### 核心原理：`forward` 与 `output` 职责解耦

透明代理（REDIR / TPROXY / TUN）正常接管时，局域网设备访问海外的流量会先进入路由器本机的代理核心，再由代理核心作为本机进程通过 `output` 链出站；**正常情况下不会有合法的 LAN 海外流量直接穿过 `forward` 链出 WAN**。

利用这一差异即可同时满足“高安全性”与“订阅灵活性”：
1. **对 `forward`（LAN→WAN）实施 Fail-Closed 白名单**：除私有地址、动态同步的中国大陆 IPv4 集合与局域网必要转发外，其余一切直接拒绝。这样无论代理核心正在重启、尚未启动或已崩溃，内网任何设备都**不可能**通过直连把真实家宽 IP、未映射 Fake-IP、IPv6、STUN 或旁路 DNS 漏出 WAN。
2. **对 `output`（路由器本机→WAN）保持订阅开放**：不在 `output` 上写死某一家代理服务器的 IP 白名单，使所有当前和未来新添加的订阅节点均可正常出站，仅封堵全局 IPv6、STUN、Fake-IP 段逃逸与公开已知高危 AI API 官方网段的直连。

#### 四层落地方法

1. **防火墙层（随系统防火墙开机先于拨号生效）**
   - 参考模板：[`80-anti-leak-guard.nft`](./80-anti-leak-guard.nft)（若只需轻量防 WebRTC/STUN，也可选用 [`80-stun-guard.nft`](./80-stun-guard.nft)）。
   - **适配要点**：先通过 `ubus call network.interface.wan status` 等命令确认真实 L3 出接口名（例如拨号接口 `pppoe-wan` 与底层物理口）及 Fake-IP 网段（默认 `198.18.0.0/15`）。
   - **启动顺序**：把规则放进系统防火墙早期加载目录（如 OpenWrt `/etc/nftables.d/`），确保 `firewall` 服务在网络/PPPoE 拨号之前完成加载。
   - **国内 IPv4 集动态同步与校验**：由路由器既有的大陆路由前缀文件定期自动生成对应的 nftables `set`（如 `79-anti-leak-cn4.nft`），生成脚本在替换前必须校验条目数量合理且**绝不包含** Fake-IP 段、公共海外 DNS 及 AI 官方 API 网段，再经过 `fw4 check` 语法检查后重载。
   - **严格私有集与 DNS 防旁路**：私有集务必**抠除 Fake-IP 网段**（防止过期/未映射的 Fake-IP 命中私有放行）；在 `dstnat` 劫持 LAN 53 端口；在 `forward` 拦截 IPv6、STUN（Magic Cookie `0x2112a442` 与常见端口）、旁路 `53/853` 及常见国内 DoH `443` 端口，并在最后对未命中 `private4`/`cn4` 的剩余 IPv4 执行快速拒绝（TCP Reset / ICMP admin-prohibited）。

2. **`dnsmasq` 停机防回退与冷启动时序层**
   - **持久化 `no-resolv` 抵御回退**：许多 OpenClash 固件在停机、重启或异常退出时会调用 `revert_dnsmasq` 把上游恢复为运营商 DHCP/PPPoE 分配的国内 DNS，造成重启窗口内查询海外域名被 GFW DNS 投毒或直接泄露解析意图。应在系统级 `dnsmasq` 配置中持久化 `no-resolv`，使代理核心未就绪时海外域名直接返回 `REFUSED`，**宁可短时不可达也绝不询问国内 ISP DNS**。
   - **断电冷启动 NTP 与 DoH 引导白名单**：无内置 RTC 电池的软路由在全屋断电重来时，系统时钟可能归零；若时间未校准，代理内核无法校验证书、所有 DoH/HTTPS 均会握手失败造成死锁。因此需在 `dnsmasq` 仅针对路由器本地使用的**具体 NTP 对时域名**与**国内 DoH 引导域名**保留向单个纯净国内 DNS 的解析放行，使冷启动后先完成授时与节点域名解析，再拉起代理。
   - **取消长缓存覆盖并开启 Fake-IP 持久化**：移除强行延长缓存的 `min_cache_ttl` / `use_stale_cache` 等配置（避免 Fake-IP 1 秒 TTL 被放大成一小时旧缓存），并在 OpenClash 开启 Fake-IP 缓存持久化（`store_fakeip`），防止核心重启后常驻应用持有旧 Fake-IP 报错。

3. **代理核心（Mihomo）抗抖动、防重连与自愈层**
   - 通用覆写逻辑已集成在 [`../scripts/openclash-anti-leak.rb`](../scripts/openclash-anti-leak.rb)（务必挂载在自定义覆写入口最前）：
   - **开启 `sniffer.override-destination: true` 与 `force-dns-mapping: true`**：一旦客户端在路由器切换/重启瞬间缓存了错误 IP 或 GFW 污染黑洞 IP，若不覆盖目标，Mihomo 会让节点去连那个假 IP 并卡死超时（诱发 Codex / Claude Code 连续报 `error sending request`）。开启目标覆盖后，核心只要嗅探到 TLS SNI 或 HTTP Host 即可自动把目的地替换回真实域名交给海外节点解析，实现自愈。
   - **首条封堵未映射 Fake-IP**：在 `rules:` 第一条置入 `IP-CIDR,<Fake-IP段>,REJECT,no-resolve`，且必须排在 `GEOIP,private,DIRECT,no-resolve` 之前——有效映射由规则域名引擎先匹配走代理，失效映射则直接拒绝而不落入直连。
   - **精简 DNS 并发消除 `:853` 误切换**：`dns.nameserver` 只保留 2 路经代理的持久 HTTP/2 DoH（移除与同源 DoH 重复竞速的 DoT `:853`），从根源消灭并发竞赛取消导致的大量 `context canceled` 日志，避免误触 `Auto` 健康检查和无谓的并发建连脉冲。
   - **长连接保活与协议容灾排序**：设置 `keep-alive-idle` / `keep-alive-interval` 稳定 AI 流式长连接；`Auto` 统一采用 `fallback`，剔除明文 `socks5` 与 `DIRECT`/`COMPATIBLE`，把加密 TCP（如 VLESS REALITY）排在 UDP/QUIC（如 Hysteria2 / TUIC，晚高峰极易受 QoS 阻断）之前，并配置 `empty-fallback: REJECT`。

4. **局域网高并发 / NAS / P2P 隔离原则**
   - 通过 DHCP 静态租约锁定 NAS 或下载机的内网 IP 后，在**代理规则层**将 `SRC-IP-CIDR,<设备IP>/32,DIRECT` 与 `GEOSITE,category-public-tracker,DIRECT`、Tracker 关键字及对应 `fake-ip-filter` / `nameserver-policy` 设为直连（可向 [`openclash-anti-leak.rb`](../scripts/openclash-anti-leak.rb) 传入环境变量 `ANTI_LEAK_DIRECT_SRC_CIDRS` 自动生成）。
   - **重要警示**：在 Fake-IP 模式下，**切勿**用防火墙源地址黑名单让设备绕过 OpenClash，因为此时 `dnsmasq` 仍在向该设备返回 `198.18.x.x` 假 IP，绕过代理核心后将导致设备完全断网或触发转发拦截。

#### 两阶段实测验收方法论

- **阶段 A（常态防泄露与自愈验收）**：
  1. 出口 IP 核验一致、随机未缓存子域名 `edns.ip-api.com` 显示解析器归属海外同区；
  2. 通过 `--resolve <AI域名>:443:<任意污染/错误IP>` 强制投喂假 IP 访问目标站，确认能在 1~2 秒内正常返回 HTTP 状态（证明 SNI 目标覆盖自愈生效，未卡死）；
  3. 局域网直连国内公共 DoH `443` 或未走代理的海外 53/853 应被立即 TCP Reset 并命中防火墙拒绝计数；
  4. 代理日志内 `:853` `context canceled` 与 `doesn't match any rule using DIRECT` 应为 `0`，NAS/BT 流量均匹配 `DIRECT`。
- **阶段 B（模拟代理停机 / 断电重启 Fail-Closed 验收）**：
  1. 在可控窗口手动停止代理核心，立即在客户端查询 AI 域名应全部返回 `REFUSED`（零国内 IP 返回）；
  2. 同时查询路由器冷启动所需 NTP 域名仍应返回有效 IP（保障断电恢复对时）；
  3. 直连任意海外公网 IP 与 Fake-IP 段均应在毫秒级被拒绝，且防火墙 `anti_leak_forward_overseas_blocked`、`anti_leak_fakeip_wan_blocked` 计数递增；
  4. 重新启动代理核心待就绪后，**无需清空客户端本地 DNS 缓存**即应自动恢复正常出口与 AI 访问。

---

### 可选严格模式：单 VPS 源站白名单（仅适用于长期固定单一自建 VPS）

> [!WARNING]
> 下述双层单 IP 白名单（`90-overseas-firewall.nft` + `overseas-guard` + `overseas-endpoint`）会拒绝除指定单一 VPS IP 外的所有非大陆 IPv4 出站，包括新添加的 **ZZProxy 等第三方订阅节点**与外部 DNS。如需新增或切换其他订阅，必须先停用 `overseas-endpoint`、删除 `firewall.overseas_guard_sync`、停用 `overseas-guard`、移除 `/etc/nftables.d/90-overseas-firewall.nft`，并执行 `/etc/init.d/firewall restart` 清理残留链后再切换。对于大多数家庭用户，更推荐上方**不锁死订阅的全生命周期 Fail-Closed 方案**。

若OpenClash 选择家庭直连，而该严格防火墙拒绝该连接，请求就会失败。抵达 VPS 后，住宅出口和 VPS 出口仍由 Xray 按账号和目标站选择。

### 严格模式 WAN 上的判定顺序

下面两条链只处理匹配实际 WAN 出接口的流量。`forward` 看到从 LAN 设备转发的报文，`output` 看到路由器本机程序发出的报文。

| 顺序 | 命中条件 | 路由器动作 |
| --- | --- | --- |
| 1 | 两条链先检查外层 STUN。匹配现代 STUN 报头特征的 UDP，或发往 UDP 3478、3479、5349 及 TCP 3478、5349 的连接 | 拒绝。端口规则按目的端口生效，优先于国内地址和代理例外。日志限速，计数器记录命中。 |
| 2 | 仅 `output` 检查套接字 GID 和代理入口。参考规则要求 `meta skgid 65534`，且目的 IPv4 与目的端口同时命中对应的 TCP 或 UDP 白名单 | 允许该外层连接。`forward` 直接进入第 3 步。迁移时核对建立外层连接的实际进程及套接字 GID，包括可能使用的本机 Xray 桥接。 |
| 3 | 其余 WAN IPv6 | 拒绝。参考部署采用 IPv4 出网。 |
| 4 | 目的 IPv4 命中本地地址集 `overseas_private4`，或国内 IPv4 集 `overseas_cn4` | 允许。国内归属取决于这台路由器加载的 IP 前缀表。 |
| 5 | DHCPv4 客户端广播，目标 `255.255.255.255`，UDP 源端口 68、目的端口 67 | 允许。 |
| 6 | 其余直接出 WAN 的 IPv4 | 拒绝并计数。 |

参考 UDP 报头匹配检查长度至少 28 字节、STUN 类型的高两位为 0、magic cookie 为 `0x2112a442`。订阅和 VPS 里的 UDP 19302–19309 属于代理路由规则。

参考本地地址集包括 `10.0.0.0/8`、`100.64.0.0/10`、`127.0.0.0/8`、`169.254.0.0/16`、`172.16.0.0/12` 和 `192.168.0.0/16`。STUN 经已建立的加密代理隧道时，家庭 WAN 看到的是隧道外层。VPS 和住宅代理是否支持这段 UDP，要另行实测。

### 三个入口怎样放行

| 入站协议 | 路由器代理实际要连接的目标 |
| --- | --- |
| 01 REALITY 直连 | VPS 源站 IPv4 的 TCP 443，列入 `overseas_proxy_tcp4`。 |
| 02 Hysteria2 备用 | VPS 源站 IPv4 的 UDP 8443–8447，五个公网端口均列入 `overseas_proxy_udp4`。VPS 将 8444–8447 转到监听端口 8443。 |
| ☁️ Cloudflare Tunnel | 节点实际拨号的 Cloudflare 边缘 IPv4 与 TCP 端口，参考节点使用 443。按节点的真实解析或连接记录核对候选边缘，地址变化后复核。 |

仅含「VPS 源站 + 端口」的集合覆盖前两种入口。CF 备用入口需要有一条获准到达边缘的路径。若采用进程白名单，例外应限定到该进程使用的边缘地址和端口。Claude 域名和 204 探测地址是隧道内目的地，保留在订阅规则里。桌面 Clash Verge 自行拨号时，隧道外层对家庭路由器属于 `forward`，路由器本机的 GID 例外不适用于该桌面。

### 持久化、启动与验收

在这套 OpenWrt 参考部署中，fw4 从 `/etc/nftables.d/90-overseas-firewall.nft` 和 `/etc/overseas-firewall/cn4.nft` 加载策略。独立服务 `/etc/init.d/overseas-guard` 在启动早期加载 `inet overseas_guard` 表。两张表的 `forward` 和 `output` 钩子优先级分别为 10（fw4）和 20（独立表）。较早的表放行后，后面的表仍可以拒绝。

独立服务校验规则、国内地址表的 SHA-256 和候选规则语法。状态 `current` 表示当前配置已装入。更新失败时，已有表保留为 `retained`。冷启动时先建立 `minimal`，当前配置装入失败后尝试有效的 `last-good` 快照。参考最小策略的国内地址集为空，代理例外只含源站 TCP 443 与 UDP 8443。变更 WAN 或节点前保留本地管理和回滚路径。核对持久化规则、校验清单和内置最小策略，并在成功加载后核对新快照。

测试 OpenClash 时，先确认设备网关、活动配置及覆写后的策略组。测试 Clash Verge 时，确认应用流量已进入本机代理或 TUN。两者同时运行时，用客户端的连接记录确认接管位置。

在路由器上可用以下只读命令核对实际设备、钩子和拒绝计数。

```sh
ubus call network.interface.wan status | jsonfilter -e '@.l3_device'
/etc/init.d/overseas-guard status
for table in fw4 overseas_guard
do
    nft -n list chain inet "$table" overseas_forward
    nft -n list chain inet "$table" overseas_output
    nft -n list counter inet "$table" overseas_direct4_blocked
done
```

1. 用 `ip -4 route get <自有测试服务器的IP>` 查该目的地实际经过的设备，与两张表的 `oifname` 对照。PPPoE 的三层设备可能是 `pppoe-wan`。若规则仅匹配下层以太网口，走 PPPoE 设备的报文就不会命中这些限制。启用 IPv6 时也要核对实际 IPv6 出接口。防火墙重载、WAN 重拨或切换上联网口后重新核对。
2. 从路由器本机和一台受管 LAN 设备分别连接自有境外服务器上已确认可用、且不在直连许可内的端口。核对由哪个客户端接管、哪张表的拒绝计数增加，以及 WAN 上是否出现到目标端口的直接握手。拒绝测试以命中相应规则为准。
3. 再测一个应当直连的国内地址。通过 OpenClash 手动固定三个入口各发一个新请求，逐端口验证 HY2，单独验证 CF 边缘可达。用连接记录和 WAN 外层目的地址核对路径。这样能分别验收「AI 组只能选 VPS」和「普通设备的境外直连受到防火墙限制」。

## 5. 发布、备份与回滚

- **发布前**，在私有位置保存 3x-ui 的一致性数据库备份。运行中的 SQLite 可用在线备份接口或 `.backup`，以包含已提交的 WAL 数据。保存面板中的 Xray 模板与 Clash 订阅模板、生成的 Xray 配置，以及这次涉及的 Nginx、Tunnel 路由、证书续期钩子、持久化防火墙和 OpenClash 覆写。记录当时的活动配置。备份含账号和密钥，应限制访问并保留一份加密的离机副本。
- **发布时**，用对应版本的 `xray run -test -c <候选完整配置>`、`mihomo -t -d <测试数据目录> -f <该账号完整订阅>` 及 `nginx -t` 分别验证。Mihomo 测试目录要有模板所用的 GeoIP、GeoSite 等数据。将变动写回对应的持久化来源，在维护窗口加载改动，再比较实际运行的路由与用户下载到的订阅。
- **恢复时**，优先恢复本次改动的模板、账号绑定或防火墙配置，保留其他账号随后发生的变更。整机恢复要使用与备份兼容的服务版本及一致的面板数据库。恢复 Tunnel 连接凭据、证书和私钥并检查文件权限。重新连接面板、下载一份完整订阅，复测三个入口、账号出口、YouTube 登录和播放、未匹配身份、家庭直连拦截。变更 VPS 公网 IP 时，同步更新 DNS、住宅 SOCKS5 的来源白名单、家庭防火墙的入口地址和订阅中的源站直连规则。
