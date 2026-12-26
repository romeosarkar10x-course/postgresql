CREATE FUNCTION parcel_support (internal) RETURNS internal AS 'MODULE_PATHNAME' LANGUAGE C IMMUTABLE STRICT;

ALTER FUNCTION parcel_add (parcels, parcels) SUPPORT parcel_support;

CREATE AGGREGATE parcel_total (parcels) (SFUNC = parcel_add, STYPE = parcels, INITCOND = '0');

CREATE FUNCTION full_boxes (parcels, integer) RETURNS text AS 'MODULE_PATHNAME' LANGUAGE C STRICT;

REVOKE
EXECUTE ON FUNCTION full_boxes (parcels, integer)
FROM
    PUBLIC;
