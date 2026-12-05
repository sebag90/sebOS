ARG HELIX_IMAGE=ghcr.io/sebag90/helix:latest
ARG DEVSHELL_IMAGE=ghcr.io/sebag90/devshell:latest

FROM ${HELIX_IMAGE} AS helix
FROM quay.io/fedora-ostree-desktops/silverblue:45
# FROM quay.io/fedora-ostree-desktops/cosmic-atomic:44

RUN --mount=type=tmpfs,dst=/tmp \
    wget --no-hsts $(curl -s https://api.github.com/repos/cormullion/juliamono/releases/latest | \
        jq -r '.assets[] | select(.name == "JuliaMono-ttf.tar.gz") | .browser_download_url') -O /tmp/JuliaMono.tar.gz \
    && mkdir -p /usr/share/fonts/JuliaMono \
    && tar -xzf /tmp/JuliaMono.tar.gz -C /usr/share/fonts/JuliaMono/ \
    && fc-cache -fv

# DNF packages
RUN dnf remove -y firefox firefox-langpacks \
    && dnf install -y \
    lsd \
    fish \
    foot \
    stow \
    just \
    && dnf clean all

RUN curl -fsSL https://github.com/zellij-org/zellij/releases/latest/download/zellij-x86_64-unknown-linux-musl.tar.gz \
    | tar -xz -C /usr/bin

COPY --from=helix /usr/local/bin/hx /usr/bin/hx
COPY --from=helix /usr/local/share/helix /usr/share/helix

COPY cosign.pub /etc/pki/containers/sebos.pub
RUN mkdir -p /etc/containers/registries.d \
    && policy=$([ -f /etc/containers/policy.json ] && echo /etc/containers/policy.json || echo /usr/share/containers/policy.json) \
    && jq '.transports.docker["ghcr.io/sebag90/sebos"] = [{"type":"sigstoreSigned","keyPath":"/etc/pki/containers/sebos.pub","signedIdentity":{"type":"matchRepository"}}]' \
        "$policy" > /tmp/policy.json \
    && mv /tmp/policy.json /etc/containers/policy.json \
    && printf 'docker:\n  ghcr.io/sebag90/sebos:\n    use-sigstore-attachments: true\n' \
        > /etc/containers/registries.d/sebos.yaml

ENV HELIX_RUNTIME=/usr/share/helix/runtime
RUN ["bootc", "container", "lint"]
