#!/bin/sh
set -eu
umask 022
source_dir=$1/fieldwork/libpq
out=$1/.libpq/$2
mkdir -p "$out"
interfaces=src/interfaces
ecpg=$interfaces/ecpg
"$ecpg/preproc/ecpg" -I "$ecpg/include" -o embedded.c "$source_dir/embedded.pgc"
set -- -static -I "$interfaces/libpq" -I "$ecpg/include" -I src/include \
    "$interfaces/libpq/libpq.a" src/common/libpgcommon_shlib.a src/port/libpgport_shlib.a -lm -pthread
cc -Wall -Wextra -Werror -o "$out/client" "$source_dir/client.c" "$source_dir/startup.c" -Wl,--wrap=send,--wrap=recv "$@"
cc -o "$out/embedded" embedded.c "$ecpg/ecpglib/libecpg.a" "$ecpg/pgtypeslib/libpgtypes.a" "$@"
