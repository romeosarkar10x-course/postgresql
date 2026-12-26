/* libpq 17 doesn't decode startup or trace the separate cancellation socket.
 * Observe the two short untyped writes and the first server handshake only.
 * The lab uses a Unix socket without TLS. Never print keys or SASL data. */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

static unsigned char incoming[16384];
static size_t used;
static int startup = 1, sent, canceled;

static unsigned word(const void *p)
{
    uint32_t n;
    memcpy(&n, p, 4);
    return ntohl(n);
}

ssize_t __real_send(int, const void *, size_t, int);
ssize_t __real_recv(int, void *, size_t, int);

ssize_t __wrap_send(int fd, const void *p, size_t len, int flags)
{
    ssize_t n = __real_send(fd, p, len, flags);
    if (n >= 8 && word(p) == (unsigned)n) {
        unsigned code = word((const char *)p + 4);
        if (startup && (code >> 16) == 3) sent = 1;
        if (code == 80877102) canceled = 1;
    }
    return n;
}

ssize_t __wrap_recv(int fd, void *p, size_t len, int flags)
{
    ssize_t n = __real_recv(fd, p, len, flags);
    if (startup && n > 0) {
        if ((size_t)n > sizeof incoming - used) exit(1);
        memcpy(incoming + used, p, n);
        used += n;
    }
    return n;
}

void check_startup(void)
{
    static const unsigned expected[] = {10, 11, 12, 0};
    size_t auth = 0;
    int key = 0, ready = 0;
    startup = 0;
    if (!sent) exit(1);
    puts("F StartupMessage");
    for (size_t i = 0; i < used; ) {
        if (used - i < 5) exit(1);
        unsigned len = word(incoming + i + 1);
        if (len < 4 || len >= used - i) exit(1);
        switch (incoming[i]) {
        case 'R':
            if (len < 8 || auth >= 4 || word(incoming + i + 5) != expected[auth]) exit(1);
            printf("B Authentication %u\n", expected[auth++]);
            break;
        case 'K': key = 1; puts("B BackendKeyData [redacted]"); break;
        case 'Z': ready = 1; puts("B ReadyForQuery"); break;
        }
        i += len + 1;
    }
    memset(incoming, 0, sizeof incoming);
    if (auth != 4 || !key || !ready) exit(1);
}

void check_cancel(void)
{
    if (!canceled) exit(1);
    puts("F CancelRequest [redacted]");
}
