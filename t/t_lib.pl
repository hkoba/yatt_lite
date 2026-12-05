use strict;
use warnings;
require Carp;
sub MY () {__PACKAGE__}
require List::MoreUtils;

# $_[0] should be $dist_root/t, which is normally $FindBin::Bin.

my $dir = do {
  my $d = $_[0] || $FindBin::Bin or die "bindir is empty!";
  $d //= $FindBin::Bin; # To suppress warning.
  MY->rel2abs(untaint_any($d));
};

if (not -e "$FindBin::Bin/t_lib.pl" and not defined $_[0]) {
  print STDERR "# Subdirectory tests should set \@_ to t_lib.pl\n";
  exit 1;
}

use File::Basename;
sub untaint_any {$_[0] =~ m{(.*)}s and $1}

#
# Under taint mode (perl -T, t/runtests.zsh -T), running a subprocess
# needs a clean environment and untainted $^X. The directory of $^X comes
# first in PATH so that
# `#!/usr/bin/env perl` scripts run under the perl which runs the tests.
# Note: $FindBin::Bin is intentionally left tainted. Tests must not hide
# the taint of paths which real apps (app.psgi) would pass to YATT::Lite.
#
# Perl refuses to run a subprocess when PATH has a directory which is
# writable by group or others ("Insecure directory in $ENV{PATH}"), and
# perl itself may be installed in such a directory (ex. tool cache of CI
# runners). So such directories are dropped. Then `env perl` may not find
# the perl which runs the tests, so tests must run scripts as
# `$^X script` rather than relying on their #! line.
#
if (${^TAINT}) {
  my %dup;
  $ENV{PATH} = join ":", grep {
    -d $_ and not $dup{$_}++ and not ((stat(_))[2] & 022)
  } dirname(untaint_any($^X)), qw(/usr/local/bin /usr/bin /bin);
  $^X = untaint_any($^X);
  delete @ENV{qw(IFS CDPATH ENV BASH_ENV)};
}
use base qw/File::Spec/;

my (@libdir);

#
# When the checkout itself is a directory named YATT (with this t/
# directly in it), its parent is a library root for YATT::Lite. A YATT
# directory further up is a different checkout: e.g. `./Build disttest`
# unpacks YATT-Lite-X.Y/ inside the checkout, and mixing that outer
# YATT::Lite into the dist's tests is exactly what GH-301 reports.
# blib/lib and the @INC hook below cover the dist case.
#
my @d;
foreach my $seg (MY->splitdir($dir)) {
  # Collapse "." and ".." lexically (callers pass things like
  # "$FindBin::Bin/../../../../t"); no realpath, symlinks stay as spelled.
  if ($seg eq '.') { next }
  elsif ($seg eq '..' and @d > 1 and $d[-1] ne '..') { pop @d }
  else { push @d, $seg }
}
my $p = List::MoreUtils::last_index(sub {$_ eq 'YATT'}, @d);
if ($p >= 0 and $p < $#d and $d[$p+1] eq 't') {
  my @outer_dir = @d[0 .. ($p-1)];
  push @libdir, MY->catdir(@outer_dir);
  if ($outer_dir[-1] eq 'lib'
      and -d (my $local_lib = MY->catdir(@outer_dir[0..$#outer_dir-1], qw(local lib perl5)))) {
    push @libdir, $local_lib;
  }
}

if (-d (my $d = "$dir/../blib/lib")."/YATT") {
  push @libdir, $d;
}

my $hook = sub {
  my ($this, $orig_modfn) = @_;
  return unless (my $modfn = $orig_modfn) =~ s!^YATT/!!;
  Carp::cluck("orig_modfn=$orig_modfn, dir=$dir, modfn=$modfn\n") if $ENV{DEBUG_INC};
  return unless -r (my $realfn = "$dir/../$modfn");
  warn "=> found $realfn" if $ENV{DEBUG_INC};
  open my $fh, '<', $realfn or die "Can't open $realfn:$!";
  $fh;
};

unshift @INC, $hook;

my $ins = $INC[$#INC] eq "." ? $#INC : @INC;
splice @INC, $ins, 0, $hook, $hook;
# XXX: Why I need to put this into @INC-hook 3times?!

require lib;

if (@libdir) {
  import lib @libdir;

  print STDERR join("\n", @libdir), "\n" if $ENV{DEBUG_INC};
}

# Should returns $dist_root

return "$dir/..";
