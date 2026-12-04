use v5.26;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use ProjectTest qw(run_command);
use lib "$FindBin::Bin/../lib";
use LocalDocker qw(require_local_docker);
use File::Temp qw(tempdir);
use Time::HiRes qw(time sleep);
plan skip_all => 'opt in with make test-network' unless ($ENV{RUN_NETWORK_LIVE}//'') eq '1';
require_local_docker();
my $direct = ($ENV{RUN_NETWORK_NO_PUBLISH}//'') eq '1';
$direct && $^O ne 'linux' and BAIL_OUT('direct host bridge probes require Linux');
my $dir = tempdir('unbound-acl-XXXXXXXX', TMPDIR=>1,CLEANUP=>1);
my ($name) = $dir =~ m{([^/]+)\z}; $name=lc $name;
my $image = 'unbound-recursive:dev';
my (@networks,@volumes,@containers,@gateways,@subnets);
sub docker { run_command(['docker',@_],'',90); }
sub checked {
    my ($label,@args)=@_;
    my $r=docker(@args);
    ok($r->{code}==0,$label) or die "$label: $r->{stderr}";
    return $r->{stdout};
}
sub inspect_one {
    my ($label,$format,$target)=@_;
    my $value=checked($label,'inspect','--format',$format,$target);
    chomp $value;
    return $value;
}
sub instance {
    my ($suffix,$internal)=@_;
    my ($net,$volume,$resolver)=map { "$name-$_-$suffix" } qw(net state resolver);
    checked('create automatically allocated bridge','network','create','--driver','bridge','--ipv6=false',($internal?'--internal':()),$net);
    push @networks,$net;
    my $subnet=checked('inspect IPv4 subnet','network','inspect','--format','{{range .IPAM.Config}}{{println .Subnet}}{{end}}',$net);
    chomp $subnet; push @subnets,$subnet;
    checked('create disposable state','volume','create',$volume); push @volumes,$volume;
    my @hardening=('--user','10001:10001','--read-only','--cap-drop','ALL','--security-opt','no-new-privileges:true','--memory','512m','--cpus','1','--pids-limit','64','--network',$net);
    my @ports=(!$internal && !$direct) ? ('-p','127.0.0.1::5353/udp','-p','127.0.0.1::5353/tcp') : ();
    push @containers,$resolver;
    checked('start real image','run','-d','--pull','never','--name',$resolver,@hardening,@ports,'--tmpfs','/run/resolver:uid=10001,gid=10001,mode=0750,size=1m','--tmpfs','/tmp:uid=10001,gid=10001,mode=0700,size=16m','--mount',"type=volume,src=$volume,dst=/state",$image);
    my $deadline=time()+60; my $healthy=0;
    while(time()<$deadline) { my $r=docker('exec',$resolver,'/usr/local/bin/healthcheck.sh'); if(!$r->{code}) {$healthy=1;last;} sleep 1; }
    ok($healthy,'loopback UDP permitted') or die 'resolver not ready';
    checked('loopback TCP permitted','exec',$resolver,'/usr/local/bin/healthcheck.sh','--tcp');
    my $status=checked('read PID 1 security status','exec',$resolver,'cat','/proc/1/status');
    like($status,qr/^CapEff:\s+0+\s*$/m,'effective capabilities empty');
    like($status,qr/^NoNewPrivs:\s+1\s*$/m,'no-new-privileges effective');
    like($status,qr/^Seccomp:\s+2\s*$/m,'seccomp filter effective');
    like($status,qr/^Uid:\s+10001\s+10001\s+10001\s+10001\s*$/m,'process UIDs non-root');
    my $conf=checked('read generated configuration','exec',$resolver,'cat','/run/resolver/recursive.conf');
    like($conf,qr/^\s*access-control: 0\.0\.0\.0\/0 refuse$/m,'default refusal retained');
    my @allowed=$conf =~ /^\s*access-control: (\S+) allow$/mg;
    my $address=inspect_one('inspect resolver address','{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}',$resolver);
    $address =~ /\A(?:\d{1,3}\.){3}\d{1,3}\z/ or die 'invalid isolated address';
    if ($internal) {
        is_deeply(\@allowed,['127.0.0.0/8'],'internal network: only loopback authorized');
    } else {
        my $gateway=inspect_one('inspect actual gateway','{{range .NetworkSettings.Networks}}{{.Gateway}}{{end}}',$resolver);
        $gateway =~ /\A(?:\d{1,3}\.){3}\d{1,3}\z/ or die 'invalid gateway';
        push @gateways,$gateway;
        is_deeply(\@allowed,['127.0.0.0/8',"$gateway/32"],'only actual gateway and loopback authorized');
    }
    if ($internal || $direct) { is(checked('inspect publication','port',$resolver),'','no host port published'); }
    if (!$internal) {
        my @hostports;
        for my $proto (qw(udp tcp)) {
            if ($direct) { push @hostports,5353; next; }
            my $binding=checked("inspect $proto publication",'port',$resolver,"5353/$proto");
            my ($port)=$binding =~ /\A127\.0\.0\.1:(\d+)\s*\z/;
            ok(defined($port),"$proto loopback only") or die 'unsafe publication';
            push @hostports,$port;
        }
        my $probe=run_command([$^X,"$FindBin::Bin/host-probe.pl",@hostports,$direct?$address:'127.0.0.1'],'',20);
        is($probe->{code},0,'host UDP and TCP accepted') or die "$probe->{stdout}$probe->{stderr}";
    }
    for my $proto (qw(-u -t)) {
        my $reply=checked("unauthorized same-bridge peer $proto",'run','--rm','--pull','never',@hardening,'--entrypoint','/usr/bin/timeout','--no-healthcheck',$image,'5s','drill',$proto,'-p','5353','resolver-health.test.',"\@$address",'A');
        like($reply,qr/^;; ->>HEADER<<-.*rcode: REFUSED,/m,"ACL refuses peer $proto");
        unlike($reply,qr/^resolver-health\.test\.\s+\d+\s+IN\s+A\s+192\.0\.2\.53/m,'no health answer leaked');
    }
    checked('restart same isolated resolver','restart',$resolver);
    $deadline=time()+60; $healthy=0;
    while(time()<$deadline) { my $r=docker('exec',$resolver,'/usr/local/bin/healthcheck.sh'); if(!$r->{code}) {$healthy=1;last;} sleep 1; }
    ok($healthy,'resolver healthy after restart') or die 'resolver did not restart';
    my $again=checked('read ACL after restart','exec',$resolver,'cat','/run/resolver/recursive.conf');
    is($again,$conf,'configuration regenerated identically after restart');
}
my $success=eval {
    local $SIG{INT}=sub {die "interrupted\n"}; local $SIG{TERM}=sub {die "terminated\n"};
    instance('one',0); instance('two',0); instance('internal',1);
    isnt($gateways[0],$gateways[1],'simultaneous bridges have different gateways');
    isnt($subnets[0],$subnets[1],'simultaneous bridges have distinct subnets');
    1;
};
my $error=$@;
for my $c (reverse @containers) {my $r=docker('rm','-f',$c); ok(!$r->{code},'remove disposable resolver') or diag($r->{stderr});}
for my $v (reverse @volumes) {my $r=docker('volume','rm',$v); ok(!$r->{code},'remove disposable state') or diag($r->{stderr});}
for my $n (reverse @networks) {my $r=docker('network','rm',$n); ok(!$r->{code},'remove disposable network') or diag($r->{stderr});}
ok($success,'network audit completed') or diag($error);
done_testing;
