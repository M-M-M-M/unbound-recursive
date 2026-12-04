use v5.26;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use ProjectTest qw(write_bytes read_bytes run_command);
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use File::Copy qw(copy);
use JSON::PP qw(encode_json);

plan skip_all => 'labctl intentionally rejects root; run as a non-root operator' if $< == 0;
my $root = tempdir(CLEANUP=>1);
make_path(map { "$root/$_" } qw(bin monitoring lib .monitoring-lab));
chmod 0700, "$root/.monitoring-lab" or die $!;
for my $file (qw(monitoring/labctl.pl monitoring/BenchmarkMetrics.pm monitoring/MonitoringMeasure.pm lib/LocalDocker.pm)) {
    copy("$FindBin::Bin/../$file", "$root/$file") or die $!;
}
my ($gid) = split / /, $(;
write_bytes("$root/.monitoring-lab/identity.json",encode_json({project=>'unbound-mon-'.('a'x16),password=>'b'x32,token=>'c'x64,uid=>0+$<,gid=>0+$gid}));
write_bytes("$root/bin/docker", <<'MOCK');
#!/usr/bin/env perl
use strict;
use warnings;
my $args = join ' ', @ARGV;
if ($args =~ /\Acompose --env-file \/dev\/null -p unbound-mon-a{16} -f compose.yaml exec -T influxdb du -sk /) {
    print "592\t/var/lib/influxdb2\n8\t/etc/influxdb2\n";
} elsif ($args =~ /\Acompose .* influx bucket list --org lab --name resolver-lab\z/) {
    print "ID\tName\tRetention\tShard group duration\tOrganization ID\tSchema Type\nabc\tresolver-lab\t24h0m0s\t1h0m0s\tdef\timplicit\n";
} elsif ($args =~ /\Acompose .* influx query .* --raw /) {
    exit 7 if $ENV{MOCK_QUERY_FAILURE};
    print ",result,table,_start,_stop,_value\n,,0,2026-01-01T00:00:00Z,2026-01-02T00:00:00Z,25\n";
} elsif ($args =~ /\Acompose --env-file \/dev\/null -p unbound-mon-a{16} -f compose.yaml ps --status running -q (unbound|telegraf|grafana|influxdb)\z/) {
    my %id=(unbound=>'1',telegraf=>'2',grafana=>'3',influxdb=>'4');
    print $id{$1} x 64, "\n";
} elsif ($args eq 'stats --no-stream '.join(' ',map {$_ x 64} 1..4)) {
    print "four lab IDs only\n";
} else { die "unexpected mock Docker command\n"; }
MOCK
chmod 0700, "$root/bin/docker" or die $!;
local $ENV{PATH} = "$root/bin:$ENV{PATH}";
local $ENV{DOCKER_CONTEXT} = '';
local $ENV{DOCKER_HOST} = 'unix:///mock.sock';
local $ENV{WATCH_INTERVAL} = 1;
local $ENV{WATCH_COUNT} = 2;
local $ENV{WATCH_CSV} = "$root/history.csv";
local $ENV{MOCK_QUERY_FAILURE} = '';
sub cli { return run_command([$^X,"$root/monitoring/labctl.pl",@_],undef,10); }
my $result=cli('measure');
is($result->{code},0,'compact command');
like($result->{stdout},qr/UTC\s+Data KiB.*\n.*592\s+8\s+600\s+25\s+24h0m0s\s+1h0m0s/s,'compact values');
$result=cli('measure-raw');
is($result->{code},0,'raw command');
like($result->{stdout},qr/UTC:.*592\s+\/var\/lib\/influxdb2.*Stored source samples.*,,0,.*25/s,'raw output order and details');
$result=cli('watch');
is($result->{code},0,'bounded watch');
is(scalar(split /\n/, $result->{stdout}),3,'header and two rows');
like($result->{stdout},qr/Elapsed.*Growth KiB.*Samples 24h.*Delta/,'watch headings');
is(scalar(split /\n/,read_bytes($ENV{WATCH_CSV})),3,'CSV header and two rows');
$result=cli('watch');
ok($result->{code} != 0,'CSV collision fails');
$result=cli('resources');
is($result->{code},0,'resource command');
is($result->{stdout},"four lab IDs only\n",'only validated four service IDs');
$ENV{MOCK_QUERY_FAILURE}=1;
$result=cli('measure');
ok($result->{code} != 0,'failed query fails measurement');
is($result->{stdout},'','no misleading partial data row');
done_testing;
