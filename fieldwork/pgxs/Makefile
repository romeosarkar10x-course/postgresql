EXTENSION = parcels
MODULES = parcels
DATA = parcels--1.0.sql parcels--1.0--1.1.sql
REGRESS = parcels
PG_CONFIG ?= pg_config
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
