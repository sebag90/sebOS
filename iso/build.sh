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
mkdir -p /usr/lib/image-builder/bootc

SESSION_FILE="$(find /usr/share/wayland-sessions /usr/share/xsessions -maxdepth 1 -name '*.desktop' -printf '%f\n' 2>/dev/null | sort | head -1)"

if [[ -n "${SESSION_FILE}" ]]; then
    # Desktop live ISO (GNOME / Silverblue / etc.)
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

    DRACUT_MODULES="dmsquash-live dmsquash-live-autooverlay"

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
else
    # Headless base -> Anaconda WebUI installer ISO (target OS remains terminal-only)
    dnf install -y \
        anaconda \
        anaconda-install-img-deps \
        anaconda-dracut \
        dracut-config-generic \
        dracut-network \
        net-tools \
        "grub2-efi-${EFI_ARCH}-cdboot" \
        plymouth \
        cockpit-ws \
        cockpit-bridge \
        anaconda-webui \
        firefox \
        gnome-kiosk \
        mesa-dri-drivers \
        default-fonts-core-sans \
        isomd5sum \
        squashfs-tools \
        xorriso
    dnf clean all

    DRACUT_MODULES="anaconda dmsquash-live"

    cat > /usr/lib/image-builder/bootc/iso.yaml <<EOYAML
label: "${ISO_LABEL}"
grub2:
  timeout: 10
  entries:
    - name: "Install ${ISO_NAME}"
      linux: "/images/pxeboot/vmlinuz inst.stage2=hd:LABEL=${ISO_LABEL} inst.webui enforcing=0 quiet rhgb"
      initrd: "/images/pxeboot/initrd.img"
    - name: "Install ${ISO_NAME} (basic graphics mode)"
      linux: "/images/pxeboot/vmlinuz inst.stage2=hd:LABEL=${ISO_LABEL} inst.webui enforcing=0 quiet rhgb nomodeset"
      initrd: "/images/pxeboot/initrd.img"
    - name: "Install ${ISO_NAME} (text mode)"
      linux: "/images/pxeboot/vmlinuz inst.stage2=hd:LABEL=${ISO_LABEL} inst.text enforcing=0 quiet"
      initrd: "/images/pxeboot/initrd.img"
EOYAML

    grep -q '^install:' /etc/passwd || \
        echo "install:x:0:0:root:/root:/usr/libexec/anaconda/run-anaconda" >> /etc/passwd
    grep -q '^install:' /etc/shadow || \
        echo "install::14438:0:99999:7:::" >> /etc/shadow
    passwd -d root
    [[ ! -e /usr/share/anaconda/list-harddrives-stub ]] || \
        mv /usr/share/anaconda/list-harddrives-stub /usr/bin/list-harddrives
    if [[ -d /etc/yum.repos.d ]]; then
        mv /etc/yum.repos.d /etc/anaconda.repos.d
    elif [[ -d /usr/share/dnf5/repos.d ]]; then
        mv /usr/share/dnf5/repos.d /etc/anaconda.repos.d
    fi
    ln -sf /usr/lib/systemd/system/anaconda.target /etc/systemd/system/default.target
    rm -f /usr/lib/systemd/system-generators/systemd-gpt-auto-generator
    systemctl disable kmsconvt@.service 2>/dev/null || :
    ln -sf /usr/lib/systemd/system/anaconda-shell@.service /etc/systemd/system/autovt@.service
    if [[ ! -e /usr/lib/systemd/user/pipewire.service.d/allowroot.conf ]]; then
        mkdir -p /etc/systemd/user/pipewire.service.d /etc/systemd/user/pipewire.socket.d
        printf '[Unit]\nConditionUser=\n' > /etc/systemd/user/pipewire.service.d/allowroot.conf
        printf '[Unit]\nConditionUser=\n' > /etc/systemd/user/pipewire.socket.d/allowroot.conf
    fi
fi

# Rebuild initramfs with live squashfs (and installer for headless) support
KERNEL="$(basename /usr/lib/modules/*)"
DRACUT_NO_XATTR=1 dracut --force --zstd --reproducible --no-hostonly \
    --add "${DRACUT_MODULES}" \
    "/usr/lib/modules/${KERNEL}/initramfs.img" "${KERNEL}"

# image-builder reads shim/grub from /boot/efi; Fedora 44+ stores them in /usr/lib/efi
mkdir -p /boot/efi/EFI
if [[ -d /usr/lib/efi ]]; then
    cp -av /usr/lib/efi/*/*/EFI/. /boot/efi/EFI/
else
    cp -av /usr/lib/bootupd/updates/EFI/. /boot/efi/EFI/
fi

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
