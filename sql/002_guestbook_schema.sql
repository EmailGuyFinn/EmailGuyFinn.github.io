CREATE TABLE IF NOT EXISTS public.guestbook (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL CHECK (length(trim(name)) > 0),
    message text NOT NULL CHECK (length(trim(message)) > 0),
    response text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.guestbook
    DROP CONSTRAINT IF EXISTS guestbook_name_length_check;
ALTER TABLE public.guestbook
    ADD CONSTRAINT guestbook_name_length_check
        CHECK (length(trim(name)) BETWEEN 1 AND 100);

ALTER TABLE public.guestbook
    DROP CONSTRAINT IF EXISTS guestbook_message_length_check;
ALTER TABLE public.guestbook
    ADD CONSTRAINT guestbook_message_length_check
        CHECK (length(trim(message)) BETWEEN 1 AND 2000);

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS private.guestbook_rate_limits (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    client_ip inet NOT NULL,
    window_started_at timestamptz NOT NULL,
    submission_count integer NOT NULL CHECK (submission_count > 0)
);

CREATE UNIQUE INDEX IF NOT EXISTS guestbook_rate_limits_client_ip_uidx
    ON private.guestbook_rate_limits (client_ip);

CREATE INDEX IF NOT EXISTS guestbook_rate_limits_window_idx
    ON private.guestbook_rate_limits (window_started_at);

ALTER TABLE private.guestbook_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.guestbook_rate_limits FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.enforce_guestbook_rate_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    request_role text;
    request_headers jsonb;
    forwarded_ip text;
    client_ip inet;
    checked_at timestamptz := clock_timestamp();
    request_count integer;
BEGIN
    request_role := nullif(current_setting('request.jwt.claim.role', true), '');
    IF request_role IS NULL THEN
        request_role := nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role';
    END IF;

    IF request_role IS DISTINCT FROM 'anon'
       AND request_role IS DISTINCT FROM 'authenticated' THEN
        RETURN NEW;
    END IF;

    request_headers := coalesce(
        nullif(current_setting('request.headers', true), '')::jsonb,
        '{}'::jsonb
    );
    forwarded_ip := coalesce(
        nullif(request_headers ->> 'x-forwarded-for', ''),
        nullif(request_headers ->> 'x-real-ip', '')
    );
    client_ip := nullif(btrim(split_part(coalesce(forwarded_ip, ''), ',', 1)), '')::inet;

    IF client_ip IS NULL THEN
        RAISE SQLSTATE 'PGRST' USING
            MESSAGE = '{"code":"rate_limit_unavailable","message":"Could not determine client IP","details":null,"hint":null}',
            DETAIL = '{"status":503}';
    END IF;

    DELETE FROM private.guestbook_rate_limits
    WHERE window_started_at <= checked_at - interval '1 hour';

    INSERT INTO private.guestbook_rate_limits AS limits (
        client_ip,
        window_started_at,
        submission_count
    )
    VALUES (client_ip, checked_at, 1)
    ON CONFLICT (client_ip) DO UPDATE
    SET window_started_at = CASE
            WHEN limits.window_started_at <= checked_at - interval '1 hour' THEN checked_at
            ELSE limits.window_started_at
        END,
        submission_count = CASE
            WHEN limits.window_started_at <= checked_at - interval '1 hour' THEN 1
            ELSE limits.submission_count + 1
        END
    RETURNING submission_count INTO request_count;

    IF request_count > 5 THEN
        RAISE SQLSTATE 'PGRST' USING
            MESSAGE = '{"code":"guestbook_rate_limited","message":"Guestbook limit reached. Please try again later.","details":null,"hint":null}',
            DETAIL = '{"status":429}';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION private.enforce_guestbook_rate_limit()
    FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS guestbook_submission_rate_limit ON public.guestbook;
CREATE TRIGGER guestbook_submission_rate_limit
    BEFORE INSERT ON public.guestbook
    FOR EACH ROW
    EXECUTE FUNCTION private.enforce_guestbook_rate_limit();

ALTER TABLE public.guestbook ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.guestbook FROM anon, authenticated;
GRANT SELECT ON TABLE public.guestbook TO anon, authenticated;
GRANT INSERT (name, message) ON TABLE public.guestbook TO anon, authenticated;
DROP POLICY IF EXISTS "Public read guestbook" ON public.guestbook;
CREATE POLICY "Public read guestbook"
    ON public.guestbook FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Public add guestbook messages" ON public.guestbook;
CREATE POLICY "Public add guestbook messages"
    ON public.guestbook FOR INSERT
    TO anon, authenticated
    WITH CHECK (length(trim(name)) > 0 AND length(trim(message)) > 0);
