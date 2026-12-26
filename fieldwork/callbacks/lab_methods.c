#include "postgres.h"
#include "access/amapi.h"
#include "access/tableam.h"
#include "access/tsmapi.h"
#include "utils/fmgrprotos.h"

PG_MODULE_MAGIC;

/* Decorate each built-in dispatch table without changing its shared copy. */
static bool
next_row(TableScanDesc scan, ScanDirection dir, TupleTableSlot *slot)
{
	bool found = GetHeapamTableAmRoutine()->scan_getnextslot(scan, dir, slot);

	elog(NOTICE, "heap slot %s", found ? "row" : "end");
	return found;
}

PG_FUNCTION_INFO_V1(lab_heap);
Datum
lab_heap(PG_FUNCTION_ARGS)
{
	/* Table AM routines must live for the lifetime of the backend. */
	static TableAmRoutine methods;

	methods = *GetHeapamTableAmRoutine();
	methods.scan_getnextslot = next_row;
	PG_RETURN_POINTER(&methods);
}

static amgettuple_function gist_next;

static bool
next_tid(IndexScanDesc scan, ScanDirection dir)
{
	bool found = gist_next(scan, dir);

	elog(NOTICE, "gist tid %s", found ? "hit" : "end");
	return found;
}

PG_FUNCTION_INFO_V1(lab_gist);
Datum
lab_gist(PG_FUNCTION_ARGS)
{
	IndexAmRoutine *methods = (IndexAmRoutine *) DatumGetPointer(gisthandler(fcinfo));

	gist_next = methods->amgettuple;
	methods->amgettuple = next_tid;
	PG_RETURN_POINTER(methods);
}

static NextSampleBlock_function system_block;

static BlockNumber
next_block(SampleScanState *node, BlockNumber blocks)
{
	BlockNumber block = system_block(node, blocks);

	if (BlockNumberIsValid(block))
		elog(NOTICE, "system block %u", block);
	else
		elog(NOTICE, "system block end");
	return block;
}

PG_FUNCTION_INFO_V1(lab_sample);
Datum
lab_sample(PG_FUNCTION_ARGS)
{
	TsmRoutine *methods = (TsmRoutine *) DatumGetPointer(tsm_system_handler(fcinfo));

	system_block = methods->NextSampleBlock;
	methods->NextSampleBlock = next_block;
	PG_RETURN_POINTER(methods);
}
