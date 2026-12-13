-- Supabase/PostgreSQL schema for the site's public project and art catalog.
-- Browser clients may read catalog rows; writes remain server-side only.

CREATE TABLE IF NOT EXISTS public.projects (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug text NOT NULL UNIQUE,
    name text NOT NULL CHECK (length(trim(name)) > 0),
    emoji text NOT NULL DEFAULT '',
    status text NOT NULL CHECK (
        status IN ('Finished', 'In Progress', 'Not Started', 'Concept')
    ),
    short_description text NOT NULL DEFAULT '',
    description text NOT NULL DEFAULT '',
    is_pinned boolean NOT NULL DEFAULT false,
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.project_images (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
    image_url text NOT NULL CHECK (length(trim(image_url)) > 0),
    alt_text text NOT NULL DEFAULT '',
    sort_order integer NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS public.art_pieces (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug text NOT NULL UNIQUE,
    name text NOT NULL CHECK (length(trim(name)) > 0),
    description text NOT NULL DEFAULT '',
    connected_project_id uuid REFERENCES public.projects(id) ON DELETE SET NULL,
    image_url text NOT NULL CHECK (length(trim(image_url)) > 0),
    image_alt_text text NOT NULL DEFAULT '',
    is_pinned boolean NOT NULL DEFAULT false,
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.project_references (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
    label text NOT NULL CHECK (length(trim(label)) > 0),
    url text NOT NULL CHECK (length(trim(url)) > 0),
    sort_order integer NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS public.tools (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug text NOT NULL UNIQUE,
    name text NOT NULL CHECK (length(trim(name)) > 0),
    description text NOT NULL DEFAULT '',
    icon_url text NOT NULL CHECK (length(trim(icon_url)) > 0),
    url text NOT NULL CHECK (length(trim(url)) > 0),
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- Add fields introduced for the current page templates when upgrading an
-- earlier version of this schema.
ALTER TABLE public.projects
    ADD COLUMN IF NOT EXISTS emoji text NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS short_description text NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS is_pinned boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS sort_order integer NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.art_pieces
    ADD COLUMN IF NOT EXISTS is_pinned boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS sort_order integer NOT NULL DEFAULT 0;

CREATE INDEX IF NOT EXISTS project_images_project_order_idx
    ON public.project_images (project_id, sort_order);

CREATE INDEX IF NOT EXISTS art_pieces_connected_project_idx
    ON public.art_pieces (connected_project_id);

CREATE INDEX IF NOT EXISTS project_references_project_order_idx
    ON public.project_references (project_id, sort_order);

CREATE INDEX IF NOT EXISTS projects_status_idx
    ON public.projects (status);

CREATE INDEX IF NOT EXISTS projects_pinned_order_idx
    ON public.projects (is_pinned, sort_order);

CREATE INDEX IF NOT EXISTS art_pieces_pinned_order_idx
    ON public.art_pieces (is_pinned, sort_order);

CREATE INDEX IF NOT EXISTS tools_order_idx
    ON public.tools (sort_order);

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.set_updated_at() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS projects_set_updated_at ON public.projects;
CREATE TRIGGER projects_set_updated_at
    BEFORE UPDATE ON public.projects
    FOR EACH ROW
    EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.art_pieces ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tools ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
    public.projects,
    public.project_images,
    public.art_pieces,
    public.project_references,
    public.tools
FROM anon, authenticated;

GRANT USAGE ON SCHEMA public TO anon, authenticated;

GRANT SELECT ON TABLE
    public.projects,
    public.project_images,
    public.art_pieces,
    public.project_references,
    public.tools
TO anon, authenticated;

DROP POLICY IF EXISTS "Public read projects" ON public.projects;
CREATE POLICY "Public read projects"
    ON public.projects FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Public read project images" ON public.project_images;
CREATE POLICY "Public read project images"
    ON public.project_images FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Public read art pieces" ON public.art_pieces;
CREATE POLICY "Public read art pieces"
    ON public.art_pieces FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Public read project references" ON public.project_references;
CREATE POLICY "Public read project references"
    ON public.project_references FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Public read tools" ON public.tools;
CREATE POLICY "Public read tools"
    ON public.tools FOR SELECT
    TO anon, authenticated
    USING (true);
