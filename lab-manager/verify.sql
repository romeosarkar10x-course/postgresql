-- Compare logical definitions across major versions. PostgreSQL 18 adds catalog
-- rows for NOT NULL, so compare nullability via pg_attribute on both servers.
SELECT
    jsonb_build_object (
        'tables',
        (
            SELECT
                jsonb_agg (
                    tablename
                    ORDER BY
                        tablename
                )
            FROM
                pg_tables
            WHERE
                schemaname = 'public'
        ),
        'columns',
        (
            SELECT
                jsonb_agg (
                    jsonb_build_array (
                        c.relname,
                        c.relpersistence,
                        a.attname,
                        format_type (a.atttypid, a.atttypmod),
                        a.attnotnull,
                        a.attidentity,
                        a.attgenerated,
                        pg_get_expr (d.adbin, d.adrelid)
                    )
                    ORDER BY
                        c.relname,
                        a.attnum
                )
            FROM
                pg_attribute a
                JOIN pg_class c ON c.oid = a.attrelid
                LEFT JOIN pg_attrdef d ON d.adrelid = c.oid
                AND d.adnum = a.attnum
            WHERE
                c.relnamespace = to_regnamespace ('public')
                AND c.relkind = 'r'
                AND a.attnum > 0
                AND NOT a.attisdropped
        ),
        'constraints',
        (
            SELECT
                jsonb_agg (
                    jsonb_build_array (
                        CAST(CAST(conrelid AS regclass) AS text),
                        conname,
                        pg_get_constraintdef (oid),
                        convalidated
                    )
                    ORDER BY
                        CAST(CAST(conrelid AS regclass) AS text),
                        conname
                )
            FROM
                pg_constraint
            WHERE
                connamespace = to_regnamespace ('public')
                AND contype IN ('p', 'u', 'f', 'c')
        ),
        'indexes',
        (
            SELECT
                jsonb_agg (
                    indexdef
                    ORDER BY
                        indexname
                )
            FROM
                pg_indexes
            WHERE
                schemaname = 'public'
        ),
        'sequences',
        (
            SELECT
                jsonb_agg (
                    jsonb_build_array (
                        sequencename,
                        start_value,
                        increment_by,
                        max_value,
                        min_value,
                        cycle,
                        last_value
                    )
                    ORDER BY
                        sequencename
                )
            FROM
                pg_sequences
            WHERE
                schemaname = 'public'
        ),
        'customers',
        (
            SELECT
                jsonb_agg (
                    c
                    ORDER BY
                        id
                )
            FROM
                customers c
        ),
        'orders',
        (
            SELECT
                jsonb_agg (
                    o
                    ORDER BY
                        id
                )
            FROM
                orders o
        ),
        'order_items',
        (
            SELECT
                jsonb_agg (
                    i
                    ORDER BY
                        id
                )
            FROM
                order_items i
        )
    );
