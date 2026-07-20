# SCOPE.md — terraform-google-instance-template

> Lightweight SCOPE.md for a **standalone** module (this suite's definition: single keystone
> resource, no natural `for_each`-managed child collection), drafted alongside the README rather
> than as a dedicated pre-authoring step.

## Design intent

Provisions a single, wholly immutable `google_compute_instance_template` as a versioned,
disposable rollout artifact. Because every argument on this resource is force-new at the GCE API
level, this module's entire design centers on making template *replacement* safe and cheap: the
house pattern is `name_prefix` (never a fixed `name`) paired with
`lifecycle { create_before_destroy = true }`, so a caller can change any input and get a new
template created before the old one is destroyed, with no window where no template exists at all.
This module does not manage the consumer of the template (a managed instance group, or a
standalone instance created directly from the template) — it only produces the template and emits
identity references (`self_link` / `self_link_unique`) for a sibling module to consume.

## In scope

- `google_compute_instance_template.this` (single keystone resource)

In-scope nested blocks/fields: `disk` (unified boot+data disk block, at least one entry, exactly
one `boot = true`), `network_interface` (incl. `access_config` gated by
`assign_external_ip`, `alias_ip_range`), `service_account`, `scheduling` (preemptible/
automatic_restart/on_host_maintenance/provisioning_model/instance_termination_action subset),
`shielded_instance_config`, `guest_accelerator`, `advanced_machine_features`, `labels`, `timeouts`
(create/delete only — no update timeout exists on this resource).

Deliberately out of scope for v1.0.0 (see variables.tf's file-header scope-decision note for full
rationale): `confidential_instance_config`, `network_performance_config`,
`reservation_affinity`, `disk.source_image_encryption_key` / `disk.source_snapshot_encryption_key`
(CSEK for the source image/snapshot), `disk.resource_manager_tags` / top-level
`resource_manager_tags`, `disk.provisioned_iops` / `disk.provisioned_throughput` /
`disk.storage_pool` (Hyperdisk-specific), `disk.architecture`, `disk.guest_os_features`,
`network_interface`'s IPv6/dynamic-NIC fields, and `scheduling`'s sole-tenant/advanced
SPOT-lifecycle fields.

## Out of scope / consumed by id

- The managed instance group (or standalone instance) that actually consumes this template —
  owned by `terraform-google-managed-instance-group` (or a caller creating
  `google_compute_instance_from_template` directly), which references this module's `self_link` /
  `self_link_unique` output.
- The subnetwork referenced by `network_interfaces[*].subnetwork` — owned by
  `terraform-google-vpc-network`, consumed here by self_link only.
- The service account referenced by `service_account_email` — owned by
  `terraform-google-service-account`, consumed here by email only.
- Firewall rules matching `var.tags` via `target_tags` — owned by `terraform-google-firewall-policy`.
- Any CMEK key referenced by `disks[*].disk_encryption_key.kms_key_self_link` — owned by
  `terraform-google-kms-keyring`, never defaulted to a specific key by this module.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `network_interfaces[*].subnetwork` | `string` (self_link) | `terraform-google-vpc-network` |
| `service_account_email` | `string` (email) | `terraform-google-service-account` |
| `disks[*].disk_encryption_key.kms_key_self_link` | `string` (self_link, optional) | `terraform-google-kms-keyring` |

## 🔑 Required IAM Roles

- `roles/compute.instanceAdmin.v1` on the target project (create/modify/delete instance templates)

## ☁️ GCP Prerequisites

- `compute.googleapis.com` API enabled on the target project (via `terraform-google-project-services`,
  applied before this module per this suite's recommended module-ordering convention)

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Terraform-internal resource identifier | Reference only |
| `self_link` | URI of the created template | `terraform-google-managed-instance-group`'s `instance_template_self_link` input |
| `self_link_unique` | Uniquely-identifying URI for this specific template incarnation | A MIG `version.instance_template` argument that wants the stronger eventual-consistency guarantee |
| `name` | Realized template name (whichever of `name`/`name_prefix`/auto-generated actually took effect) | Reference / tagging in calling compositions |
| `numeric_id` | GCE's own numeric template identifier | Reference only |

## Provider gotchas

- **The entire resource is immutable.** Every argument in `variables.tf` is effectively force-new —
  there is no in-place update path at the GCE API level for an instance template, unlike
  `google_compute_instance` (which allows some in-place changes via
  `allow_stopping_for_update`). Any configuration change destroys the existing template and
  creates a new one.
- **`name_prefix` + `lifecycle { create_before_destroy = true }` is the house pattern** for rolling
  template versions without downtime. A fixed `name` combined with `create_before_destroy` risks a
  duplicate-name collision, since Terraform would attempt to create the replacement under the same
  name before destroying the original.
- **`disk` is a single unified block** (not separate `boot_disk`/`attached_disk` resources as on
  `google_compute_instance`), with no nested `initialize_params` — image/size/type fields sit
  directly on each `disk` entry, and exactly one entry must set `boot = true`.
- **`access_config.public_ptr_domain_name` is computed-only** on this resource (settable on
  `google_compute_instance`, not here) — do not attempt to set it.
- **`timeouts` supports only `create`/`delete`** — there is no `update` timeout on this resource.
- Downstream compositions that grant IAM access to the attached service account and then
  immediately reference this template should account for GCP's IAM propagation lag (up to ~60
  seconds) before relying on that access from instances created off this template.

## Design decisions

- `disks` and `network_interfaces` are modeled as ordered lists (not `for_each`-keyed maps) because
  GCE assigns device/interface ordering by list position, and this module's `assign_external_ip`
  gate and boot-disk validation both key off specific list semantics (index 0 for network
  interfaces; exactly one `boot = true` entry for disks) — matching
  `terraform-google-compute-instance`'s precedent for the same reasoning.
- `disk_type` is deliberately not constrained by a closed `validation {}` list, for the same reason
  this suite's own SCOPE.md convention gives for not hardcoding a region allow-list: GCP adds new disk
  type families (Hyperdisk generations) over time, and a hardcoded list would go stale.
- `service_account {}` is always rendered (never gated as optional) so the secure-by-default empty
  `service_account_scopes` list actually takes effect, rather than letting GCP fall back to a
  broader historical default scope set.
