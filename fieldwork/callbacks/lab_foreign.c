#include "postgres.h"
#include "foreign/fdwapi.h"
#include "optimizer/pathnode.h"
#include "optimizer/planmain.h"
#include "optimizer/restrictinfo.h"

PG_MODULE_MAGIC;

/* The external source is a fixed feed of three integer parcel IDs. */
static void
feed_size(PlannerInfo *root, RelOptInfo *rel, Oid table)
{
	rel->rows = 3;
}

static void
feed_paths(PlannerInfo *root, RelOptInfo *rel, Oid table)
{
	add_path(rel, (Path *) create_foreignscan_path(root, rel, NULL, rel->rows,
#if PG_VERSION_NUM >= 180000
												   0, /* disabled nodes */
#endif
												   0, 1, NIL, rel->lateral_relids,
												   NULL, NIL, NIL));
}

static ForeignScan *
feed_plan(PlannerInfo *root, RelOptInfo *rel, Oid table, ForeignPath *path,
		  List *target, List *clauses, Plan *outer)
{
	return make_foreignscan(target, extract_actual_clauses(clauses, false),
							rel->relid, NIL, NIL, NIL, NIL, outer);
}

static void
feed_begin(ForeignScanState *state, int flags)
{
	TupleDesc desc = state->ss.ss_ScanTupleSlot->tts_tupleDescriptor;

	if (desc->natts != 1 || TupleDescAttr(desc, 0)->attisdropped ||
		TupleDescAttr(desc, 0)->atttypid != INT4OID)
		elog(ERROR, "feed expects one integer column");
	state->fdw_state = palloc0(sizeof(int));
}

static TupleTableSlot *
feed_next(ForeignScanState *state)
{
	TupleTableSlot *slot = ExecClearTuple(state->ss.ss_ScanTupleSlot);
	int *cursor = state->fdw_state;

	if (*cursor == 3)
		return slot;
	(*cursor)++;
	elog(NOTICE, "feed id %d", *cursor);
	slot->tts_values[0] = Int32GetDatum(*cursor);
	slot->tts_isnull[0] = false;
	return ExecStoreVirtualTuple(slot);
}

static void
feed_rewind(ForeignScanState *state)
{
	*((int *) state->fdw_state) = 0;
}

static void
feed_end(ForeignScanState *state)
{
	pfree(state->fdw_state);
}

PG_FUNCTION_INFO_V1(lab_foreign);
Datum
lab_foreign(PG_FUNCTION_ARGS)
{
	FdwRoutine *methods = makeNode(FdwRoutine);

	methods->GetForeignRelSize = feed_size;
	methods->GetForeignPaths = feed_paths;
	methods->GetForeignPlan = feed_plan;
	methods->BeginForeignScan = feed_begin;
	methods->IterateForeignScan = feed_next;
	methods->ReScanForeignScan = feed_rewind;
	methods->EndForeignScan = feed_end;
	PG_RETURN_POINTER(methods);
}
