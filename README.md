# onecloud-archlinux

玩客云（Thunder OneCloud，Amlogic S805 / meson8b）的 **Arch Linux ARM 云编译**项目。

GitHub Actions 自动完成：下载 ArchLinuxARM armv7 根文件系统 → 交叉编译 6.12 内核
（带 onecloud 设备树）→ 打包成整盘镜像和 **eMMC 线刷包**。

## 产物

每次构建产出两个文件（都带 `.sha256sum`）：

| 文件 | 用途 |
|---|---|
| `burn-<内核版本>.img.zst` | **eMMC 线刷包**，晶晨 USB 烧录工具刷入 eMMC |
| `system-<内核版本>.img.zst` | 整盘镜像，写 SD 卡 / U 盘启动，再用 `alarm_install.sh` 装进 eMMC |

下载后在电脑上解压：

```bash
zstd -d burn-6.12.28-onecloud.img.zst
```

## 默认账号

- `root` / `root`
- `alarm` / `alarm`（在 `wheel` 组，可 `sudo`）

第一次启动会自动把 root 分区和文件系统扩展成整块 eMMC（`growroot.service`）。

## 刷机

### 方式一：USB 线刷（推荐，能把 u-boot 一起写好）

1. 解压出 `burn-*.img`
2. 电脑装 **Amlogic USB Burning Tool v2.2.4**（Windows）
3. 拆机，按教程短接 eMMC 的 CLK 脚（或使用板载的短接点）让 S805 进入 MaskROM
4. USB 双公头线连接电脑，烧录工具里导入 `burn-*.img`，勾选「擦除所有」，开始
5. 烧完断电，拔掉短接线，重新上电

> 线刷会清空原系统（包括 u-boot），之后要恢复 Kwrt/OpenWrt 也要重新线刷对应包。

### 方式二：SD 卡 + 免拆机安装

1. 把 `system-*.img` 写到 SD 卡（Etcher / `dd`）
2. 插卡启动，串口或网络登录
3. 执行 `alarm_install.sh`，脚本会分区并把系统写进 eMMC

## 构建

- 触发：push 到 `main`、或 Actions 页面手动 `Run workflow`
- 耗时：约 60–90 分钟
- 内核：`linux` 子模块（v6.12.28）+ `patch/linux/*.patch`（onecloud dts、CAN、USB/HDMI 等）
- 根文件系统：`ArchLinuxARM-armv7-latest.tar.gz`，包列表见 `config/main.pkg.conf`

改包列表后直接 push 就会重新构建。

## 结构

```
build.sh                    构建主脚本（分区、pacstrap、编内核、打线刷包）
config/main.pkg.conf        要装的软件包
config/services.conf        开机启用的 systemd 服务
config/uboot/boot.cmd       u-boot 引导脚本
config/uboot/boot.env       引导参数（rootdev=LABEL=alarmroot）
patch/linux/*.patch         内核补丁（含 meson8b-onecloud 设备树）
patch/rootfs/               覆盖进根文件系统的文件
```

## 说明

本项目基于 [ffashion/onecloud-archlinux-arm-3dprinter](https://github.com/ffashion/onecloud-archlinux-arm-3dprinter)
（GPL-2.0-or-later）改造，去掉了 Klipper / Moonraker / Fluidd 3D 打印负载。
线刷包封装依赖 [hzyitc/u-boot-onecloud](https://github.com/hzyitc/u-boot-onecloud)
和 [hzyitc/AmlImg](https://github.com/hzyitc/AmlImg)。

## 许可

GPL-2.0-or-later
