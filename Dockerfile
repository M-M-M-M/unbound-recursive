FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
LABEL org.opencontainers.image.source="https://github.com/M-M-M-M/unbound-recursive" \
      org.opencontainers.image.description="Private recursive DNS resolver with DNSSEC" \
      org.opencontainers.image.licenses="MIT"
RUN apt-get update && apt-get upgrade -y && apt-get install -y --no-install-recommends \
      unbound dns-root-data ldnsutils ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -m 0750 -o 10001 -g 10001 /state /run/resolver \
    && test -s /usr/share/dns/root.key && test -s /usr/share/dns/root.hints
COPY config/unbound.conf /etc/unbound/recursive.conf
COPY --chmod=0755 scripts/entrypoint.sh scripts/healthcheck.sh scripts/render-config.sh /usr/local/bin/
COPY --chmod=0644 scripts/gateway-acl.awk /usr/local/bin/
USER 10001:10001
EXPOSE 5353/udp 5353/tcp
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 CMD ["/usr/local/bin/healthcheck.sh"]
