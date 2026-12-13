#!/usr/bin/env perl
# タグや entity の直後の改行の扱い (GH-326) を、従来の動作と新しい規則とで
# 見比べるための道具。
#
#   ./try.pl                       examples/*.yatt を全部
#   ./try.pl examples/09*.yatt     指定したファイルだけ
#   ./try.pl -s FILE               生成された perl コードも表示
#   ./try.pl FILE -- ARG...        index の引数 (位置引数) を渡す
#   ./try.pl --raw compat [-s] FILE   その動作の出力だけをそのまま出す (gui.tcl 用)
#   ./try.pl --also NAME=LIBDIR FILE  別の作業ツリーの YATT (LIBDIR/YATT) での
#                                     出力も並べる。変更案を試す時に
#
#   compat = 従来の動作 (compat_newline_cut => 1)
#   new    = 新しい規則 (既定)
use strict; use warnings;
use utf8;
use FindBin;
BEGIN {
  # YATT/samples/newline-lab に居る時は、この YATT を使う。
  # NEWLINE_LAB_LIB が有れば、そちらの YATT を使う (--also 用)。
  my @libdir = $ENV{NEWLINE_LAB_LIB} ? $ENV{NEWLINE_LAB_LIB}
    : do "$FindBin::Bin/../find_yatt_lib.pl";
  require lib; lib->import(@libdir) if @libdir;
}
use File::Basename;
use YATT::Lite;

binmode STDOUT, ':utf8';

my @MODES = (
  [compat => '従来の動作 (compat_newline_cut)', [compat_newline_cut => 1]],
  [new    => '新しい規則 (既定)', []],
);

my ($show_src, $raw, @also);
while (@ARGV and $ARGV[0] =~ /^-/) {
  my $o = shift;
  last if $o eq '--';
  if ($o eq '-s') { $show_src = 1 }
  elsif ($o eq '--raw') { $raw = shift }
  elsif ($o eq '--also') {
    my ($name, $libdir) = split /=/, shift, 2;
    utf8::decode($name);
    -d "$libdir/YATT" or die "--also: No YATT in $libdir\n";
    push @also, [$name, $libdir];
  }
  else { die "Unknown option $o\n" }
}
my (@files, @args);
while (@ARGV) {
  my $a = shift;
  if ($a eq '--') { @args = @ARGV; last }
  push @files, $a;
}
utf8::decode($_) for @args;
@files = sort glob("$FindBin::Bin/examples/*.yatt") unless @files;

sub read_template {
  my ($file) = @_;
  open my $fh, '<:utf8', $file or die "$file: $!\n";
  local $/; scalar <$fh>;
}

my $app_no = 0;
# => ($output, $generated_code)
sub render {
  my ($mode, $text) = @_;
  my ($name, $title, $opts) = @$mode;
  my $code = '';
  my $out = do {
    # debug_cgen は生成コードを STDERR に出すので、それを横取りする。
    open my $olderr, '>&', \*STDERR or die $!;
    close STDERR;
    open STDERR, '>:utf8', \$code or die $!;
    my $out = eval {
      my $yatt = YATT::Lite->new(
        app_ns => "NewlineLab" . ++$app_no,
        vfs => [data => {index => $text}],
        debug_cgen => 2,
        @$opts,
      );
      $yatt->render('index', [@args]);
    };
    my $err = $@;
    close STDERR;
    open STDERR, '>&', $olderr or die $!;
    defined $out ? $out : "ERROR: $err";
  };
  utf8::decode($code);
  ($out, $code);
}

# 別の作業ツリーの YATT で (既定の動作で) 実行した結果。
sub render_also {
  my ($libdir, $file) = @_;
  local $ENV{NEWLINE_LAB_LIB} = $libdir;
  my @res = map {
    my @opt = $_ ? '-s' : ();
    open my $ph, '-|', $^X, $0, '--raw', 'new', @opt, $file, '--', @args
      or die $!;
    binmode $ph, ':utf8';
    local $/; scalar <$ph>;
  } 0, 1;
  @res;
}

sub visible {
  my ($s) = @_;
  $s =~ s/\n/⏎\n/g;
  $s .= "(EOF)";
  join "", map {"    | $_\n"} split /\n/, $s, -1;
}

if ($raw) {
  my ($mode) = grep {$_->[0] eq $raw} @MODES
    or die "Unknown mode: $raw\n";
  my ($out, $code) = render($mode, read_template($files[0]));
  print $show_src ? $code : $out;
  exit;
}

for my $file (@files) {
  print "=" x 70, "\n", basename($file), "\n", "=" x 70, "\n";
  my $text = read_template($file);
  print "  template:\n", visible($text);
  my %out;
  for my $mode (@MODES) {
    my ($name, $title) = @$mode;
    ($out{$name}, my $code) = render($mode, $text);
    my $mark = $name eq 'compat' ? ''
      : $out{$name} eq $out{compat} ? '  (従来と同じ)' : '  ** 従来と違う **';
    print "  [$name] $title$mark\n";
    print visible($out{$name}) if $name eq 'compat' or $out{$name} ne $out{compat};
    print "  generated code:\n", map("    > $_\n", split /\n/, $code) if $show_src;
  }
  for my $also (@also) {
    my ($name, $libdir) = @$also;
    my ($out, $code) = render_also($libdir, $file);
    my $mark = $out eq $out{new} ? '  (new と同じ)' : '  ** new と違う **';
    print "  [$name] $libdir$mark\n";
    print visible($out) if $out ne $out{new};
    print "  generated code:\n", map("    > $_\n", split /\n/, $code) if $show_src;
  }
  print "\n";
}
