-- Run after 001_catalog_schema.sql and 002_guestbook_schema.sql.
-- Converts legacy bigint IDs to UUIDs while preserving rows and catalog relations.
BEGIN;

CREATE TEMP TABLE _uuid_project_id_map (
    old_id bigint PRIMARY KEY,
    new_id uuid NOT NULL UNIQUE
) ON COMMIT DROP;

DO $$
DECLARE
    project_id_type text;
BEGIN
    SELECT data_type
    INTO project_id_type
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'projects'
      AND column_name = 'id';

    IF project_id_type = 'bigint' THEN
        INSERT INTO pg_temp._uuid_project_id_map (old_id, new_id)
        SELECT id, gen_random_uuid()
        FROM public.projects;
    ELSIF project_id_type IS DISTINCT FROM 'uuid' THEN
        RAISE EXCEPTION 'Unsupported public.projects.id type: %', project_id_type;
    END IF;
END;
$$;

ALTER TABLE public.project_images
    DROP CONSTRAINT IF EXISTS project_images_project_id_fkey;
ALTER TABLE public.art_pieces
    DROP CONSTRAINT IF EXISTS art_pieces_connected_project_id_fkey;
ALTER TABLE public.project_references
    DROP CONSTRAINT IF EXISTS project_references_project_id_fkey;

DO $$
DECLARE
    fk_spec record;
    column_type text;
    temporary_column text;
    has_unmapped_reference boolean;
    project_id_type text;
BEGIN
    SELECT data_type
    INTO project_id_type
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'projects'
      AND column_name = 'id';

    FOR fk_spec IN
        SELECT *
        FROM (VALUES
            ('project_images', 'project_id', true),
            ('art_pieces', 'connected_project_id', false),
            ('project_references', 'project_id', true)
        ) AS relations(table_name, column_name, is_required)
    LOOP
        SELECT data_type
        INTO column_type
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = fk_spec.table_name
          AND column_name = fk_spec.column_name;

        IF column_type = 'bigint' THEN
            IF project_id_type <> 'bigint' THEN
                RAISE EXCEPTION 'Cannot map %.% to UUID: projects.id is already %',
                    fk_spec.table_name, fk_spec.column_name, project_id_type;
            END IF;

            temporary_column := fk_spec.column_name || '_uuid';
            EXECUTE format(
                'ALTER TABLE public.%I ADD COLUMN %I uuid',
                fk_spec.table_name, temporary_column
            );
            EXECUTE format(
                'UPDATE public.%I AS child
                 SET %I = mapping.new_id
                 FROM pg_temp._uuid_project_id_map AS mapping
                 WHERE child.%I = mapping.old_id',
                fk_spec.table_name, temporary_column, fk_spec.column_name
            );
            EXECUTE format(
                'SELECT EXISTS (
                    SELECT 1
                    FROM public.%I AS child
                    LEFT JOIN pg_temp._uuid_project_id_map AS mapping
                      ON child.%I = mapping.old_id
                    WHERE child.%I IS NOT NULL
                      AND mapping.new_id IS NULL
                )',
                fk_spec.table_name, fk_spec.column_name, fk_spec.column_name
            ) INTO has_unmapped_reference;

            IF has_unmapped_reference THEN
                RAISE EXCEPTION 'Cannot preserve unmapped references in %.%',
                    fk_spec.table_name, fk_spec.column_name;
            END IF;

            EXECUTE format(
                'ALTER TABLE public.%I DROP COLUMN %I',
                fk_spec.table_name, fk_spec.column_name
            );
            EXECUTE format(
                'ALTER TABLE public.%I RENAME COLUMN %I TO %I',
                fk_spec.table_name, temporary_column, fk_spec.column_name
            );
            IF fk_spec.is_required THEN
                EXECUTE format(
                    'ALTER TABLE public.%I ALTER COLUMN %I SET NOT NULL',
                    fk_spec.table_name, fk_spec.column_name
                );
            END IF;
        ELSIF column_type IS DISTINCT FROM 'uuid' THEN
            RAISE EXCEPTION 'Unsupported type for public.%.%: %',
                fk_spec.table_name, fk_spec.column_name, column_type;
        END IF;
    END LOOP;
END;
$$;

DO $$
DECLARE
    target_table text;
    id_type text;
BEGIN
    FOREACH target_table IN ARRAY ARRAY[
        'projects',
        'project_images',
        'art_pieces',
        'project_references',
        'tools',
        'guestbook'
    ]
    LOOP
        SELECT data_type
        INTO id_type
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = target_table
          AND column_name = 'id';

        IF id_type = 'bigint' THEN
            EXECUTE format(
                'ALTER TABLE public.%I DROP CONSTRAINT IF EXISTS %I',
                target_table, target_table || '_pkey'
            );
            EXECUTE format(
                'ALTER TABLE public.%I ADD COLUMN id_uuid uuid',
                target_table
            );

            IF target_table = 'projects' THEN
                UPDATE public.projects AS project
                SET id_uuid = mapping.new_id
                FROM pg_temp._uuid_project_id_map AS mapping
                WHERE project.id = mapping.old_id;
            ELSE
                EXECUTE format(
                    'UPDATE public.%I SET id_uuid = gen_random_uuid()',
                    target_table
                );
            END IF;

            EXECUTE format(
                'ALTER TABLE public.%I ALTER COLUMN id_uuid SET NOT NULL',
                target_table
            );
            EXECUTE format(
                'ALTER TABLE public.%I DROP COLUMN id',
                target_table
            );
            EXECUTE format(
                'ALTER TABLE public.%I RENAME COLUMN id_uuid TO id',
                target_table
            );
            EXECUTE format(
                'ALTER TABLE public.%I ALTER COLUMN id SET DEFAULT gen_random_uuid()',
                target_table
            );
            EXECUTE format(
                'ALTER TABLE public.%I ADD CONSTRAINT %I PRIMARY KEY (id)',
                target_table, target_table || '_pkey'
            );
        ELSIF id_type IS DISTINCT FROM 'uuid' THEN
            RAISE EXCEPTION 'Unsupported public.%.id type: %', target_table, id_type;
        END IF;
    END LOOP;
END;
$$;

ALTER TABLE public.project_images
    ADD CONSTRAINT project_images_project_id_fkey
    FOREIGN KEY (project_id) REFERENCES public.projects(id) ON DELETE CASCADE;
ALTER TABLE public.art_pieces
    ADD CONSTRAINT art_pieces_connected_project_id_fkey
    FOREIGN KEY (connected_project_id) REFERENCES public.projects(id) ON DELETE SET NULL;
ALTER TABLE public.project_references
    ADD CONSTRAINT project_references_project_id_fkey
    FOREIGN KEY (project_id) REFERENCES public.projects(id) ON DELETE CASCADE;

DO $$
DECLARE
    id_type text;
BEGIN
    SELECT data_type
    INTO id_type
    FROM information_schema.columns
    WHERE table_schema = 'private'
      AND table_name = 'guestbook_rate_limits'
      AND column_name = 'id';

    IF id_type = 'bigint' THEN
        ALTER TABLE private.guestbook_rate_limits
            DROP CONSTRAINT IF EXISTS guestbook_rate_limits_pkey;
        ALTER TABLE private.guestbook_rate_limits
            ADD COLUMN id_uuid uuid;
        UPDATE private.guestbook_rate_limits
        SET id_uuid = gen_random_uuid()
        WHERE id_uuid IS NULL;
        ALTER TABLE private.guestbook_rate_limits
            DROP COLUMN id;
        ALTER TABLE private.guestbook_rate_limits
            RENAME COLUMN id_uuid TO id;
        ALTER TABLE private.guestbook_rate_limits
            ALTER COLUMN id SET DEFAULT gen_random_uuid(),
            ALTER COLUMN id SET NOT NULL;
        ALTER TABLE private.guestbook_rate_limits
            ADD CONSTRAINT guestbook_rate_limits_pkey PRIMARY KEY (id);
    ELSIF id_type IS DISTINCT FROM 'uuid' THEN
        RAISE EXCEPTION 'Unsupported private.guestbook_rate_limits.id type: %', id_type;
    END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS guestbook_rate_limits_client_ip_uidx
    ON private.guestbook_rate_limits (client_ip);

CREATE INDEX IF NOT EXISTS project_images_project_order_idx
    ON public.project_images (project_id, sort_order);
CREATE INDEX IF NOT EXISTS art_pieces_connected_project_idx
    ON public.art_pieces (connected_project_id);
CREATE INDEX IF NOT EXISTS project_references_project_order_idx
    ON public.project_references (project_id, sort_order);

COMMIT;
