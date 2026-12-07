#!/usr/bin/env perl
# sb_read.pl <raw screencap> [png out]: the status bar's background and its
# icons, from an `adb shell screencap` raw file (a 12- or 16-byte header, then
# RGBA). Prints "bg=<cream|ink|other>(<luma>) icons=<dark|white|none>(<n>)":
# the background sampled at the bar's centre, away from the icons; the icons
# as the pixels in the clock's region (x 30..330, y 20..110) at least 60 luma
# from that background, dark or white by their side of it. "none" means no
# icon pixel stands out: icons that don't read on what's under them.
# flat=yes when three points of the page match the bar's background (the
# launch screen is one colour; the launcher's wallpaper isn't).
# With a second argument, also writes the frame as a PNG (for a look).
use strict;
use warnings;
use Compress::Zlib;

my ($path, $png) = @ARGV;
my $d = do { local $/; open(my $f, '<:raw', $path) or do { print "unread\n"; exit 2 }; <$f> };
length($d) > 16 or do { print "unread\n"; exit 2 };
my ($w, $h) = unpack('V V', substr($d, 0, 8));
my $head = length($d) - $w * $h * 4;
($w > 0 && $h > 0 && $head >= 8 && $head <= 32) or do { print "unread (w $w h $h head $head)\n"; exit 2 };
sub luma { my ($x, $y) = @_; my ($r, $g, $b) = unpack('C3', substr($d, $head + ($y * $w + $x) * 4, 3)); return 0.299 * $r + 0.587 * $g + 0.114 * $b; }
my $sx = int($w / 2); my $sy = int(64 * $h / 2400);
my $bg = 0; $bg += luma($sx + $_ * 6, $sy) for (-2 .. 2); $bg /= 5;
my $bgc = $bg > 200 ? 'cream' : $bg < 90 ? 'ink' : 'other';
my ($dark, $white) = (0, 0);
my ($x1, $x2, $y1, $y2) = (int(30 * $w / 1080), int(330 * $w / 1080), int(20 * $h / 2400), int(110 * $h / 2400));
for my $y ($y1 .. $y2) { for my $x ($x1 .. $x2) { my $l = luma($x, $y); if ($l < $bg - 60) { $dark++ } elsif ($l > $bg + 60) { $white++ } } }
my @pg = map { luma(int($_->[0] * $w), int($_->[1] * $h)) } ([0.5, 0.125], [0.15, 0.7], [0.85, 0.3]);
my $flat = (grep { abs($_ - $bg) > 8 } @pg) ? "no" : "yes";   # the launch screen is one flat colour; the launcher's wallpaper isn't
my $ic = ($dark > 50 && $dark >= $white) ? 'dark' : ($white > 50) ? 'white' : 'none';
printf "bg=%s(%d) icons=%s(%d) flat=%s\n", $bgc, $bg, $ic, $ic eq 'dark' ? $dark : $white, $flat;
if ($png) {
  my $raw = '';
  for my $y (0 .. $h - 1) { $raw .= "\0" . substr($d, $head + $y * $w * 4, $w * 4); }
  my $chunk = sub { my ($t, $c) = @_; return pack('N', length $c) . $t . $c . pack('N', crc32($t . $c)); };
  open(my $o, '>:raw', $png) or exit 0;
  print $o "\x89PNG\r\n\x1a\n", $chunk->('IHDR', pack('N N C C C C C', $w, $h, 8, 6, 0, 0, 0)), $chunk->('IDAT', compress($raw, 6)), $chunk->('IEND', '');
  close $o;
}
exit 0;
