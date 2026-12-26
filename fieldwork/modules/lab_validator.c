#include "postgres.h"
#include "fmgr.h"
#include "libpq/oauth.h"

PG_MODULE_MAGIC;

/* Synthetic fixtures only. Never install on a real server. */
static bool
validate(const ValidatorModuleState *state, const char *token, const char *role,
         ValidatorModuleResult *result)
{
    result->authorized = strcmp(token, "fixture-granted") == 0;
    if (result->authorized || strcmp(token, "fixture-denied") == 0)
        result->authn_id = pstrdup("courier");
    if (strcmp(token, "fixture-other") == 0)
    {
        result->authorized = true;
        result->authn_id = pstrdup("dispatcher");
    }
    elog(LOG, "dispatch validator %s for %s", result->authorized ? "allowed" : "denied",
         result->authn_id ? result->authn_id : "unknown");
    return true;
}

static void
finish(ValidatorModuleState *state)
{
    elog(LOG, "dispatch validator closed");
}

const OAuthValidatorCallbacks *
_PG_oauth_validator_module_init(void)
{
    static const OAuthValidatorCallbacks callbacks = {
        .magic = PG_OAUTH_VALIDATOR_MAGIC,
        .validate_cb = validate,
        .shutdown_cb = finish
    };

    return &callbacks;
}
