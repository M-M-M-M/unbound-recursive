#!/bin/sh
set -eu
umask 027
# Do not reset RFC 5011 state on rebuild. Fail if the existing file is empty.
if [ ! -e /state/root.key ]; then
    tmp=$(mktemp /state/root.key.XXXXXX)
    trap 'rm -f "$tmp"' EXIT HUP INT TERM
    cp /usr/share/dns/root.key "$tmp"
    chmod 0640 "$tmp"
    mv "$tmp" /state/root.key
    trap - EXIT HUP INT TERM
fi
[ -s /state/root.key ] && [ -w /state/root.key ] && [ -w /state ] || {
    echo 'DNSSEC trust-anchor state is missing or not writable' >&2; exit 1;
}
# Keep the immutable base available to unbound-control; render the running
# configuration into the existing private tmpfs on every start/restart.
config=$(mktemp /run/resolver/recursive.conf.XXXXXX)
trap 'rm -f "$config"' EXIT HUP INT TERM
/usr/local/bin/render-config.sh /etc/unbound/recursive.conf /proc/net/route > "$config"
/usr/sbin/unbound-checkconf "$config"
mv "$config" /run/resolver/recursive.conf
trap - EXIT HUP INT TERM
exec /usr/sbin/unbound -d -c /run/resolver/recursive.conf
