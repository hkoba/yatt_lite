#!/usr/bin/perl -T
# -*- mode: perl; coding: utf-8 -*-
#----------------------------------------
# Taint mode: what YATT::Lite trusts and what it does not.
# (See "TAINT MODE" in YATT::Lite::Factory pod)
#
# The -T on the first line makes this test always run under taint mode,
# even in normal `prove` (which honors it).
#
# yath (Test2::Harness) honors it too, but its stream formatter dies with
# "Insecure dependency in open" under -T. So tell it to use TAP for this test:
# HARNESS-NO-STREAM
#----------------------------------------
use strict;
use warnings qw(FATAL all NONFATAL misc);
use FindBin; BEGIN { do(($FindBin::Bin =~ m{(.*)}s)[0] . "/t_lib.pl") }
#----------------------------------------

use Test::More;
use File::Temp qw(tempdir);
use Scalar::Util qw(tainted);

BEGIN {
  foreach my $req (qw(Plack HTTP::Request::Common HTTP::Message::PSGI)) {
    unless (eval qq{require $req}) {
      plan skip_all => "$req is not installed."; exit;
    }
    $req->import;
  }
  unless (${^TAINT}) {
    plan skip_all => "Not in taint mode (run with perl -T or prove)"; exit;
  }
}

use YATT::t::t_preload; # To make Devel::Cover happy.
use YATT::Lite::Util qw(untaint_any catch);
use YATT::Lite::Util::File qw(mkfile_may_wait);

# $0 is tainted under -T and nobody untaints it.
my $TAINT = substr($0, 0, 0);
sub taint { $_[0] . $TAINT }

ok tainted(taint("foo")), "sanity: taint() makes tainted string";

# All request-derived strings in a PSGI env are tainted, like a real
# server under -T would give.
sub tainted_env {
  my ($req) = @_;
  my $env = req_to_psgi($req);
  foreach my $key (keys %$env) {
    next if not defined $env->{$key} or ref $env->{$key};
    next if $key =~ /^psgix?\./;
    $env->{$key} = taint($env->{$key});
  }
  $env;
}

my $TMP = untaint_any(tempdir(CLEANUP => $ENV{NO_CLEANUP} ? 0 : 1));
END {
  chdir('/');
}

#========================================
# Fixture
#========================================

my $app = "$TMP/app";

MY->mkfile_may_wait
  ("$app/public/index.yatt", <<'END'
<!yatt:args x>
<h2>&yatt:x;</h2>
x=&yatt:is_tainted(:x);
param=&yatt:is_tainted(:param(x));
cookie=&yatt:is_tainted(:cookie_value(c));
cookies_in=&yatt:is_tainted(:cookies_in_value(c));
nested=&yatt:nested_tainted();
path_info=&yatt:is_tainted(:prop(path_info));

<!yatt:page detail="/detail/:id">
id=&yatt:id;
tainted=&yatt:is_tainted(:id);
subpath=&yatt:is_tainted(:prop(subpath));

<!yatt:page typed="/typed/:id:name/{num:digit}/{ym:[0-9]{4}-[0-9]{2}}">
id=&yatt:is_tainted(:id);
num=&yatt:is_tainted(:num);
ym=&yatt:is_tainted(:ym);

<!yatt:page loose="/loose/{a}/{b:nonempty}/{c:any}">
a=&yatt:is_tainted(:a);
b=&yatt:is_tainted(:b);
c=&yatt:is_tainted(:c);

<!yatt:page mixed="/mixed/:a/{b:digit}">
a=&yatt:is_tainted(:a);
b=&yatt:is_tainted(:b);
END

   , "$app/public/write.ydo", <<'END'
sub {
  my ($this, $CON) = @_;
  my $fn = $CON->param('fn');
  open my $fh, '>', $fn or die "Can't open $fn: $!";
  print $CON "written";
}
END

   , "$TMP/outside/foo.yatt", <<'END'
<h2>outside</h2>
END

   , "$TMP/outside2/foo.yatt", <<'END'
<h2>outside2</h2>
END
  );

{
  package TestTaintApp;
  use YATT::Lite::WebMVC0::SiteApp -as_base;
  use YATT::Lite qw/Entity *CON/;
  Entity is_tainted => sub {
    my ($this, $value) = @_;
    Scalar::Util::tainted($value) ? 'tainted' : 'clean';
  };
  Entity prop => sub {
    my ($this, $name) = @_;
    $CON->cget($name);
  };
  Entity cookie_value => sub {
    my ($this, $name) = @_;
    my $cgi = $CON->cget('cgi') or return undef;
    $cgi->cookies->{$name};
  };
  Entity cookies_in_value => sub {
    my ($this, $name) = @_;
    $CON->cget('env') or return undef;
    $CON->cookies_in->{$name};
  };
  Entity nested_tainted => sub {
    my ($this) = @_;
    $CON->cget('cgi') or return '';
    my $n = $CON->param('n') or return '';
    join ",", map {Scalar::Util::tainted($_) ? 'tainted' : 'clean'}
      $n->{a}, $n->{b}[0];
  };
}

sub request {
  my ($site, $req) = @_;
  my $res;
  my $error = catch {
    $res = HTTP::Response->from_psgi($site->to_app->(tainted_env($req)));
  };
  $error ? (500, "DIED: $error") : ($res->code, $res->content);
}

#========================================
# Trusted: paths configured by the app owner
#========================================

my $site = do {
  my $site;
  is catch {
    $site = TestTaintApp->new
      (app_ns => 'TestTaintApp1'
       # Even when tainted (typically made from $FindBin::Bin)
       , app_root => taint($app)
       , doc_root => taint("$app/public"));
  }, '', "tainted app_root and doc_root are accepted (owner config)";
  $site;
};

ok !tainted($site->cget('app_root')), "app_root is untainted";
ok !tainted($site->cget('doc_root')), "doc_root is untainted";

#========================================
# Requests with tainted env are served
#========================================

{
  my ($code, $body) = request($site, GET "/?x=<b>hello</b>");
  is $code, 200, "GET with tainted env: 200";
  like $body, qr{<h2>&lt;b&gt;hello&lt;/b&gt;</h2>}
    , "GET with tainted env: parameter is rendered (escaped)";
  like $body, qr{^path_info=tainted$}m
    , "path_info is kept tainted";
}

{
  my ($code, $body) = request($site, POST "/", [x => "posted"]);
  is $code, 200, "POST with tainted env: 200";
  like $body, qr{<h2>posted</h2>}, "POST with tainted env: body";
}

{
  my ($code, $body) = request($site, GET "/detail/foo123");
  is $code, 200, "subroute with tainted env: 200";
  like $body, qr{^id=foo123$}m, "subroute with tainted env: body";
  like $body, qr{^subpath=tainted$}m, "subpath is kept tainted";
}

{
  my ($code) = request($site, GET "/../../etc/passwd");
  isnt $code, 200, "path traversal is rejected";
}

#========================================
# Untrusted: values from the request must stay tainted
#========================================

{
  my $params = YATT::Lite::Util::parse_nested_query
    (taint("x=hello&y[]=%41&y[]=b"), 'utf-8');
  ok tainted($params->{x}), "parse_nested_query: scalar value is kept tainted";
  ok tainted($params->{y}[0]), "parse_nested_query: array value is kept tainted";
}

# XS parsers under Plack::Request (WWW::Form::UrlEncoded, Cookie::Baker)
# return untainted values even from a tainted env. So YATT::Lite marks
# them tainted again (YATT::Lite::WebMVC0::Request).
{
  my ($code, $body) = request($site, GET "/?x=hello", Cookie => "c=value");
  like $body, qr{^x=tainted$}m, "argument from query parameter is tainted";
  like $body, qr{^param=tainted$}m, "\$CON->param() of query is tainted";
  like $body, qr{^cookie=tainted$}m, "cookie value (Plack::Request) is tainted";
  like $body, qr{^cookies_in=tainted$}m, "cookie value (cookies_in) is tainted";

  ($code, $body) = request($site, POST "/", [x => "posted"]);
  like $body, qr{^x=tainted$}m, "argument from urlencoded body is tainted";
  like $body, qr{^param=tainted$}m, "\$CON->param() of urlencoded body is tainted";

  ($code, $body) = request($site, POST "/", Content_Type => 'form-data'
                           , Content => [x => "posted"]);
  like $body, qr{^x=tainted$}m, "argument from multipart body is tainted";

  ($code, $body) = request($site, GET "/?x=hello&n[a]=1&n[b][]=2");
  like $body, qr{^nested=tainted,tainted$}m, "nested parameters are tainted";

  my $evil = "$TMP/evil.txt";
  ($code, $body) = request($site, GET "/write.ydo?fn=$evil");
  ok !-e $evil, "a file named by a request parameter is not written";
  like $body, qr{Insecure dependency}, "... and it is reported as insecure";
  unlink $evil if -e $evil;
}

# Subroute arguments are regexp captures of (tainted) subpath.
# An argument without type nor pattern (matches [^/]+) is not validated
# at all, so it is kept tainted. An argument with type or pattern is
# validated by the template author, so it is clean.
{
  my ($code, $body) = request($site, GET "/detail/foo123");
  like $body, qr{^tainted=tainted$}m, "subroute :var is tainted";

  ($code, $body) = request($site, GET "/typed/foo/123/2026-12");
  is $code, 200, "typed subroute: 200";
  like $body, qr{^id=clean$}m, "subroute :var:name is clean";
  like $body, qr{^num=clean$}m, "subroute {var:digit} is clean";
  like $body, qr{^ym=clean$}m, "subroute {var:REGEXP} is clean";

  ($code, $body) = request($site, GET "/loose/x/y/z");
  is $code, 200, "loose subroute: 200";
  like $body, qr{^a=tainted$}m, "subroute {var} is tainted";
  like $body, qr{^b=tainted$}m, "subroute {var:nonempty} is tainted";
  like $body, qr{^c=tainted$}m, "subroute {var:any} is tainted";

  ($code, $body) = request($site, GET "/mixed/x/12");
  like $body, qr{^a=tainted$}m, "mixed subroute: :var is tainted";
  like $body, qr{^b=clean$}m, "mixed subroute: {var:digit} is clean";
}

#========================================
# Untrusted: a tainted filename can not bring in a new template directory
# (It can only select a template in already trusted directories)
#========================================

{
  my $res;
  is catch {
    $res = $site->render_file(taint("$app/public/index.yatt"), {x => 'file'});
  }, '', "render_file: tainted filename under doc_root is accepted";
  is $res && $res->status, 200, "render_file: status";

  my $error = catch {
    $site->render_file(taint("$TMP/outside/foo.yatt"), {});
  };
  like $error, qr{Insecure dependency|tainted}
    , "render_file: tainted filename outside doc_root is rejected";

  is catch {
    $res = $site->render_file("$TMP/outside2/foo.yatt", {});
  }, '', "render_file: untainted filename outside doc_root is accepted";
  like $res && $res->body, qr{<h2>outside2</h2>}, "render_file: body";
}

done_testing();
