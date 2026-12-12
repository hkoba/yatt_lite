#!/usr/bin/env perl
# -*- mode: perl; coding: utf-8 -*-
#
# (Compatibility option) compat_my_bareword の warn / CODE モード (GH-318)
#
#  <yatt:my x=foo> の bareword を旧来どおり文字列として扱いつつ、
#  行番号付きの警告を出す。CODE なら警告 (Error object) を closure に渡す。
#  (allow と新規則のテストは t/xhf/lite/3-my*.xhf)
#
#----------------------------------------
use strict;
use warnings qw(FATAL all NONFATAL misc);
use FindBin; BEGIN { do(($FindBin::Bin =~ m{(.*)}s)[0] . "/t_lib.pl") }
#----------------------------------------

use Test::More;
use File::Temp qw/tempdir/;

use YATT::t::t_preload; # To make Devel::Cover happy.
use YATT::Lite::WebMVC0::SiteApp;
use YATT::Lite::Util::File qw/mkfile_may_wait/;

my $tempdir = tempdir(CLEANUP => 1);
END {chdir "/"}
my $testno = 0;

my $make_app = sub {
  my ($opts, %files) = @_;
  my $app_root = "$tempdir/t" . ++$testno;
  my $docroot = "$app_root/docs";
  YATT::Lite::Util::File->mkfile_may_wait(
    map {("$docroot/$_" => $files{$_})} keys %files
  );
  YATT::Lite::WebMVC0::SiteApp->new(
    app_ns => "TestMyBareword$testno",
    app_root => $app_root,
    doc_root => $docroot,
    @$opts,
  );
};

my %files = (
  'index.yatt' => <<'END',
<!yatt:args foo="?FOO">
<h2>title</h2>
<yatt:my x=foo
   y="quoted"
   z=x/>
<yatt:block b=foo>[&yatt:x;|&yatt:y;|&yatt:z;|&yatt:b;]</yatt:block>
END
);

my $expect = "<h2>title</h2>\n[foo|quoted|x|foo]\n";

{
  my $site = $make_app->([compat_my_bareword => 'warn'], %files);

  my @warnings;
  my $got = do {
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    eval {$site->render("index")} // "ERROR: $@";
  };

  is $got, $expect, "warn: bareword is still a string";

  is scalar(@warnings), 3, "warn: one warning for each bareword"
    or diag explain \@warnings;

  like $warnings[0]
    , qr{^Bareword value 'foo' for <yatt:my x=foo> is treated as a string \(compat_my_bareword\)\. Quote it like x="foo" at file \S*index\.yatt line 3\n\z}
    , "warn: message, file and line";

  like $warnings[1], qr{^Bareword value 'x' for <yatt:my z=x> .* line 5\n\z}
    , "warn: line number of the attribute in a multiline element";

  like $warnings[2], qr{^Bareword value 'foo' for <yatt:block b=foo> .* line 6\n\z}
    , "warn: yatt:block too";
}

{
  my @got;
  my $site = $make_app->([compat_my_bareword => sub { push @got, @_ }]
                         , %files);

  my @warnings;
  my $got = do {
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    eval {$site->render("index")} // "ERROR: $@";
  };

  is $got, $expect, "CODE: bareword is still a string";

  is_deeply \@warnings, [], "CODE: nothing is warned";

  is scalar(@got), 3, "CODE: closure is called for each bareword";

  my $err = $got[0];
  isa_ok $err, 'YATT::Lite::Error', "CODE: argument";
  like $err->{tmpl_file}, qr{index\.yatt\z}, "CODE: tmpl_file";
  is $err->{tmpl_line}, 3, "CODE: tmpl_line";
  like $err->reason, qr{^Bareword value 'foo' for <yatt:my x=foo> is treated as a string}
    , "CODE: reason";
  is_deeply [map {$_->{tmpl_line}} @got], [3, 5, 6], "CODE: all lines";
}

{
  my $site = $make_app->([compat_my_bareword => sub { die $_[0] }], %files);

  my $got = eval {$site->render("index")} // "ERROR: $@";

  like $got, qr{^ERROR: Bareword value 'foo' for <yatt:my x=foo> .* at file \S*index\.yatt line 3}s
    , "CODE: closure can promote the warning to an error";
}

{
  my $got = eval {
    my $site = $make_app->([compat_my_bareword => 'yes'], %files);
    $site->render("index");
  } // "ERROR: $@";

  like $got, qr{^ERROR: Invalid value for compat_my_bareword}
    , "invalid value is rejected";
}

done_testing();
