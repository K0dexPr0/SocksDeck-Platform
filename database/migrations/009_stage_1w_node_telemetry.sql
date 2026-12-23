-- Stage 1W: replay-protected, body-signed remote node telemetry.
-- The API runtime receives EXECUTE only. The authenticator role owns this narrow function.

-- socksdeck:statement
ALTER TABLE socksdeck_nodes
    ADD COLUMN IF NOT EXISTS telemetry_snapshot JSONB NULL,
    ADD COLUMN IF NOT EXISTS telemetry_collected_at TIMESTAMPTZ NULL;

-- socksdeck:statement
ALTER TABLE socksdeck_nodes
    DROP CONSTRAINT IF EXISTS ck_socksdeck_nodes_telemetry_snapshot;

-- socksdeck:statement
ALTER TABLE socksdeck_nodes
    ADD CONSTRAINT ck_socksdeck_nodes_telemetry_snapshot
    CHECK (
        (telemetry_snapshot IS NULL AND telemetry_collected_at IS NULL)
        OR
        (telemetry_snapshot IS NOT NULL
         AND jsonb_typeof(telemetry_snapshot) = 'object'
         AND pg_column_size(telemetry_snapshot) <= 32768
         AND telemetry_collected_at IS NOT NULL)
    );

-- socksdeck:statement
CREATE OR REPLACE FUNCTION socksdeck_record_agent_telemetry(
    p_node_id UUID,
    p_nonce_sha256 BYTEA,
    p_telemetry JSONB
) RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $agent_telemetry$
DECLARE
    inserted_rows INTEGER;
    updated_rows INTEGER;
    collected_at TIMESTAMPTZ;
BEGIN
    IF p_node_id IS NULL
       OR p_nonce_sha256 IS NULL
       OR octet_length(p_nonce_sha256) <> 32
       OR p_telemetry IS NULL
       OR jsonb_typeof(p_telemetry) <> 'object'
       OR pg_column_size(p_telemetry) > 32768
       OR NOT (p_telemetry ? 'collectedAt') THEN
        RETURN FALSE;
    END IF;

    BEGIN
        collected_at := (p_telemetry->>'collectedAt')::timestamptz;
    EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN
        RETURN FALSE;
    END;

    IF collected_at IS NULL
       OR collected_at < clock_timestamp() - interval '10 minutes'
       OR collected_at > clock_timestamp() + interval '1 minute' THEN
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
           updated_at = clock_timestamp(),
           telemetry_snapshot = p_telemetry,
           telemetry_collected_at = collected_at
     WHERE node_id = p_node_id
       AND status IN ('pending', 'online', 'offline');

    GET DIAGNOSTICS updated_rows = ROW_COUNT;
    RETURN updated_rows = 1;
END
$agent_telemetry$;

-- socksdeck:statement
REVOKE ALL ON FUNCTION socksdeck_record_agent_telemetry(UUID, BYTEA, JSONB) FROM PUBLIC;

-- socksdeck:statement
GRANT USAGE ON SCHEMA public TO socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT CREATE ON SCHEMA public TO socksdeck_agent_authenticator;

-- socksdeck:statement
ALTER FUNCTION socksdeck_record_agent_telemetry(UUID, BYTEA, JSONB)
    OWNER TO socksdeck_agent_authenticator;

-- socksdeck:statement
REVOKE CREATE ON SCHEMA public FROM socksdeck_agent_authenticator;

-- socksdeck:statement
GRANT EXECUTE ON FUNCTION socksdeck_record_agent_telemetry(UUID, BYTEA, JSONB)
    TO socksdeck_runtime;
