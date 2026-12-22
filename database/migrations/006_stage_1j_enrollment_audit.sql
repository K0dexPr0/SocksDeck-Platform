-- Stage 1J: single-active-token guard and tenant-scoped append-only audit records.
ALTER TABLE socksdeck_node_enrollment_tokens
    ADD COLUMN IF NOT EXISTS revoked_at TIMESTAMPTZ NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conname = 'ck_socksdeck_node_enrollment_terminal_state'
           AND conrelid = 'public.socksdeck_node_enrollment_tokens'::regclass
    ) THEN
        ALTER TABLE socksdeck_node_enrollment_tokens
            ADD CONSTRAINT ck_socksdeck_node_enrollment_terminal_state
            CHECK (NOT (consumed_at IS NOT NULL AND revoked_at IS NOT NULL));
    END IF;
END
$$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_socksdeck_node_enrollment_active_name
    ON socksdeck_node_enrollment_tokens (tenant_id, node_name)
    WHERE consumed_at IS NULL AND revoked_at IS NULL;

CREATE TABLE IF NOT EXISTS socksdeck_tenant_audit (
    audit_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    actor_identity_id UUID NOT NULL REFERENCES socksdeck_external_identities(identity_id) ON DELETE RESTRICT,
    action VARCHAR(64) NOT NULL CHECK (length(btrim(action)) BETWEEN 1 AND 64),
    resource_type VARCHAR(48) NOT NULL CHECK (length(btrim(resource_type)) BETWEEN 1 AND 48),
    resource_id UUID NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(metadata) = 'object'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_tenant_audit_tenant_created
    ON socksdeck_tenant_audit (tenant_id, created_at DESC, audit_id);

REVOKE ALL ON TABLE socksdeck_tenant_audit FROM PUBLIC;
GRANT SELECT, INSERT ON TABLE socksdeck_tenant_audit TO socksdeck_runtime;

ALTER TABLE socksdeck_tenant_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_tenant_audit FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS socksdeck_tenant_audit_scope ON socksdeck_tenant_audit;
CREATE POLICY socksdeck_tenant_audit_scope ON socksdeck_tenant_audit
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid);

-- Runtime may append and read audit records, but cannot update or delete them.
