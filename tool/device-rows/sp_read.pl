#!/usr/bin/env perl
# sp_read.pl <uiautomator.xml> <category id>...  (#262, Summary's By category)
# For each id, the row sum-cat-<id>: every text and content-desc inside its
# bounds, joined " | ", then its share after the "·":
#   a whole number      "· 34%" / "· 34 %" (de, a no-break space)
#   lt1                 the spoken "less than 1%" / "weniger als 1 %", and no
#                       "<1%" or "· 0%" text with it
#   vis<1               a "<1%" text in the tree (the screen's, which should
#                       stay out of it: ExcludeSemantics), whatever else
#   lt1+0%              the spoken label and a "· 0%" text both
#   ?                   none of these
# One line per id, in screen order (top first): "<id> <y1> <share> <texts>".
# NOID for an id not in the dump; NODUMP (exit 2) when the file holds no node.
use strict;
use warnings;
use utf8;
binmode STDOUT, ':encoding(UTF-8)';

my ($path, @ids) = @ARGV;
my $xml = do { local $/; open(my $f, '<:encoding(UTF-8)', $path) or do { print "NODUMP\n"; exit 2 }; <$f> };
my @nodes;
while ($xml =~ /<node\s([^>]*?)\/?>/g) {
  my $a = $1; my %n;
  while ($a =~ /([\w-]+)="([^"]*)"/g) { $n{$1} = $2; }
  for my $k ('text', 'content-desc') {
    next unless defined $n{$k};
    $n{$k} =~ s/&lt;/</g; $n{$k} =~ s/&gt;/>/g; $n{$k} =~ s/&amp;/&/g;
    $n{$k} =~ s/&apos;/'/g; $n{$k} =~ s/&quot;/"/g; $n{$k} =~ s/&#10;/ \/ /g;
  }
  if (($n{bounds} // '') =~ /^\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]$/) { $n{box} = [$1, $2, $3, $4]; }
  push @nodes, \%n;
}
@nodes or do { print "NODUMP\n"; exit 2 };

my @out;
for my $id (@ids) {
  my ($t) = grep { ($_->{'resource-id'} // '') eq "sum-cat-$id" && $_->{box} } @nodes;
  unless ($t) { push @out, [1e9, "$id NOID"]; next; }
  my ($x1, $y1, $x2, $y2) = @{ $t->{box} };
  my (@texts, %seen);
  for my $n (@nodes) {
    my $b = $n->{box} or next;
    next unless $b->[0] >= $x1 && $b->[1] >= $y1 && $b->[2] <= $x2 && $b->[3] <= $y2;
    for my $k ('text', 'content-desc') {
      my $v = $n->{$k}; next unless defined $v && length $v;
      push @texts, $v unless $seen{$v}++;
    }
  }
  my $all = join(' | ', @texts);
  my $share = '?';
  # Each tested on its own: a leaked "<1%" wins over the spoken label, and a
  # spoken label next to a "· 0%" is its own (failing) value, never lt1.
  my $spoken = $all =~ /(?:less than|weniger als)\s*1\s*%/i;
  my $zero = $all =~ /·\s*0\s*%/;
  if ($all =~ /<\s*1\s*%/) { $share = 'vis<1'; }
  elsif ($spoken && $zero) { $share = 'lt1+0%'; }
  elsif ($spoken) { $share = 'lt1'; }
  elsif ($all =~ /·\s*(\d+)\s*%/) { $share = $1; }
  push @out, [$y1, "$id $y1 $share $all"];
}
print "$_->[1]\n" for sort { $a->[0] <=> $b->[0] } @out;
