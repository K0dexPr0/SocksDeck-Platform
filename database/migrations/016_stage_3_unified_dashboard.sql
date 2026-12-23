-- socksdeck:stage-3-unified-dashboard
-- Stage 3: unified admin dashboard support — user quotas, connection limits, data quotas.
-- Applies after 015_stage_2e_security_definer_search_path.sql

-- socksdb:statement
-- Per-user quotas editable from the admin dashboard.
CREATE TABLE IF NOT EXISTS public.socksdeck_user_quotas (
    quota_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL
        REFERENCES public.socksdeck_local_accounts(account_id) ON DELETE CASCADE,
    max_connections INT NOT NULL DEFAULT 10,
    data_quota_bytes BIGINT NULL,
    used_bytes BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id)
);

-- socksdb:statement
-- Dashboard view showing each user's quota and usage (used_bytes is recomputed from telemetry/API).
CREATE OR REPLACE VIEW public.vw_dashboard_user_quotas AS
SELECT 
    a.account_id,
    a.email_normalized,
    COALESCE(q.max_connections, 10) AS max_connections,
    COALESCE(q.data_quota_bytes, NULL) AS data_quota_bytes,
    COALESCE(q.used_bytes, 0) AS used_bytes,
    q.updated_at
FROM public.socksdeck_local_accounts a
LEFT JOIN public.socksdeck_user_quotas q ON a.account_id = q.user_id;

-- socksdb:statement
-- Add quota columns to user accounts (idempotent defaults).
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'socksdeck_local_accounts' AND column_name = 'max_connections'
    ) THEN
        ALTER TABLE public.socksdeck_local_accounts ADD COLUMN max_connections INT NOT NULL DEFAULT 10;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'socksdeck_local_accounts' AND column_name = 'data_quota_bytes'
    ) THEN
        ALTER TABLE public.socksdeck_local_accounts ADD COLUMN data_quota_bytes BIGINT NULL;
    END IF;
END
$$;

-- socksdb:statement
-- Runtime grants for the new quota tables.
REVOKE ALL ON TABLE public.socksdeck_user_quotas FROM PUBLIC;
GRANT SELECT (quota_id, user_id, max_connections, used_bytes) ON TABLE public.socksdeck_user_quotas TO socksdeck_runtime;
GRANT INSERT (user_id, max_connections, data_quota_bytes, used_bytes) ON TABLE public.socksdeck_user_quotas TO socksdeck_runtime;
GRANT UPDATE (max_connections, data_quota_bytes, used_bytes) ON TABLE public.socksdeck_user_quotas TO socksdeck_runtime;

-- socksdb:statement
-- Runtime can read/write the dashboard view; configurator can alter it.
GRANT SELECT ON TABLE public.vw_dashboard_user_quotas TO socksdeck_runtime;
REVOKE ALL ON TABLE public.vw_dashboard_user_quotas FROM socksdeck_protocol_configurator;
GRANT SELECT, ALTER ON TABLE public.vw_dashboard_user_quotas TO socksdeck_protocol_configurator;