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

## 快捷脚本（可选）

以上手动步骤是主要的安装方式，适用于任何环境。`orbien.sh` 只是在 Linux（systemd）/ macOS（launchd）上的可选快捷方式：自动下载对应平台发布包、校验 SHA256、写入二进制与配置并注册服务，不替代手动安装。

```shell
# 安装服务端
sudo ./orbien.sh server install

# 安装客户端并指向你的服务端
sudo ./orbien.sh client install --server your-server:9527 --token '<token>'

# 更新到最新版本
sudo ./orbien.sh server update
sudo ./orbien.sh client update
```

更多参数见 `./orbien.sh --help`。
