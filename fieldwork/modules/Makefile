MODULES = lab_language lab_worker lab_output lab_archive
PG_CONFIG ?= pg_config
ifneq ($(filter 18.%,$(shell $(PG_CONFIG) --version)),)
MODULES += lab_validator
PROGRAM = lab_login
OBJS = lab_login.o
PG_CPPFLAGS = -I$(shell $(PG_CONFIG) --includedir)
PG_LIBS = -L$(shell $(PG_CONFIG) --libdir) -lpq
endif
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
