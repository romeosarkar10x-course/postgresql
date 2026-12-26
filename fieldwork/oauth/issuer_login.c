#include <stdio.h>
#include <string.h>
#include <libpq-fe.h>

static char bearer[65];

static int
supply(PGauthData type, PGconn *conn, void *data)
{
    if (type != PQAUTHDATA_OAUTH_BEARER_TOKEN)
        return -1;
    ((PGoauthBearerRequest *) data)->token = bearer;
    return 1;
}

int
main(void)
{
    PGconn *conn;
    PGresult *res;

    if (fread(bearer, 1, 64, stdin) != 64 || getchar() != EOF)
        return 2;
    PQsetAuthDataHook(supply);
    conn = PQconnectdb("oauth_issuer=https://127.0.0.1:8443 "
                       "oauth_client_id=ledger require_auth=oauth");
    if (PQstatus(conn) != CONNECTION_OK)
    {
        fputs(PQerrorMessage(conn), stderr);
        PQfinish(conn);
        return 1;
    }
    res = PQexec(conn, "SELECT current_user, system_user");
    if (PQresultStatus(res) != PGRES_TUPLES_OK || PQntuples(res) != 1)
    {
        fputs(PQerrorMessage(conn), stderr);
        PQclear(res);
        PQfinish(conn);
        return 2;
    }
    printf("%s|%s\n", PQgetvalue(res, 0, 0), PQgetvalue(res, 0, 1));
    PQclear(res);
    PQfinish(conn);
    return 0;
}
