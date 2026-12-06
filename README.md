# sebos

Custom Fedora `bootc` multi-arch (`amd64` / `arm64`) images signed with Cosign:

- **`ghcr.io/sebag90/sebos:latest`** (desktop): `quay.io/fedora-ostree-desktops/silverblue:45` + [Helix](https://helix-editor.com/), [JuliaMono](https://juliamono.netlify.app/), `zellij`, `lsd`, `fish`, `foot`, `stow`, and `just`.
- **`ghcr.io/sebag90/sebos-headless:latest`** (server): `quay.io/fedora/fedora-bootc:45` + `hx`, `zellij`, `lsd`, `fish`, `stow`, and `just` (terminal-only OS, graphical WebUI installer ISO).

## Install

### Live / Installer ISO (offline installer)

1. Run **Actions → Build ISO → Run workflow** on GitHub (or build locally with `just image && just iso`, or `just variant=headless image && just variant=headless iso`).
2. Flash the ISO to a USB drive and boot into the live desktop (`sebos`) or Anaconda WebUI installer (`sebos-headless`).

Installed systems are automatically configured to pull signed updates from their matching repository (`ghcr.io/sebag90/sebos:latest` or `ghcr.io/sebag90/sebos-headless:latest`).

### Switch from an existing Fedora Atomic / bootc system

```sh
sudo bootc switch ghcr.io/sebag90/sebos:latest           # desktop
sudo bootc switch ghcr.io/sebag90/sebos-headless:latest  # headless server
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
cosign verify --key cosign.pub ghcr.io/sebag90/sebos-headless:latest
```

## Local Development

Requires `podman` and `just`.

```sh
just                                 # list recipes
just image                           # build desktop image (localhost/sebos)
just iso                             # build desktop ISO -> ./output/install-<arch>.iso
just variant=headless image          # build headless image (localhost/sebos-headless)
just variant=headless iso            # build headless ISO -> ./output/install-headless-<arch>.iso
just variant=headless arch=arm64 iso # cross-build arm64 ISO (requires qemu-user-static)
just clean                           # remove ./output
```

## CI

- **Build image** (`.github/workflows/build.yml`): builds `amd64` (`ubuntu-latest`) and `arm64` (`ubuntu-24.04-arm`), pushes multi-arch manifests for `ghcr.io/sebag90/sebos:latest` and `ghcr.io/sebag90/sebos-headless:latest` on every push to `main` and weekly (Mondays at 04:00 UTC), and signs recursively with Cosign. Requires `SIGNING_SECRET` (private `cosign.key`) in repository secrets matching `cosign.pub`.
- **Build ISO** (`.github/workflows/build-iso.yml`): manually triggered (`workflow_dispatch`, `variant: all|desktop|headless`, `arch: all|amd64|arm64`) to build installer ISOs and upload them as workflow artifacts.
