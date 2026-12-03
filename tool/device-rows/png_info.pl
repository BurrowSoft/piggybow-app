#!/usr/bin/env perl
# png_info.pl <file>: "<W>x<H> <bytes> <sha256 first 16> <chunk types, in order, each once>"
# Prints NOTPNG (exit 2) when the file isn't a PNG, NOFILE (exit 3) when it's
# missing or empty.
use strict;
use warnings;
use Digest::SHA qw(sha256_hex);

my $path = shift;
-s $path or do { print "NOFILE\n"; exit 3 };
my $d = do { local $/; open(my $f, '<:raw', $path) or do { print "NOFILE\n"; exit 3 }; <$f> };
substr($d, 0, 8) eq "\x89PNG\r\n\x1a\n" or do { print "NOTPNG\n"; exit 2 };
my ($i, $w, $h, %seen, @kinds) = (8, 0, 0);
while ($i + 8 <= length $d) {
  my ($len, $kind) = unpack('N a4', substr($d, $i, 8));
  ($w, $h) = unpack('N N', substr($d, $i + 8, 8)) if $kind eq 'IHDR';
  push @kinds, $kind unless $seen{$kind}++;
  $i += 12 + $len;
  last if $kind eq 'IEND';
}
printf "%dx%d %d %s %s\n", $w, $h, length $d, substr(sha256_hex($d), 0, 16), join(',', @kinds);
exit 0;
