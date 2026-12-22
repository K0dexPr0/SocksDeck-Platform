-- SocksDeck Stage 1D: PostgreSQL approval and append-only audit storage.
-- Apply with a dedicated migration role. Runtime role must not own these tables.

CREATE TABLE IF NOT EXISTS socksdeck_operation_approvals (
    approval_id UUID PRIMARY KEY,
    plan_id UUID NOT NULL UNIQUE,
    target_unit VARCHAR(160) NOT NULL CHECK (target_unit = 'socksdeck-api.service'),
    operation SMALLINT NOT NULL CHECK (operation IN (2, 3, 4)),
    configuration_sha256 CHAR(64) NOT NULL CHECK (configuration_sha256 ~ '^[0-9A-F]{64}$'),
    binding_sha256 CHAR(64) NOT NULL CHECK (binding_sha256 ~ '^[0-9A-F]{64}$'),
    approver_actor_id VARCHAR(200) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    consumed_at TIMESTAMPTZ NULL,
    CHECK (expires_at > created_at),
    CHECK (expires_at <= created_at + INTERVAL '15 minutes'),
    CHECK (consumed_at IS NULL OR (consumed_at >= created_at AND consumed_at < expires_at))
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_approvals_expiry
    ON socksdeck_operation_approvals (expires_at)
    WHERE consumed_at IS NULL;

CREATE TABLE IF NOT EXISTS socksdeck_operation_audit (
    sequence_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id UUID NOT NULL UNIQUE,
    occurred_at TIMESTAMPTZ NOT NULL,
    actor_id VARCHAR(200) NOT NULL,
    event_type VARCHAR(80) NOT NULL,
    plan_id UUID NOT NULL,
    approval_id UUID NULL,
    target_unit VARCHAR(160) NOT NULL CHECK (target_unit = 'socksdeck-api.service'),
    operation SMALLINT NOT NULL CHECK (operation IN (1, 2, 3, 4)),
    configuration_sha256 CHAR(64) NOT NULL CHECK (configuration_sha256 ~ '^[0-9A-F]{64}$'),
    binding_sha256 CHAR(64) NOT NULL CHECK (binding_sha256 ~ '^[0-9A-F]{64}$'),
    outcome VARCHAR(80) NOT NULL,
    detail_code VARCHAR(120) NULL,
    previous_event_sha256 CHAR(64) NOT NULL CHECK (previous_event_sha256 ~ '^[0-9A-F]{64}$'),
    event_sha256 CHAR(64) NOT NULL CHECK (event_sha256 ~ '^[0-9A-F]{64}$'),
    payload_json JSONB NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_operation_audit_plan
    ON socksdeck_operation_audit (plan_id, sequence_id);

-- Run as the database owner during provisioning. The API runtime role receives
-- SELECT/INSERT only on audit; it must never receive UPDATE/DELETE/TRUNCATE.
-- Replace socksdeck_runtime with the role created by the installer.
REVOKE UPDATE, DELETE, TRUNCATE ON socksdeck_operation_audit FROM PUBLIC;
