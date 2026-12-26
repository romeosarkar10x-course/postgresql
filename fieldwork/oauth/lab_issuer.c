#include "postgres.h"
#include <time.h>
#include "fmgr.h"
#include "libpq/oauth.h"
#include "miscadmin.h"
#include "storage/fd.h"

PG_MODULE_MAGIC;

/* Private, single-token registry written by the disposable HTTPS issuer. */
static bool
validate(const ValidatorModuleState *state, const char *token, const char *role,
         ValidatorModuleResult *result)
{
    FILE *registry = AllocateFile("grant", "r");
    char bearer[65], issuer[64], subject[32], audience[32], scope[32];
    long expires;
    int fields;
    const char *reason;

    if (!registry)
    {
        elog(LOG, "registry unavailable");
        return false;
    }
    fields = fscanf(registry, "%64s %63s %31s %31s %31s %ld",
                    bearer, issuer, subject, audience, scope, &expires);
    FreeFile(registry);
    if (fields != 6 || strcmp(bearer, token) != 0)
        reason = "unknown token";
    else if (strcmp(issuer, MyProcPort->hba->oauth_issuer) != 0)
        reason = "wrong issuer";
    else if (expires <= time(NULL))
        reason = "expired";
    else if (strcmp(audience, "postgres") != 0)
        reason = "wrong audience";
    else if (strcmp(scope, MyProcPort->hba->oauth_scope) != 0)
        reason = "wrong scope";
    else
    {
        result->authorized = true;
        result->authn_id = pstrdup(subject);
        elog(LOG, "registry accepted %s for %s", subject, scope);
        return true;
    }
    elog(LOG, "registry denied %s", reason);
    return true;
}

const OAuthValidatorCallbacks *
_PG_oauth_validator_module_init(void)
{
    static const OAuthValidatorCallbacks callbacks = {
        .magic = PG_OAUTH_VALIDATOR_MAGIC,
        .validate_cb = validate
    };

    return &callbacks;
}
