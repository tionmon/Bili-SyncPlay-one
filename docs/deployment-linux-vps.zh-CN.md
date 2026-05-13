# Linux VPS 一键部署

本页说明如何把 Bili-SyncPlay 服务端部署到 Debian/Ubuntu 系 Linux VPS。脚本默认拉取原服务仓库：

```bash
https://github.com/tionmon/Bili-SyncPlay.git
```

本仓库 `https://github.com/tionmon/Bili-SyncPlay-one` 只保存一键部署脚本和说明，不改变服务端源码仓库地址。

## 常规部署

在 VPS 上执行：

```bash
curl -fsSL https://raw.githubusercontent.com/tionmon/Bili-SyncPlay-one/main/scripts/deploy-linux.sh -o deploy-linux.sh
bash deploy-linux.sh
```

默认行为：

- 部署目录：`/home/git/Bili-SyncPlay`
- 服务仓库：`https://github.com/tionmon/Bili-SyncPlay.git`
- 分支：`main`
- 监听端口：`8787`
- systemd 服务名：`bili-syncplay`
- 默认安装并启用本机 Redis，使用 `redis://127.0.0.1:6379`

常用参数：

```bash
bash deploy-linux.sh \
  --dir /opt/Bili-SyncPlay \
  --repo https://github.com/tionmon/Bili-SyncPlay.git \
  --branch main \
  --port 8787 \
  --allowed-origins chrome-extension://<extension-id>
```

如果不想使用 Redis，可用单机内存模式：

```bash
bash deploy-linux.sh --memory
```

如果使用外部 Redis，不需要脚本安装本机 Redis：

```bash
bash deploy-linux.sh \
  --skip-redis \
  --redis-url redis://10.0.0.11:6379
```

## 代理部署

中国大陆 VPS 如访问 GitHub、NodeSource 或 npm 不稳定，可以使用代理脚本。代理地址支持 `HOST:PORT`、`http://HOST:PORT`、`https://HOST:PORT` 和 `socks5://HOST:PORT`。

```bash
curl -fsSL https://raw.githubusercontent.com/tionmon/Bili-SyncPlay-one/main/scripts/deploy-linux-proxy.sh -o deploy-linux-proxy.sh
bash deploy-linux-proxy.sh --proxy 127.0.0.1:7890
```

代理脚本会设置 `http_proxy`、`https_proxy`、`HTTP_PROXY`、`HTTPS_PROXY`，然后调用常规部署脚本。常规部署参数可继续追加：

```bash
bash deploy-linux-proxy.sh \
  --proxy 127.0.0.1:7890 \
  --dir /opt/Bili-SyncPlay \
  --port 8787 \
  --allowed-origins chrome-extension://<extension-id>
```

如果代理服务在内网地址，可按需扩展直连列表：

```bash
bash deploy-linux-proxy.sh \
  --proxy 127.0.0.1:7890 \
  --no-proxy 127.0.0.1,localhost,::1,10.0.0.0/8
```

## 部署后检查

脚本成功后会启动 systemd 服务，并检查本机 HTTP 入口：

```bash
curl http://127.0.0.1:8787/
```

常用运维命令：

```bash
systemctl status bili-syncplay --no-pager
journalctl -u bili-syncplay -f
systemctl restart bili-syncplay
```

环境文件写入：

```bash
/etc/bili-syncplay/server.env
```

如果浏览器扩展无法连接，优先检查 `ALLOWED_ORIGINS` 是否包含当前扩展 ID：

```bash
sudoedit /etc/bili-syncplay/server.env
sudo systemctl restart bili-syncplay
```

`ALLOWED_ORIGINS` 必须是裸 Origin，例如：

```text
ALLOWED_ORIGINS=chrome-extension://abcdefghijklmnop
```

不要写路径、尾随斜杠、通配符或 `ws://`。
