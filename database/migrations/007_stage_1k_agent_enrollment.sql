-- Stage 1K: enroll an agent atomically using a single-use token and an ECDSA public key.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER TABLE socksdeck_nodes
    ADD COLUMN IF NOT EXISTS agent_public_key_spki BYTEA NULL,
    ADD COLUMN IF NOT EXISTS agent_key_fingerprint VARCHAR(64) NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
         WHERE conname = 'ck_socksdeck_node_agent_key_pair'
           AND conrelid = 'public.socksdeck_nodes'::regclass
    ) THEN
        ALTER TABLE socksdeck_nodes
            ADD CONSTRAINT ck_socksdeck_node_agent_key_pair
            CHECK (
                (agent_public_key_spki IS NULL AND agent_key_fingerprint IS NULL)
                OR
                (agent_public_key_spki IS NOT NULL
                 AND agent_key_fingerprint IS NOT NULL
                 AND octet_length(agent_public_key_spki) BETWEEN 64 AND 512
                 AND length(agent_key_fingerprint) = 64
                 AND translate(agent_key_fingerprint, '0123456789abcdef', '') = '')
            );
    END IF;
END
$$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_socksdeck_nodes_agent_key_fingerprint
    ON socksdeck_nodes (agent_key_fingerprint)
    WHERE agent_key_fingerprint IS NOT NULL;

CREATE OR REPLACE FUNCTION socksdeck_enroll_agent_node(
    p_token_hash BYTEA,
    p_node_name VARCHAR(128),
    p_platform VARCHAR(16),
    p_architecture VARCHAR(16),
    p_agent_version VARCHAR(64),
    p_public_key_spki BYTEA,
    p_key_fingerprint VARCHAR(64)
) RETURNS TABLE (
    node_id UUID,
    tenant_id UUID
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    enrolled_tenant_id UUID;
    creator_identity_id UUID;
    created_node_id UUID;
BEGIN
    IF p_token_hash IS NULL OR octet_length(p_token_hash) <> 32
       OR p_node_name IS NULL
       OR length(btrim(p_node_name)) NOT BETWEEN 1 AND 128
       OR p_node_name !~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$'
       OR p_platform IS NULL OR p_platform NOT IN ('linux', 'windows')
       OR p_architecture IS NULL OR p_architecture NOT IN ('x64', 'arm64', 'unknown')
       OR p_agent_version IS NULL OR length(btrim(p_agent_version)) NOT BETWEEN 1 AND 64
       OR p_public_key_spki IS NULL OR octet_length(p_public_key_spki) NOT BETWEEN 64 AND 512
       OR p_key_fingerprint IS NULL OR p_key_fingerprint !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Invalid agent enrollment request';
    END IF;

    UPDATE public.socksdeck_node_enrollment_tokens AS token
       SET consumed_at = clock_timestamp()
     WHERE token.token_hash = p_token_hash
       AND token.node_name = p_node_name
       AND token.consumed_at IS NULL
       AND token.revoked_at IS NULL
       AND token.expires_at > clock_timestamp()
    RETURNING token.tenant_id, token.created_by_identity_id
         INTO enrolled_tenant_id, creator_identity_id;

    IF NOT FOUND THEN
        RETURN;
    END IF;
    IF creator_identity_id IS NULL THEN
        RAISE EXCEPTION 'Enrollment token has no issuing identity';
    END IF;

    INSERT INTO public.socksdeck_nodes (
        node_id, tenant_id, node_name, platform, architecture,
        agent_version, status, created_by_identity_id,
        agent_public_key_spki, agent_key_fingerprint
    )
    VALUES (
        gen_random_uuid(), enrolled_tenant_id, p_node_name, p_platform, p_architecture,
        p_agent_version, 'pending', creator_identity_id,
        p_public_key_spki, p_key_fingerprint
    )
    RETURNING socksdeck_nodes.node_id INTO created_node_id;

    INSERT INTO public.socksdeck_tenant_audit (
        audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
    )
    VALUES (
        gen_random_uuid(), enrolled_tenant_id, creator_identity_id,
        'node.agent.enrolled', 'node', created_node_id,
        jsonb_build_object(
            'nodeName', p_node_name,
            'platform', p_platform,
            'architecture', p_architecture,
            'agentVersion', p_agent_version,
            'keyFingerprint', p_key_fingerprint
        )
    );

    RETURN QUERY SELECT created_node_id, enrolled_tenant_id;
END;
$$;

REVOKE ALL ON FUNCTION socksdeck_enroll_agent_node(
    BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR
) FROM PUBLIC;

GRANT USAGE ON SCHEMA public TO socksdeck_agent_enroller;
GRANT SELECT, UPDATE ON TABLE socksdeck_node_enrollment_tokens TO socksdeck_agent_enroller;
GRANT INSERT ON TABLE socksdeck_nodes TO socksdeck_agent_enroller;
GRANT INSERT ON TABLE socksdeck_tenant_audit TO socksdeck_agent_enroller;
GRANT CREATE ON SCHEMA public TO socksdeck_agent_enroller;
ALTER FUNCTION socksdeck_enroll_agent_node(
    BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR
) OWNER TO socksdeck_agent_enroller;
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_enroller;

GRANT EXECUTE ON FUNCTION socksdeck_enroll_agent_node(
    BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR
) TO socksdeck_runtime;
)
            );
    END IF;
END
$$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_socksdeck_nodes_agent_key_fingerprint
    ON socksdeck_nodes (agent_key_fingerprint)
    WHERE agent_key_fingerprint IS NOT NULL;

CREATE OR REPLACE FUNCTION socksdeck_enroll_agent_node(
    p_token_hash BYTEA,
    p_node_name VARCHAR(128),
    p_platform VARCHAR(16),
    p_architecture VARCHAR(16),
    p_agent_version VARCHAR(64),
    p_public_key_spki BYTEA,
    p_key_fingerprint VARCHAR(64)
) RETURNS TABLE (
    node_id UUID,
    tenant_id UUID
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    enrolled_tenant_id UUID;
    creator_identity_id UUID;
    created_node_id UUID;
BEGIN
    IF p_token_hash IS NULL OR octet_length(p_token_hash) <> 32
       OR p_node_name IS NULL
       OR length(btrim(p_node_name)) NOT BETWEEN 1 AND 128
       OR p_node_name !~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$'
       OR p_platform IS NULL OR p_platform NOT IN ('linux', 'windows')
       OR p_architecture IS NULL OR p_architecture NOT IN ('x64', 'arm64', 'unknown')
       OR p_agent_version IS NULL OR length(btrim(p_agent_version)) NOT BETWEEN 1 AND 64
       OR p_public_key_spki IS NULL OR octet_length(p_public_key_spki) NOT BETWEEN 64 AND 512
       OR p_key_fingerprint IS NULL OR p_key_fingerprint !~ '^[0-9a-f]{64}$' THEN
        RAISE EXCEPTION 'Invalid agent enrollment request';
    END IF;

    UPDATE public.socksdeck_node_enrollment_tokens AS token
       SET consumed_at = clock_timestamp()
     WHERE token.token_hash = p_token_hash
       AND token.node_name = p_node_name
       AND token.consumed_at IS NULL
       AND token.revoked_at IS NULL
       AND token.expires_at > clock_timestamp()
    RETURNING token.tenant_id, token.created_by_identity_id
         INTO enrolled_tenant_id, creator_identity_id;

    IF NOT FOUND THEN
        RETURN;
    END IF;
    IF creator_identity_id IS NULL THEN
        RAISE EXCEPTION 'Enrollment token has no issuing identity';
    END IF;

    INSERT INTO public.socksdeck_nodes (
        node_id, tenant_id, node_name, platform, architecture,
        agent_version, status, created_by_identity_id,
        agent_public_key_spki, agent_key_fingerprint
    )
    VALUES (
        gen_random_uuid(), enrolled_tenant_id, p_node_name, p_platform, p_architecture,
        p_agent_version, 'pending', creator_identity_id,
        p_public_key_spki, p_key_fingerprint
    )
    RETURNING socksdeck_nodes.node_id INTO created_node_id;

    INSERT INTO public.socksdeck_tenant_audit (
        audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
    )
    VALUES (
        gen_random_uuid(), enrolled_tenant_id, creator_identity_id,
        'node.agent.enrolled', 'node', created_node_id,
        jsonb_build_object(
            'nodeName', p_node_name,
            'platform', p_platform,
            'architecture', p_architecture,
            'agentVersion', p_agent_version,
            'keyFingerprint', p_key_fingerprint
        )
    );

    RETURN QUERY SELECT created_node_id, enrolled_tenant_id;
END;
$$;

REVOKE ALL ON FUNCTION socksdeck_enroll_agent_node(
    BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR
) FROM PUBLIC;

GRANT USAGE ON SCHEMA public TO socksdeck_agent_enroller;
GRANT SELECT, UPDATE ON TABLE socksdeck_node_enrollment_tokens TO socksdeck_agent_enroller;
GRANT INSERT ON TABLE socksdeck_nodes TO socksdeck_agent_enroller;
GRANT INSERT ON TABLE socksdeck_tenant_audit TO socksdeck_agent_enroller;
GRANT CREATE ON SCHEMA public TO socksdeck_agent_enroller;
ALTER FUNCTION socksdeck_enroll_agent_node(
    BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR
) OWNER TO socksdeck_agent_enroller;
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_enroller;

GRANT EXECUTE ON FUNCTION socksdeck_enroll_agent_node(
    BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR
) TO socksdeck_runtime;
