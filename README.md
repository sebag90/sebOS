# sebos

Custom Fedora Silverblue `bootc` desktop image (`ghcr.io/sebag90/sebos:latest`), signed with Cosign.

Adds [Helix](https://helix-editor.com/) (from `ghcr.io/sebag90/helix`), [JuliaMono](https://juliamono.netlify.app/), `lsd`, `fish`, `foot`, and `stow` on top of `quay.io/fedora-ostree-desktops/silverblue:45`.

## Install

### Live ISO (offline installer)

1. Run **Actions → Build ISO → Run workflow** on GitHub (or build locally with `just image && just iso`).
2. Flash the ISO to a USB drive and boot into the live desktop to run the Anaconda installer.

Installed systems are automatically configured to pull signed updates from `ghcr.io/sebag90/sebos:latest`.

### Switch from an existing Fedora Atomic / bootc system

```sh
sudo bootc switch ghcr.io/sebag90/sebos:latest
sudo systemctl reboot
```

After reboot, make sure your `/etc/containers/policy.json` wasn't kept from a previous manual edit:

```sh
grep -q sebos.pub /etc/containers/policy.json || sudo cp /usr/etc/containers/policy.json /etc/containers/policy.json
```

## Updating & Rollback

```sh
sudo bootc upgrade   # stage latest signed image for next reboot
bootc status         # inspect current & staged deployments
sudo bootc rollback  # roll back to previous deployment
```

## Verify Signature

```sh
cosign verify --key cosign.pub ghcr.io/sebag90/sebos:latest
```

## Local Development

Requires `podman`, `just`, and optionally `qemu-system-x86_64` + OVMF.

```sh
just            # list recipes
just image      # build local container image (localhost/sebos)
just iso        # build live installer ISO -> ./output/install.iso
just up         # boot ISO in QEMU
just up disk    # boot installed virtual disk in QEMU
just down       # stop QEMU
just clean      # remove ./output
```

## CI

- **Build image** (`.github/workflows/build.yml`): builds, pushes, and signs `ghcr.io/sebag90/sebos:latest` on every push to `main` and weekly (Mondays at 04:00 UTC). Requires `SIGNING_SECRET` (private `cosign.key`) in repository secrets matching `cosign.pub`.
- **Build ISO** (`.github/workflows/build-iso.yml`): manually triggered (`workflow_dispatch`) to build a live installer ISO from `ghcr.io/sebag90/sebos:latest` and upload it as a workflow artifact.
