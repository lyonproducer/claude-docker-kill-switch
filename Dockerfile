FROM node:22-bookworm

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        bash ca-certificates curl git jq locales ripgrep sudo tzdata unzip \
    && sed -i 's/^# en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen \
    && locale-gen en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/*

ENV LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 LANGUAGE=en_US:en

RUN npm install -g @anthropic-ai/claude-code @opencode/cli@2.4.4 \
    && groupmod -n dev node \
    && usermod -l dev -d /home/dev -m -g dev node \
    && install -d -o dev -g dev /workspace /home/dev/.claude \
        /home/dev/.config/opencode /home/dev/.local/share/opencode \
    && chown -R dev:dev /home/dev

COPY --chmod=755 entrypoint.sh /usr/local/bin/ai-entrypoint

USER dev
ENV HOME=/home/dev
WORKDIR /workspace
RUN claude --version && opencode --version
ENTRYPOINT ["/usr/local/bin/ai-entrypoint"]
