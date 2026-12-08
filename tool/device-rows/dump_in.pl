#!/usr/bin/env perl
# dump_in.pl <uiautomator.xml> <resource-id> [text|checked|bounds|attr:<name>]
# text (default): every text and content-desc of the nodes inside that id's
#   bounds (the node itself included), line breaks joined " / ", in dump order,
#   each once, joined " | ".
# checked: "true"/"false" of the first checkable node inside those bounds.
# bounds: the id's bounds as "x1 y1 x2 y2".
# attr:<name>: one attribute of the id's own node, e.g. attr:clickable,
#   attr:enabled, attr:content-desc (NOATTR, exit 5, when it has none).
# Prints NOID (exit 3) when the id isn't in the dump, NODUMP (exit 2) when the
# file is missing or holds no node: never an empty answer that reads as
# "nothing there".
use strict;
use warnings;

my ($path, $rid, $what) = @ARGV;
$what ||= 'text';
my $xml = do { local $/; open(my $f, '<:raw', $path) or do { print "NODUMP\n"; exit 2 }; <$f> };
my @nodes;
while ($xml =~ /<node\s([^>]*?)\/?>/g) {
  my $a = $1; my %n;
  while ($a =~ /([\w-]+)="([^"]*)"/g) { $n{$1} = $2; }
  if (($n{bounds} // '') =~ /^\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]$/) { $n{box} = [$1, $2, $3, $4]; }
  push @nodes, \%n;
}
@nodes or do { print "NODUMP\n"; exit 2 };
my ($t) = grep { ($_->{'resource-id'} // '') eq $rid && $_->{box} } @nodes;
$t or do { print "NOID\n"; exit 3 };
my ($x1, $y1, $x2, $y2) = @{ $t->{box} };
if ($what eq 'bounds') { print "$x1 $y1 $x2 $y2\n"; exit 0; }
# attr:<name>: that attribute of the id's own node (the first with the id),
# verbatim after unescaping, line breaks as " / ". An attribute the node
# doesn't have prints NOATTR (exit 5): never an empty answer that reads as
# "false" or "no label".
if ($what =~ /^attr:([\w-]+)$/) {
  my $k = $1;
  exists $t->{$k} or do { print "NOATTR\n"; exit 5 };
  my $v = unxml($t->{$k}); $v =~ s/\r//g; $v =~ s/\n/ \/ /g;
  print "$v\n"; exit 0;
}
my @in = grep { my $b = $_->{box}; $b && $b->[0] >= $x1 && $b->[1] >= $y1 && $b->[2] <= $x2 && $b->[3] <= $y2 } @nodes;
if ($what eq 'checked') {
  for (@in) { if (($_->{checkable} // '') eq 'true') { print(($_->{checked} // '?'), "\n"); exit 0; } }
  print "NOCHECKABLE\n"; exit 4;
}
sub unxml { my $s = shift; $s =~ s/&#10;|&#13;/\n/g; $s =~ s/&quot;/"/g; $s =~ s/&apos;/'/g; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&amp;/&/g; return $s; }
my (%seen, @out);
for my $n (@in) {
  for my $k ('text', 'content-desc') {
    my $v = unxml($n->{$k} // ''); $v =~ s/\r//g; $v =~ s/\n/ \/ /g; $v =~ s/^\s+|\s+$//g;
    next if $v eq '' || $seen{$v}++;
    push @out, $v;
  }
}
print join(' | ', @out), "\n";
exit 0;
