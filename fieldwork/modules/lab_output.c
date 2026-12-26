#include "postgres.h"
#include "fmgr.h"
#include "replication/logical.h"
#include "utils/rel.h"

PG_MODULE_MAGIC;

static void
start(LogicalDecodingContext *ctx, OutputPluginOptions *opts, bool init)
{
    opts->output_type = OUTPUT_PLUGIN_TEXTUAL_OUTPUT;
    if (ctx->output_plugin_options != NIL)
        elog(ERROR, "dispatch stream takes no options");
}

static void
emit(LogicalDecodingContext *ctx, const char *message)
{
    OutputPluginPrepareWrite(ctx, true);
    appendStringInfoString(ctx->out, message);
    OutputPluginWrite(ctx, true);
}

static void
begin_tx(LogicalDecodingContext *ctx, ReorderBufferTXN *txn)
{
    emit(ctx, "begin");
}

static void
change(LogicalDecodingContext *ctx, ReorderBufferTXN *txn, Relation rel,
       ReorderBufferChange *row)
{
    if (row->action == REORDER_BUFFER_CHANGE_INSERT)
        emit(ctx, RelationGetRelationName(rel));
}

static void
commit_tx(LogicalDecodingContext *ctx, ReorderBufferTXN *txn, XLogRecPtr lsn)
{
    emit(ctx, "commit");
}

static void
finish(LogicalDecodingContext *ctx)
{
    elog(LOG, "dispatch stream closed");
}

void
_PG_output_plugin_init(OutputPluginCallbacks *cb)
{
    cb->startup_cb = start;
    cb->begin_cb = begin_tx;
    cb->change_cb = change;
    cb->commit_cb = commit_tx;
    cb->shutdown_cb = finish;
}
