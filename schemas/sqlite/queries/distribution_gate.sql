-- ============================================================================
-- Query:     schemas/sqlite/queries/distribution_gate.sql (MKB-84 / Deliverable 1 v1.0.4)
-- Schema:    schemas/sqlite/001_catalog.sql (books, works, jurisdictions,
--            evidence_artifacts, content_artifacts, rights_manifest)
-- Parameters: :book_id, :edition_id, :territory_code, :as_of_utc
-- Purpose:   Deterministic Fail-Closed Evaluator separating:
--              (A) Rights Eligibility  (is_rights_eligible / rights_decision_reason)
--              (B) Artifact Readiness  (is_artifact_ready  / artifact_readiness_reason)
--              (C) Final Distribution  (is_distributable = A AND B / decision_reason)
--              (D) Live Evidence-Backed Print-Parity Provenance (MKB-83)
--                  (effective_print_parity_status, effective_text_provenance_level,
--                   is_trusted_verified_parity_badge, parity_badge_suppression_reason)
-- ============================================================================

WITH valid_territory AS (
    SELECT j.territory_code
    FROM jurisdictions j
    WHERE j.territory_code = :territory_code
      AND j.territory_code != 'GLOBAL'
      AND j.is_active = 1
),
candidate_policy AS (
    SELECT
        rm.*,
        ea.artifact_type      AS evidence_artifact_type,
        ea.verification_state AS evidence_verification_state,
        ea.artifact_sha256    AS evidence_artifact_sha256,
        CASE WHEN rm.territory_code = :territory_code THEN 1 ELSE 2 END AS precedence_rank
    FROM rights_manifest rm
    JOIN valid_territory vt ON 1 = 1
    LEFT JOIN evidence_artifacts ea ON ea.evidence_ref = rm.supporting_evidence_ref
    WHERE rm.book_id = :book_id
      AND rm.edition_id = :edition_id
      AND rm.territory_code IN (vt.territory_code, 'GLOBAL')
    ORDER BY precedence_rank ASC
    LIMIT 1
),
evaluated AS (
    SELECT
        b.book_id,
        b.edition_id,
        b.work_id,
        coalesce(w.underlying_text_status, b.underlying_text_status) AS underlying_text_status,
        b.text_provenance_level,
        b.print_parity_status,
        b.print_parity_evidence_ref,
        b.print_parity_coverage,
        pea.artifact_type      AS parity_evidence_type,
        pea.verification_state AS parity_evidence_state,
        CASE
            WHEN b.print_parity_status = 'NOT_VERIFIED' THEN 'NOT_VERIFIED'
            WHEN pea.artifact_type = 'PARITY_AUDIT_LOG' AND pea.verification_state = 'VERIFIED' THEN b.print_parity_status
            ELSE 'NOT_VERIFIED'
        END AS effective_print_parity_status,
        CASE
            WHEN b.text_provenance_level = 'LEVEL_1_PRINT_VERIFIED_PROOFREAD'
             AND NOT (
                 b.print_parity_status = 'VERIFIED'
                 AND pea.artifact_type = 'PARITY_AUDIT_LOG'
                 AND pea.verification_state = 'VERIFIED'
             )
            THEN 'LEVEL_2_DIGITIZED_UNICODE'
            ELSE b.text_provenance_level
        END AS effective_text_provenance_level,
        CASE
            WHEN b.print_parity_status = 'VERIFIED'
             AND pea.artifact_type = 'PARITY_AUDIT_LOG'
             AND pea.verification_state = 'VERIFIED'
            THEN 1 ELSE 0
        END AS is_trusted_verified_parity_badge,
        CASE
            WHEN b.print_parity_status = 'NOT_VERIFIED' THEN 'NONE'
            WHEN pea.artifact_type = 'PARITY_AUDIT_LOG' AND pea.verification_state = 'VERIFIED' THEN 'NONE'
            WHEN pea.evidence_ref IS NULL THEN 'SUPPRESSED_PARITY_EVIDENCE_MISSING'
            WHEN pea.artifact_type != 'PARITY_AUDIT_LOG' THEN 'SUPPRESSED_PARITY_EVIDENCE_INVALID_TYPE'
            ELSE 'SUPPRESSED_PARITY_EVIDENCE_' || pea.verification_state
        END AS parity_badge_suppression_reason,
        b.version             AS book_revision,
        b.db_sha256           AS content_sha256,
        ca.artifact_id,
        ca.storage_ref,
        ca.artifact_sha256    AS registered_artifact_sha256,
        ca.byte_size          AS artifact_byte_size,
        ca.verification_state AS artifact_verification_state,
        :territory_code AS requested_territory,
        CASE WHEN EXISTS (SELECT 1 FROM valid_territory) THEN 1 ELSE 0 END AS is_valid_territory,
        cp.rights_id,
        cp.policy_version,
        cp.territory_code AS matched_territory,
        cp.distribution_clearance,
        cp.rights_tier,
        cp.license_basis,
        cp.critical_edition_apparatus_cleared,
        cp.supporting_evidence_ref,
        cp.evidence_artifact_type,
        cp.evidence_verification_state,
        cp.effective_from_utc,
        cp.expires_at_utc,
        cp.review_due_utc,
        cp.overdue_review_policy,
        CASE
            WHEN NOT EXISTS (SELECT 1 FROM valid_territory) THEN 0
            WHEN cp.rights_id IS NULL THEN 0
            WHEN cp.distribution_clearance != 'CLEARED' THEN 0
            WHEN cp.critical_edition_apparatus_cleared != 1 THEN 0
            WHEN cp.supporting_evidence_ref IS NULL THEN 0
            WHEN coalesce(cp.evidence_artifact_type, '') NOT IN ('LEGAL_MEMO', 'PUBLISHER_GRANT', 'LICENSE_SNAPSHOT') THEN 0
            WHEN coalesce(cp.evidence_verification_state, '') != 'VERIFIED' THEN 0
            WHEN cp.effective_from_utc > :as_of_utc THEN 0
            WHEN cp.expires_at_utc IS NOT NULL AND cp.expires_at_utc <= :as_of_utc THEN 0
            WHEN cp.review_due_utc <= :as_of_utc AND cp.overdue_review_policy = 'BLOCK_DISTRIBUTION' THEN 0
            WHEN NOT EXISTS (
                SELECT 1
                FROM json_each(cp.permitted_uses_json) AS pu
                WHERE pu.value = 'OFFLINE_BUNDLE_DISTRIBUTION'
            ) THEN 0
            ELSE 1
        END AS is_rights_eligible,
        CASE
            WHEN NOT EXISTS (SELECT 1 FROM valid_territory) THEN 'DENY_INVALID_OR_UNSUPPORTED_TERRITORY'
            WHEN cp.rights_id IS NULL THEN 'DENY_NO_RIGHTS_RECORD'
            WHEN cp.distribution_clearance != 'CLEARED' THEN 'DENY_CLEARANCE_' || cp.distribution_clearance
            WHEN cp.critical_edition_apparatus_cleared != 1 THEN 'DENY_APPARATUS_NOT_CLEARED'
            WHEN cp.supporting_evidence_ref IS NULL THEN 'DENY_EVIDENCE_MISSING'
            WHEN coalesce(cp.evidence_artifact_type, '') NOT IN ('LEGAL_MEMO', 'PUBLISHER_GRANT', 'LICENSE_SNAPSHOT') THEN 'DENY_INVALID_EVIDENCE_TYPE'
            WHEN coalesce(cp.evidence_verification_state, '') != 'VERIFIED' THEN 'DENY_EVIDENCE_NOT_VERIFIED'
            WHEN cp.effective_from_utc > :as_of_utc THEN 'DENY_NOT_YET_EFFECTIVE'
            WHEN cp.expires_at_utc IS NOT NULL AND cp.expires_at_utc <= :as_of_utc THEN 'DENY_EXPIRED_AT_RUNTIME'
            WHEN cp.review_due_utc <= :as_of_utc AND cp.overdue_review_policy = 'BLOCK_DISTRIBUTION' THEN 'DENY_REVIEW_OVERDUE'
            WHEN NOT EXISTS (
                SELECT 1
                FROM json_each(cp.permitted_uses_json) AS pu
                WHERE pu.value = 'OFFLINE_BUNDLE_DISTRIBUTION'
            ) THEN 'DENY_OFFLINE_DISTRIBUTION_NOT_PERMITTED'
            ELSE 'ALLOW_RIGHTS_ELIGIBLE'
        END AS rights_decision_reason,
        CASE
            WHEN b.db_sha256 IS NULL OR length(b.db_sha256) != 64 THEN 0
            WHEN ca.artifact_id IS NULL THEN 0
            WHEN ca.artifact_sha256 != b.db_sha256 THEN 0
            WHEN ca.byte_size IS NULL OR ca.byte_size <= 0 THEN 0
            WHEN length(trim(coalesce(ca.storage_ref, ''))) = 0 THEN 0
            WHEN ca.verification_state != 'VERIFIED' THEN 0
            ELSE 1
        END AS is_artifact_ready,
        CASE
            WHEN b.db_sha256 IS NULL OR length(b.db_sha256) != 64 THEN 'NOT_READY_MISSING_CONTENT_SHA256'
            WHEN ca.artifact_id IS NULL THEN 'NOT_READY_NO_ARTIFACT_FOR_REVISION'
            WHEN ca.artifact_sha256 != b.db_sha256 THEN 'NOT_READY_ARTIFACT_HASH_MISMATCH'
            WHEN ca.byte_size IS NULL OR ca.byte_size <= 0 THEN 'NOT_READY_INVALID_BYTE_SIZE'
            WHEN length(trim(coalesce(ca.storage_ref, ''))) = 0 THEN 'NOT_READY_MISSING_STORAGE_REF'
            WHEN ca.verification_state != 'VERIFIED' THEN 'NOT_READY_ARTIFACT_NOT_VERIFIED_' || ca.verification_state
            ELSE 'READY_VERIFIED_CONTENT_ARTIFACT'
        END AS artifact_readiness_reason,
        CASE
            WHEN cp.rights_id IS NOT NULL AND cp.review_due_utc <= :as_of_utc THEN 1
            ELSE 0
        END AS review_overdue_flag
    FROM books b
    LEFT JOIN works w ON w.work_id = b.work_id
    LEFT JOIN evidence_artifacts pea
           ON pea.evidence_ref = b.print_parity_evidence_ref
    LEFT JOIN content_artifacts ca
           ON ca.book_id = b.book_id
          AND ca.edition_id = b.edition_id
          AND ca.book_revision = b.version
    LEFT JOIN candidate_policy cp
           ON cp.book_id = b.book_id
          AND cp.edition_id = b.edition_id
    WHERE b.book_id = :book_id
      AND b.edition_id = :edition_id
)
SELECT
    ev.*,
    CASE
        WHEN ev.is_rights_eligible = 1 AND ev.is_artifact_ready = 1 THEN 1
        ELSE 0
    END AS is_distributable,
    CASE
        WHEN ev.is_rights_eligible = 0 THEN ev.rights_decision_reason
        WHEN ev.is_artifact_ready = 0 THEN 'DENY_ARTIFACT_' || ev.artifact_readiness_reason
        ELSE 'ALLOW_DISTRIBUTABLE'
    END AS decision_reason
FROM evaluated ev;
