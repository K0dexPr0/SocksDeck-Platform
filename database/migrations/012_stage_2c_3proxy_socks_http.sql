-- Stage 2C: tenant-scoped SOCKS5 and HTTP CONNECT proxy credentials.
-- Runtime can manage only the current tenant's users. A narrow BYPASSRLS
-- function exposes active credential hashes only to the config reconciler.

CREATE TABLE IF NOT EXISTS public.socksdeck_proxy_users (
    proxy_user_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL
        REFERENCES public.socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    display_username VARCHAR(32) NOT NULL
        CHECK (display_username ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$'),
    proxy_username VARCHAR(96) NOT NULL UNIQUE
        CHECK (proxy_username ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,95}$'),
    password_hash VARCHAR(256) NOT NULL
        CHECK (password_hash ~ '^CR:\$3\$[a-f0-9]{32}\$[A-Za-z0-9+/=]{20,160}$'),
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    expires_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_rotated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, display_username),
    CHECK (expires_at IS NULL OR expires_at > created_at)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_proxy_users_tenant
    ON public.socksdeck_proxy_users (tenant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_socksdeck_proxy_users_active
    ON public.socksdeck_proxy_users (is_enabled, expires_at)
    WHERE is_enabled = TRUE;

REVOKE ALL ON TABLE public.socksdeck_proxy_users FROM PUBLIC;
GRANT SELECT (
    proxy_user_id, tenant_id, display_username, proxy_username,
    is_enabled, expires_at, created_at, updated_at, last_rotated_at
) ON TABLE public.socksdeck_proxy_users TO socksdeck_runtime;
GRANT INSERT (
    proxy_user_id, tenant_id, display_username, proxy_username,
    password_hash, is_enabled, expires_at
) ON TABLE public.socksdeck_proxy_users TO socksdeck_runtime;
GRANT UPDATE (
    password_hash, is_enabled, expires_at, updated_at, last_rotated_at
) ON TABLE public.socksdeck_proxy_users TO socksdeck_runtime;

ALTER TABLE public.socksdeck_proxy_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.socksdeck_proxy_users FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS socksdeck_proxy_users_tenant_scope
    ON public.socksdeck_proxy_users;
CREATE POLICY socksdeck_proxy_users_tenant_scope
    ON public.socksdeck_proxy_users
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid);

REVOKE ALL ON TABLE public.socksdeck_proxy_users FROM socksdeck_proxy_configurator;
GRANT SELECT ON TABLE public.socksdeck_proxy_users TO socksdeck_proxy_configurator;

DROP FUNCTION IF EXISTS public.socksdeck_proxy_auth_snapshot();
CREATE FUNCTION public.socksdeck_proxy_auth_snapshot()
RETURNS TABLE (
    proxy_username VARCHAR(96),
    password_hash VARCHAR(256)
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT p.proxy_username, p.password_hash
      FROM public.socksdeck_proxy_users AS p
     WHERE p.is_enabled = TRUE
       AND (p.expires_at IS NULL OR p.expires_at > now())
     ORDER BY p.proxy_username;
$$;

REVOKE ALL ON FUNCTION public.socksdeck_proxy_auth_snapshot() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.socksdeck_proxy_auth_snapshot()
    TO socksdeck_runtime;

GRANT CREATE ON SCHEMA public TO socksdeck_proxy_configurator;
ALTER FUNCTION public.socksdeck_proxy_auth_snapshot()
    OWNER TO socksdeck_proxy_configurator;
REVOKE CREATE ON SCHEMA public FROM socksdeck_proxy_configurator;

-- Runtime cannot directly read password hashes or bypass tenant RLS.
