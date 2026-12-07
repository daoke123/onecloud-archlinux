## Thunder OneCloud · Arch Linux ARM

玩客云（Amlogic S805 / meson8b）的 Arch Linux ARM 系统，GitHub Actions 云端编译产物。

### 下载哪个

| 文件 | 用途 |
|---|---|
| **`burn-*.img.zst`** | **eMMC 线刷包**，晶晨 USB Burning Tool 刷入，能一把写好 u-boot + 系统 |
| `system-*.img.zst` | 整盘镜像，写 SD 卡/U 盘启动，进系统后跑 `alarm_install.sh` 装进 eMMC |

解压：`zstd -d xxx.img.zst`（Windows 用 7-Zip ZS 或 zstd.exe）

### 里面是什么

- 内核 **6.12.28-onecloud**，带这只板子的专用设备树 `meson8b-onecloud.dtb`
- 根文件系统 **Arch Linux ARM armv7h**，pacman 源已换成清华
- 已装：base、NetworkManager、openssh、sudo、vim、htop、net-tools、curl、wget、mkinitcpio、uboot-tools、parted、cloud-guest-utils
- 开机自启：NetworkManager、sshd、systemd-resolved、systemd-timesyncd、growroot（首次启动扩分区）、led（指示灯）
- **没有**桌面、没有 3D 打印机那套（Klipper/Moonraker/Fluidd），纯命令行服务器

### 账号

只有 **root / root**，SSH 直接 root 登录。刷完第一件事改密码：

```bash
passwd
```

### 线刷步骤

1. 解压出 `burn-*.img`
2. Windows 装 **Amlogic USB Burning Tool v2.2.4**
3. 导入镜像 → 勾选「擦除所有」
4. 玩客云断电、短接 eMMC CLK 脚进入 MaskROM
5. USB 连接电脑，识别后松开短接，点「开始」
6. 100% 完成后断电，拔短接线，上电

> ⚠️ 线刷会重写 u-boot 并清空原系统（现在的 Kwrt/OpenWrt 会没）。
> 想恢复要重新线刷对应的包。

### 第一次启动

- LED 转绿表示系统起来了
- `growroot.service` 会自动把 root 分区+文件系统扩到整块 eMMC（约 7 GB），几十秒
- 主机名 `onecloud`，从主路由 DHCP 列表找 IP

```bash
ssh root@<IP>
passwd
timedatectl set-timezone Asia/Shanghai
pacman -Syu
```

### 校验

下载后核对同名的 `.sha256sum`：

```bash
sha256sum -c burn-*.img.zst.sha256sum
```

### 已知限制

- eMMC 扩分区依赖 `growpart`，失败时手动：
  `growpart /dev/mmcblk1 2 && resize2fs /dev/mmcblk1p2`
- 无 HDMI 输出，调试靠 USB-TTL 串口（3.3V，115200，`ttyAML0`）
- A5 四核很慢，别在机上编译大件

### 想改默认软件包

编辑仓库 `config/main.pkg.conf` 后 push，Actions 自动重编。

---
源码与构建脚本：https://github.com/daoke123/onecloud-archlinux
基于 [ffashion/onecloud-archlinux-arm-3dprinter](https://github.com/ffashion/onecloud-archlinux-arm-3dprinter)（GPL-2.0-or-later）
线刷封装：[hzyitc/u-boot-onecloud](https://github.com/hzyitc/u-boot-onecloud) + [hzyitc/AmlImg](https://github.com/hzyitc/AmlImg)
