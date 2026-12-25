# One-shot synthetic endpoints for the network-free authentication lab.
use strict;
use warnings;
use IO::Socket::INET;

alarm 20;
my $mode = shift;
my $ldap = $mode eq 'ldap';
my $listener = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1',
    $ldap ? (LocalPort => 1389, Proto => 'tcp', Listen => 1, ReuseAddr => 1)
          : (LocalPort => 18120, Proto => 'udp'),
) or die "bind: $!";
$| = 1;
print "ready\n";

if (!$ldap) {
    # Observe the Access-Request, then deliberately send no response.
    defined $listener->recv(my $packet, 4096) or die "recv: $!";
    die "expected Access-Request" unless length($packet) >= 20 && ord($packet) == 1;
    print "RADIUS request observed\n";
    exit;
}

# Only short-form BER with one-byte message IDs and simple LDAPv3 binds.
sub field {
    my ($tag, $value) = @_;
    return pack('CC', $tag, length($value)) . $value;
}

sub receive {
    my ($client, $length) = @_;
    my $data = '';
    while (length($data) < $length) {
        $client->read($data, $length - length($data), length($data)) or die "short bind";
    }
    return $data;
}

for my $secret ($ENV{TEST_PASSWORD}, 'incorrect') {
    my $client = $listener->accept or die "accept: $!";
    my ($tag, $length) = unpack('CC', receive($client, 2));
    die "expected short LDAP message" unless $tag == 0x30 && $length < 128;
    my $message = receive($client, $length);
    my $id = substr($message, 0, 3);
    my $bind = field(2, chr(3)) . field(4, 'uid=directory') . field(0x80, $secret);
    die "unexpected simple bind" unless $id =~ /^\x02\x01/s && $message eq $id . field(0x60, $bind);
    my $code = $secret eq 'incorrect' ? 49 : 0;
    my $result = field(10, chr($code)) . field(4, '') . field(4, '');
    print $client field(0x30, $id . field(0x61, $result)) or die "reply: $!";
    print "LDAP result $code\n";
}
