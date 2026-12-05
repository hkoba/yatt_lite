package YATT::Lite::WebMVC0::Request;
use strict;
use warnings qw(FATAL all NONFATAL misc);

# Plack::Request, except that values taken from the request are kept
# tainted under perl -T.
#
# XS parsers used by Plack::Request (WWW::Form::UrlEncoded::XS,
# Cookie::Baker::XS) return untainted values even when the PSGI env is
# tainted. Since YATT::Lite is the one who calls Plack::Request->new,
# it marks them tainted again here.
#
# See "TAINT MODE" in YATT::Lite::Factory.

use parent qw(Plack::Request);

use Scalar::Util ();
use YATT::Lite::Util ();

# Nothing is overridden unless taint mode, so there is no cost for
# ordinary (non -T) applications.
if (${^TAINT}) {
  foreach my $meth (qw(query_parameters body_parameters parameters)) {
    my $super = Plack::Request->can($meth);
    my $sub = sub {
      my $self = shift;
      $self->_yatt_taint_hmv($meth, $super->($self, @_));
    };
    no strict 'refs';
    *{$meth} = $sub;
  }

  my $super = Plack::Request->can('cookies');
  my $sub = sub {
    my $self = shift;
    my $cookies = $super->($self, @_);
    foreach my $value (values %$cookies) {
      next if not defined $value or ref $value
        or Scalar::Util::tainted($value);
      $value = YATT::Lite::Util::taint_any($value);
    }
    $cookies;
  };
  no strict 'refs';
  *{'cookies'} = $sub;
}

# Plack::Request caches each Hash::MultiValue in env and callers may
# modify it (ex. $req->parameters->remove($key)). So this taints the
# cached object in place, only once for each object.
sub _yatt_taint_hmv {
  my ($self, $kind, $hmv) = @_;
  return $hmv unless defined $hmv;
  my $env = $self->env;
  my $addr = Scalar::Util::refaddr($hmv);
  return $hmv if ($env->{"yatt.request.tainted.$kind"} // 0) == $addr;
  my @flatten = $hmv->flatten;
  $hmv->clear;
  while (my ($key, $value) = splice @flatten, 0, 2) {
    # (Uploads are not in these parameters. Hash keys can't be tainted)
    $hmv->add($key, YATT::Lite::Util::taint_any($value));
  }
  $env->{"yatt.request.tainted.$kind"} = $addr;
  $hmv;
}

1;
