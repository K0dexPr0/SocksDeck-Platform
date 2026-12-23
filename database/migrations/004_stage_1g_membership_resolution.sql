-- Stage 1G: resolve only the authenticated identity's active tenant memberships.
-- The SECURITY DEFINER owner is a dedicated NOLOGIN BYPASSRLS role with SELECT-only
-- access to tenant/membership tables and INSERT+SELECT on the external identity map.
-- It is intentionally not the API runtime role and must never be granted to logins.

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
    ON CONFLICT (issuer, subject) DO NOTHING;

    SELECT identity_id INTO resolved_id
      FROM public.socksdeck_external_identities
     WHERE issuer = p_issuer AND subject = p_subject;

    RETURN resolved_id;
END;
$$;

CREATE OR REPLACE FUNCTION socksdeck_list_active_memberships(
    p_issuer VARCHAR(512),
    p_subject VARCHAR(512)
) RETURNS TABLE (
    tenant_id UUID,
    slug VARCHAR(63),
    display_name VARCHAR(160),
    role VARCHAR(16)
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF p_issuer IS NULL OR length(btrim(p_issuer)) NOT BETWEEN 1 AND 512
       OR p_subject IS NULL OR length(btrim(p_subject)) NOT BETWEEN 1 AND 512 THEN
        RAISE EXCEPTION 'Invalid external identity';
    END IF;

    RETURN QUERY
    SELECT t.tenant_id, t.slug, t.display_name, m.role
      FROM public.socksdeck_external_identities AS i
      JOIN public.socksdeck_tenant_memberships AS m ON m.identity_id = i.identity_id
      JOIN public.socksdeck_tenants AS t ON t.tenant_id = m.tenant_id
     WHERE i.issuer = p_issuer
       AND i.subject = p_subject
       AND m.status = 'active'
       AND t.status = 'active'
     ORDER BY t.display_name, t.tenant_id;
END;
$$;

REVOKE CREATE ON SCHEMA public FROM PUBLIC;

REVOKE ALL ON FUNCTION socksdeck_resolve_external_identity(VARCHAR, VARCHAR) FROM PUBLIC;
REVOKE ALL ON FUNCTION socksdeck_list_active_memberships(VARCHAR, VARCHAR) FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO socksdeck_identity_resolver;
GRANT SELECT, INSERT ON TABLE socksdeck_external_identities TO socksdeck_identity_resolver;
GRANT SELECT ON TABLE socksdeck_tenants, socksdeck_tenant_memberships TO socksdeck_identity_resolver;
GRANT CREATE ON SCHEMA public TO socksdeck_identity_resolver;
ALTER FUNCTION socksdeck_resolve_external_identity(VARCHAR, VARCHAR) OWNER TO socksdeck_identity_resolver;
ALTER FUNCTION socksdeck_list_active_memberships(VARCHAR, VARCHAR) OWNER TO socksdeck_identity_resolver;
REVOKE CREATE ON SCHEMA public FROM socksdeck_identity_resolver;

GRANT EXECUTE ON FUNCTION socksdeck_resolve_external_identity(VARCHAR, VARCHAR) TO socksdeck_runtime;
GRANT EXECUTE ON FUNCTION socksdeck_list_active_memberships(VARCHAR, VARCHAR) TO socksdeck_runtime;
