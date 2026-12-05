#!/usr/bin/bash
set -xeuo pipefail

: "${IMAGE_REF:?}"
UPDATE_IMAGE_REF="${UPDATE_IMAGE_REF:-${IMAGE_REF}}"
ISO_NAME="${ISO_NAME:-$(. /etc/os-release && echo "$NAME $VERSION_ID")}"
if [[ -z "${ISO_LABEL:-}" ]]; then
    # ISO 9660 volume labels are limited to 32 characters
    ISO_LABEL="$(echo -n "${ISO_NAME}" | tr -c 'A-Za-z0-9_-' '-' | cut -c1-27)-Live"
fi

case "$(uname -m)" in
    x86_64) EFI_ARCH=x64 ;;
    aarch64) EFI_ARCH=aa64 ;;
    *) echo "Unsupported architecture $(uname -m)"; exit 1 ;;
esac

# /root is a symlink into /var, which is empty in the image
mkdir -p "$(realpath /root)"

dnf install -y \
    anaconda-live \
    dracut-live \
    livesys-scripts \
    "grub2-efi-${EFI_ARCH}-cdboot" \
    fuse-overlayfs \
    isomd5sum \
    squashfs-tools \
    xorriso \
    parted \
    gnome-disk-utility
dnf clean all

# Rebuild initramfs with live squashfs support
KERNEL="$(basename /usr/lib/modules/*)"
DRACUT_NO_XATTR=1 dracut --force --zstd --reproducible --no-hostonly \
    --add "dmsquash-live dmsquash-live-autooverlay" \
    "/usr/lib/modules/${KERNEL}/initramfs.img" "${KERNEL}"

# image-builder reads shim/grub from /boot/efi; Fedora 44+ stores them in /usr/lib/efi
mkdir -p /boot/efi/EFI
if [[ -d /usr/lib/efi ]]; then
    cp -av /usr/lib/efi/*/*/EFI/. /boot/efi/EFI/
else
    cp -av /usr/lib/bootupd/updates/EFI/. /boot/efi/EFI/
fi

mkdir -p /usr/lib/image-builder/bootc
cat > /usr/lib/image-builder/bootc/iso.yaml <<EOYAML
label: "${ISO_LABEL}"
grub2:
  timeout: 10
  entries:
    - name: "Start ${ISO_NAME} Live"
      linux: "/images/pxeboot/vmlinuz root=live:CDLABEL=${ISO_LABEL} rd.live.image enforcing=0 quiet rhgb"
      initrd: "/images/pxeboot/initrd.img"
    - name: "Start ${ISO_NAME} Live (basic graphics mode)"
      linux: "/images/pxeboot/vmlinuz root=live:CDLABEL=${ISO_LABEL} rd.live.image enforcing=0 quiet rhgb nomodeset"
      initrd: "/images/pxeboot/initrd.img"
EOYAML

# Configure live session desktop
SESSION_FILE="$(find /usr/share/wayland-sessions /usr/share/xsessions -maxdepth 1 -name '*.desktop' -printf '%f\n' 2>/dev/null | sort | head -1)"
case "${SESSION_FILE}" in
    cosmic*) LIVESYS_SESSION=cosmic ;;
    gnome*) LIVESYS_SESSION=gnome ;;
    plasma*) LIVESYS_SESSION=kde ;;
    sway*) LIVESYS_SESSION=sway ;;
    xfce*) LIVESYS_SESSION=xfce ;;
    budgie*) LIVESYS_SESSION=budgie ;;
    *) LIVESYS_SESSION="" ;;
esac
sed -i "s/^livesys_session=.*/livesys_session=\"${LIVESYS_SESSION}\"/" /etc/sysconfig/livesys
systemctl enable livesys.service livesys-late.service
systemctl disable bootc-fetch-apply-updates.timer rpm-ostreed-automatic.timer || :

# Larger /var/tmp in the live session for ostree staging during install
cat > /usr/lib/systemd/system/var-tmp.mount <<'EOUNIT'
[Unit]
Description=Larger tmpfs for /var/tmp on the live system

[Mount]
What=tmpfs
Where=/var/tmp
Type=tmpfs
Options=size=50%%,nr_inodes=1m

[Install]
WantedBy=local-fs.target
EOUNIT
systemctl enable var-tmp.mount

# Point Anaconda at the embedded bootc image and its remote update target
cat >> /usr/share/anaconda/interactive-defaults.ks <<EOKS

bootc --source-imgref containers-storage:${IMAGE_REF} --target-imgref ${UPDATE_IMAGE_REF}
EOKS
