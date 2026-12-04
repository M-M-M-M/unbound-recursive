use v5.26;
use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use ProjectTest qw(run_command);
use IO::Socket::INET;
use POSIX qw(_exit);
my $probe="$FindBin::Bin/host-probe.pl";
sub response {
    my ($request,$valid)=@_;
    return substr($request,0,2).pack('n5',0x8180,1,1,0,0).substr($request,12)
        ."\xc0\x0c".pack('nnNnC4',1,1,60,4,192,0,2,$valid?53:54);
}
sub read_exact {
    my ($socket,$n)=@_; my $out='';
    while(length($out)<$n) { my $count=sysread($socket,my $buf,$n-length($out)); defined($count) && $count>0 or die 'short read'; $out.=$buf; }
    return $out;
}
sub fixture {
    my ($valid)=@_;
    my $udp=IO::Socket::INET->new(LocalAddr=>'127.0.0.1',LocalPort=>0,Proto=>'udp') or die "UDP: $!";
    my $tcp=IO::Socket::INET->new(LocalAddr=>'127.0.0.1',LocalPort=>0,Proto=>'tcp',Listen=>1) or die "TCP: $!";
    my $pid=fork(); defined($pid) or die "fork: $!";
    if (!$pid) {
        alarm 10;
        my $peer=recv($udp,my $request,4096,0); defined($peer) or _exit(1);
        defined(send($udp,response($request,$valid),0,$peer)) or _exit(1);
        if($valid) { my $client=$tcp->accept() or _exit(1); my $msg=read_exact($client,unpack('n',read_exact($client,2))); my $reply=response($msg,1); print {$client} pack('n',length($reply)).$reply or _exit(1); close $client; }
        _exit(0);
    }
    my $r=run_command([$^X,$probe,$udp->sockport,$tcp->sockport],'',15);
    close $udp; close $tcp; waitpid($pid,0);
    is($?,0,'local DNS fixture exited cleanly');
    return $r;
}
my $r=fixture(1);
is($r->{code},0,'host UDP/TCP accepts exact synthetic answer');
like($r->{stdout},qr/PASS: host udp.*\nPASS: host tcp/s,'both transport results');
$r=fixture(0);
isnt($r->{code},0,'incorrect address rejected');
like($r->{stderr},qr/unexpected udp DNS answer/,'wrong answer diagnosed');
isnt(run_command([$^X,$probe,0])->{code},0,'invalid port refused');
isnt(run_command([$^X,$probe,53,53,'example.org'])->{code},0,'host name refused');
done_testing;
