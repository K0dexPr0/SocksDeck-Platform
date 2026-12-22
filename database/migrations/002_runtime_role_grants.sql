-- Apply as the dedicated migration owner after database roles have been provisioned.
-- The API login must be a member of socksdeck_runtime, never the owner of these tables.

REVOKE ALL ON TABLE socksdeck_operation_approvals FROM PUBLIC;
REVOKE ALL ON TABLE socksdeck_operation_audit FROM PUBLIC;

GRANT USAGE ON SCHEMA public TO socksdeck_runtime;

GRANT SELECT, INSERT, UPDATE
    ON TABLE socksdeck_operation_approvals
    TO socksdeck_runtime;

GRANT SELECT, INSERT
    ON TABLE socksdeck_operation_audit
    TO socksdeck_runtime;

GRANT USAGE, SELECT
    ON SEQUENCE socksdeck_operation_audit_sequence_id_seq
    TO socksdeck_runtime;

REVOKE UPDATE, DELETE, TRUNCATE
    ON TABLE socksdeck_operation_audit
    FROM socksdeck_runtime;

-- Deliberately no UPDATE/DELETE/TRUNCATE grants on the audit table.
-- Runtime credentials must not own either table or the sequence.
