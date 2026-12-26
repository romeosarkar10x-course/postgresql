MODULES = lab_issuer
PROGRAM = issuer_login
OBJS = issuer_login.o
PG_CONFIG ?= pg_config
PG_CPPFLAGS = -I$(shell $(PG_CONFIG) --includedir)
PG_LIBS = -L$(shell $(PG_CONFIG) --libdir) -lpq
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
