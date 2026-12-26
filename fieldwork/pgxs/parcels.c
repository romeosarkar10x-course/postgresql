#include "postgres.h"
#include "fmgr.h"
#include "catalog/pg_type_d.h"
#include "common/int.h"
#include "executor/spi.h"
#include "nodes/supportnodes.h"
#include "utils/builtins.h"

PG_MODULE_MAGIC;

static int32
checked_count(int32 count)
{
    if (count < 0)
        ereport(ERROR, (errcode(ERRCODE_NUMERIC_VALUE_OUT_OF_RANGE),
                        errmsg("negative parcel count")));
    return count;
}

PG_FUNCTION_INFO_V1(parcels_in);
Datum
parcels_in(PG_FUNCTION_ARGS)
{
    PG_RETURN_INT32(checked_count(pg_strtoint32(PG_GETARG_CSTRING(0))));
}

PG_FUNCTION_INFO_V1(parcels_out);
Datum
parcels_out(PG_FUNCTION_ARGS)
{
    PG_RETURN_CSTRING(psprintf("%d", PG_GETARG_INT32(0)));
}

PG_FUNCTION_INFO_V1(parcel_count);
Datum
parcel_count(PG_FUNCTION_ARGS)
{
    PG_RETURN_INT32(checked_count(PG_GETARG_INT32(0)));
}

PG_FUNCTION_INFO_V1(parcel_add);
Datum
parcel_add(PG_FUNCTION_ARGS)
{
    int32 total;

    if (pg_add_s32_overflow(PG_GETARG_INT32(0), PG_GETARG_INT32(1), &total))
        ereport(ERROR, (errcode(ERRCODE_NUMERIC_VALUE_OUT_OF_RANGE),
                        errmsg("parcel count overflow")));
    PG_RETURN_INT32(total);
}

PG_FUNCTION_INFO_V1(parcel_support);
Datum
parcel_support(PG_FUNCTION_ARGS)
{
    Node *request = (Node *) PG_GETARG_POINTER(0);

    if (IsA(request, SupportRequestSimplify))
    {
        List *args = ((SupportRequestSimplify *) request)->fcall->args;
        Node *right = lsecond(args);

        if (IsA(right, Const))
        {
            Const *c = (Const *) right;

            if (!c->constisnull && DatumGetInt32(c->constvalue) == 0)
                PG_RETURN_POINTER(linitial(args));
        }
    }
    PG_RETURN_POINTER(NULL);
}

PG_FUNCTION_INFO_V1(full_boxes);
Datum
full_boxes(PG_FUNCTION_ARGS)
{
    Oid types[] = {INT4OID, INT4OID};
    Datum args[] = {PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)};
    char *value;
    text *result;
    Size len;

    if (PG_GETARG_INT32(1) < 0)
        ereport(ERROR, (errcode(ERRCODE_INVALID_PARAMETER_VALUE),
                        errmsg("negative box size")));

    /* On ERROR the aborting (sub)transaction unwinds the SPI stack. */
    if (SPI_connect() != SPI_OK_CONNECT)
        elog(ERROR, "SPI_connect failed");
    if (SPI_execute_with_args("SELECT $1 OPERATOR(pg_catalog./) $2", 2,
                              types, args, NULL, true, 1) != SPI_OK_SELECT ||
        SPI_processed != 1)
        elog(ERROR, "expected one packing result");
    value = SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1);
    len = strlen(value);
    /* SPI_finish frees value. Allocate the result in the caller's context. */
    result = SPI_palloc(VARHDRSZ + len);
    SET_VARSIZE(result, VARHDRSZ + len);
    memcpy(VARDATA(result), value, len);
    if (SPI_finish() != SPI_OK_FINISH)
        elog(ERROR, "SPI_finish failed");
    PG_RETURN_TEXT_P(result);
}
