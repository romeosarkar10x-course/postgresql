#include <stdio.h>
#include <string.h>
#include <libpq-fe.h>

static char *fixture;

static int
supply(PGauthData type, PGconn *conn, void *data)
{
    if (type != PQAUTHDATA_OAUTH_BEARER_TOKEN)
        return -1;
    ((PGoauthBearerRequest *) data)->token = fixture;
    return 1;
}

int
main(int argc, char **argv)
{
    PGconn *conn;
    int failed;

    if (argc == 1)
        fixture = "fixture-granted";
    else if (strcmp(argv[1], "denied") == 0)
        fixture = "fixture-denied";
    else if (strcmp(argv[1], "other") == 0)
        fixture = "fixture-other";
    else
        return 2;
    PQsetAuthDataHook(supply);
    conn = PQconnectdb("user=courier dbname=postgres oauth_issuer=https://fixture.invalid "
                       "oauth_client_id=lab require_auth=oauth");
    failed = PQstatus(conn) != CONNECTION_OK;
    if (failed)
        fputs(PQerrorMessage(conn), stderr);
    PQfinish(conn);
    return failed;
}
