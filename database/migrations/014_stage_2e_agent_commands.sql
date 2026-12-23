-- Stage 2E.1: tenant-scoped, typed agent command queue.
-- Commands are claimed only by the enrolled node identity. The API runtime
-- receives EXECUTE on narrow functions and no direct table access.

-- socksdeck:statement
CREATE UNIQUE INDEX IF NOT EXISTS ux_socksdeck_nodes_tenant_node
    ON socksdeck_nodes (tenant_id, node_id);

-- socksdeck:statement
CREATE TABLE IF NOT EXISTS socksdeck_agent_commands (
    command_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES socksdeck_tenants(tenant_id) ON DELETE RESTRICT,
    node_id UUID NOT NULL,
    sequence_number BIGINT NOT NULL CHECK (sequence_number > 0),
    idempotency_key UUID NOT NULL,
    operation VARCHAR(64) NOT NULL CHECK (operation IN ('host.services.list', 'host.health.get', 'agent.version.get')),
    arguments JSONB NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(arguments) = 'object' AND pg_column_size(arguments) <= 8192),
    payload_sha256 BYTEA NOT NULL CHECK (octet_length(payload_sha256) = 32),
    status VARCHAR(16) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'leased', 'accepted', 'running', 'succeeded', 'failed', 'rejected', 'expired')),
    created_by_identity_id UUID NULL REFERENCES socksdeck_external_identities(identity_id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    not_before TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    expires_at TIMESTAMPTZ NOT NULL,
    lease_expires_at TIMESTAMPTZ NULL,
    acknowledged_at TIMESTAMPTZ NULL,
    completed_at TIMESTAMPTZ NULL,
    result_code VARCHAR(64) NULL,
    result_json JSONB NULL CHECK (result_json IS NULL OR
        (jsonb_typeof(result_json) = 'object' AND pg_column_size(result_json) <= 8192)),
    UNIQUE (node_id, sequence_number),
    UNIQUE (node_id, idempotency_key),
    FOREIGN KEY (tenant_id, node_id) REFERENCES socksdeck_nodes(tenant_id, node_id) ON DELETE RESTRICT,
    CHECK (expires_at > created_at AND expires_at <= created_at + INTERVAL '10 minutes'),
    CHECK (lease_expires_at IS NULL OR lease_expires_at <= expires_at),
    CHECK (completed_at IS NULL OR completed_at >= created_at)
);

-- socksdeck:statement
CREATE INDEX IF NOT EXISTS ix_socksdeck_agent_commands_node_queue
    ON socksdeck_agent_commands (node_id, sequence_number)
    WHERE status IN ('pending', 'leased', 'accepted', 'running');

-- socksdeck:statement
ALTER TABLE socksdeck_agent_commands ENABLE ROW LEVEL SECURITY;

-- socksdeck:statement
ALTER TABLE socksdeck_agent_commands FORCE ROW LEVEL SECURITY;

-- socksdeck:statement
DROP POLICY IF EXISTS socksdeck_agent_command_tenant_scope ON socksdeck_agent_commands;

-- socksdeck:statement
CREATE POLICY socksdeck_agent_command_tenant_scope ON socksdeck_agent_commands
    USING (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = NULLIF(current_setting('socksdeck.tenant_id', true), '')::uuid);

-- socksdeck:statement
REVOKE ALL ON TABLE socksdeck_agent_commands FROM PUBLIC;

-- socksdeck:statement
GRANT SELECT, INSERT ON TABLE socksdeck_agent_commands TO socksdeck_runtime;

-- socksdeck:statement
GRANT SELECT, UPDATE ON TABLE socksdeck_agent_commands TO socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT INSERT ON TABLE socksdeck_tenant_audit TO socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT CREATE ON SCHEMA public TO socksdeck_agent_authenticator;

-- socksdeck:statement
CREATE OR REPLACE FUNCTION socksdeck_claim_agent_command(
    p_node_id UUID,
    p_nonce_sha256 BYTEA
) RETURNS TABLE (
    command_id UUID,
    sequence_number BIGINT,
    operation VARCHAR(64),
    arguments JSONB,
    payload_sha256 BYTEA,
    expires_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $claim_agent_command$
DECLARE
    claimed_id UUID;
    claimed_tenant UUID;
    claimed_actor UUID;
BEGIN
    IF p_node_id IS NULL OR p_nonce_sha256 IS NULL OR octet_length(p_nonce_sha256) <> 32 THEN
        RETURN;
    END IF;

    PERFORM 1 FROM public.socksdeck_nodes
     WHERE node_id = p_node_id
       AND agent_public_key_spki IS NOT NULL
       AND status IN ('pending', 'online', 'offline')
     FOR UPDATE;
    IF NOT FOUND THEN RETURN; END IF;

    DELETE FROM public.socksdeck_agent_request_nonces
     WHERE node_id = p_node_id AND expires_at <= clock_timestamp();

    INSERT INTO public.socksdeck_agent_request_nonces(node_id, nonce_sha256, expires_at)
    VALUES (p_node_id, p_nonce_sha256, clock_timestamp() + INTERVAL '5 minutes')
    ON CONFLICT (node_id, nonce_sha256) DO NOTHING;
    IF NOT FOUND THEN RETURN; END IF;

    UPDATE public.socksdeck_nodes
       SET status = 'online', last_seen_at = clock_timestamp(), updated_at = clock_timestamp()
     WHERE node_id = p_node_id AND status IN ('pending', 'online', 'offline');

    UPDATE public.socksdeck_agent_commands
       SET status = 'pending', lease_expires_at = NULL
     WHERE node_id = p_node_id AND status IN ('leased', 'accepted', 'running')
       AND lease_expires_at <= clock_timestamp() AND expires_at > clock_timestamp();

    UPDATE public.socksdeck_agent_commands
       SET status = 'expired', completed_at = clock_timestamp(), result_code = 'command_expired'
     WHERE node_id = p_node_id AND status IN ('pending', 'leased', 'accepted', 'running')
       AND expires_at <= clock_timestamp();

    SELECT c.command_id INTO claimed_id
      FROM public.socksdeck_agent_commands AS c
     WHERE c.node_id = p_node_id AND c.status = 'pending'
       AND c.not_before <= clock_timestamp() AND c.expires_at > clock_timestamp()
     ORDER BY c.sequence_number
     LIMIT 1
     FOR UPDATE SKIP LOCKED;

    IF claimed_id IS NULL THEN RETURN; END IF;

    UPDATE public.socksdeck_agent_commands AS c
       SET status = 'leased',
           lease_expires_at = LEAST(c.expires_at, clock_timestamp() + INTERVAL '60 seconds')
     WHERE c.command_id = claimed_id;

    -- Record dispatch in the same transaction as the lease so the audit trail
    -- cannot claim delivery unless the command was actually leased.
    SELECT c.tenant_id, c.created_by_identity_id
      INTO claimed_tenant, claimed_actor
      FROM public.socksdeck_agent_commands AS c
     WHERE c.command_id = claimed_id;

    IF claimed_actor IS NOT NULL THEN
        INSERT INTO public.socksdeck_tenant_audit(
            audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
        ) VALUES (
            gen_random_uuid(), claimed_tenant, claimed_actor, 'node.agent.command.dispatched',
            'agent_command', claimed_id,
            jsonb_build_object('nodeId', p_node_id, 'nonceSha256', encode(p_nonce_sha256, 'hex'))
        );
    END IF;

    RETURN QUERY
    SELECT c.command_id, c.sequence_number, c.operation, c.arguments, c.payload_sha256, c.expires_at
      FROM public.socksdeck_agent_commands AS c
     WHERE c.command_id = claimed_id;
END
$claim_agent_command$;

-- socksdeck:statement
CREATE OR REPLACE FUNCTION socksdeck_record_agent_command_result(
    p_node_id UUID,
    p_nonce_sha256 BYTEA,
    p_command_id UUID,
    p_payload_sha256 BYTEA,
    p_status VARCHAR(16),
    p_result_code VARCHAR(64),
    p_result_json JSONB
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $record_agent_command_result$
DECLARE
    target_tenant UUID;
    target_actor UUID;
    changed INTEGER;
BEGIN
    IF p_node_id IS NULL OR p_nonce_sha256 IS NULL OR octet_length(p_nonce_sha256) <> 32
       OR p_command_id IS NULL OR p_payload_sha256 IS NULL OR octet_length(p_payload_sha256) <> 32
       OR p_status IS NULL OR p_status NOT IN ('accepted', 'running', 'succeeded', 'failed', 'rejected')
       OR p_result_code IS NULL OR p_result_code !~ '^[A-Za-z0-9_-]{1,64}$'
       OR p_result_json IS NULL OR jsonb_typeof(p_result_json) <> 'object'
       OR pg_column_size(p_result_json) > 8192 THEN
        RETURN FALSE;
    END IF;

    PERFORM 1 FROM public.socksdeck_nodes
     WHERE node_id = p_node_id AND agent_public_key_spki IS NOT NULL
       AND status IN ('pending', 'online', 'offline')
     FOR UPDATE;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    DELETE FROM public.socksdeck_agent_request_nonces
     WHERE node_id = p_node_id AND expires_at <= clock_timestamp();

    INSERT INTO public.socksdeck_agent_request_nonces(node_id, nonce_sha256, expires_at)
    VALUES (p_node_id, p_nonce_sha256, clock_timestamp() + INTERVAL '5 minutes')
    ON CONFLICT (node_id, nonce_sha256) DO NOTHING;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    -- A successful result may have committed while its HTTP response was lost.
    -- Accept an exact retry with a fresh nonce without duplicating audit or state transitions.
    IF EXISTS (
        SELECT 1
          FROM public.socksdeck_agent_commands
         WHERE command_id = p_command_id
           AND node_id = p_node_id
           AND payload_sha256 = p_payload_sha256
           AND status = p_status
           AND result_code = p_result_code
           AND result_json = p_result_json
           AND completed_at IS NOT NULL
    ) THEN
        RETURN TRUE;
    END IF;

    UPDATE public.socksdeck_agent_commands
       SET status = p_status,
           lease_expires_at = CASE WHEN p_status IN ('accepted', 'running')
               THEN LEAST(expires_at, clock_timestamp() + INTERVAL '60 seconds')
               ELSE lease_expires_at END,
           acknowledged_at = CASE WHEN p_status IN ('accepted', 'running') THEN COALESCE(acknowledged_at, clock_timestamp()) ELSE acknowledged_at END,
           completed_at = CASE WHEN p_status IN ('succeeded', 'failed', 'rejected') THEN clock_timestamp() ELSE NULL END,
           result_code = p_result_code,
           result_json = p_result_json
     WHERE command_id = p_command_id AND node_id = p_node_id
       AND payload_sha256 = p_payload_sha256
       AND status IN ('leased', 'accepted', 'running')
       AND expires_at > clock_timestamp()
       AND (lease_expires_at IS NULL OR lease_expires_at > clock_timestamp())
       AND ((status = 'leased' AND p_status IN ('accepted', 'running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'accepted' AND p_status IN ('running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'running' AND p_status IN ('succeeded', 'failed', 'rejected')));
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN RETURN FALSE; END IF;

    SELECT n.tenant_id, c.created_by_identity_id
      INTO target_tenant, target_actor
      FROM public.socksdeck_nodes AS n
      JOIN public.socksdeck_agent_commands AS c ON c.node_id = n.node_id
     WHERE n.node_id = p_node_id AND c.command_id = p_command_id;
    IF target_actor IS NOT NULL THEN
      INSERT INTO public.socksdeck_tenant_audit(
          audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
      ) VALUES (
        gen_random_uuid(), target_tenant, target_actor, 'node.agent.command.result',
        'agent_command', p_command_id,
        jsonb_build_object('nodeId', p_node_id, 'status', p_status, 'resultCode', p_result_code)
      );
    END IF;
    RETURN TRUE;
END
$record_agent_command_result$;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) FROM PUBLIC;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) FROM PUBLIC;

-- socksdeck:statement
ALTER FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) TO socksdeck_runtime;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) TO socksdeck_runtime;

       OR p_result_json IS NULL OR jsonb_typeof(p_result_json) <> 'object'
       OR pg_column_size(p_result_json) > 8192 THEN
        RETURN FALSE;
    END IF;

    PERFORM 1 FROM public.socksdeck_nodes
     WHERE node_id = p_node_id AND agent_public_key_spki IS NOT NULL
       AND status IN ('pending', 'online', 'offline')
     FOR UPDATE;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    DELETE FROM public.socksdeck_agent_request_nonces
     WHERE node_id = p_node_id AND expires_at <= clock_timestamp();

    INSERT INTO public.socksdeck_agent_request_nonces(node_id, nonce_sha256, expires_at)
    VALUES (p_node_id, p_nonce_sha256, clock_timestamp() + INTERVAL '5 minutes')
    ON CONFLICT (node_id, nonce_sha256) DO NOTHING;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    -- A successful result may have committed while its HTTP response was lost.
    -- Accept an exact retry with a fresh nonce without duplicating audit or state transitions.
    IF EXISTS (
        SELECT 1
          FROM public.socksdeck_agent_commands
         WHERE command_id = p_command_id
           AND node_id = p_node_id
           AND payload_sha256 = p_payload_sha256
           AND status = p_status
           AND result_code = p_result_code
           AND result_json = p_result_json
           AND completed_at IS NOT NULL
    ) THEN
        RETURN TRUE;
    END IF;

    UPDATE public.socksdeck_agent_commands
       SET status = p_status,
           lease_expires_at = CASE WHEN p_status IN ('accepted', 'running')
               THEN LEAST(expires_at, clock_timestamp() + INTERVAL '60 seconds')
               ELSE lease_expires_at END,
           acknowledged_at = CASE WHEN p_status IN ('accepted', 'running') THEN COALESCE(acknowledged_at, clock_timestamp()) ELSE acknowledged_at END,
           completed_at = CASE WHEN p_status IN ('succeeded', 'failed', 'rejected') THEN clock_timestamp() ELSE NULL END,
           result_code = p_result_code,
           result_json = p_result_json
     WHERE command_id = p_command_id AND node_id = p_node_id
       AND payload_sha256 = p_payload_sha256
       AND status IN ('leased', 'accepted', 'running')
       AND expires_at > clock_timestamp()
       AND (lease_expires_at IS NULL OR lease_expires_at > clock_timestamp())
       AND ((status = 'leased' AND p_status IN ('accepted', 'running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'accepted' AND p_status IN ('running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'running' AND p_status IN ('succeeded', 'failed', 'rejected')));
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN RETURN FALSE; END IF;

    SELECT n.tenant_id, c.created_by_identity_id
      INTO target_tenant, target_actor
      FROM public.socksdeck_nodes AS n
      JOIN public.socksdeck_agent_commands AS c ON c.node_id = n.node_id
     WHERE n.node_id = p_node_id AND c.command_id = p_command_id;
    IF target_actor IS NOT NULL THEN
      INSERT INTO public.socksdeck_tenant_audit(
          audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
      ) VALUES (
        gen_random_uuid(), target_tenant, target_actor, 'node.agent.command.result',
        'agent_command', p_command_id,
        jsonb_build_object('nodeId', p_node_id, 'status', p_status, 'resultCode', p_result_code)
      );
    END IF;
    RETURN TRUE;
END
$record_agent_command_result$;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) FROM PUBLIC;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) FROM PUBLIC;

-- socksdeck:statement
ALTER FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) TO socksdeck_runtime;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) TO socksdeck_runtime;

       OR p_result_json IS NULL OR jsonb_typeof(p_result_json) <> 'object'
       OR pg_column_size(p_result_json) > 8192 THEN
        RETURN FALSE;
    END IF;

    PERFORM 1 FROM public.socksdeck_nodes
     WHERE node_id = p_node_id AND agent_public_key_spki IS NOT NULL
       AND status IN ('pending', 'online', 'offline')
     FOR UPDATE;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    DELETE FROM public.socksdeck_agent_request_nonces
     WHERE node_id = p_node_id AND expires_at <= clock_timestamp();

    INSERT INTO public.socksdeck_agent_request_nonces(node_id, nonce_sha256, expires_at)
    VALUES (p_node_id, p_nonce_sha256, clock_timestamp() + INTERVAL '5 minutes')
    ON CONFLICT (node_id, nonce_sha256) DO NOTHING;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    -- A successful result may have committed while its HTTP response was lost.
    -- Accept an exact retry with a fresh nonce without duplicating audit or state transitions.
    IF EXISTS (
        SELECT 1
          FROM public.socksdeck_agent_commands
         WHERE command_id = p_command_id
           AND node_id = p_node_id
           AND payload_sha256 = p_payload_sha256
           AND status = p_status
           AND result_code = p_result_code
           AND result_json = p_result_json
           AND completed_at IS NOT NULL
    ) THEN
        RETURN TRUE;
    END IF;

    UPDATE public.socksdeck_agent_commands
       SET status = p_status,
           lease_expires_at = CASE WHEN p_status IN ('accepted', 'running')
               THEN LEAST(expires_at, clock_timestamp() + INTERVAL '60 seconds')
               ELSE lease_expires_at END,
           acknowledged_at = CASE WHEN p_status IN ('accepted', 'running') THEN COALESCE(acknowledged_at, clock_timestamp()) ELSE acknowledged_at END,
           completed_at = CASE WHEN p_status IN ('succeeded', 'failed', 'rejected') THEN clock_timestamp() ELSE NULL END,
           result_code = p_result_code,
           result_json = p_result_json
     WHERE command_id = p_command_id AND node_id = p_node_id
       AND payload_sha256 = p_payload_sha256
       AND status IN ('leased', 'accepted', 'running')
       AND expires_at > clock_timestamp()
       AND (lease_expires_at IS NULL OR lease_expires_at > clock_timestamp())
       AND ((status = 'leased' AND p_status IN ('accepted', 'running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'accepted' AND p_status IN ('running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'running' AND p_status IN ('succeeded', 'failed', 'rejected')));
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN RETURN FALSE; END IF;

    SELECT n.tenant_id, c.created_by_identity_id
      INTO target_tenant, target_actor
      FROM public.socksdeck_nodes AS n
      JOIN public.socksdeck_agent_commands AS c ON c.node_id = n.node_id
     WHERE n.node_id = p_node_id AND c.command_id = p_command_id;
    IF target_actor IS NOT NULL THEN
      INSERT INTO public.socksdeck_tenant_audit(
          audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
      ) VALUES (
        gen_random_uuid(), target_tenant, target_actor, 'node.agent.command.result',
        'agent_command', p_command_id,
        jsonb_build_object('nodeId', p_node_id, 'status', p_status, 'resultCode', p_result_code)
      );
    END IF;
    RETURN TRUE;
END
$record_agent_command_result$;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) FROM PUBLIC;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) FROM PUBLIC;

-- socksdeck:statement
ALTER FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) TO socksdeck_runtime;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) TO socksdeck_runtime;

       OR p_result_json IS NULL OR jsonb_typeof(p_result_json) <> 'object'
       OR pg_column_size(p_result_json) > 8192 THEN
        RETURN FALSE;
    END IF;

    PERFORM 1 FROM public.socksdeck_nodes
     WHERE node_id = p_node_id AND agent_public_key_spki IS NOT NULL
       AND status IN ('pending', 'online', 'offline')
     FOR UPDATE;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    DELETE FROM public.socksdeck_agent_request_nonces
     WHERE node_id = p_node_id AND expires_at <= clock_timestamp();

    INSERT INTO public.socksdeck_agent_request_nonces(node_id, nonce_sha256, expires_at)
    VALUES (p_node_id, p_nonce_sha256, clock_timestamp() + INTERVAL '5 minutes')
    ON CONFLICT (node_id, nonce_sha256) DO NOTHING;
    IF NOT FOUND THEN RETURN FALSE; END IF;

    -- A successful result may have committed while its HTTP response was lost.
    -- Accept an exact retry with a fresh nonce without duplicating audit or state transitions.
    IF EXISTS (
        SELECT 1
          FROM public.socksdeck_agent_commands
         WHERE command_id = p_command_id
           AND node_id = p_node_id
           AND payload_sha256 = p_payload_sha256
           AND status = p_status
           AND result_code = p_result_code
           AND result_json = p_result_json
           AND completed_at IS NOT NULL
    ) THEN
        RETURN TRUE;
    END IF;

    UPDATE public.socksdeck_agent_commands
       SET status = p_status,
           lease_expires_at = CASE WHEN p_status IN ('accepted', 'running')
               THEN LEAST(expires_at, clock_timestamp() + INTERVAL '60 seconds')
               ELSE lease_expires_at END,
           acknowledged_at = CASE WHEN p_status IN ('accepted', 'running') THEN COALESCE(acknowledged_at, clock_timestamp()) ELSE acknowledged_at END,
           completed_at = CASE WHEN p_status IN ('succeeded', 'failed', 'rejected') THEN clock_timestamp() ELSE NULL END,
           result_code = p_result_code,
           result_json = p_result_json
     WHERE command_id = p_command_id AND node_id = p_node_id
       AND payload_sha256 = p_payload_sha256
       AND status IN ('leased', 'accepted', 'running')
       AND expires_at > clock_timestamp()
       AND (lease_expires_at IS NULL OR lease_expires_at > clock_timestamp())
       AND ((status = 'leased' AND p_status IN ('accepted', 'running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'accepted' AND p_status IN ('running', 'succeeded', 'failed', 'rejected'))
         OR (status = 'running' AND p_status IN ('succeeded', 'failed', 'rejected')));
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN RETURN FALSE; END IF;

    SELECT n.tenant_id, c.created_by_identity_id
      INTO target_tenant, target_actor
      FROM public.socksdeck_nodes AS n
      JOIN public.socksdeck_agent_commands AS c ON c.node_id = n.node_id
     WHERE n.node_id = p_node_id AND c.command_id = p_command_id;
    IF target_actor IS NOT NULL THEN
      INSERT INTO public.socksdeck_tenant_audit(
          audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata
      ) VALUES (
        gen_random_uuid(), target_tenant, target_actor, 'node.agent.command.result',
        'agent_command', p_command_id,
        jsonb_build_object('nodeId', p_node_id, 'status', p_status, 'resultCode', p_result_code)
      );
    END IF;
    RETURN TRUE;
END
$record_agent_command_result$;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) FROM PUBLIC;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) FROM PUBLIC;

-- socksdeck:statement
ALTER FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_claim_agent_command(UUID, BYTEA) TO socksdeck_runtime;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB) TO socksdeck_runtime;
