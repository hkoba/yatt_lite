package YATT::Lite::WebMVC0::SubRoutes;
use strict;
use warnings qw(FATAL all NONFATAL misc);
use Carp;

use YATT::Lite::Types ([Route =>
			-fields => [qw/_pattern_re
				       _unvalidated
				       name
				       pattern item params/]]);
use YATT::Lite::RegexpNames;

sub new {
  bless [], shift;
}

sub prepend {
  my $self = shift; unshift @$self, @_; $self;
}

sub append {
  my $self = shift; push @$self, @_; $self;
}

sub match {
  my $self = shift;
  foreach my Route $r (@$self) {
    my ($slash, @match) = $_[0] =~ $r->{_pattern_re}
      or next;
    if (${^TAINT} and my @unvalidated = @{$r->{_unvalidated}}) {
      # Regexp captures are untainted by perl. That is right for
      # arguments which have a type or a pattern (the template author
      # validates them by it). But an argument without them is not
      # validated at all, so make it inherit the taintedness of the subpath.
      # (See "TAINT MODE" in YATT::Lite::Factory)
      my $taint = substr($_[0], 0, 0);
      defined $_ and $_ .= $taint for @match[@unvalidated];
    }
    return ($r->{item} // $r->{name}, $r->{params}, \@match);
  }
  return;
}

sub create {
  my ($self, $spec, $item) = @_;
  my ($name, $pat) = ref $spec eq 'ARRAY' ? @$spec : (undef, $spec);
  my Route $r = $self->Route->new;
  $r->{name}    = $name;
  $r->{pattern} = $pat;
  $r->{item}    = $item;
  ($r->{_pattern_re}, $r->{params}, $r->{_unvalidated})
    = $self->parse_pattern_with_validity($pat);
  $r;
}

my %re_paren = qw!( (?: ) )?!;

# Types which accept (almost) anything, so can not be treated as validation.
sub is_validating_type {
  my ($self, $type) = @_;
  $type !~ /^(?:any|nonempty)\z/;
}

sub parse_pattern {
  my ($self, $pat) = @_;
  my ($re, $params) = $self->parse_pattern_with_validity($pat);
  ($re, @$params);
}

# Returns ($regexp, \@params, \@unvalidated).
# @unvalidated is a list of indices of params which have no validation.
sub parse_pattern_with_validity {
  my ($self, $pat) = @_;

  my (@pat, @params, @unvalidated);
  unless ($pat =~ m!^/!g) {
    croak "Unsupported url pattern! $pat";
  }

  my $last = 0;
  while ($pat =~ m!\G(?: ([^:{}()]+)             # $1 other text
		   |    (?<=/) \:(\w+(?:\:\w+)*) # $2 :var:type
		   | \{(\w+                      # $3 {var:...}
		       (?:
			 : (?: (?:\w+(?:\:\w+)*) #    :type
			 | (?: [^{}]+            #    regexp(other than {})
			   | (\{                 # $4 re-qualifier(nestable)
			       (?: (?> [^{}]+)
			       | (?-1)
			       )*
			       \})
			   )+
			 )
		       )?
		     )
		     \}
		   | ([()])                      # $5 (optional)
		   )
		  !xg) {
    if (not @pat) {
      push @pat, "(/)"; # To make sure first slash is captured.
    }
    if ($1) {
      push @pat, quotemeta($1);
    } elsif (my $var_type = $2 // $3) {
      my ($name, $type_or_pat) = split /:/, $var_type, 2;
      my $var = [$name];
      push @pat, do {
	unless ($type_or_pat) {
	  push @unvalidated, scalar @params;
	  q!([^/]+)!
	} elsif (my ($type) = $type_or_pat =~ /^(\w+)$/) {
	  my $sub = $self->can("re_$type")
	    or croak "Unknown pattern type: $type";
	  push @$var, $type;
	  push @unvalidated, scalar @params
	    unless $self->is_validating_type($type);
	  '('.$sub->($self, 1).')'; # partial pattern
	} else {
	  "($type_or_pat)";
	}
      };
      push @params, $var;
    } elsif ($5) {
      push @pat, $re_paren{$5};
    } else {
      last;
    }
  } continue {
    $last = pos($pat);
  }
  push @pat, quotemeta(substr($pat, $last)) if $last < length $pat;
  my $all = join "", @pat;

  (qr{^$all$}x, \@params, \@unvalidated);
}

1;
