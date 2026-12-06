---
sidebar_position: 1
sidebar_label: systemd
title: systemd
---

## Linux

下文介绍在 Linux 操作系统通过 systemd 安装 **orbien-server** 服务端。

1. 安装 systemd

```shell
# CentOS/RHEL
yum install systemd

# Debian/Ubuntu
apt install systemd
```
2. 创建 orbien-server 服务 

```toml
sudo tee /etc/systemd/system/orbien-server.service > /dev/null << 'EOF'
[Unit]
Description = orbien server
After = network.target syslog.target
Wants = network.target

[Service]
Type = simple
# 需要修改为实际路径
ExecStart = /path/to/orbien-server -c /path/to/orbien-server.toml

[Install]
WantedBy = multi-user.target
EOF
```

3. 设置开机自启动

```shell
sudo systemctl enable orbien-server
```

:::tip[常用命令]
1. 启动 orbien-server

```shell
sudo systemctl start orbien-server
```

2. 停止 orbien-server
```shell
sudo systemctl stop orbien-server
```
3. 重启 orbien-server
```shell
sudo systemctl restart orbien-server
```
4. 查看 orbien-server 状态
```shell
sudo systemctl status orbien-server
```

:::

### 快捷安装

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
