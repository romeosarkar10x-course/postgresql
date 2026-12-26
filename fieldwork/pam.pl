# Only for the disposable container's ledger-pam service.
use strict;
use warnings;

alarm 5;
die unless $ENV{PAM_SERVICE} eq 'ledger-pam';
chdir '/tmp/ledger-pam' or die;
open my $events, '>>', 'events' or die;
sub decision {
    my ($result) = @_;
    print $events "$ENV{PAM_TYPE} $result\n" or die;
    exit($result eq 'allowed' ? 0 : 1);
}

open my $user, '<', 'role' or die;
decision('unknown') unless $ENV{PAM_USER} eq readline($user);
if ($ENV{PAM_TYPE} eq 'auth') {
    open my $store, '<', 'password' or decision('unavailable');
    my $token = <STDIN> // '';
    $token =~ s/\0\z//;
    decision($token eq readline($store) ? 'allowed' : 'denied');
}
if ($ENV{PAM_TYPE} eq 'account') {
    decision(-f 'active' ? 'allowed' : 'denied');
}
die "unexpected PAM phase";
