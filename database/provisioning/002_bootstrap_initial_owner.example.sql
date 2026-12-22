\set ON_ERROR_STOP on
\if :{?issuer}
\else
  \echo 'Required psql variable: issuer (exact HTTPS OIDC issuer)'
  \quit 64
\endif
\if :{?subject}
\else
  \echo 'Required psql variable: subject (exact OIDC sub claim)'
  \quit 64
\endif
\if :{?tenant_slug}
\else
  \echo 'Required psql variable: tenant_slug'
  \quit 64
\endif
\if :{?tenant_display_name}
\else
  \echo 'Required psql variable: tenant_display_name'
  \quit 64
\endif

BEGIN;

CREATE TEMP TABLE socksdeck_bootstrap_args ON COMMIT DROP AS
SELECT :'issuer'::text AS issuer,
       :'subject'::text AS subject,
       :'tenant_slug'::text AS tenant_slug,
       :'tenant_display_name'::text AS tenant_display_name;

DO $bootstrap$
DECLARE
    args RECORD;
    v_identity_id UUID;
    v_tenant_id UUID;
    v_existing_role VARCHAR(16);
    v_existing_status VARCHAR(16);
BEGIN
    SELECT * INTO STRICT args FROM socksdeck_bootstrap_args;

    IF args.issuer !~ '^https://' OR length(args.issuer) > 512
       OR length(btrim(args.subject)) NOT BETWEEN 1 AND 512
       OR args.tenant_slug !~ '^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])$'
       OR length(btrim(args.tenant_display_name)) NOT BETWEEN 1 AND 160 THEN
        RAISE EXCEPTION 'Invalid initial owner or tenant bootstrap arguments';
    END IF;

    SELECT identity_id INTO v_identity_id
      FROM public.socksdeck_external_identities
     WHERE issuer = args.issuer AND subject = args.subject;

    IF v_identity_id IS NULL THEN
        INSERT INTO public.socksdeck_external_identities (identity_id, issuer, subject)
        VALUES (gen_random_uuid(), args.issuer, args.subject)
        RETURNING identity_id INTO v_identity_id;
    END IF;

    SELECT tenant_id INTO v_tenant_id
      FROM public.socksdeck_tenants
     WHERE slug = args.tenant_slug;

    IF v_tenant_id IS NULL THEN
        INSERT INTO public.socksdeck_tenants (tenant_id, slug, display_name, status)
        VALUES (gen_random_uuid(), args.tenant_slug, args.tenant_display_name, 'active')
        RETURNING tenant_id INTO v_tenant_id;
    ELSIF NOT EXISTS (
        SELECT 1 FROM public.socksdeck_tenants
         WHERE tenant_id = v_tenant_id
           AND display_name = args.tenant_display_name
           AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Tenant slug already exists with different metadata or inactive status';
    END IF;

    SELECT role, status INTO v_existing_role, v_existing_status
      FROM public.socksdeck_tenant_memberships
     WHERE tenant_id = v_tenant_id AND identity_id = v_identity_id;

    IF FOUND THEN
        IF v_existing_role <> 'owner' OR v_existing_status <> 'active' THEN
            RAISE EXCEPTION 'Existing membership is not an active owner; refusing automatic privilege escalation';
        END IF;
    ELSE
        IF EXISTS (
            SELECT 1 FROM public.socksdeck_tenant_memberships
             WHERE tenant_id = v_tenant_id
        ) THEN
            RAISE EXCEPTION 'Tenant already has members; this bootstrap script only initializes an empty tenant';
        END IF;

        INSERT INTO public.socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
        VALUES (v_tenant_id, v_identity_id, 'owner', 'active');
    END IF;
END
$bootstrap$;

COMMIT;
