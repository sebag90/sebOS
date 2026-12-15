ARG HELIX_IMAGE=ghcr.io/sebag90/helix:latest
ARG BASE_IMAGE=quay.io/fedora-ostree-desktops/silverblue:45

FROM ${HELIX_IMAGE} AS helix
FROM ${BASE_IMAGE}

ARG IMAGE_REF=ghcr.io/sebag90/sebos

LABEL org.opencontainers.image.source="https://github.com/sebag90/sebos"

# Desktop-only: JuliaMono font (detected via preinstalled desktop sessions)
RUN --mount=type=tmpfs,dst=/tmp \
    if [ -n "$(find /usr/share/wayland-sessions /usr/share/xsessions -maxdepth 1 -name '*.desktop' 2>/dev/null)" ]; then \
        curl -fsSL "$(curl -fsSL https://api.github.com/repos/cormullion/juliamono/releases/latest | \
            jq -r '.assets[] | select(.name == "JuliaMono-ttf.tar.gz") | .browser_download_url')" -o /tmp/JuliaMono.tar.gz \
        && mkdir -p /usr/share/fonts/JuliaMono \
        && tar -xzf /tmp/JuliaMono.tar.gz -C /usr/share/fonts/JuliaMono/ \
        && fc-cache -fv; \
    fi

# DNF packages (desktop adds foot and drops Firefox; headless stays terminal-only)
RUN if [ -n "$(find /usr/share/wayland-sessions /usr/share/xsessions -maxdepth 1 -name '*.desktop' 2>/dev/null)" ]; then \
        dnf remove -y firefox firefox-langpacks; \
        extra_pkgs="foot"; \
    fi \
    && dnf install -y \
        lsd \
        fish \
        stow \
        just \
        btop \
        git \
        ${extra_pkgs:-} \
    && dnf clean all

RUN curl -fsSL "https://github.com/zellij-org/zellij/releases/latest/download/zellij-$(uname -m)-unknown-linux-musl.tar.gz" \
    | tar -xz -C /usr/bin

COPY --from=helix /usr/local/bin/hx /usr/lib/helix/hx
COPY --from=helix /usr/local/share/helix/runtime /usr/lib/helix/runtime
RUN ln -s /usr/lib/helix/hx /usr/bin/hx

COPY cosign.pub /etc/pki/containers/sebos.pub
RUN mkdir -p /etc/containers/registries.d \
    && policy=$([ -f /etc/containers/policy.json ] && echo /etc/containers/policy.json || echo /usr/share/containers/policy.json) \
    && jq --arg ref "${IMAGE_REF}" \
       '.transports.docker[$ref] = [{"type":"sigstoreSigned","keyPath":"/etc/pki/containers/sebos.pub","signedIdentity":{"type":"matchRepository"}}]' \
       "$policy" > /tmp/policy.json \
    && mv /tmp/policy.json /etc/containers/policy.json \
    && printf 'docker:\n  %s:\n    use-sigstore-attachments: true\n' "${IMAGE_REF}" \
        > /etc/containers/registries.d/sebos.yaml

# No automatic updates
RUN systemctl mask bootc-fetch-apply-updates.timer

RUN ["bootc", "container", "lint"]
