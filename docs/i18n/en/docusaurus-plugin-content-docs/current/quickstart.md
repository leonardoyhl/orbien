---
sidebar_position: 3
title: Quick Start
---

# Quick Start

[Download](download.mdx) the archive for your platform and extract it.

## Server

```toml
# orbien-server.toml
listen = "0.0.0.0:9527"
```

```shell
./orbien-server -c orbien-server.toml
```

## Client

If you find the CLI cumbersome, you can use [Orbien Desktop](download.mdx).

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

## Quick install (for Linux or macOS)

Use the [orbien.sh](https://raw.githubusercontent.com/orbien-org/orbien/refs/heads/main/orbien.sh) script to install or update the server or client (the desktop client is not supported).

```shell
curl -fsSL https://raw.githubusercontent.com/orbien-org/orbien/refs/heads/main/orbien.sh -o orbien.sh
chmod +x orbien.sh

# Install the server
sudo ./orbien.sh server install

# Install the client (connects to 127.0.0.1:9527 by default)
sudo ./orbien.sh client install
# Or: install the client and point it at your server
sudo ./orbien.sh client install --server your-server:9527 --token '<token>'

# Update an existing installation to the latest release
sudo ./orbien.sh server update
sudo ./orbien.sh client update
```

Run `./orbien.sh --help` for all options (custom install directory, offline package, version pinning, and more).
