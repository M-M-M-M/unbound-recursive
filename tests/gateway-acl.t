use v5.26;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use ProjectTest qw(run_command write_bytes);
use File::Temp qw(tempdir);
my $dir = tempdir(CLEANUP => 1);
my $script = "$FindBin::Bin/../scripts/gateway-acl.awk";
my $header = "Iface Destination Gateway Flags RefCnt Use Metric Mask MTU Window IRTT\n";
my $route = "eth0 00000000 01001BAC 0003 0 0 0 00000000 0 0 0\n";
sub check {
    my ($label, $input, $code, $expected) = @_;
    my $r = run_command(['awk', '-f', $script], $input);
    is($r->{code}, $code, "$label: status");
    is($r->{stdout}, $expected, "$label: ACL");
}
check('automatic bridge', $header.$route, 0, "    access-control: 172.27.0.1/32 allow\n");
check('different gateway', $header."eth0 00000000 0135FD0A 0003 0 0 0 00000000 0 0 0\n", 0, "    access-control: 10.253.53.1/32 allow\n");
check('internal bridge', $header."eth0 00001BAC 00000000 0001 0 0 0 0000FFFF 0 0 0\n", 0, '');
check('no routes', $header, 0, '');
check('missing header', $route, 1, '');
check('empty input', '', 1, '');
check('multiple defaults', $header.$route.$route, 1, '');
for my $bad ('00000000','GG000000','0100007F','010000E0','010000F0','FFFFFFFF','01000000','01001BA','01001BAC\naccess-control:') {
    my $row = $route; $row =~ s/01001BAC/$bad/;
    check("invalid gateway $bad", $header.$row, 1, '');
}
for my $flags ('0001','0000','0203','0002','garbage') {
    my $row = $route; $row =~ s/0003/$flags/;
    check("invalid flags $flags", $header.$row, 1, '');
}
check('invalid mask', $header.($route =~ s/00000000 0 0 0$/FFFFFFFF 0 0 0/r), 1, '');
check('truncated row', $header."eth0 00000000\n", 1, '');
check('valid then malformed row', $header.$route."garbage\n", 1, '');
my $render = "$FindBin::Bin/../scripts/render-config.sh";
my $base = "$FindBin::Bin/../config/unbound.conf";
my $routefile = "$dir/route";
write_bytes($routefile, $header.$route);
my $r = run_command([$render, $base, $routefile]);
is($r->{code}, 0, 'render production template');
like($r->{stdout}, qr/^    access-control: 172\.27\.0\.1\/32 allow$/m, 'one gateway only');
like($r->{stdout}, qr/^    access-control: 0\.0\.0\.0\/0 refuse$/m, 'default refusal retained');
like($r->{stdout}, qr/^    access-control: 127\.0\.0\.0\/8 allow$/m, 'loopback retained');
unlike($r->{stdout}, qr/RESOLVER_GATEWAY_ACL|172\.30\.53\.0/, 'no fixed subnet or marker');
write_bytes($routefile, $header);
$r = run_command([$render, $base, $routefile]);
is($r->{code}, 0, 'no default route: loopback only');
is(scalar(() = $r->{stdout} =~ /access-control:.*allow/g), 1, 'no gateway authorization without route');
write_bytes($routefile, $header.$route.$route);
$r = run_command([$render, $base, $routefile]);
isnt($r->{code}, 0, 'ambiguous route rejected');
is($r->{stdout}, '', 'no partial configuration');
write_bytes("$dir/duplicate", "    # RESOLVER_GATEWAY_ACL\n    # RESOLVER_GATEWAY_ACL\n");
$r = run_command([$render, "$dir/duplicate", $routefile]);
isnt($r->{code}, 0, 'duplicate marker rejected');
my $fixture = "$FindBin::Bin/../benchmark/resolver.conf";
$r = run_command([$render, $fixture, $routefile]);
is($r->{code}, 0, 'explicit isolated benchmark unchanged');
is($r->{stdout}, ProjectTest::read_bytes($fixture), 'benchmark configuration identical');
done_testing;
