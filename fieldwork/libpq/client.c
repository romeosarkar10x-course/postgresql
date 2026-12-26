#include <arpa/inet.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <libpq-fe.h>
#include <libpq/libpq-fs.h>

void check_startup(void);
void check_cancel(void);

#define CHECK(expr) do { if (!(expr)) { \
    fprintf(stderr, "Failed at line %d: %s\n", __LINE__, #expr); exit(1); \
} } while (0)

static void status(PGresult *r, ExecStatusType expected)
{
    CHECK(r && PQresultStatus(r) == expected);
    PQclear(r);
}

static void command(PGconn *c, const char *sql)
{
    status(PQexec(c, sql), PGRES_COMMAND_OK);
}

static void failure(PGresult *r, const char *code)
{
    CHECK(r && PQresultStatus(r) == PGRES_FATAL_ERROR);
    const char *state = PQresultErrorField(r, PG_DIAG_SQLSTATE);
    CHECK(state && !strcmp(state, code));
    printf("SQLSTATE %s\n", state);
    PQclear(r);
}

static void scalar(PGresult *r, const char *expected)
{
    CHECK(r && PQresultStatus(r) == PGRES_TUPLES_OK && PQntuples(r) == 1);
    CHECK(!PQgetisnull(r, 0, 0) && !strcmp(PQgetvalue(r, 0, 0), expected));
    PQclear(r);
}

static const char lookup[] = "SELECT units FROM tickets WHERE id=$1";

static void blocking(PGconn *c, const char *id, const char *units)
{
    scalar(PQexec(c, "SELECT 42"), "42");
    scalar(PQexecParams(c, lookup, 1, NULL, &id, NULL, NULL, 0), units);
    uint32_t key = htonl(atoi(id)), value;
    const char *bytes = (const char *)&key;
    int len = 4, binary = 1;
    PGresult *r = PQexecParams(c, lookup, 1, NULL, &bytes, &len, &binary, binary);
    CHECK(r && PQresultStatus(r) == PGRES_TUPLES_OK && PQntuples(r) == 1);
    CHECK(PQfformat(r, 0) == 1 && PQftype(r, 0) == 23 && PQgetlength(r, 0, 0) == 4);
    memcpy(&value, PQgetvalue(r, 0, 0), 4);
    CHECK((int32_t)ntohl(value) == atoi(units));
    PQclear(r);
    printf("blocking text=binary %s\n", units);
}

static void wait_socket(PGconn *c, short events)
{
    struct pollfd fd = {PQsocket(c), events, 0};
    CHECK(poll(&fd, 1, 5000) == 1);
    if (fd.revents & POLLIN) CHECK(PQconsumeInput(c));
    CHECK(fd.revents & events);
}

static void flush(PGconn *c)
{
    int rc;
    while ((rc = PQflush(c)) == 1) wait_socket(c, POLLIN | POLLOUT);
    CHECK(rc == 0);
}

static PGresult *next(PGconn *c)
{
    while (PQisBusy(c)) wait_socket(c, POLLIN);
    return PQgetResult(c);
}

static void asynchronous(PGconn *c, const char *id, const char *units)
{
    PGconn *observer = PQconnectdb("");
    CHECK(PQstatus(observer) == CONNECTION_OK);
    CHECK(PQsetnonblocking(c, 1) == 0);
    CHECK(PQsendQuery(c, "SELECT pg_sleep(30)"));
    flush(c);
    char query[180];
    snprintf(query, sizeof query, "SELECT EXISTS (SELECT FROM pg_stat_activity "
             "WHERE pid=%d AND wait_event='PgSleep')", PQbackendPID(c));
    for (int i = 0; ; ++i) {
        PGresult *r = PQexec(observer, query);
        CHECK(i < 200 && PQresultStatus(r) == PGRES_TUPLES_OK);
        int sleeping = *PQgetvalue(r, 0, 0) == 't';
        PQclear(r);
        if (sleeping) break;
        usleep(10000);
    }
    PQfinish(observer);
    PGcancelConn *cancel = PQcancelCreate(c);
    CHECK(cancel && PQcancelBlocking(cancel));
    PQcancelFinish(cancel);
    check_cancel();
    failure(next(c), "57014");
    CHECK(!next(c));
    CHECK(PQsendQueryParams(c, lookup, 1, NULL, &id, NULL, NULL, 0));
    flush(c);
    scalar(next(c), units);
    CHECK(!next(c));
    printf("async recovered %s\n", units);
}

static void pipeline(PGconn *c, const char *id, const char *units)
{
    CHECK(PQenterPipelineMode(c));
    const char *batch[] = {"INSERT INTO effects VALUES(1)", "SELECT 1/0",
                           "INSERT INTO effects VALUES(2)"};
    for (int i = 0; i < 3; ++i)
        CHECK(PQsendQueryParams(c, batch[i], 0, NULL, NULL, NULL, NULL, 0));
    CHECK(PQpipelineSync(c));
    CHECK(PQsendQueryParams(c, lookup, 1, NULL, &id, NULL, NULL, 0));
    CHECK(PQpipelineSync(c));
    flush(c);
    status(next(c), PGRES_COMMAND_OK);
    CHECK(!next(c));
    failure(next(c), "22012");
    CHECK(!next(c));
    status(next(c), PGRES_PIPELINE_ABORTED);
    CHECK(!next(c));
    status(next(c), PGRES_PIPELINE_SYNC);
    scalar(next(c), units);
    CHECK(!next(c));
    status(next(c), PGRES_PIPELINE_SYNC);
    CHECK(PQexitPipelineMode(c));
    CHECK(PQsetnonblocking(c, 0) == 0);
    scalar(PQexec(c, "SELECT count(*) FROM effects"), "0");
    printf("pipeline rolled back, skipped, recovered %s\n", units);
}

static void copy_rows(PGconn *c)
{
    status(PQexec(c, "COPY effects FROM STDIN"), PGRES_COPY_IN);
    /* 17 omits payloads but reports a spurious trace length mismatch. */
    PQuntrace(c);
    CHECK(PQputCopyData(c, "7\n8\n", 4) == 1);
    puts("F CopyData 4 bytes (API)");
    PQtrace(c, stdout);
    PQsetTraceFlags(c, PQTRACE_SUPPRESS_TIMESTAMPS);
    CHECK(PQputCopyEnd(c, NULL) == 1);
    status(PQgetResult(c), PGRES_COMMAND_OK);
    CHECK(!PQgetResult(c));
    status(PQexec(c, "COPY (SELECT * FROM effects ORDER BY id) TO STDOUT"), PGRES_COPY_OUT);
    char *row;
    for (int i = 7; i <= 8; ++i) {
        CHECK(PQgetCopyData(c, &row, 0) == 2);
        puts("B CopyData 2 bytes (API)");
        CHECK(row[0] == '0' + i && row[1] == '\n');
        PQfreemem(row);
    }
    CHECK(PQgetCopyData(c, &row, 0) == -1);
    status(PQgetResult(c), PGRES_COMMAND_OK);
    CHECK(!PQgetResult(c));
    puts("COPY round trip 7 8");
}

static void objects(PGconn *c, int size)
{
    command(c, "BEGIN");
    Oid oid = lo_create(c, InvalidOid);
    CHECK(oid != InvalidOid);
    int fd = lo_open(c, oid, INV_WRITE);
    CHECK(fd >= 0);
    char block[4096], sql[256];
    for (int pos = 0; pos < size; ) {
        int n = size - pos < 4096 ? size - pos : 4096;
        for (int i = 0; i < n; ++i) block[i] = (pos + i) % 251;
        CHECK(lo_write(c, fd, block, n) == n);
        pos += n;
    }
    CHECK(lo_close(c, fd) == 0);
    snprintf(sql, sizeof sql, "INSERT INTO attachments VALUES (%u)", oid);
    command(c, sql);
    command(c, "COMMIT");
    command(c, "BEGIN");
    fd = lo_open(c, oid, INV_WRITE);
    CHECK(fd >= 0 && lo_write(c, fd, "bad", 3) == 3);
    command(c, "ROLLBACK");

    command(c, "SET ROLE reader");
    snprintf(sql, sizeof sql, "SELECT lo_get(%u,0,1)", oid);
    failure(PQexec(c, sql), "42501");
    command(c, "RESET ROLE");
    snprintf(sql, sizeof sql, "GRANT SELECT ON LARGE OBJECT %u TO reader", oid);
    command(c, sql);
    command(c, "SET ROLE reader");
    command(c, "BEGIN");
    fd = lo_open(c, oid, INV_READ);
    CHECK(fd >= 0);
    int pos = 0, n;
    while ((n = lo_read(c, fd, block, sizeof block)) > 0)
        for (int i = 0; i < n; ++i) CHECK((unsigned char)block[i] == pos++ % 251);
    CHECK(n == 0 && pos == size && lo_close(c, fd) == 0);
    command(c, "COMMIT");
    printf("reader verified %d bytes after rollback\n", size);
}

int main(int argc, char **argv)
{
    CHECK(argc == 4);
    PGconn *c = PQconnectdb("");
    CHECK(PQstatus(c) == CONNECTION_OK && PQlibVersion() == PQserverVersion(c));
    check_startup();
    PQtrace(c, stdout);
    PQsetTraceFlags(c, PQTRACE_SUPPRESS_TIMESTAMPS);
    blocking(c, argv[1], argv[2]);
    asynchronous(c, argv[1], argv[2]);
    pipeline(c, argv[1], argv[2]);
    copy_rows(c);
    PQuntrace(c);
    objects(c, atoi(argv[3]));
    PQfinish(c);
    return 0;
}
