FROM postgres:17 AS old
FROM postgres:18
COPY --from=old /usr/lib/postgresql/17 /usr/lib/postgresql/17
COPY --from=old /usr/share/postgresql/17 /usr/share/postgresql/17
