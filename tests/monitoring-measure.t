use v5.26;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/../monitoring";
use File::Temp qw(tempdir);
use MonitoringMeasure qw(parse_measurement watch_options watch_row open_csv csv_row container_id);

my $utc = '2026-01-01T00:00:00Z';
my $du = "592\t/var/lib/influxdb2\n8\t/etc/influxdb2\n";
my $bucket = "ID\tName\tRetention\tShard group duration\tOrganization ID\tSchema Type\nabc\tresolver-lab\t24h0m0s\t1h0m0s\tdef\timplicit\n";
my $header = ',result,table,_start,_stop,_value';
my $flux = "#group,false,false,true,true,false\n#datatype,string,long,dateTime:RFC3339,dateTime:RFC3339,long\n#default,_result,,,,\n$header\n,,0,2025-12-31T00:00:00Z,2026-01-01T00:00:00Z,16225\n";
my $m = parse_measurement($utc, $du, $bucket, $flux);
is_deeply($m, {utc=>$utc, data=>592, config=>8, total=>600, samples=>16225, retention=>'24h0m0s', shard=>'1h0m0s'}, 'actual measurement');
is(parse_measurement($utc,$du,$bucket,'')->{samples},0,'successful empty result');
is(parse_measurement($utc,$du,$bucket,"$header\n")->{samples},0,'header-only result');
for my $bad (["592\t/var/lib/influxdb2\n",$bucket,$flux],[$du,$bucket,"$flux$flux"],[$du,$bucket,"$header\n,,0,a,b,broken\n"],[$du,"unexpected\n",$flux],[$du,$bucket,"error: failed\n"],[$du.$du,$bucket,$flux]) {
    ok(!eval { parse_measurement($utc,@$bad); 1 },'invalid or ambiguous measurement rejected');
}
my $later = {%$m, data=>500, total=>508, samples=>16220};
is_deeply(watch_row($m,$m,undef,0),[$utc,'00:00:00',592,8,600,0,16225,'-', '24h0m0s','1h0m0s'],'initial row');
is_deeply(watch_row($later,$m,$m,90061),[$utc,'25:01:01',500,8,508,-92,16220,-5,'24h0m0s','1h0m0s'],'negative rolling count and growth, elapsed over one day');
is_deeply(watch_options(undef,undef),[30,0],'default interval and unlimited rows');
is_deeply(watch_options('2','3'),[2,3],'finite smoke');
for my $bad (['0','1'],['-1','1'],['1.5','1'],['3601','1'],['1','-1'],['1','x'],['1','1000001']) {
    ok(!eval { watch_options(@$bad); 1 },'invalid watch option rejected');
}
my $dir = tempdir(CLEANUP=>1);
my $file = "$dir/history.csv";
my $fh = open_csv($file);
print {$fh} csv_row(watch_row($later,$m,$m,90061)) or die $!;
close $fh or die $!;
open my $in,'<',$file or die $!;
my @lines=<$in>; close $in or die $!;
like($lines[0],qr/^utc,elapsed,data_kib,config_kib,total_kib,growth_kib,samples_24h,sample_delta,retention,shard_duration\n$/,'CSV header');
is($lines[1],"$utc,25:01:01,500,8,508,-92,16220,-5,24h0m0s,1h0m0s\n",'CSV data');
is((stat($file))[2]&0777,0600,'private CSV');
ok(!eval { open_csv($file); 1 },'refuses overwrite');
symlink($file,"$dir/link") or die $!;
ok(!eval { open_csv("$dir/link"); 1 },'refuses symlink');
my $id='a'x64;
is(container_id("$id\n"),$id,'one full container ID');
for ('',"$id\n$id\n",'invalid',"$id other") { ok(!eval {container_id($_);1},'bad container selection rejected'); }
done_testing;
