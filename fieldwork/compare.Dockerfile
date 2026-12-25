FROM postgres@sha256:97fb53376be3e4fb1a8a61421daa69dcc3bf2fa39bda3259f5245f9a455af1a9 AS old
FROM postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328
COPY --from=old /usr/lib/postgresql/17 /usr/lib/postgresql/17
COPY --from=old /usr/share/postgresql/17 /usr/share/postgresql/17
