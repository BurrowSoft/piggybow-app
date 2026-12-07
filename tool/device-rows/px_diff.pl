#!/usr/bin/env perl
# px_diff.pl <a.raw> <b.raw> <x1,y1,x2,y2>: how many pixels in the box differ
# between two raw screen captures (`adb shell screencap`, a 12- or 16-byte
# header, then RGBA) by more than 24 in any channel. "unread" (exit 2) when a
# capture can't be read or the sizes differ.
use strict;
use warnings;
my ($fa, $fb, $box) = @ARGV;
sub load { my $p = shift; open(my $f, '<:raw', $p) or return; local $/; my $d = <$f>; return unless defined $d && length($d) > 16;
  my ($w, $h) = unpack('V V', substr($d, 0, 8)); my $o = length($d) - $w * $h * 4; return unless $w > 0 && $h > 0 && $o >= 8 && $o <= 32; return [$d, $w, $h, $o]; }
my ($A, $B) = (load($fa), load($fb));
unless ($A && $B && $A->[1] == $B->[1] && $A->[2] == $B->[2]) { print "unread\n"; exit 2; }
my ($w, $h) = ($A->[1], $A->[2]);
my ($x1, $y1, $x2, $y2) = split /,/, $box;
$x1 = 0 if $x1 < 0; $y1 = 0 if $y1 < 0; $x2 = $w - 1 if $x2 >= $w; $y2 = $h - 1 if $y2 >= $h;
my $n = 0;
for my $y ($y1 .. $y2) { for my $x ($x1 .. $x2) {
  my $i = ($y * $w + $x) * 4;
  my @a = unpack('C3', substr($A->[0], $A->[3] + $i, 3)); my @b = unpack('C3', substr($B->[0], $B->[3] + $i, 3));
  $n++ if abs($a[0] - $b[0]) > 24 || abs($a[1] - $b[1]) > 24 || abs($a[2] - $b[2]) > 24; } }
print "$n\n";
