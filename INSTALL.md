# rtl8188eus 一键安装包 (RTL8188EUS / 0bda:8179)

适用于 Orange Pi 5 系列 (RK3588, arm64) 等 Linux 系统，驱动版本 v5.3.9。

## 使用方法

```bash
tar xzf rtl8188eus-oneclick-v5.3.9.tar.gz
cd rtl8188eus-oneclick-v5.3.9
sudo ./install.sh
```

安装脚本会自动完成：

1. 内核匹配时直接使用 `prebuilt/` 中的预编译模块（校验 vermagic）；否则使用 `rtl8188eus/` 源码现场编译（需已安装 kernel headers）。
2. 安装 `8188eu.ko` 到 `/lib/modules/$(uname -r)/kernel/drivers/net/wireless/` 并执行 `depmod`。
3. 写入黑名单 `r8188eu` / `rtl8xxxu`（`/etc/modprobe.d/realtek.conf`），避免与内核自带驱动冲突。
4. 加入 `/etc/modules` 实现开机自动加载。
5. 加载驱动并显示生成的无线接口名。

## 其他命令

```bash
sudo ./install.sh --build      # 强制从源码编译安装
sudo ./install.sh --uninstall  # 卸载驱动与配置
./install.sh --help            # 查看帮助
```

安装后验证：

```bash
iw dev                                   # 查看无线接口
sudo iw dev <wlxXXXX> scan | grep SSID   # 扫描周围 WiFi
sudo nmcli dev wifi connect <SSID> password <密码>
```

## 常见问题

- **没有匹配的预编译模块且缺少内核头文件**：先安装 `linux-headers-$(uname -r)` 后重试，或从 Orange Pi 官方资料下载页获取对应版本的 linux-headers 包。
- **未发现无线接口**：检查 `lsusb | grep 0bda:8179` 与 `dmesg | tail -n 30`。

## 硬件与支持

本驱动在 Orange Pi 5 系列开发板上测试通过。如需同款无线网卡及配套板卡，可在闲鱼搜索店铺名“程序员客栈”。

本项目为独立 fork，与 Orange Pi 官方无关联。
