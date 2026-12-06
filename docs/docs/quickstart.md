---
sidebar_position: 3
title: 快速开始
---

# 快速开始

[下载](download.mdx)对应平台的二进制压缩包解压

## 服务端

```toml
# orbien-server.toml
listen = "0.0.0.0:9527"
```

```shell
./orbien-server -c orbien-server.toml
```

## 客户端

如果觉得命令行 CLI 操作麻烦，可以使用 [Orbien Desktop](download.mdx) 桌面客户端。

```toml
# orbien.toml
server = "127.0.0.1:9527"

[[tunnels]]
name = "mysql"
protocol = "tcp"
service = "127.0.0.1:3306"
remotePort = 9000
```

```shell
./orbien -c orbien.toml
```

## 快捷安装（当前仅支持 Linux 和 macOS）

用 [orbien.sh](https://raw.githubusercontent.com/orbien-org/orbien/refs/heads/main/orbien.sh) 脚本安装或更新服务端、客户端，暂不支持桌面客户端。

```shell
curl -fsSL https://raw.githubusercontent.com/orbien-org/orbien/refs/heads/main/orbien.sh -o orbien.sh
chmod +x orbien.sh

# 安装服务端
sudo ./orbien.sh server install

# 安装客户端（默认连接 127.0.0.1:9527）
sudo ./orbien.sh client install
# 或：安装客户端并指定服务端地址
sudo ./orbien.sh client install --server your-server:9527 --token '<token>'

# 更新已有服务端/客户端至最新版本
sudo ./orbien.sh server update
sudo ./orbien.sh client update
```

更多参数见 `./orbien.sh --help`（自定义安装目录、离线安装包、指定版本等）。
