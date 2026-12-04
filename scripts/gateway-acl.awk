# Linux /proc/net/route encodes IPv4 words in native byte order (little-endian
# on the supported amd64/arm64 Linux images). Never authorize an entire bridge.
function hexbyte(s,   a,b) {
    a = index("0123456789ABCDEF", substr(s, 1, 1)) - 1
    b = index("0123456789ABCDEF", substr(s, 2, 1)) - 1
    return a * 16 + b
}
function word(s) { return length(s) == 8 && s ~ /^[0-9A-Fa-f]+$/ }
NR == 1 {
    if (NF != 11 || $1 != "Iface" || $2 != "Destination" || $3 != "Gateway" || $4 != "Flags" || $8 != "Mask") bad = 1
    next
}
{
    if (NF != 11 || !word($2) || !word($3) || !word($8) || length($4) != 4 || $4 !~ /^[0-9A-Fa-f]+$/) { bad = 1; next }
    if ($2 != "00000000") next
    if (++defaults != 1 || $8 != "00000000" || $4 != "0003" || $1 == "lo") { bad = 1; next }
    g = toupper($3)
    a = hexbyte(substr(g, 7, 2)); b = hexbyte(substr(g, 5, 2))
    c = hexbyte(substr(g, 3, 2)); d = hexbyte(substr(g, 1, 2))
    if (a == 0 || a == 127 || a >= 224) { bad = 1; next }
    gateway = sprintf("%d.%d.%d.%d", a, b, c, d)
}
END {
    if (NR == 0 || bad) exit 1
    if (defaults == 1) printf "    access-control: %s/32 allow\n", gateway
}
