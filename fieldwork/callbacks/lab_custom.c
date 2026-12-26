#include "postgres.h"
#include "executor/executor.h"
#include "access/tableam.h"
#include "nodes/extensible.h"
#include "optimizer/paths.h"
#include "optimizer/restrictinfo.h"
#include "utils/lsyscache.h"

PG_MODULE_MAGIC;

static void
start_scan(CustomScanState *state, EState *estate, int flags)
{
	ScanState *scan = &state->ss;

	scan->ss_currentScanDesc = table_beginscan(scan->ss_currentRelation,
											   estate->es_snapshot, 0, NULL);
}

static TupleTableSlot *
read_slot(ScanState *scan)
{
	TupleTableSlot *slot = scan->ss_ScanTupleSlot;

	if (!table_scan_getnextslot(scan->ss_currentScanDesc, scan->ps.state->es_direction, slot))
		return NULL;
	elog(NOTICE, "custom candidate");
	return slot;
}

static bool
recheck(ScanState *scan, TupleTableSlot *slot)
{
	return true;
}

static TupleTableSlot *
run_scan(CustomScanState *state)
{
	return ExecScan(&state->ss, read_slot, recheck);
}

static void
rewind_scan(CustomScanState *state)
{
	table_rescan(state->ss.ss_currentScanDesc, NULL);
	ExecScanReScan(&state->ss);
}

static void
finish_scan(CustomScanState *state)
{
	table_endscan(state->ss.ss_currentScanDesc);
}

static const CustomExecMethods execution = {
	.CustomName = "ParcelScan",
	.BeginCustomScan = start_scan,
	.ExecCustomScan = run_scan,
	.ReScanCustomScan = rewind_scan,
	.EndCustomScan = finish_scan
};

static Node *
create_state(CustomScan *plan)
{
	CustomScanState *state = makeNode(CustomScanState);

	state->methods = &execution;
	state->slotOps = &TTSOpsBufferHeapTuple;
	return (Node *) state;
}

static const CustomScanMethods provider = {
	.CustomName = "ParcelScan",
	.CreateCustomScanState = create_state
};

static Plan *
plan_scan(PlannerInfo *root, RelOptInfo *rel, CustomPath *path, List *target,
		  List *clauses, List *children)
{
	CustomScan *scan = makeNode(CustomScan);

	scan->methods = &provider;
	scan->scan.scanrelid = rel->relid;
	scan->scan.plan.targetlist = target;
	scan->scan.plan.qual = extract_actual_clauses(clauses, false);
	return &scan->scan.plan;
}

static const CustomPathMethods paths = {
	.CustomName = "ParcelScan",
	.PlanCustomPath = plan_scan
};

static set_rel_pathlist_hook_type previous;

static void
choose_scan(PlannerInfo *root, RelOptInfo *rel, Index rti, RangeTblEntry *rte)
{
	Path *seq;
	CustomPath *path;

	if (previous)
		previous(root, rel, rti, rte);
	/* Only replace the fixture's sole sequential path in this LOAD session. */
	if (rte->rtekind != RTE_RELATION || rte->relkind != RELKIND_RELATION ||
		root->parse->commandType != CMD_SELECT || list_length(rel->pathlist) != 1 ||
		strcmp(get_rel_name(rte->relid), "parcel_heap") != 0)
		return;
	seq = linitial(rel->pathlist);
	if (seq->pathtype != T_SeqScan || seq->param_info)
		return;
	path = makeNode(CustomPath);
	path->path = *seq;
	NodeSetTag(path, T_CustomPath);
	path->path.pathtype = T_CustomScan;
	path->path.parallel_safe = false;
	path->methods = &paths;
	rel->pathlist = list_make1(path);
}

void
_PG_init(void)
{
	RegisterCustomScanMethods(&provider);
	previous = set_rel_pathlist_hook;
	set_rel_pathlist_hook = choose_scan;
}
