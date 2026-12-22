-- Stage 1G: safely enumerate the authenticated identity's active tenant memberships.
-- Call only with issuer/subject claims from a JWT already validated by the OIDC handler.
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
SET search_path = pg_catalog, public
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
       AND i.issuer = p_issuer
       AND m.status = 'active'
       AND t.status = 'active'
     ORDER BY t.display_name, t.tenant_id;
END;
$$;

REVOKE ALL ON FUNCTION socksdeck_list_active_memberships(VARCHAR, VARCHAR) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION socksdeck_list_active_memberships(VARCHAR, VARCHAR) TO socksdeck_runtime;
