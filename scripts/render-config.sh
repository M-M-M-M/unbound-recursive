#!/bin/sh
# Render only the immutable production marker; offline fixtures can supply
# an explicit separate configuration without automatic gateway authorization.
set -eu
[ "$#" = 2 ] || exit 2
marker='    # RESOLVER_GATEWAY_ACL'
count=$(grep -Fxc "$marker" "$1") || [ "$?" = 1 ] || exit 1
case "$count" in
    0) cat "$1"; exit ;;
    1) ;;
    *) echo 'Ambiguous gateway ACL marker' >&2; exit 1 ;;
esac
acl=$(LC_ALL=C awk -f "$(dirname "$0")/gateway-acl.awk" "$2") || {
    echo 'Invalid or ambiguous IPv4 routing table' >&2; exit 1;
}
LC_ALL=C awk -v marker="$marker" -v acl="$acl" '
    $0 == marker { if (acl != "") print acl; next }
    { print }
' "$1"
