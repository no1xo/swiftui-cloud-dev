FROM swift:6.3.3-noble

RUN apt-get update \
    && apt-get install -y --no-install-recommends sudo git ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --uid 1000 --create-home --shell /bin/bash vscode \
    && install -d -m 0750 -o root -g root /etc/sudoers.d \
    && printf 'vscode ALL=(root) NOPASSWD:ALL\\n' > /etc/sudoers.d/vscode \
    && chmod 0440 /etc/sudoers.d/vscode

USER vscode
WORKDIR /workspaces
