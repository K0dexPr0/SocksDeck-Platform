-- Stage 2B: append-only audit for allowlisted host service operations.
CREATE TABLE IF NOT EXISTS public.socksdeck_host_service_audit (
    event_id UUID PRIMARY KEY,
    occurred_at TIMESTAMPTZ NOT NULL,
    actor_issuer VARCHAR(512) NOT NULL CHECK (length(btrim(actor_issuer)) BETWEEN 1 AND 512),
    actor_subject VARCHAR(512) NOT NULL CHECK (length(btrim(actor_subject)) BETWEEN 1 AND 512),
    operation VARCHAR(16) NOT NULL CHECK (operation IN ('status', 'start', 'stop', 'restart')),
    service_name VARCHAR(160) NOT NULL
        CHECK (service_name ~ '^[A-Za-z0-9][A-Za-z0-9_.@:-]*[.]service$'),
    reason VARCHAR(500) NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
    outcome VARCHAR(24) NOT NULL CHECK (outcome IN ('requested', 'succeeded', 'failed')),
    detail_code VARCHAR(120) NULL
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_host_service_audit_time
    ON public.socksdeck_host_service_audit (occurred_at DESC);

REVOKE ALL ON TABLE public.socksdeck_host_service_audit FROM PUBLIC;
GRANT SELECT, INSERT ON TABLE public.socksdeck_host_service_audit TO socksdeck_runtime;
REVOKE UPDATE, DELETE, TRUNCATE ON TABLE public.socksdeck_host_service_audit FROM socksdeck_runtime;
