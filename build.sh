#!/usr/bin/env bash
#
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright(c) 2026 ffashion <helloworldffashion@gmail.com>
# Modified for plain Arch Linux ARM (no 3D printer payload)
#
# 构建产物：
#   build/system-<ver>.img.zst  —— 写卡/写U盘用的整盘镜像
#   build/burn-<ver>.img.zst    —— 晶晨 USB 烧录工具用的 eMMC 线刷包
#
set -ev

livecd="build/livecd"

systemimg="build/system.img"
burnimg="build/burn.img"
bootfs=$livecd/mnt/boot
rootfs=$livecd/mnt

export chlivedo="arch-chroot $livecd qemu-arm-static /bin/bash -c"
export chrootdo="systemd-nspawn -D $rootfs qemu-arm-static /bin/bash -c"

export LOCALVERSION=-onecloud
export KERNEL_VERSION="undefined"
export COMMIT_ID="undefined"

function pre_build() {
    mkdir -p build
    truncate --size=$((1024 * 6))M $systemimg

    OFFSET=16
    BOOTSIZE=256

    partition_script_output=$(
        {
            echo  "label: dos"
            echo  "1 : name=\"bootfs\", start=${OFFSET}MiB, size=${BOOTSIZE}MiB, type=ea"
            echo  "2 : name=\"rootfs\", start=$((${OFFSET} + ${BOOTSIZE}))MiB, type=83"
        }
    )

    echo "${partition_script_output}" | sfdisk ${systemimg}

    LOOP=$(losetup --show --partscan --find $systemimg)
    mkfs.fat -n alarmboot  ${LOOP}p1
    mkfs.ext4 -L alarmroot ${LOOP}p2

    COMMIT_ID=`git rev-parse HEAD`
}

function pre_build_rootfs() {

    url="http://os.archlinuxarm.org/os/ArchLinuxARM-armv7-latest.tar.gz"
    livepack="build/ArchLinuxARM-armv7-latest.tar.gz"

    if [ ! -e $livepack ]; then
        curl -L -o $livepack $url
    fi
    mkdir -p $livecd
    # fix warning
    mount --bind $livecd $livecd
    bsdtar -xpf $livepack -C $livecd

    cp -p /usr/bin/qemu-arm-static $livecd/bin/qemu-arm-static

    $chlivedo "sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf"
    $chlivedo "pacman-key --init"
    $chlivedo "pacman-key --populate archlinuxarm"
    $chlivedo "pacman --noconfirm -Syyu"
    $chlivedo "pacman --noconfirm -S arch-install-scripts cloud-guest-utils"
    $chlivedo "pacman --noconfirm -S base-devel git"

    mount ${LOOP}p2 $rootfs
}

function pre_build_linux()
{
    echo "prepare linux"
}

function build_rootfs() {

    for package in $(cat config/*.pkg.conf); do
        $chlivedo "pacstrap -cGM /mnt $package"
    done

    cp -p /usr/bin/qemu-arm-static $rootfs/bin/qemu-arm-static

    mount ${LOOP}p1 $bootfs

    # 覆盖 rootfs 里的文件（fstab / sshd / systemd 单元 / 脚本）
    (cd patch/rootfs && tar -c --owner=root --group=root .) | (cd "$rootfs" && tar -xp)

    # 生成 fstab
    BOOTFS_UUID="$(blkid -s UUID -o value ${LOOP}p1)"
    ROOTFS_UUID="$(blkid -s UUID -o value ${LOOP}p2)"

    printf '%s\n' \
        "UUID=$ROOTFS_UUID / ext4 defaults,noatime,nodiratime,commit=600,errors=remount-ro 0 1" \
        "UUID=$BOOTFS_UUID  /boot vfat defaults 0 2" \
        "tmpfs /tmp tmpfs defaults,nosuid 0 0" \
    > $rootfs/etc/fstab

    # 启用服务
    $chrootdo "systemctl enable $(cat config/services.conf)"

    $chlivedo "echo 'onecloud' > /mnt/etc/hostname"
    $chlivedo "echo 'LANG=C' > /mnt/etc/locale.conf"
    $chlivedo "echo -n > /mnt/etc/machine-id"

    # 账号：root / alarm（pacstrap 出来的是干净 rootfs，没有 alarm 用户，需要自建）
    $chrootdo "id alarm >/dev/null 2>&1 || useradd -m -G wheel -s /bin/bash alarm"
    $chrootdo "echo root:root | chpasswd"
    $chrootdo "echo alarm:alarm | chpasswd"
    $chrootdo "echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel"

    $chrootdo "pacman-key --init"
    $chrootdo "pacman-key --populate archlinuxarm"

    $chrootdo "sed -i '1i Server = https://mirrors.tuna.tsinghua.edu.cn/archlinuxarm/\$arch/\$repo' /etc/pacman.d/mirrorlist"
}

function post_build_rootfs() {

    umount ${LOOP}p1
    umount ${LOOP}p2

    tune2fs -M / ${LOOP}p2
    e2fsck -yf -E discard ${LOOP}p2
    resize2fs -M ${LOOP}p2
    e2fsck -yf ${LOOP}p2

    zstd $systemimg -o $systemimg.zst
}

function build_linux()
{
    for file in patch/linux/*.patch; do
        patch -N -p 1 -d linux <$file
    done

    cd linux

    make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- onecloud_defconfig
    make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j$[$(nproc) * 2]
    make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j$[$(nproc) * 2] LOADADDR=0x00208000 uImage
    make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j$[$(nproc) * 2] dtbs

    KERNEL_VERSION=`make -s kernelrelease`
    cd -
}

function post_build_linux()
{
    cd linux

    make ARCH=arm INSTALL_MOD_PATH=../$rootfs modules_install
    make ARCH=arm INSTALL_HDR_PATH=../$rootfs headers_install
    make ARCH=arm INSTALL_PATH=../$bootfs install

    dtbfile=arch/arm/boot/dts/amlogic/meson8b-onecloud.dtb
    cp $dtbfile ../$bootfs

    uimage=arch/arm/boot/uImage
    cp $uimage ../$bootfs

    cd -

    # 生成 initramfs 并转成 u-boot 能直接加载的 uInitrd
    $chrootdo "echo '#KEYMAP=us' > /etc/vconsole.conf"
    $chrootdo "mkinitcpio -k ${KERNEL_VERSION} -g /boot/initramfs-${KERNEL_VERSION}.img"

    mkimage -C none -A arm -T script -d config/uboot/boot.cmd config/uboot/boot.scr

    cp -r config/uboot/boot.cmd $bootfs
    cp -r config/uboot/boot.env $bootfs
    cp -r config/uboot/boot.scr $bootfs

    $chrootdo "mkimage -A arm -O linux -T ramdisk -C gzip -n uInitrd -d /boot/initramfs-${KERNEL_VERSION}.img /boot/uInitrd"

    echo $COMMIT_ID >> $bootfs/commit
}

function build_burn_img()
{
    UBOOT_REPO=hzyitc/u-boot-onecloud
    UBOOT_RELEASE=latest
    UBOOT_BURNIMG=eMMC.burn.img

    mkdir -p build/burn
    local ver="v0.3.1"
    curl -L -o ./build/AmlImg https://github.com/hzyitc/AmlImg/releases/download/$ver/AmlImg_${ver}_linux_amd64
    chmod +x ./build/AmlImg

    echo "::group::Download u-boot"
    curl -L -o ./build/uboot.img https://github.com/${UBOOT_REPO}/releases/$UBOOT_RELEASE/download/${UBOOT_BURNIMG}
    echo "::endgroup::"

    echo "::group::Unpack u-boot"
    ./build/AmlImg unpack ./build/uboot.img build/burn/
    echo "::endgroup::"

    loop=$(losetup --find --show --partscan $systemimg)
    img2simg ${loop}p1 build/burn/boot.simg
    img2simg ${loop}p2 build/burn/rootfs.simg
    losetup -d $loop
    chown $(id -u):$(id -g) -R build/burn/

    echo -n "sha1sum $(sha1sum build/burn/boot.simg | awk '{print $1}')" > build/burn/boot.VERIFY
    echo -n "sha1sum $(sha1sum build/burn/rootfs.simg | awk '{print $1}')" > build/burn/rootfs.VERIFY

    printf '%s\n' \
        "PARTITION:boot:sparse:boot.simg" \
        "VERIFY:boot:normal:boot.VERIFY" \
        "PARTITION:rootfs:sparse:rootfs.simg" \
        "VERIFY:rootfs:normal:rootfs.VERIFY" \
    >> build/burn/commands.txt

    ./build/AmlImg pack $burnimg build/burn/

    zstd $burnimg -o $burnimg.zst
}

function generate_burn_checksum() {
    burnimg_version=build/burn-${KERNEL_VERSION}.img
    mv $burnimg.zst $burnimg_version.zst
    sha256sum $burnimg_version.zst > $burnimg_version.zst.sha256sum
}

function generate_checksum()
{
    systemimg_version=build/system-${KERNEL_VERSION}.img
    mv $systemimg.zst $systemimg_version.zst
    sha256sum $systemimg_version.zst > $systemimg_version.zst.sha256sum
}

pre_build

pre_build_rootfs
pre_build_linux

build_rootfs
build_linux

post_build_linux
post_build_rootfs

generate_checksum

build_burn_img
generate_burn_checksum
