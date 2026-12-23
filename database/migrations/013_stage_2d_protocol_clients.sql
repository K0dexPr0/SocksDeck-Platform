-- Stage 2D: tenant-scoped Xray VLESS/REALITY and sing-box Shadowsocks clients.
-- Credentials are protected by ASP.NET Core Data Protection before persistence.

CREATE TABLE IF NOT EXISTS public.socksdeck_protocol_clients (
    protocol_client_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL
        REFERENCES public.socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    engine VARCHAR(16) NOT NULL CHECK (engine IN ('xray', 'sing-box')),
    protocol VARCHAR(32) NOT NULL
        CHECK (
            (engine = 'xray' AND protocol = 'vless-reality')
            OR (engine = 'sing-box' AND protocol = 'shadowsocks-2022')
        ),
    display_name VARCHAR(48) NOT NULL
        CHECK (display_name ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,47}$'),
    client_name VARCHAR(112) NOT NULL
        CHECK (client_name ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{2,111}$'),
    credential_protected VARCHAR(4096) NOT NULL
        CHECK (length(credential_protected) BETWEEN 1 AND 4096),
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    expires_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_rotated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, engine, protocol, display_name),
    UNIQUE (engine, protocol, client_name),
    CHECK (expires_at IS NULL OR expires_at > created_at)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_protocol_clients_tenant
    ON public.socksdeck_protocol_clients (tenant_id, engine, protocol, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_socksdeck_protocol_clients_active
    ON public.socksdeck_protocol_clients (engine, protocol, is_enabled, expires_at)
    WHERE is_enabled = TRUE;

REVOKE ALL ON TABLE public.socksdeck_protocol_clients FROM PUBLIC;
GRANT SELECT (
    protocol_client_id, tenant_id, engine, protocol, display_name,
    client_name, is_enabled, expires_at, created_at, updated_at, last_rotated_at
) ON TABLE public.socksdeck_protocol_clients TO socksdeck_runtime;
GRANT INSERT (
    protocol_client_id, tenant_id, engine, protocol, display_name,
    client_name, credential_protected, is_enabled, expires_at
) ON TABLE public.socksdeck_protocol_clients TO socksdeck_runtime;
GRANT UPDATE (
    credential_protected, is_enabled, expires_at, updated_at, last_rotated_at
) ON TABLE public.socksdeck_protocol_clients TO socksdeck_runtime;

ALTER TABLE public.socksdeck_protocol_clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.socksdeck_protocol_clients FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS socksdeck_protocol_clients_tenant_scope
    ON public.socksdeck_protocol_clients;
CREATE POLICY socksdeck_protocol_clients_tenant_scope
    ON public.socksdeck_protocol_clients
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid);

REVOKE ALL ON TABLE public.socksdeck_protocol_clients FROM socksdeck_protocol_configurator;
GRANT SELECT ON TABLE public.socksdeck_protocol_clients TO socksdeck_protocol_configurator;

DROP FUNCTION IF EXISTS public.socksdeck_protocol_config_snapshot();
CREATE FUNCTION public.socksdeck_protocol_config_snapshot()
RETURNS TABLE (
    engine VARCHAR(16),
    protocol VARCHAR(32),
    client_name VARCHAR(112),
    credential_protected VARCHAR(4096)
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT p.engine, p.protocol, p.client_name, p.credential_protected
      FROM public.socksdeck_protocol_clients AS p
     WHERE p.is_enabled = TRUE
       AND (p.expires_at IS NULL OR p.expires_at > now())
     ORDER BY p.engine, p.protocol, p.client_name;
$$;

REVOKE ALL ON FUNCTION public.socksdeck_protocol_config_snapshot() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.socksdeck_protocol_config_snapshot()
    TO socksdeck_runtime;

GRANT CREATE ON SCHEMA public TO socksdeck_protocol_configurator;
ALTER FUNCTION public.socksdeck_protocol_config_snapshot()
    OWNER TO socksdeck_protocol_configurator;
REVOKE CREATE ON SCHEMA public FROM socksdeck_protocol_configurator;

-- Runtime can write encrypted credentials and read tenant metadata, but cannot
-- directly SELECT credential_protected or bypass tenant RLS.


-- A tenant-scoped lookup lets an authorized tenant administrator recover a
-- share link after a pending config reconciliation without granting direct
-- SELECT access to the encrypted credential column.
CREATE OR REPLACE FUNCTION public.socksdeck_get_protocol_client_credential(
    p_protocol_client_id UUID
)
RETURNS TABLE (
    engine VARCHAR(16),
    protocol VARCHAR(32),
    display_name VARCHAR(48),
    client_name VARCHAR(112),
    credential_protected VARCHAR(4096),
    is_enabled BOOLEAN,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ,
    last_rotated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT p.engine, p.protocol, p.display_name, p.client_name,
           p.credential_protected, p.is_enabled, p.expires_at,
           p.created_at, p.last_rotated_at
      FROM public.socksdeck_protocol_clients AS p
     WHERE p.protocol_client_id = p_protocol_client_id
       AND p.tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid;
$$;

REVOKE ALL ON FUNCTION public.socksdeck_get_protocol_client_credential(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.socksdeck_get_protocol_client_credential(UUID)
    TO socksdeck_runtime;

GRANT CREATE ON SCHEMA public TO socksdeck_protocol_configurator;
ALTER FUNCTION public.socksdeck_get_protocol_client_credential(UUID)
    OWNER TO socksdeck_protocol_configurator;
REVOKE CREATE ON SCHEMA public FROM socksdeck_protocol_configurator;
