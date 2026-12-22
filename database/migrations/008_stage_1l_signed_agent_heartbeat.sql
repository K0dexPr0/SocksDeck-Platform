-- Stage 1L: replay-protected, signed agent heartbeat.
-- The API runtime receives EXECUTE only; it never receives BYPASSRLS or direct nonce-table access.
-- socksdeck:statement
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'socksdeck_agent_authenticator') THEN
        CREATE ROLE socksdeck_agent_authenticator NOLOGIN BYPASSRLS;
    END IF;
END
$$;

-- socksdeck:statement
CREATE TABLE IF NOT EXISTS socksdeck_agent_request_nonces (
    node_id UUID NOT NULL REFERENCES socksdeck_nodes(node_id) ON DELETE CASCADE,
    nonce_sha256 BYTEA NOT NULL CHECK (octet_length(nonce_sha256) = 32),
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    expires_at TIMESTAMPTZ NOT NULL CHECK (expires_at > created_at),
    PRIMARY KEY (node_id, nonce_sha256)
);

-- socksdeck:statement
CREATE INDEX IF NOT EXISTS ix_socksdeck_agent_request_nonces_expiry
    ON socksdeck_agent_request_nonces (expires_at);

-- socksdeck:statement
REVOKE ALL ON TABLE socksdeck_agent_request_nonces FROM PUBLIC;

-- socksdeck:statement
CREATE OR REPLACE FUNCTION socksdeck_get_agent_identity(p_node_id UUID)
RETURNS TABLE (public_key_spki BYTEA, node_status VARCHAR(16))
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $agent_identity$
    SELECT n.agent_public_key_spki, n.status
      FROM public.socksdeck_nodes AS n
     WHERE n.node_id = p_node_id
       AND n.agent_public_key_spki IS NOT NULL
       AND n.agent_key_fingerprint IS NOT NULL
       AND n.status IN ('pending', 'online', 'offline')
$agent_identity$;

-- socksdeck:statement
CREATE OR REPLACE FUNCTION socksdeck_record_agent_heartbeat(
    p_node_id UUID,
    p_nonce_sha256 BYTEA
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $agent_heartbeat$
DECLARE
    inserted_rows INTEGER;
    updated_rows INTEGER;
BEGIN
    IF p_node_id IS NULL OR p_nonce_sha256 IS NULL OR octet_length(p_nonce_sha256) <> 32 THEN
        RETURN FALSE;
    END IF;

    PERFORM 1
      FROM public.socksdeck_nodes
     WHERE node_id = p_node_id
       AND agent_public_key_spki IS NOT NULL
       AND status IN ('pending', 'online', 'offline')
     FOR UPDATE;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    DELETE FROM public.socksdeck_agent_request_nonces
     WHERE node_id = p_node_id
       AND expires_at <= clock_timestamp();

    INSERT INTO public.socksdeck_agent_request_nonces
        (node_id, nonce_sha256, expires_at)
    VALUES
        (p_node_id, p_nonce_sha256, clock_timestamp() + interval '5 minutes')
    ON CONFLICT (node_id, nonce_sha256) DO NOTHING;

    GET DIAGNOSTICS inserted_rows = ROW_COUNT;
    IF inserted_rows <> 1 THEN
        RETURN FALSE;
    END IF;

    UPDATE public.socksdeck_nodes
       SET status = 'online',
           last_seen_at = clock_timestamp(),
           updated_at = clock_timestamp()
     WHERE node_id = p_node_id
       AND status IN ('pending', 'online', 'offline');

    GET DIAGNOSTICS updated_rows = ROW_COUNT;
    RETURN updated_rows = 1;
END
$agent_heartbeat$;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_get_agent_identity(UUID) FROM PUBLIC;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_record_agent_heartbeat(UUID, BYTEA) FROM PUBLIC;

-- socksdeck:statement
GRANT USAGE ON SCHEMA public TO socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT SELECT, UPDATE ON TABLE socksdeck_nodes TO socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT SELECT, INSERT, DELETE ON TABLE socksdeck_agent_request_nonces TO socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT CREATE ON SCHEMA public TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_get_agent_identity(UUID) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_record_agent_heartbeat(UUID, BYTEA) OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_get_agent_identity(UUID) TO socksdeck_runtime;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_record_agent_heartbeat(UUID, BYTEA) TO socksdeck_runtime;
