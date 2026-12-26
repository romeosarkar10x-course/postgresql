#include "postgres.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "postmaster/bgworker.h"
#include "postmaster/interrupt.h"
#include "storage/ipc.h"
#include "storage/latch.h"
#include "utils/wait_event.h"

PG_MODULE_MAGIC;
PGDLLEXPORT void lab_main(Datum arg);

void
_PG_init(void)
{
    BackgroundWorker worker = {0};

    worker.bgw_flags = BGWORKER_SHMEM_ACCESS;
    worker.bgw_start_time = BgWorkerStart_RecoveryFinished;
    worker.bgw_restart_time = BGW_NEVER_RESTART;
    strcpy(worker.bgw_library_name, "lab_worker");
    strcpy(worker.bgw_function_name, "lab_main");
    strcpy(worker.bgw_type, "dispatch worker");
    strcpy(worker.bgw_name, "dispatch listener");
    worker.bgw_main_arg = BoolGetDatum(false);
    RegisterBackgroundWorker(&worker);

    strcpy(worker.bgw_name, "failed dispatch");
    worker.bgw_main_arg = BoolGetDatum(true);
    RegisterBackgroundWorker(&worker);
}

void
lab_main(Datum arg)
{
    pqsignal(SIGTERM, SignalHandlerForShutdownRequest);
    BackgroundWorkerUnblockSignals();
    if (DatumGetBool(arg))
        elog(FATAL, "dispatch worker rejected configuration");

    elog(LOG, "dispatch listener ready");
    while (!ShutdownRequestPending)
    {
        WaitLatch(MyLatch, WL_LATCH_SET | WL_EXIT_ON_PM_DEATH, -1, PG_WAIT_EXTENSION);
        ResetLatch(MyLatch);
    }
    elog(LOG, "dispatch listener stopped");
    proc_exit(0);
}
