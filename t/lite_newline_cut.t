#!/usr/bin/env perl
# -*- mode: perl; coding: utf-8 -*-
#
# (Compatibility option) compat_newline_cut が SiteApp から CGen まで届くこと (GH-326)
#
#  規則そのもののテストは t/xhf/lite/18-newline-after-tag*.xhf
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
    app_ns => "TestNewlineCut$testno",
    app_root => $app_root,
    doc_root => $docroot,
    @$opts,
  );
};

my %files = (
  # タグの後が text だけ
  'tag.yatt' => <<'END',
<yatt:if "1">
A
</yatt:if>
B
END
  # code 型 entity 呼び出しの後ろに、別の entity
  'entity.yatt' => <<'END',
<yatt:mail><:yatt:name>Taro</:yatt:name></yatt:mail>

<!yatt:widget mail name=code v="?v">
Dear &yatt:name();
Thanks, &yatt:v;.
END
);

{
  my $site = $make_app->([], %files);

  is eval {$site->render("tag")} // "ERROR: $@", "A\nB\n"
    , "default: newline after a tag is cut";

  is eval {$site->render("entity")} // "ERROR: $@", "Dear Taro\nThanks, v.\n\n"
    , "default: newline after an entity is kept";
}

{
  my $site = $make_app->([compat_newline_cut => 1], %files);

  is eval {$site->render("tag")} // "ERROR: $@", "A\n\nB\n"
    , "compat_newline_cut: newline after a tag is kept, if only text follows";

  is eval {$site->render("entity")} // "ERROR: $@", "Dear TaroThanks, v.\n\n"
    , "compat_newline_cut: newline after code type entity call is cut";
}

done_testing();
