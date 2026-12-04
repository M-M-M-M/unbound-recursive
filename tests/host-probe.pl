#!/usr/bin/env perl
use v5.26;
use strict;
use warnings;
use IO::Socket::INET;
use Socket qw(AF_INET inet_pton);

# Test only the synthetic health record from the host network namespace.
my ($udp, $tcp, $address) = @ARGV;
$tcp //= $udp;
$address //= '127.0.0.1';
@ARGV >= 1 && @ARGV <= 3 && $address =~ /\A[0-9.]+\z/ && inet_pton(AF_INET, $address)
    or die "usage: host-probe.pl UDP_PORT [TCP_PORT [numeric_IPv4]]\n";
for ($udp, $tcp) { defined && /\A\d+\z/ && $_ > 0 && $_ <= 65535 or die "invalid port\n"; }
sub read_exact {
    my ($socket, $size) = @_;
    my $out = '';
    while (length($out) < $size) {
        my $n = sysread($socket, my $buf, $size-length($out));
        defined($n) && $n > 0 or die "incomplete TCP DNS response\n";
        $out .= $buf;
    }
    return $out;
}
sub probe {
    my ($proto, $port) = @_;
    local $SIG{ALRM} = sub { die "$proto DNS probe timed out\n"; };
    local $SIG{PIPE} = 'IGNORE';
    alarm 6;
    my $id = int(rand(65536));
    my $name = "\x0fresolver-health\x04test\x00";
    my $question = $name . pack('n2', 1, 1);
    my $request = pack('n6', $id, 0x0100, 1, 0, 0, 0) . $question;
    my $socket = IO::Socket::INET->new(PeerAddr => $address, PeerPort => $port,
        Proto => $proto, Timeout => 5) or die "connect $proto: $!\n";
    my $wire = $proto eq 'tcp' ? pack('n',length($request)).$request : $request;
    my $written = syswrite($socket, $wire);
    defined($written) && $written == length($wire) or die "send $proto failed\n";
    my $reply;
    if ($proto eq 'tcp') { $reply = read_exact($socket, unpack('n',read_exact($socket,2))); }
    else { defined recv($socket,$reply,65535,0) or die "receive UDP: $!\n"; }
    close $socket or die "close $proto socket: $!\n";
    alarm 0;
    length($reply) >= 12 or die "short $proto response\n";
    my ($rid,$flags,$qd,$an) = unpack('n4',$reply);
    $rid == $id && ($flags & 0xfa0f) == 0x8000 && $qd == 1 && $an == 1
        && substr($reply,12,length($question)) eq $question or die "unexpected $proto DNS header/question\n";
    my $off = 12 + length($question);
    if (substr($reply,$off,2) eq "\xc0\x0c") { $off += 2; }
    elsif (substr($reply,$off,length($name)) eq $name) { $off += length($name); }
    else { die "unexpected $proto DNS owner\n"; }
    length($reply) >= $off+14 or die "short $proto DNS answer\n";
    my ($type,$class,$ttl,$len) = unpack('nnNn',substr($reply,$off,10));
    $type == 1 && $class == 1 && $len == 4 && substr($reply,$off+10,4) eq pack('C4',192,0,2,53)
        or die "unexpected $proto DNS answer\n";
    print "PASS: host $proto synthetic DNS record\n";
}
probe('udp',$udp);
probe('tcp',$tcp);
