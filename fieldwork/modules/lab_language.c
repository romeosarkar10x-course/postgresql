#include "postgres.h"
#include "catalog/pg_proc.h"
#include "commands/trigger.h"
#include "fmgr.h"
#include "utils/builtins.h"
#include "utils/syscache.h"

PG_MODULE_MAGIC;
PG_FUNCTION_INFO_V1(lab_handler);

/* The whole language is one instruction, returning the dispatch state. */
Datum
lab_handler(PG_FUNCTION_ARGS)
{
    Oid id = fcinfo->flinfo->fn_oid;
    HeapTuple tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(id));
    Form_pg_proc proc;
    Datum source;
    bool isnull;

    if (!HeapTupleIsValid(tuple))
        elog(ERROR, "missing function %u", id);
    proc = (Form_pg_proc) GETSTRUCT(tuple);
    if (CALLED_AS_TRIGGER(fcinfo) || proc->prokind != PROKIND_FUNCTION ||
        proc->pronargs || proc->proretset || proc->prorettype != TEXTOID)
        elog(ERROR, "expected a scalar function () returning text");

    source = SysCacheGetAttr(PROCOID, tuple, Anum_pg_proc_prosrc, &isnull);
    if (isnull || strcmp(TextDatumGetCString(source), "dispatch") != 0)
        elog(ERROR, "unknown dispatch instruction");
    ReleaseSysCache(tuple);
    PG_RETURN_TEXT_P(cstring_to_text("ready"));
}
