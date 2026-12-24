-- socksdeck:stage-3-unified-dashboard
-- Stage 3: unified admin dashboard support — user quotas, connection limits, data quotas.
-- Applies after 015_stage_2e_security_definer_search_path.sql

-- socksdeck:statement
-- Per-user quotas editable from the admin dashboard. Tenant-scoped via RLS.
CREATE TABLE IF NOT EXISTS public.socksdeck_user_quotas (
    quota_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL
        REFERENCES public.socksdeck_tenants(tenant_id) ON DELETE CASCADE,
    user_id UUID NOT NULL
        REFERENCES public.socksdeck_local_accounts(account_id) ON DELETE CASCADE,
    max_connections INT NOT NULL DEFAULT 10,
    data_quota_bytes BIGINT NULL,
    used_bytes BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, user_id)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_user_quotas_tenant
    ON public.socksdeck_user_quotas (tenant_id, user_id);

CREATE INDEX IF NOT EXISTS ix_socksdeck_user_quotas_active
    ON public.socksdeck_user_quotas (user_id)
    WHERE max_connections > 0;

-- socksdeck:statement
-- Dashboard view showing each user's quota and usage, scoped to the current tenant.
CREATE OR REPLACE VIEW public.vw_dashboard_user_quotas AS
SELECT 
    a.account_id,
    a.email_normalized,
    a.tenant_id,
    COALESCE(q.max_connections, 10) AS max_connections,
    COALESCE(q.data_quota_bytes, NULL) AS data_quota_bytes,
    COALESCE(q.used_bytes, 0) AS used_bytes,
    q.updated_at
FROM public.socksdeck_local_accounts a
LEFT JOIN public.socksdeck_user_quotas q ON a.account_id = q.user_id
WHERE a.tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid;

-- socksdeck:statement
-- Runtime grants for the new quota table (RLS-protected, column-level).
REVOKE ALL ON TABLE public.socksdeck_user_quotas FROM PUBLIC;
GRANT SELECT (quota_id, tenant_id, user_id, max_connections, used_bytes) ON TABLE public.socksdeck_user_quotas TO socksdeck_runtime;
GRANT INSERT (tenant_id, user_id, max_connections, data_quota_bytes, used_bytes) ON TABLE public.socksdeck_user_quotas TO socksdeck_runtime;
GRANT UPDATE (max_connections, data_quota_bytes, used_bytes, updated_at) ON TABLE public.socksdeck_user_quotas TO socksdeck_runtime;

-- socksdeck:statement
-- RLS: each runtime session sees only its own tenant's quotas.
ALTER TABLE public.socksdeck_user_quotas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.socksdeck_user_quotas FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS socksdeck_user_quotas_tenant_scope ON public.socksdeck_user_quotas;
CREATE POLICY socksdeck_user_quotas_tenant_scope
    ON public.socksdeck_user_quotas
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid);

-- socksdeck:statement
-- Dashboard view read access for runtime; no direct access for configurator role.
REVOKE ALL ON TABLE public.vw_dashboard_user_quotas FROM PUBLIC;
GRANT SELECT ON TABLE public.vw_dashboard_user_quotas TO socksdeck_runtime;

-- socksdeck:statement
-- Runtime column grants on local accounts for dashboard user management
-- (is_enabled enable/disable, tenant_id tenant scoping).
GRANT SELECT (account_id, email_normalized, is_enabled, tenant_id) ON TABLE public.socksdeck_local_accounts TO socksdeck_runtime;
GRANT UPDATE (is_enabled, updated_at) ON TABLE public.socksdeck_local_accounts TO socksdeck_runtime;
