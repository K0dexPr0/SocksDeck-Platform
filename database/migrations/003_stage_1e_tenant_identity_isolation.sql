-- SocksDeck Stage 1E: tenant identity and row-level isolation foundation.
-- Apply as the dedicated migration owner after socksdeck_runtime exists.
-- The API must set socksdeck.tenant_id transaction-locally after resolving
-- the authenticated external identity and verifying an active membership.

CREATE TABLE IF NOT EXISTS socksdeck_external_identities (
    identity_id UUID PRIMARY KEY,
    issuer VARCHAR(512) NOT NULL CHECK (length(btrim(issuer)) BETWEEN 1 AND 512),
    subject VARCHAR(512) NOT NULL CHECK (length(btrim(subject)) BETWEEN 1 AND 512),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (issuer, subject)
);

CREATE TABLE IF NOT EXISTS socksdeck_tenants (
    tenant_id UUID PRIMARY KEY,
    slug VARCHAR(63) NOT NULL UNIQUE
        CHECK (slug ~ '^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])$'),
    display_name VARCHAR(160) NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 160),
    status VARCHAR(16) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS socksdeck_tenant_memberships (
    tenant_id UUID NOT NULL REFERENCES socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    identity_id UUID NOT NULL REFERENCES socksdeck_external_identities(identity_id) ON DELETE RESTRICT,
    role VARCHAR(16) NOT NULL CHECK (role IN ('owner', 'admin', 'operator', 'viewer')),
    status VARCHAR(16) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'invited', 'suspended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, identity_id)
);

CREATE INDEX IF NOT EXISTS ix_socksdeck_memberships_identity
    ON socksdeck_tenant_memberships (identity_id, status, tenant_id);

-- Resolve the OIDC issuer/subject pair without granting the API broad
-- SELECT access to the global identity table. Call only after JWT validation.
CREATE OR REPLACE FUNCTION socksdeck_resolve_external_identity(
    p_issuer VARCHAR(512),
    p_subject VARCHAR(512)
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resolved_id UUID;
BEGIN
    IF p_issuer IS NULL OR length(btrim(p_issuer)) NOT BETWEEN 1 AND 512
       OR p_subject IS NULL OR length(btrim(p_subject)) NOT BETWEEN 1 AND 512 THEN
        RAISE EXCEPTION 'Invalid external identity';
    END IF;

    INSERT INTO public.socksdeck_external_identities (identity_id, issuer, subject)
    VALUES (gen_random_uuid(), p_issuer, p_subject)
    ON CONFLICT (issuer, subject) DO UPDATE
        SET issuer = EXCLUDED.issuer
    RETURNING identity_id INTO resolved_id;

    RETURN resolved_id;
END;
$$;

REVOKE ALL ON FUNCTION socksdeck_resolve_external_identity(VARCHAR, VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION socksdeck_resolve_external_identity(VARCHAR, VARCHAR) TO socksdeck_runtime;

REVOKE ALL ON TABLE socksdeck_external_identities FROM PUBLIC;
REVOKE ALL ON TABLE socksdeck_tenants FROM PUBLIC;
REVOKE ALL ON TABLE socksdeck_tenant_memberships FROM PUBLIC;

GRANT SELECT, INSERT, UPDATE ON TABLE socksdeck_tenants TO socksdeck_runtime;
GRANT SELECT, INSERT, UPDATE ON TABLE socksdeck_tenant_memberships TO socksdeck_runtime;

ALTER TABLE socksdeck_tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_tenants FORCE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_tenant_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE socksdeck_tenant_memberships FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS socksdeck_tenant_scope ON socksdeck_tenants;
CREATE POLICY socksdeck_tenant_scope ON socksdeck_tenants
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid);

DROP POLICY IF EXISTS socksdeck_membership_scope ON socksdeck_tenant_memberships;
CREATE POLICY socksdeck_membership_scope ON socksdeck_tenant_memberships
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid);

-- Deliberately no DELETE grants. Membership removal and last-owner protection
-- require the application transaction service introduced in a later slice.
