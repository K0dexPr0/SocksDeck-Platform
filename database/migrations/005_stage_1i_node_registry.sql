-- Stage 1I: tenant-scoped node registry and hashed, one-time enrollment token records.
-- Plaintext enrollment tokens are never persisted. The token issuer must return the
-- raw token once and store only SHA-256(token) in token_hash.

CREATE TABLE IF NOT EXISTS socksdeck_nodes (
    node_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    node_name VARCHAR(128) NOT NULL CHECK (length(btrim(node_name)) BETWEEN 1 AND 128),
    platform VARCHAR(16) NOT NULL CHECK (platform IN ('linux', 'windows')),
    architecture VARCHAR(16) NOT NULL DEFAULT 'unknown'
        CHECK (architecture IN ('x64', 'arm64', 'unknown')),
    agent_version VARCHAR(64) NULL CHECK (agent_version IS NULL OR length(btrim(agent_version)) BETWEEN 1 AND 64),
    status VARCHAR(16) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'online', 'offline', 'disabled', 'revoked')),
    last_seen_at TIMESTAMPTZ NULL,
    created_by_identity_id UUID NULL REFERENCES socksdeck_external_identities(identity_id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tenant_id, node_name)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_nodes_tenant_status_seen
    ON socksdeck_nodes (tenant_id, status, last_seen_at DESC);

CREATE TABLE IF NOT EXISTS socksdeck_node_enrollment_tokens (
    enrollment_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    node_name VARCHAR(128) NOT NULL CHECK (length(btrim(node_name)) BETWEEN 1 AND 128),
    token_hash BYTEA NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
    created_by_identity_id UUID NULL REFERENCES socksdeck_external_identities(identity_id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL CHECK (expires_at > created_at),
    consumed_at TIMESTAMPTZ NULL CHECK (consumed_at IS NULL OR consumed_at >= created_at)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_node_enrollment_tenant_expiry
    ON socksdeck_node_enrollment_tokens (tenant_id, expires_at)
    WHERE consumed_at IS NULL;

REVOKE ALL ON TABLE socksdeck_nodes FROM PUBLIC;
REVOKE ALL ON TABLE socksdeck_node_enrollment_tokens FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE ON TABLE socksdeck_nodes TO socksdeck_runtime;
GRANT SELECT, INSERT, UPDATE ON TABLE socksdeck_node_enrollment_tokens TO socksdeck_runtime;

ALTER TABLE socksdeck_nodes ENABLE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_nodes FORCE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_node_enrollment_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_node_enrollment_tokens FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS socksdeck_node_tenant_scope ON socksdeck_nodes;
CREATE POLICY socksdeck_node_tenant_scope ON socksdeck_nodes
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid);

DROP POLICY IF EXISTS socksdeck_node_enrollment_tenant_scope ON socksdeck_node_enrollment_tokens;
CREATE POLICY socksdeck_node_enrollment_tenant_scope ON socksdeck_node_enrollment_tokens
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid);

-- No DELETE grants. Node removal/revocation and token cleanup require audited lifecycle services.
