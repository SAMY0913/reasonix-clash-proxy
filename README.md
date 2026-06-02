# Reasonix Clash Proxy

> 一键让 Reasonix AI 翻墙：启动 Clash → 系统代理 → API 切节点。3 秒。零配置。

[![Windows](https://img.shields.io/badge/Windows-0078D6?logo=windows&logoColor=white)](https://github.com)
[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1+-5391FE?logo=powershell&logoColor=white)](https://github.com)
[![License MIT](https://img.shields.io/badge/License-MIT-green)](LICENSE)

## 这是什么？

Reasonix 的 `web_search` 和 `web_fetch` 在某些网络环境下无法访问外网（Google、Wikipedia 等）。这个项目通过 Clash 代理解决这个问题：

```
直连 Google → 不通 ❌
                ↓ 自动降级
curl -x http://127.0.0.1:7890 → 通 ✅
```

Reasonix AI 会在 `web_search` 失败时自动调用本脚本启动代理，然后通过 `curl -x` 走代理获取内容。对用户透明。

## 效果演示

```powershell
PS> .\proxy.ps1 start

[proxy] Core  : mihomo.exe
[proxy] Config: 19d1deec196.yaml          # ← 自动发现的最新订阅配置
[proxy] Port ready: 127.0.0.1:7890 (1s)
[api]  API ready: 9090 (1s)
[proxy] System proxy ENABLED
[api]  Switching [GLOBAL] -> [JP - 日本大阪 - 08] ...
[api]  Node: JP - 日本大阪 - 08

# 3 秒后，外网通了：
PS> curl -x http://127.0.0.1:7890 -sL -o NUL -w "%{http_code}" https://www.google.com
200
```

## 兼容的 Clash 客户端

| 客户端 | 自动发现 | 说明 |
|--------|---------|------|
| **Mihomo Party** / Clash Party | ✅ | 自动读取 `profile.yaml` 最新订阅 |
| **Clash Verge Rev** | ✅ | 自动定位安装目录 |
| **Clash for Windows** | ✅ | `~/.config/clash/` |
| **FlClash** | ✅ | 路径兼容 |
| **独立 mihomo 内核** | ⚠️ | 在 `proxy.json` 里指定内核路径 |
| **Clash Premium (闭源)** | ❌ | 无 REST API |

## 安装

### 方式一：独立使用

```bash
git clone https://github.com/yourname/reasonix-clash-proxy.git
cd reasonix-clash-proxy
# 编辑 proxy.json（一般不需要）
# 直接使用：
powershell -File proxy.ps1 start
```

### 方式二：集成到 Reasonix 项目

```bash
# 复制到你的项目的 .reasonix 目录
cp proxy.json  你的项目/.reasonix/proxy.json
cp proxy.ps1   你的项目/.reasonix/scripts/proxy.ps1
cp SKILL.md    你的项目/.reasonix/skills/proxy-on/SKILL.md
```

## 使用

| 命令 | 作用 |
|------|------|
| `start` | 启动 mihomo + API + 系统代理 + 切默认节点 |
| `stop` | 关闭系统代理 + 杀 mihomo |
| `status` | 查看运行状态 + 配置 + 连通性 |
| `test` | 自动检测：直连不通就拉起代理 |
| `restart` | 重启 |
| `node` | 列出所有可用节点 |
| `node <名称>` | 切换到指定节点 |
| `tun` | TUN 虚拟网卡模式（需管理员 UAC） |
| `simple` | 只开关系统代理（Clash GUI 已启动时用） |

### 常用场景

```powershell
# 局域网受限，需要代理
proxy.ps1 start

# 查看当前节点和连通性
proxy.ps1 status

# 换个节点
proxy.ps1 node "HK - 香港HKT - 07"

# 用完关掉
proxy.ps1 stop
```

## 配置

`proxy.json` 所有字段：

| 字段 | 默认 | 说明 |
|------|------|------|
| `clash_core` | `"auto"` | mihomo.exe 完整路径 |
| `clash_work_dir` | `"auto"` | Clash 工作目录（含 geoip.dat 等数据文件） |
| `clash_config_file` | `"auto"` | YAML 配置路径。`"auto"` 自动从订阅获取 |
| `proxy_host` | `"127.0.0.1"` | 代理监听地址 |
| `proxy_port` | `7890` | HTTP/SOCKS 代理端口 |
| `api_port` | `9090` | Clash REST API 端口 |
| `api_secret` | `""` | API 密钥（如果启用了 Secret） |
| `test_url` | `"https://www.google.com"` | 连通性检测目标 |
| `test_timeout` | `5` | 检测超时（秒） |
| `startup_timeout` | `15` | 启动等待超时（秒） |
| `default_group` | `"GLOBAL"` | API 切节点时的代理组名 |
| `default_node` | `"auto"` | 启动后自动切换的节点名。`"auto"` 不切换 |

### 什么时候需要改配置？

**绝大多数情况不需要。** 仅在以下场景手动指定：

```json
// 场景 1：非标准安装路径
{
  "clash_core": "D:\\my-tools\\clash\\mihomo.exe",
  "clash_work_dir": "D:\\my-tools\\clash\\work"
}

// 场景 2：代理组名不同（有些配置用 "Proxy" 而不是 "GLOBAL"）
{
  "default_group": "Proxy"
}

// 场景 3：指定默认节点
{
  "default_node": "JP - 日本大阪 - 08"
}
```

## 工作原理

```
proxy.ps1 start
  │
  ├─ 1. 加载 proxy.json（字段为 "auto" 则触发自动发现）
  │
  ├─ 2. 自动发现
  │    ├─ mihomo.exe → 遍历常见安装路径
  │    ├─ 工作目录 → Mihomo Party / CFW / 自定义
  │    └─ 配置文件 → profile.yaml 最新订阅 → 回退 config.yaml
  │
  ├─ 3. 运行 mihomo.exe -d <work> -f <config.yaml>
  │
  ├─ 4. 等待就绪（TCP 7890 + REST API 9090）
  │
  ├─ 5. 开 Windows 系统代理（注册表）
  │
  └─ 6. PUT /proxies/{group} → 切换节点
```

### Agent 行为规则

Reasonix AI 在使用本项目时遵循以下规则：

1. `web_search` / `web_fetch` 失败 → 执行 `test` 自动检测回退
2. 直连不通的 URL → 降级为 `curl -x http://127.0.0.1:7890 -sL "URL"`
3. 用户说"开代理" → `start`；"关代理" → `stop`

这些规则已写入 `proxy.ps1` 头部注释，Reasonix AI 启动时会读取。

## 常见问题

<details>
<summary><b>Q: web_search 开代理后还是搜不到？</b></summary>

A: Reasonix 的 `web_search`/`web_fetch` 运行在沙箱中，不走 Windows 系统代理。这是 Reasonix 平台的设计，不是本项目的 bug。AI 会自动降级为 `curl -x` 走代理。
</details>

<details>
<summary><b>Q: 代理启动了但外网不通？</b></summary>

A: 检查三步：
1. 节点是否过期 → 在 Clash GUI 中更新订阅
2. 节点名是否正确 → `proxy.ps1 node` 查看可用节点
3. 代理组名是否对 → 有些配置用 `Proxy` 而不是 `GLOBAL`，修改 `default_group`
</details>

<details>
<summary><b>Q: 能开机自启吗？</b></summary>

A: 本项目设计为**按需启动**（省流量）。如需开机自启，在 Clash GUI 中开启"开机启动"即可，然后用 `simple` 命令开关系统代理。
</details>

<details>
<summary><b>Q: 支持 macOS / Linux？</b></summary>

A: 暂时仅 Windows。系统代理设置在不同 OS 上有不同接口（macOS 用 `networksetup`，Linux 用 `gsettings`），欢迎 PR。
</details>

## 项目结构

```
reasonix-clash-proxy/
├── README.md        # 本文件
├── proxy.json       # 配置（用户可编辑）
├── proxy.ps1        # 主脚本 (~190 行 PowerShell)
└── SKILL.md         # Reasonix Skill 定义
```

## License

MIT
