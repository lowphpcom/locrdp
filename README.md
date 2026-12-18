# locrdp

已追加更新菜单：
```bash
sudo bash locrdp-selfhost-eturnal-setup.sh update
```

```bash
sudo bash locrdp-selfhost-eturnal-setup-NOsshProxy.sh update
```


docker 版本官方不提供，可自行利用AI固化进入 docker 部署，但如果不是需要中继服务器运行其他软件，不建议固化为docker部署。中继脚本真正运行的是eturnal.net 开源软件。所以请定期检查是否存在新版本，及时更新。AI时代下，固化软件版本是一个危险行为，请熟知。



官网下载的自建中继脚本明文内置了一组 SSH 隧道凭据，用于连接 LocRDP 官方提供的三台境外下载代理：82.25.56.121、66.187.4.123、152.67.200.38。这些代理用于缓解中国大陆用户部署自建中继时从上游下载 eturnal 源码较慢的问题。下载和安装完成后，脚本会关闭临时代理，再进行会员验证和节点绑定。

三台代理上的 wnmp 账号仅允许通过 SSH 隧道下载部署所需的软件，交互式 Shell 登录会被拒绝。脚本使用内置凭据自动建立这条隧道。LocRDP 会员账号和密码在脚本中默认留空。 交互安装时由用户输入，密码不回显，通过 HTTPS 提交给 LocRDP 官方 API 验证。安装状态文件只保存自建中继的节点编号。

基于有部分同行无法理解SSH隧道为何物，现提供无隧道版本，脚本里面没有SSH隧道账户密码了。请查阅：curl -fsSLO https://www.locrdp.cn/turn/locrdp-selfhost-eturnal-setup-NOsshProxy.sh && sudo bash locrdp-selfhost-eturnal-setup-NOsshProxy.sh

https://www.bilibili.com/video/BV1XwCtzoEPm LocRDP反驳同行说自建中继脚本存在问题的言论视频

https://www.bilibili.com/video/BV1sZCxzrEGG 这个作者你看到，能不能不要拉黑屏蔽我？你自己把我拉黑屏蔽了，又说我不提供审计，不提供三个代理服务器是否做了后门，又说登录不上去，恰恰不能证明有没有问题。。你能不能讲讲道理？你一来就说LocRDP是走了第三方服务器的。你要明白，你分析的脚本就是自建中继脚本，意思是你P2P能直连，大多数用户都在用P2P直连模式，官方社区也提供了验证P2P直连的方法。。但你拉黑我，不给评论，自己发布视频。你也自己评论逐步纠正了，也说了某些误会已经一致。这就对了呀，本身有误会有技术疑问，你需要友好讨论，而不能直接定性。你不信任自建中继脚本，甚至不信任官方中继，你可以选择P2P直连模式，直连用不上就不用就行了。你为什么要把你自己都无法验证的事情，当作你抓到了证据呢？

拿着AI分析出来，又害怕担责，一直主动说官方不会主动留后门，没有必要，但肯定存在风险，设计不合理。不认可。。。你懂不懂实锤的前提是你要攻破系统啊。你为什么不去怀疑微软系统，UU远程，不给你审计呢？不会因为是大厂，所以默认进入你心理白名单了吧？你不能区别对待啊。我也是个公司，只不过是世界五亿强而已。

所谓自建中继存在明文的wnmp和passwdwnmp SSH隧道账户密码，真正使用过代理的人，都知道SOCKS5,HTTPS,SSH隧道代理，可以配置账户密码，也可以完全无任何认证代理。只拿LocRDP的SSH隧道来讲，本身就是为了通用加速提供的代理节点，不论是密码验证，无密码验证，私钥验证，都需要公开代理IP，认证密码或私钥，不论是单独提供，还是代码里面提供，要用上就必须提供出来。而且你分析的就是自建中继脚本下载远端eturnal阶段加速使用，不能扩展到整个LocRDP程序存在后门或者必须经过第三方中转服务器的结论。P2P直连 你是一丁点都看不到是吗？ 至于审计，公司不开源的源代码，没有销售给大型机构，不需要针对个人和企业提供审计报告



最后我建议你改一下你的性格，你的视频下面的评论一直说我有小号刷屏，你不会真的认为所有反对你言论的评论都是我的小号吧？只要反对就拉黑拒绝评论，B站和微信公众号可不是我家的。真的，改一改，你不适合技术交流









让每一台 Windows 电脑安全启用远程桌面和远程协助。

locrdp 是一套面向 Windows 原生 RDP 的连接工具。它保留 `mstsc` 和 Windows 远程协助的使用体验，把设备发现、身份验证、连接协商和复杂网络环境下的路径选择交给 locrdp 处理。两台电脑使用设备码和访问密码即可建立连接，不要求被控电脑拥有公网 IP，也不要求手动映射 RDP 端口。

本仓库当前公开的是 **自建兜底中继部署脚本** 与相关文档。Windows 客户端、信令服务和会员中心等其他组件不在本仓库中发布。

## 产品定位

- 面向 Windows 原生远程桌面和远程协助，而不是重新实现一套远程桌面协议。
- 优先使用 IPv6/P2P 直连；直连不可用时自动使用 TURN 兜底中继。
- 内层 RDP 服务只允许本机回环地址访问，互联网连接由两端 locrdp 客户端处理。
- 适合远程办公、个人电脑管理、轻量运维和临时远程协助。
- 不把 locrdp 作为通用 FRP 端口映射工具，也不要求把 Windows RDP 端口暴露到公网。

## 为什么是 locrdp？

**定位说明**

**协议优势：**Windows 自带远程桌面和远程协助基于微软 RDP，重点传输画面变化，而不是不断发送整帧画面。高刷新场景下，这种差异化传输更节省带宽；部分自有远控协议更容易把家庭上传带宽推高，甚至触发 PCDN 限速。

**产品目的：**RDP 过去难用，核心障碍往往是家庭网络没有公网 IP、连接配置复杂。locrdp 正是为此设计：通过设备码、IPv6 直连和自动中继，把系统自带的远程桌面与远程协助重新变得容易连接。其他远控非常希望你使用他们的官方服务，而 locrdp 是希望你用上系统自带的远程桌面和远程协助，目的完全不一样。它不追求替代所有远控功能，而是专注于让你用好 Windows 原生能力。

## 主要能力

### Windows 原生体验

locrdp 复用 Windows 自带的 RDP 能力。连接成功后，用户仍然使用熟悉的远程桌面体验；需要现场协助时，也可以使用两端可见的 Windows 远程协助模式。

### 设备码连接

被控电脑运行 locrdp 后生成设备码和访问密码。控制端输入这些信息即可发起连接，不需要记忆公网地址、端口或虚拟组网地址。

### 自动选择网络路径

连接建立时，locrdp 会根据网络条件选择路径：

1. 优先尝试 IPv6/P2P 直连。
2. 直连不可用时使用 TURN 兜底中继。
3. 中继只转发端到端加密数据，不承担 RDP 明文解析。

### 文件传输与语音

远程会话中可以发送和接收文件。文件传输使用独立的数据通道，不占用远程画面通道；远程会话关闭后，进行中的传输仍可继续。远程协助期间还可以发起一对一语音通话，语音通道同样优先直连，必要时使用当前中继链路。

### 不暴露 RDP 公网端口

真正面向互联网的是两端 locrdp 客户端，RDP 只在本机 `127.0.0.1` 回环地址上提供服务。使用 locrdp 不需要在家庭路由器或云服务器上开放 Windows RDP 的公网入口。

## 连接流程

```text
被控 Windows 电脑运行 locrdp
        |
        | 设备注册、在线状态与连接协商
        v
控制端输入设备码和访问密码
        |
        +--> IPv6/P2P 直连（优先）
        |
        +--> TURN 兜底中继（直连失败时）
                    |
                    +--> 转发端到端加密数据
```

中继是连接路径的一部分，不是 RDP 服务的公网代理。使用官方中继或自建中继时，RDP 端口都不需要直接暴露给互联网。

## 自建兜底中继

本仓库的脚本在一台 Debian 公网服务器上安装 [eturnal](https://eturnal.net/)，完成以下工作：

- 安装必要依赖和 eturnal 服务。
- 自动检测或接受指定的公网 IPv4 地址。
- 写入 TURN 监听、realm、认证密钥和媒体端口范围。
- 尝试配置 BBR、文件描述符和任务数等吞吐参数。
- 按需放行 `ufw` 或 `firewalld` 端口。
- 使用 locrdp 账号授权并将中继绑定到该账号。
- 注册 UDP/TCP TURN 地址，供 locrdp 客户端选择。

脚本不会安装官方配额模块、流量上报模块或会话限速补丁。它只负责部署用户自己拥有和管理的 TURN 中继。

### 快速部署

在 Debian 公网服务器上执行：

```bash
curl -fsSLO https://www.locrdp.cn/turn/locrdp-selfhost-eturnal-setup.sh \
  && sudo bash locrdp-selfhost-eturnal-setup.sh
```

脚本启动后会显示菜单，选择“安装/更新”即可继续。安装流程会交互式询问 locrdp 账号或手机号以及密码；账号验证完成后，脚本会安装并启动 eturnal，然后把当前服务器注册到该账号的自建中继列表。

需要移除本机服务和会员中心节点时，可重新运行脚本选择“卸载”，或直接执行 `sudo bash locrdp-selfhost-eturnal-setup.sh uninstall`。卸载会要求输入 locrdp 账号密码，先删除会员中心的对应节点，再停止并删除本机 eturnal 服务、配置和安装文件；此前写入的防火墙规则不会自动删除。

### 系统要求

- Debian 系统（脚本会检查 `/etc/os-release` 中的发行版标识）。
- root 权限，建议使用 `sudo` 执行。
- 可从服务器访问 `api.locrdp.cn` 和 `eturnal.net`。
- 一个用于绑定中继的 locrdp 账号。
- 公网 IPv4 地址；无法自动识别时可手动设置 `PUBLIC_IP`。

脚本会自动安装或使用以下命令：`curl`、`openssl`、`python3`、`systemctl`、`sysctl`。其中 `apt-get` 用于安装缺失的基础依赖。

### 云安全组和防火墙

请同时在云厂商安全组和服务器本机防火墙放行：

| 用途 | 协议 | 默认端口 |
| --- | --- | --- |
| TURN 监听 | UDP/TCP | `3478` |
| TURN 媒体中继端口 | UDP | `49152-65535` |

脚本会在检测到 `ufw` 或运行中的 `firewalld` 时尝试写入规则，但云安全组通常仍需要手动配置。

### 可选环境变量

在运行脚本前可以通过环境变量覆盖默认值：

| 变量 | 默认值 | 作用 |
| --- | --- | --- |
| `PUBLIC_IP` | 自动检测 | 指定服务器公网 IPv4 |
| `TURN_PORT` | `3478` | TURN UDP/TCP 监听端口 |
| `RELAY_MIN_PORT` | `49152` | 媒体端口范围起点 |
| `RELAY_MAX_PORT` | `65535` | 媒体端口范围终点 |
| `REALM` | `locrdp-selfhost` | eturnal realm |
| `SELFHOST_TURN_NAME` | 主机短名 | 会员中心显示的中继名称 |
| `SELFHOST_TURN_AREA` | `self` | 中继区域标识，仅允许小写字母 |
| `TURN_CREDENTIAL_TTL` | `3600` | 临时凭据有效期，范围 300-3600 秒 |
| `LOCRDP_API_BASE_URL` | `https://api.locrdp.cn` | 高级场景下覆盖 locrdp API 地址 |
| `LOCRDP_ACCOUNT` | 交互输入 | 预填 locrdp 账号 |
| `LOCRDP_PASSWORD` | 交互输入 | 预填 locrdp 密码，不建议写入 shell 历史 |

示例：

```bash
sudo env PUBLIC_IP=203.0.113.10 \
  SELFHOST_TURN_NAME=home-turn \
  bash locrdp-selfhost-eturnal-setup.sh
```

### 部署后的检查

脚本完成后会打印 TURN URL、服务器编号和配置文件位置。可以在服务器上检查服务状态：

```bash
sudo systemctl status eturnal --no-pager
sudo journalctl -u eturnal --no-pager -n 80
sudo ss -lntup | grep ':3478'
```

默认配置文件为 `/etc/eturnal.yml`，系统调优文件为 `/etc/sysctl.d/99-locrdp-selfhost-eturnal.conf`，systemd 覆盖配置为 `/etc/systemd/system/eturnal.service.d/99-locrdp-selfhost-throughput.conf`。重新运行脚本前，如果已有 `/etc/eturnal.yml`，脚本会先生成带时间戳的备份。

### 常见问题

**脚本提示不是 Debian。**

当前脚本只支持 Debian。请使用 Debian 公网服务器，或在其他发行版上手动部署兼容的 eturnal 配置。

**无法检测公网 IPv4。**

为服务器配置公网 IPv4，或显式指定：

```bash
sudo env PUBLIC_IP=你的公网IPv4 bash locrdp-selfhost-eturnal-setup.sh
```

**服务已启动但客户端无法中继。**

检查云安全组是否同时放行 `3478/udp`、`3478/tcp` 和 `49152-65535/udp`，再检查 `relay_ipv4_addr` 是否为外部可达地址。

**账号验证或绑定失败。**

确认服务器可以访问 `https://api.locrdp.cn`，账号密码正确，并检查系统时间是否准确。绑定令牌有时效限制，脚本会在安装依赖完成后才请求授权信息。

**Windows 家庭版能否使用？**

Windows 家庭版无法开启系统远程桌面服务，这是微软版本限制；远程协助、文件传输和语音功能仍可按客户端支持情况使用。需要完整 RDP 服务时，请使用专业版、企业版或其他支持远程桌面的版本。

## 安全边界与隐私

- 不要把 `LOCRDP_PASSWORD` 写入公开脚本、镜像或 CI 日志。
- 脚本通过 HTTPS 调用 locrdp API，并使用短期授权数据绑定中继。
- 中继服务器会看到网络连接元数据和转发流量，但不应能读取端到端加密的 RDP 数据内容。
- 请把云安全组限制在实际需要的端口，不要额外开放 Windows RDP 端口。
- 脚本会修改 eturnal 配置、systemd 服务和部分内核网络参数；运行前请确认服务器属于你并且允许这些变更。
- eturnal 是独立的第三方软件，使用时还应遵守其许可证和上游安全公告。

## 项目与下载

- 项目主页：[https://www.locrdp.cn](https://www.locrdp.cn)
- Windows 客户端与产品介绍：[https://www.locrdp.cn/index.html](https://www.locrdp.cn/index.html)
- 自建中继脚本：[turn/locrdp-selfhost-eturnal-setup.sh](turn/locrdp-selfhost-eturnal-setup.sh)
- 问题反馈：[GitHub Issues](https://github.com/lowphpcom/locrdp/issues)

本仓库只发布自建中继脚本和文档。客户端、服务端 API、会员中心和其他部署组件可能通过独立渠道提供。

## 许可证

本仓库中的脚本和文档采用 [0BSD（Zero-Clause BSD）](LICENSE.md) 许可证。该许可证允许不受限制地使用、复制、修改和分发本仓库内容，无需保留版权声明。

第三方组件（包括 eturnal）不受本仓库许可证覆盖，具体以各自上游许可证为准。
