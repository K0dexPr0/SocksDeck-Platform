-- Stage 2E.2: pin temporary schemas behind trusted schemas in every privileged function.
-- Existing installations have already applied migrations 003-014, so this forward
-- migration updates stored function configuration without replaying historical migrations.

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_resolve_external_identity(VARCHAR, VARCHAR)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_list_active_memberships(VARCHAR, VARCHAR)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_enroll_agent_node(BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_get_agent_identity(UUID)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_record_agent_heartbeat(UUID, BYTEA)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_record_agent_telemetry(UUID, BYTEA, JSONB)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_bootstrap_local_owner(UUID, UUID, VARCHAR, VARCHAR, VARCHAR, VARCHAR)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_get_local_account_for_login(VARCHAR)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_validate_local_session(UUID, VARCHAR, VARCHAR, UUID)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_proxy_auth_snapshot()
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_protocol_config_snapshot()
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_get_protocol_client_credential(UUID)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_claim_agent_command(UUID, BYTEA)
    SET search_path = pg_catalog, public, pg_temp;

-- socksdeck:statement
ALTER FUNCTION public.socksdeck_record_agent_command_result(UUID, BYTEA, UUID, BYTEA, VARCHAR, VARCHAR, JSONB)
    SET search_path = pg_catalog, public, pg_temp;
