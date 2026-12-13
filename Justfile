variant := env("VARIANT", "desktop")
arch := env("ARCH", arch())
podman_arch := if arch == "arm64" { "arm64" } else if arch == "aarch64" { "arm64" } else if arch == "amd64" { "amd64" } else if arch == "x86_64" { "amd64" } else { error("Unknown arch: " + arch + " (expected amd64|x86_64 or arm64|aarch64)") }
osbuild_arch := if podman_arch == "arm64" { "aarch64" } else { "x86_64" }
base_image := if variant == "headless" { "quay.io/fedora/fedora-bootc:45" } else if variant == "desktop" { "quay.io/fedora-ostree-desktops/silverblue:45" } else { error("Unknown variant: " + variant + " (expected desktop or headless)") }
default_image_name := if variant == "headless" { "localhost/sebos-headless" } else { "localhost/sebos" }
image_name := env("IMAGE_NAME", default_image_name)
target_ref := if variant == "headless" { "ghcr.io/sebag90/sebos-headless" } else { "ghcr.io/sebag90/sebos" }
live_image_name := image_name + "-live"
iso_output_name := (if variant == "headless" { "install-headless" } else { "install" }) + "-" + podman_arch
image_builder := "ghcr.io/osbuild/image-builder-cli:latest"

[private]
default:
    @just --list

# Build the bootc container image (variant=desktop|headless, arch=amd64|arm64)
image:
    sudo podman build \
        --arch {{ podman_arch }} \
        --security-opt=label=disable \
        --cap-add=all \
        --device /dev/fuse \
        --build-arg BASE_IMAGE={{ base_image }} \
        --build-arg IMAGE_REF={{ target_ref }} \
        -t {{ image_name }} \
        -f Containerfile \
        .

[private]
live-image:
    sudo podman build \
        --arch {{ podman_arch }} \
        --pull=never \
        --cap-add=sys_admin \
        --security-opt=label=disable \
        --build-arg IMAGE_REF={{ image_name }} \
        --build-arg UPDATE_IMAGE_REF={{ target_ref }}:latest \
        --build-arg ISO_NAME={{ file_name(image_name) }} \
        --build-arg ISO_LABEL= \
        -t {{ live_image_name }} \
        -f ./iso/Containerfile \
        ./iso

# Build the installable live ISO into ./output/
iso: live-image
    mkdir -p ./output
    sudo podman run --rm -it \
        --privileged \
        --pull=newer \
        --security-opt label=type:unconfined_t \
        -v ./output:/output \
        -v /var/lib/containers/storage:/var/lib/containers/storage \
        {{ image_builder }} \
        build \
        --arch {{ osbuild_arch }} \
        --progress verbose \
        --output-dir /output \
        --output-name {{ iso_output_name }} \
        --bootc-ref {{ live_image_name }} \
        --bootc-installer-payload-ref {{ image_name }} \
        --bootc-default-fs btrfs \
        bootc-generic-iso

# Remove local build artifacts
clean:
    sudo rm -rf ./output
