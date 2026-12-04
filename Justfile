image_name := env("IMAGE_NAME", "localhost/sebos")
live_image_name := image_name + "-live"
atomic_ci_ref := "v13"
live_url := "https://raw.githubusercontent.com/AlmaLinux/atomic-ci/" + atomic_ci_ref + "/.github/actions/build-iso/live"
image_builder := "ghcr.io/osbuild/image-builder-cli:latest"

[private]
default:
    @just --list

# Build the bootc container image
image:
    sudo podman build \
        --security-opt=label=disable \
        --cap-add=all \
        --device /dev/fuse \
        -t {{ image_name }} \
        -f Containerfile \
        .

[private]
live-image:
    mkdir -p ./output/live
    curl -fsSL -o ./output/live/Containerfile {{ live_url }}/Containerfile
    curl -fsSL -o ./output/live/build.sh {{ live_url }}/build.sh
    chmod +x ./output/live/build.sh
    sudo podman build \
        --pull=never \
        --cap-add=sys_admin \
        --security-opt=label=disable \
        --build-arg IMAGE_REF={{ image_name }} \
        --build-arg ISO_NAME={{ file_name(image_name) }} \
        --build-arg ISO_LABEL= \
        -t {{ live_image_name }} \
        -f ./output/live/Containerfile \
        ./output/live

# Build the installable live ISO into ./output/install.iso
iso: live-image
    sudo podman run --rm -it \
        --privileged \
        --pull=newer \
        --security-opt label=type:unconfined_t \
        -v ./output:/output \
        -v /var/lib/containers/storage:/var/lib/containers/storage \
        {{ image_builder }} \
        build \
        --progress verbose \
        --output-dir /output \
        --output-name install \
        --bootc-ref {{ live_image_name }} \
        --bootc-installer-payload-ref {{ image_name }} \
        bootc-generic-iso

# Boot the ISO (or installed disk: `just up disk`) in QEMU
up target="iso":
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p ./output
    [[ -e ./output/disk.raw ]] || truncate -s 20G ./output/disk.raw
    args=(-M accel=kvm -cpu host -smp 2 -m 6144 -bios /usr/share/OVMF/x64/OVMF.4m.fd -serial stdio -pidfile ./output/qemu.pid -hda ./output/disk.raw)
    if [[ "{{ target }}" == "iso" ]]; then
        args+=(-boot d -cdrom ./output/install.iso)
    fi
    exec qemu-system-x86_64 "${args[@]}"

# Stop the running QEMU VM
down:
    @if [[ -f ./output/qemu.pid ]]; then kill "$(cat ./output/qemu.pid)" 2>/dev/null || true; rm -f ./output/qemu.pid; fi

# Remove local build artifacts
clean:
    sudo rm -rf ./output
