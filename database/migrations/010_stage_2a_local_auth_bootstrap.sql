-- SocksDeck Stage 2A: standalone local identity and one-time owner bootstrap.
-- Apply after migrations 001-009 as socksdeck_migrator.
-- Password hashing is performed by the API with ASP.NET Core Identity PasswordHasher.

CREATE TABLE IF NOT EXISTS public.socksdeck_local_auth_bootstrap (
    singleton BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (singleton),
    installation_id UUID NOT NULL DEFAULT gen_random_uuid() UNIQUE,
    owner_account_id UUID NULL,
    initialized_at TIMESTAMPTZ NULL,
    CHECK ((owner_account_id IS NULL) = (initialized_at IS NULL))
);

INSERT INTO public.socksdeck_local_auth_bootstrap (singleton)
VALUES (TRUE)
ON CONFLICT (singleton) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.socksdeck_local_accounts (
    account_id UUID PRIMARY KEY,
    identity_id UUID NOT NULL UNIQUE
        REFERENCES public.socksdeck_external_identities(identity_id) ON DELETE RESTRICT,
    tenant_id UUID NOT NULL
        REFERENCES public.socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    email_normalized VARCHAR(320) NOT NULL UNIQUE
        CHECK (
            length(email_normalized) BETWEEN 3 AND 320
            AND email_normalized = lower(btrim(email_normalized))
            AND email_normalized !~ '[[:space:][:cntrl:]]'
            AND email_normalized ~ '^[^@]+@[^@]+$'
            AND position('@' IN email_normalized) BETWEEN 2 AND 319
        ),
    password_hash VARCHAR(2048) NOT NULL
        CHECK (length(password_hash) BETWEEN 1 AND 2048),
    security_stamp UUID NOT NULL DEFAULT gen_random_uuid(),
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    access_failed_count INTEGER NOT NULL DEFAULT 0
        CHECK (access_failed_count BETWEEN 0 AND 1000000),
    lockout_end_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_login_at TIMESTAMPTZ NULL,
    UNIQUE (tenant_id, account_id)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_local_accounts_tenant
    ON public.socksdeck_local_accounts (tenant_id, account_id);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
          FROM pg_constraint
         WHERE conname = 'fk_socksdeck_local_bootstrap_owner'
           AND conrelid = 'public.socksdeck_local_auth_bootstrap'::regclass
    ) THEN
        ALTER TABLE public.socksdeck_local_auth_bootstrap
            ADD CONSTRAINT fk_socksdeck_local_bootstrap_owner
            FOREIGN KEY (owner_account_id)
            REFERENCES public.socksdeck_local_accounts(account_id)
            ON DELETE RESTRICT;
    END IF;
END
$$;

REVOKE ALL ON TABLE public.socksdeck_local_auth_bootstrap FROM PUBLIC;
REVOKE ALL ON TABLE public.socksdeck_local_accounts FROM PUBLIC;
GRANT SELECT ON TABLE public.socksdeck_local_auth_bootstrap TO socksdeck_runtime;
GRANT SELECT (account_id, access_failed_count, lockout_end_at) ON TABLE public.socksdeck_local_accounts TO socksdeck_runtime;
GRANT UPDATE (password_hash, security_stamp, access_failed_count, lockout_end_at, last_login_at, updated_at)
    ON TABLE public.socksdeck_local_accounts TO socksdeck_runtime;
GRANT USAGE ON SCHEMA public TO socksdeck_runtime;

-- The NOLOGIN function owner is granted to the migration role only.
GRANT USAGE ON SCHEMA public TO socksdeck_local_authenticator;
GRANT SELECT, UPDATE ON TABLE public.socksdeck_local_auth_bootstrap TO socksdeck_local_authenticator;
GRANT SELECT, INSERT, UPDATE ON TABLE public.socksdeck_local_accounts TO socksdeck_local_authenticator;
GRANT INSERT, SELECT ON TABLE public.socksdeck_external_identities TO socksdeck_local_authenticator;
GRANT SELECT, INSERT ON TABLE public.socksdeck_tenants TO socksdeck_local_authenticator;
GRANT INSERT ON TABLE public.socksdeck_tenant_memberships TO socksdeck_local_authenticator;

DROP FUNCTION IF EXISTS public.socksdeck_bootstrap_local_owner(UUID, UUID, VARCHAR, VARCHAR, VARCHAR, VARCHAR);
CREATE FUNCTION public.socksdeck_bootstrap_local_owner(
    p_account_id UUID,
    p_identity_id UUID,
    p_email_normalized VARCHAR(320),
    p_password_hash VARCHAR(2048),
    p_tenant_slug VARCHAR(63),
    p_tenant_display_name VARCHAR(160)
) RETURNS TABLE (
    installation_id UUID,
    account_id UUID,
    issuer VARCHAR(512),
    security_stamp UUID
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_installation_id UUID;
    v_tenant_id UUID;
    v_issuer VARCHAR(512);
BEGIN
    IF p_account_id IS NULL OR p_identity_id IS NULL
       OR p_email_normalized IS NULL
       OR length(p_email_normalized) NOT BETWEEN 3 AND 320
       OR p_email_normalized <> lower(btrim(p_email_normalized))
       OR p_email_normalized ~ '[[:space:][:cntrl:]]'
       OR p_email_normalized !~ '^[^@]+@[^@]+$'
       OR position('@' IN p_email_normalized) NOT BETWEEN 2 AND 319
       OR p_password_hash IS NULL OR length(p_password_hash) NOT BETWEEN 1 AND 2048
       OR p_tenant_slug IS NULL
       OR p_tenant_slug !~ '^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])$'
       OR p_tenant_display_name IS NULL
       OR length(btrim(p_tenant_display_name)) NOT BETWEEN 1 AND 160 THEN
        RAISE EXCEPTION 'Invalid local owner bootstrap arguments'
            USING ERRCODE = '22023';
    END IF;

    SELECT b.installation_id
      INTO v_installation_id
      FROM public.socksdeck_local_auth_bootstrap AS b
     WHERE b.singleton = TRUE
     FOR UPDATE;

    IF v_installation_id IS NULL THEN
        RAISE EXCEPTION 'Local authentication bootstrap state is missing'
            USING ERRCODE = '55000';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM public.socksdeck_local_auth_bootstrap
         WHERE singleton = TRUE AND owner_account_id IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Local owner bootstrap has already been completed'
            USING ERRCODE = '55000';
    END IF;

    v_issuer := 'urn:socksdeck:local:' || v_installation_id::text;

    INSERT INTO public.socksdeck_tenants (tenant_id, slug, display_name, status)
    VALUES (gen_random_uuid(), p_tenant_slug, btrim(p_tenant_display_name), 'active')
    RETURNING tenant_id INTO v_tenant_id;

    INSERT INTO public.socksdeck_external_identities (identity_id, issuer, subject)
    VALUES (p_identity_id, v_issuer, p_account_id::text);

    INSERT INTO public.socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
    VALUES (v_tenant_id, p_identity_id, 'owner', 'active');

    INSERT INTO public.socksdeck_local_accounts (
        account_id, identity_id, tenant_id, email_normalized, password_hash
    ) VALUES (
        p_account_id, p_identity_id, v_tenant_id, p_email_normalized, p_password_hash
    );

    UPDATE public.socksdeck_local_auth_bootstrap
       SET owner_account_id = p_account_id,
           initialized_at = now()
     WHERE singleton = TRUE;

    RETURN QUERY
    SELECT v_installation_id, p_account_id, v_issuer, a.security_stamp
      FROM public.socksdeck_local_accounts AS a
     WHERE a.account_id = p_account_id;
END;
$$;

REVOKE ALL ON FUNCTION public.socksdeck_bootstrap_local_owner(
    UUID, UUID, VARCHAR, VARCHAR, VARCHAR, VARCHAR
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.socksdeck_bootstrap_local_owner(
    UUID, UUID, VARCHAR, VARCHAR, VARCHAR, VARCHAR
) TO socksdeck_runtime;

GRANT CREATE ON SCHEMA public TO socksdeck_local_authenticator;
ALTER FUNCTION public.socksdeck_bootstrap_local_owner(
    UUID, UUID, VARCHAR, VARCHAR, VARCHAR, VARCHAR
) OWNER TO socksdeck_local_authenticator;
REVOKE CREATE ON SCHEMA public FROM socksdeck_local_authenticator;

-- The login function locks only the matching local account row while the
-- application verifies the password and updates lockout counters.
DROP FUNCTION IF EXISTS public.socksdeck_get_local_account_for_login(VARCHAR);
CREATE FUNCTION public.socksdeck_get_local_account_for_login(
    p_email_normalized VARCHAR(320)
) RETURNS TABLE (
    account_id UUID,
    password_hash VARCHAR(2048),
    security_stamp UUID,
    is_enabled BOOLEAN,
    lockout_end_at TIMESTAMPTZ,
    issuer VARCHAR(512),
    subject VARCHAR(512)
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT a.account_id, a.password_hash, a.security_stamp, a.is_enabled,
           a.lockout_end_at, i.issuer, i.subject
      FROM public.socksdeck_local_accounts AS a
      JOIN public.socksdeck_external_identities AS i ON i.identity_id = a.identity_id
     WHERE a.email_normalized = p_email_normalized
     FOR UPDATE OF a;
$$;

REVOKE ALL ON FUNCTION public.socksdeck_get_local_account_for_login(VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.socksdeck_get_local_account_for_login(VARCHAR) TO socksdeck_runtime;
GRANT CREATE ON SCHEMA public TO socksdeck_local_authenticator;
ALTER FUNCTION public.socksdeck_get_local_account_for_login(VARCHAR)
    OWNER TO socksdeck_local_authenticator;
REVOKE CREATE ON SCHEMA public FROM socksdeck_local_authenticator;

-- Runtime can authenticate and rotate credentials, but cannot create identities,
-- tenants, memberships, accounts, or change the one-time bootstrap marker.

-- Session validation is performed through a narrow function so the runtime
-- role does not need direct read access to password hashes or identity rows.
DROP FUNCTION IF EXISTS public.socksdeck_validate_local_session(UUID, VARCHAR, VARCHAR, UUID);
CREATE FUNCTION public.socksdeck_validate_local_session(
    p_account_id UUID,
    p_issuer VARCHAR(512),
    p_subject VARCHAR(512),
    p_security_stamp UUID
) RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM public.socksdeck_local_accounts AS a
          JOIN public.socksdeck_external_identities AS i ON i.identity_id = a.identity_id
         WHERE a.account_id = p_account_id
           AND i.issuer = p_issuer
           AND i.subject = p_subject
           AND a.security_stamp = p_security_stamp
           AND a.is_enabled = TRUE
    );
$$;

REVOKE ALL ON FUNCTION public.socksdeck_validate_local_session(UUID, VARCHAR, VARCHAR, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.socksdeck_validate_local_session(UUID, VARCHAR, VARCHAR, UUID) TO socksdeck_runtime;
GRANT CREATE ON SCHEMA public TO socksdeck_local_authenticator;
ALTER FUNCTION public.socksdeck_validate_local_session(UUID, VARCHAR, VARCHAR, UUID)
    OWNER TO socksdeck_local_authenticator;
REVOKE CREATE ON SCHEMA public FROM socksdeck_local_authenticator;
