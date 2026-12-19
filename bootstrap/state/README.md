# Optional training access and recovery

Omit training_access for the original template-only workflow. Supplying an operator_arn
and backup_bucket in training_access adds a versioned backup bucket and five IAM roles.
Use an independently verified same-account IAM user with TOTP. Review existing names
and policies before applying. The three SaliouTfStateWriter-<environment> roles cover
dev, test and staging only. Use MFA when assuming roles. Administrative access still
exists outside these roles. No production writer is installed.

SaliouTfBackupUpload can put one bootstrap snapshot key. SaliouTfBackupRecovery can
list its versions with an exact prefix and retrieve a selected version. Neither role
deletes versions. Both trust the same operator. This is not cross-account protection.
The backup bucket is not a backend. No copies are scheduled or uploaded by this code.
Keep encrypted local bootstrap state outside Git. Before live use, review first-run
recovery, test upload and version recovery with synthetic data in a separate rehearsal,
and verify a protected copy after each change. Never overwrite newer state blindly.
Do not remove training_access from a deployed configuration without a migration review.

## Training mode (default)

Supply owner, buckets with only nonproduction, and distinct roles for dev, test and staging.
Omit production_key. Without training_access, only policy templates are emitted.
The production settings below apply only with enable_production = true, both bucket names,
all four roles and a separately reviewed production KMS key. Never disable production on an
existing production deployment. Protect bootstrap state separately before any deployment.
This change does not activate the application backend or migrate state.

# Phase 7.2C local candidate

This independent bootstrap root proposes two buckets under one backend account in us-east-1. Dev, test and staging share nonproduction storage. Prod uses a separate bucket with an existing customer-managed regional KMS key. No KMS key is created. Role creation is opt-in. The owner, names, four distinct role ARNs and key ARN have no deployment defaults. Review name availability, account ownership, KMS key policy and key status before any operational use.

The innovative profile is the proposed training credential source only. The runner does not load it. Never put credentials in backend files. The templates under examples are inert with placeholder values. No application backend is configured. The bootstrap root has no configured backend either. Establish independent protected bootstrap state and recovery before any live use. Do not apply this draft.

The writer_templates output contains proposed identity policies for review, with no attachments. Verify trust, bucket policy, KMS scope and negative cross-environment access independently. The TLS deny applies to bucket and objects. Production writes must explicitly supply the approved key. Recovery operators need separate permissions. Retain noncurrent versions until retention and recovery are reviewed.

Use the default workspace only. The workspace prefix constrains listing and the object grants cover only the intended default-workspace key and lock. A deployment wrapper must enforce a trusted tuple of environment, backend account, bucket owner, region, role, key, workload account and isolated initialization directory. Check all CI and external writers before selecting native locks. Do not cut over while another writer uses a different locking mechanism.

Mocks exercise planned settings. They do not establish effective authorization, real locking, restoration or state continuity. Require separate approval for discovery, backups, lock contention and recovery tests, migration and deployment. Reconcile the 38 resource address moves separately.
