#include "postgres.h"
#include "access/xlog.h"
#include "access/xlog_internal.h"
#include "access/xloginsert.h"
#include "fmgr.h"
#include "utils/pg_lsn.h"

PG_MODULE_MAGIC;

static int32
parcel_id(XLogReaderState *record)
{
	int32 id;

	if (XLogRecGetDataLen(record) != sizeof(id))
		elog(PANIC, "invalid parcel marker");
	memcpy(&id, XLogRecGetData(record), sizeof(id));
	return id;
}

static void
redo(XLogReaderState *record)
{
	elog(LOG, "replayed parcel %d at %X/%X", parcel_id(record),
		 LSN_FORMAT_ARGS(record->EndRecPtr));
}

static void
describe(StringInfo buf, XLogReaderState *record)
{
	appendStringInfo(buf, "parcel %d", parcel_id(record));
}

static const char *
identify(uint8 info)
{
	return "MARK";
}

void
_PG_init(void)
{
	static const RmgrData manager = {
		.rm_name = "Parcel",
		.rm_redo = redo,
		.rm_desc = describe,
		.rm_identify = identify
	};

	RegisterCustomRmgr(RM_EXPERIMENTAL_ID, &manager);
}

PG_FUNCTION_INFO_V1(lab_mark);
Datum
lab_mark(PG_FUNCTION_ARGS)
{
	int32 id = PG_GETARG_INT32(0);
	XLogRecPtr end;

	XLogBeginInsert();
	XLogRegisterData((char *) &id, sizeof(id));
	end = XLogInsert(RM_EXPERIMENTAL_ID, 0);
	XLogFlush(end);
	PG_RETURN_LSN(end);
}
