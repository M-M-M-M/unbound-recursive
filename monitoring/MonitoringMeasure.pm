package MonitoringMeasure;
use v5.26;
use strict;
use warnings;
use Exporter 'import';
use Fcntl qw(O_WRONLY O_CREAT O_EXCL O_NOFOLLOW);
use IO::Handle;
our @EXPORT_OK = qw(parse_measurement watch_options watch_row open_csv csv_row container_id print_measurement print_watch_header print_watch_row);

sub parse_measurement {
    my ($utc, $du, $bucket, $flux) = @_;
    $utc =~ /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/ or die "invalid measurement timestamp\n";
    my %sizes;
    for my $line (split /\r?\n/, $du) {
        next if $line =~ /\A\s*\z/;
        $line =~ m{\A(\d+)\s+(/var/lib/influxdb2|/etc/influxdb2)\s*\z} or die "unexpected storage output\n";
        my ($size, $path) = ($1, $2);
        !exists $sizes{$path} or die "duplicate storage measurement\n";
        $sizes{$path} = 0 + $size;
    }
    my ($data, $config) = @sizes{qw(/var/lib/influxdb2 /etc/influxdb2)};
    defined $data && defined $config or die "incomplete storage measurement\n";
    my @buckets = grep { /\A\S+\s+resolver-lab\s+/ } split /\r?\n/, $bucket;
    @buckets == 1 && $buckets[0] =~ /\A\S+\s+resolver-lab\s+([0-9a-z]+)\s+([0-9a-z]+)\s+\S+\s+\S+\s*\z/ or die "missing or ambiguous lab retention metadata\n";
    my ($retention, $shard) = ($1, $2);
    my $samples;
    my $header = 0;
    for my $line (split /\r?\n/, $flux) {
        next if $line =~ /\A\s*\z/ || $line =~ /\A#(?:group|datatype|default),/;
        if ($line eq ',result,table,_start,_stop,_value') {
            !$header++ or die "multiple source-count tables\n";
            next;
        }
        $header && !defined($samples) && $line =~ /\A,(?:_result)?,\d+,[^,]+,[^,]+,(\d+)\z/ or die "unexpected source-count output\n";
        $samples = 0 + $1;
    }
    return {utc=>$utc, data=>$data, config=>$config, total=>$data+$config, samples=>$samples//0, retention=>$retention, shard=>$shard};
}

sub watch_options {
    my ($interval, $count) = @_;
    $interval = 30 unless defined($interval) && length($interval);
    $count = 0 unless defined($count) && length($count);
    $interval =~ /\A\d{1,4}\z/ && $interval >= 1 && $interval <= 3600 or die "WATCH_INTERVAL must be an integer from 1 to 3600 seconds\n";
    $count =~ /\A\d{1,7}\z/ && $count <= 1_000_000 or die "WATCH_COUNT must be an integer from 0 to 1000000\n";
    return [0+$interval, 0+$count];
}

sub watch_row {
    my ($current, $first, $previous, $elapsed) = @_;
    my $seconds = int($elapsed);
    my $duration = sprintf('%02d:%02d:%02d', int($seconds/3600), int($seconds/60)%60, $seconds%60);
    return [$current->{utc}, $duration, @{$current}{qw(data config total)}, $current->{total}-$first->{total}, $current->{samples}, defined($previous) ? $current->{samples}-$previous->{samples} : '-', @{$current}{qw(retention shard)}];
}

sub csv_row { return join(',', @{$_[0]}) . "\n"; }
sub open_csv {
    my ($path) = @_;
    sysopen(my $fh, $path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600) or die "create watch CSV (must be a new file): $!\n";
    $fh->autoflush(1);
    print {$fh} "utc,elapsed,data_kib,config_kib,total_kib,growth_kib,samples_24h,sample_delta,retention,shard_duration\n" or die "write watch CSV: $!\n";
    return $fh;
}

sub container_id {
    my ($output) = @_;
    $output =~ /\A([0-9a-f]{64})\s*\z/ or die "expected one running lab container per service\n";
    return $1;
}

sub print_measurement {
    my ($m) = @_;
    my $format = "%-20s %10s %10s %10s %12s %12s %10s\n";
    printf $format, 'UTC', 'Data KiB', 'Config KiB', 'Total KiB', 'Samples 24h', 'Retention', 'Shard';
    printf $format, @{$m}{qw(utc data config total samples retention shard)};
}

sub print_watch_header {
    printf "%-20s %10s %10s %10s %11s %12s %8s\n", 'UTC', 'Elapsed', 'Data KiB', 'Total KiB', 'Growth KiB', 'Samples 24h', 'Delta';
}

sub print_watch_row {
    my ($row) = @_;
    my @display = @$row;
    $display[5] = sprintf('%+d', $display[5]) if $display[5];
    $display[7] = sprintf('%+d', $display[7]) if $display[7] ne '-' && $display[7];
    printf "%-20s %10s %10s %10s %11s %12s %8s\n", @display[0,1,2,4,5,6,7];
}

1;

=head1 NAME

MonitoringMeasure - parse and present disposable monitoring lab measurements

=head1 DESCRIPTION

Counts distinct stored timestamps in one rolling 24-hour series, not total
writes. Growth and count deltas may be negative after compaction or expiry.
Reject ambiguous output rather than presenting a partial measurement. A
successful query without rows means zero matching samples. CSV files are new,
private, and flushed after every row.

=cut
