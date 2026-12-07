#!/usr/bin/env perl
# ring_px.pl <a.raw> <c.raw> <b.raw> <x1,y1,x2,y2> [<tx1,ty1,tx2,ty2>]
# Three raw screen captures (`adb shell screencap`, a 12- or 16-byte header,
# then RGBA): a = the target focused by key; c = the target not focused (one
# Tab on); b = the target focused again, after a touch. For the box (grown by
# 10 px) it counts the dark pixels (luma < 90) in each and prints:
#   ring=<d(a)-d(c)> back=<d(b)-d(c)> perim=<box perimeter>
#   in=<pixels dark in a and not in c, inside the box>
#   out=<the same in the 14 px band just outside the box>
#   tint=<mean luma in the second box, a minus c> (only with a second box)
# "unread" (exit 2) when a capture can't be read or the sizes differ.
use strict;
use warnings;

if (@ARGV && $ARGV[0] eq '--count') { # ring_px.pl --count <raw> <x1,y1,x2,y2>: dark px in the box grown by 10
  my $F = load($ARGV[1]) or do { print "unread\n"; exit 2 };
  my ($W, $H) = ($F->[1], $F->[2]); my ($x1, $y1, $x2, $y2) = split /,/, $ARGV[2]; my $n = 0;
  for my $y (($y1 - 10 < 0 ? 0 : $y1 - 10) .. ($y2 + 10 >= $H ? $H - 1 : $y2 + 10)) { for my $x (($x1 - 10 < 0 ? 0 : $x1 - 10) .. ($x2 + 10 >= $W ? $W - 1 : $x2 + 10)) {
    my ($r, $g, $b) = unpack('C3', substr($F->[0], $F->[3] + ($y * $W + $x) * 4, 3)); $n++ if 0.299 * $r + 0.587 * $g + 0.114 * $b < 90; } }
  print "$n\n"; exit 0;
}
my ($fa, $fc, $fb, $box, $tbox) = @ARGV;
sub load { my $p = shift; open(my $f, '<:raw', $p) or return; local $/; my $d = <$f>; return unless defined $d && length($d) > 16;
  my ($w, $h) = unpack('V V', substr($d, 0, 8)); my $o = length($d) - $w * $h * 4; return unless $w > 0 && $h > 0 && $o >= 8 && $o <= 32; return [$d, $w, $h, $o]; }
my ($A, $C, $B) = (load($fa), load($fc), load($fb));
unless ($A && $C && $B && $A->[1] == $C->[1] && $A->[1] == $B->[1] && $A->[2] == $C->[2] && $A->[2] == $B->[2]) { print "unread\n"; exit 2; }
my ($w, $h) = ($A->[1], $A->[2]);
sub luma { my ($F, $x, $y) = @_; my ($r, $g, $b) = unpack('C3', substr($F->[0], $F->[3] + ($y * $w + $x) * 4, 3)); return 0.299 * $r + 0.587 * $g + 0.114 * $b; }
sub clamp { my ($x1, $y1, $x2, $y2, $g) = @_; return (max(0, $x1 - $g), max(0, $y1 - $g), min($w - 1, $x2 + $g), min($h - 1, $y2 + $g)); }
sub max { $_[0] > $_[1] ? $_[0] : $_[1] } sub min { $_[0] < $_[1] ? $_[0] : $_[1] }
my ($x1, $y1, $x2, $y2) = split /,/, $box;
my ($gx1, $gy1, $gx2, $gy2) = clamp($x1, $y1, $x2, $y2, 10);
my %d = (a => 0, c => 0, b => 0);
for my $y ($gy1 .. $gy2) { for my $x ($gx1 .. $gx2) {
  $d{a}++ if luma($A, $x, $y) < 90; $d{c}++ if luma($C, $x, $y) < 90; $d{b}++ if luma($B, $x, $y) < 90; } }
my ($ox1, $oy1, $ox2, $oy2) = clamp($x1, $y1, $x2, $y2, 14);
my ($in, $out) = (0, 0);
for my $y ($oy1 .. $oy2) { for my $x ($ox1 .. $ox2) {
  next unless luma($A, $x, $y) < 90 && luma($C, $x, $y) >= 90;
  if ($x >= $x1 && $x <= $x2 && $y >= $y1 && $y <= $y2) { $in++ } else { $out++ } } }
my $per = 2 * (($x2 - $x1) + ($y2 - $y1));
my $tint = '';
if ($tbox) { my ($t1, $u1, $t2, $u2) = split /,/, $tbox; my ($sa, $sc, $n) = (0, 0, 0);
  for my $y ($u1 + 6 .. $u2 - 6) { for my $x ($t1 + 6 .. $t2 - 6) { $sa += luma($A, $x, $y); $sc += luma($C, $x, $y); $n++ } }
  $tint = $n ? sprintf(' tint=%.1f', ($sa - $sc) / $n) : ' tint=?'; }
printf "ring=%d back=%d perim=%d in=%d out=%d%s\n", $d{a} - $d{c}, $d{b} - $d{c}, $per, $in, $out, $tint;
exit 0;
