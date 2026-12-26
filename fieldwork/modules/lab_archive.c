#include "postgres.h"
#include "archive/archive_module.h"
#include "fmgr.h"
#include "storage/copydir.h"

PG_MODULE_MAGIC;

static bool
archive(ArchiveModuleState *state, const char *file, const char *path)
{
    char dest[MAXPGPATH];

    /* Force the archiver to retry the first segment. */
    if (!state->private_data)
    {
        state->private_data = state;
        elog(LOG, "dispatch archive deferred %s", file);
        return false;
    }
    snprintf(dest, sizeof(dest), "dispatch/%s", file);
    copy_file(path, dest);
    elog(LOG, "dispatch archive copied %s", file);
    return true;
}

static void
finish(ArchiveModuleState *state)
{
    elog(LOG, "dispatch archive closed");
}

const ArchiveModuleCallbacks *
_PG_archive_module_init(void)
{
    static const ArchiveModuleCallbacks callbacks = {
        .archive_file_cb = archive,
        .shutdown_cb = finish
    };

    return &callbacks;
}
