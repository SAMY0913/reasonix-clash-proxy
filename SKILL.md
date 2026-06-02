---
name: proxy-on
description: 启动 Clash 代理（自动发现 Clash 客户端 → mihomo → 系统代理 → 切节点）。web_search 不通时降级 curl -x。
---

# proxy-on — 外网代理门禁

## 启动

```powershell
powershell -ExecutionPolicy Bypass -File ".reasonix/scripts/proxy.ps1" start
```

启动过程（~3 秒）：

```
自动发现 Clash 安装 → 读最新订阅配置 → 启动 mihomo →
端口就绪(1s) → API 就绪(1s) → 系统代理 ON → 切目标节点
```

## Agent 规则

1. `web_search` / `web_fetch` 失败 → 执行 `test` 动作
2. 直连不通的 URL → 降级 `curl -x http://127.0.0.1:7890 -sL "URL"`
3. 用户说"开代理" → `start`；"关代理" → `stop`

## 命令

```
start    一键启动（mihomo + API + 系统代理 + 切节点）
stop     关系统代理 + 杀 mihomo
restart  重启
status   状态 + 配置 + 连通性
test     自动检测（直连不通则拉起代理）
node     列出所有节点
node <名> 切换节点
simple   只开系统代理（配合 Clash GUI 时用）
tun      TUN 模式（需管理员 UAC）
```

## 兼容

Mihomo Party / Clash Verge Rev / Clash for Windows / 独立 mihomo。
自动发现安装路径和最新订阅配置。

## 配置

`.reasonix/proxy.json` — 仅非标准安装时需修改：

```json
{
  "clash_core": "D:\\path\\to\\mihomo.exe",
  "default_node": "JP - 日本大阪 - 08"
}
```
