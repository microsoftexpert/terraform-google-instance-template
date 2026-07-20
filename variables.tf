# variables.tf — terraform-google-instance-template
#
# google_compute_instance_template verified against the live provider schema
# (hashicorp/google ~> 7.0, schema-JSON fallback at C:\tmp\gcp_schema\schema.json
# because the live provider documentation's chunked reference mixed
# google_compute_instance_template resource content with its own data-source
# variant (name/filter/self_link_unique lookup arguments) and with
# google_compute_region_instance_template, so the schema-JSON ground truth was
# used to disambiguate the resource's real argument set field-for-field).
#
# ⚠️⚠️ MANDATORY GOTCHA — THE ENTIRE RESOURCE IS IMMUTABLE ⚠️⚠️
# google_compute_instance_template has NO in-place update path at the GCE API
# level: every single argument in this file is effectively force-new. There is
# no "resize the boot disk" or "bump the machine type" partial update like
# google_compute_instance sometimes allows via allow_stopping_for_update — ANY
# change to ANY argument here destroys the existing template and creates a new
# one under a new identity. This is expected/by-design for instance templates
# (they are meant to be immutable, versioned rollout artifacts consumed by
# terraform-google-managed-instance-group), not a bug in this module.
#
# HOUSE PATTERN — name_prefix + create_before_destroy: because the resource is
# wholly immutable, this module's naming variables (var.name / var.name_prefix)
# are designed around `name_prefix` as the recommended choice, paired with
# main.tf's `lifecycle { create_before_destroy = true }`. A fixed `var.name`
# conflicts with that lifecycle rule in practice — Terraform would try to
# create the replacement template under the SAME name before destroying the
# old one, which the GCE API rejects as a duplicate-name collision. Always
# supply `name_prefix`, never a fixed `name`, when you want zero-downtime
# template rollouts consumed by a managed instance group's rolling update.
#
# SCOPE DECISION (documented per this suite's "do not attempt full catalog
# coverage in one pass — scope a first slice and expand deliberately" convention, applied
# here at the nested-block level, mirroring terraform-google-compute-instance's own
# scope-decision precedent): the live schema exposes several additional
# nested blocks/fields this v1.0.0 deliberately does NOT model, to keep the
# module reviewable:
# - `confidential_instance_config` (Confidential VM — SEV/SEV_SNP/TDX)
# - `network_performance_config` (Tier_1 networking)
# - `reservation_affinity` (sole-tenant/reservation targeting)
# - `disk.source_image_encryption_key` / `disk.source_snapshot_encryption_key`
# (CSEK for the SOURCE image/snapshot — distinct from `disk_encryption_key`,
# which IS modeled below for CMEK on the created disk itself)
# - `disk.resource_manager_tags`, top-level `resource_manager_tags`
# - `disk.provisioned_iops` / `disk.provisioned_throughput` / `disk.storage_pool`
# (Hyperdisk-specific)
# - `disk.architecture`, `disk.guest_os_features`
# - `network_interface`'s `ipv6_access_config`, `network_attachment`, `vlan`,
# `igmp_query`, `internal_ipv6_prefix_length`, `ipv6_address` (IPv6 and
# dynamic/sole-tenant NIC features)
# - `scheduling`'s `node_affinities`, `min_node_cpus`, `availability_domain`,
# `termination_time`, `max_run_duration`, `local_ssd_recovery_timeout`,
# `on_instance_stop_action` (sole-tenant and advanced SPOT-lifecycle
# scheduling)
# None of these are silently dropped — see README.md Architecture Notes for
# the full list and rationale. A future module version can extend this file
# with any of them without a breaking change (each would be a new optional
# field/block).
#
# GENUINE SCHEMA DIVERGENCES FROM google_compute_instance (do not assume
# parity between the two resources — confirmed against schema.json for both):
# 1. There is no separate `boot_disk` + `attached_disk` pair here. Instead
# the live schema exposes ONE repeatable `disk` block (min_items = 1)
# covering every disk (boot and data), distinguished by each entry's own
# `boot` boolean flag. There is also no nested `initialize_params` block
# inside `disk` — fields such as `disk_size_gb`, `disk_type`, and
# `source_image` sit directly on the `disk` block itself.
# 2. `network_interface.access_config.public_ptr_domain_name` is
# COMPUTED-ONLY on this resource (no `optional` flag in the schema) —
# unlike google_compute_instance, where the same field is settable. This
# module therefore does NOT expose `public_ptr_domain_name` as a
# configurable field on `var.external_access_config`; setting it would
# be rejected by the provider.
# 3. `timeouts` on this resource supports ONLY `create` and `delete` — there
# is no `update` timeout in the live schema, consistent with the
# resource's wholesale immutability (there is nothing to "update").
# 4. This resource exposes both `self_link` AND `self_link_unique` — the
# latter has no equivalent on google_compute_instance. See outputs.tf.
#
# NOTE ON THE UNIVERSAL TAIL (this suite's universal-tail convention): `labels` is
# modeled with the house GCP label-format validation. `timeouts` models only
# `create`/`delete` per the divergence noted above — `update` is intentionally
# absent from the type, not merely defaulted to null, since the resource
# schema does not expose it at all.
#
# NOTE ON CROSS-MODULE IDENTITY VARIABLES: `network_interfaces[*].subnetwork`
# and `service_account_email` are deliberately plain strings, not nested
# `object()` schemas of their own — they are pass-through identity references
# consumed from sibling modules (terraform-google-vpc-network's subnetwork self_link,
# terraform-google-service-account's email output), not configuration this module
# invents or validates the shape of. Never hardcode a value for either inside
# a calling composition; source both from the producing module's outputs.

# ---------------------------------------------------------------------------
# Naming — name / name_prefix (mutually exclusive; name_prefix recommended)
# ---------------------------------------------------------------------------

variable "name" {
 description = <<-EOT
 A fixed, unique name for the instance template. Optional — leave null
 (the default) and supply `name_prefix` instead.

 ⚠️ NOT RECOMMENDED for templates that will be rolled via
 `lifecycle { create_before_destroy = true }` (this module's house
 pattern — see main.tf): because the entire resource is immutable, any
 argument change forces a brand-new template, and Terraform will attempt
 to create the replacement under this SAME fixed name before destroying
 the old one — the GCE API rejects that as a duplicate-name collision.
 Use `name_prefix` instead for any template a managed instance group will
 roll without downtime.

 Mutually exclusive with `name_prefix` — set at most one.
 EOT
 type = string
 default = null
}

variable "name_prefix" {
 description = <<-EOT
 House-recommended naming pattern: creates a unique name beginning with
 this prefix (GCE appends a generated suffix). Combined with main.tf's
 `lifecycle { create_before_destroy = true }`, this lets a caller change
 any other argument in this module and get a NEW template created (under a
 new generated name) before the old template is destroyed — the pattern
 terraform-google-managed-instance-group relies on for zero-downtime template
 rollout.

 Max length 54 characters. Per the live schema, prefixes longer than 37
 characters fall back to a shortened UUID suffix that is more prone to
 collisions — keep this reasonably short.

 Mutually exclusive with `name`. Leave both null to let the provider
 auto-generate a name (rarely useful once a real rollout is in play).
 EOT
 type = string
 default = null

 validation {
 condition = var.name_prefix == null ? true: length(var.name_prefix) <= 54
 error_message = "name_prefix must be 54 characters or fewer per the live GCE schema."
 }

 validation {
 condition = !(var.name != null && var.name_prefix != null)
 error_message = "Set at most one of name or name_prefix — the two are mutually exclusive per the live schema."
 }
}

variable "description" {
 description = "A brief description of this template resource. Optional — omit to leave it unset."
 type = string
 default = null
}

variable "instance_description" {
 description = "A brief description to use for INSTANCES created from this template (distinct from `description` above, which describes the template resource itself). Optional."
 type = string
 default = null
}

variable "machine_type" {
 description = <<-EOT
 The machine type for instances created from this template, e.g.
 "e2-medium" or "n2-standard-4". Custom machine types can be formatted as
 "custom-NUMBER_OF_CPUS-AMOUNT_OF_MEMORY_MB". Required by the live schema.
 EOT
 type = string
}

variable "region" {
 description = <<-EOT
 An instance template is itself a GLOBAL resource, not bound to a zone or
 region — this is NOT a provider-level region override (this suite's
 "no project/region/zone module variable" convention concerns provider
 configuration, not this argument). Set this only when the template
 references a region-scoped resource (most commonly a custom-mode
 `subnetwork` in `var.network_interfaces`), which restricts the template
 to that region. Leave null to inherit the provider's configured region.
 EOT
 type = string
 default = null
}

# ---------------------------------------------------------------------------
# disk (required, repeatable; min_items = 1 per the live schema). Unified
# boot + data disk block — see the file header's "Genuine schema divergences"
# note. Modeled as an ordered list (not a for_each map) because exactly one
# entry must carry boot = true and GCE assigns device ordering by list
# position, mirroring how terraform-google-compute-instance orders network_interfaces.
# ---------------------------------------------------------------------------

variable "disks" {
 description = <<-EOT
 Disks for instances created from this template — at least one entry
 required, and exactly one entry must set `boot = true`. Unlike
 google_compute_instance (which has separate `boot_disk` and
 `attached_disk` resources with a nested `initialize_params` block), this
 resource's live schema exposes ONE repeatable `disk` block with
 image/size/type fields flattened directly onto it — no nested
 initialize_params here.

 [
 {
 boot = true
 auto_delete = true # default true
 device_name = null # optional; GCE assigns one if unset
 disk_name = null # optional; defaults to the instance name
 disk_size_gb = 20 # GB; inherits source image size if unset
 disk_type = "pd-balanced" # see note below — deliberately NOT validated against a closed list
 source_image = "debian-cloud/debian-12" # strongly recommended for the boot disk — see the mandatory gotcha below
 source = null # name of an EXISTING google_compute_disk; mutually exclusive in practice with source_image
 source_snapshot = null # create the disk from an existing snapshot instead of an image
 interface = "SCSI" # SCSI | NVME
 mode = "READ_WRITE" # READ_WRITE | READ_ONLY
 type = "PERSISTENT" # SCRATCH | PERSISTENT
 labels = {}
 resource_policies = [] # e.g. a snapshot schedule policy self_link; max 1 supported
 disk_encryption_key = null # CMEK — { kms_key_self_link, kms_key_service_account }; never defaulted to a specific key (per this suite's CMEK convention)
 }
 ]

 ⚠️ MANDATORY GOTCHA (whole-resource immutability, sharpened for disks):
 because the ENTIRE google_compute_instance_template is force-new, a change
 to `disks[*].source_image` does not just replace one instance's boot disk
 (as it would for google_compute_instance) — it replaces the TEMPLATE
 itself. Any managed instance group consuming this template's `self_link`/
 `self_link_unique` needs its own rolling-update strategy to actually roll
 that change out to running instances; this module cannot do that for you.

 `disk_type` (`pd-standard`, `pd-balanced`, `pd-ssd`, `pd-extreme`, or a
 `hyperdisk-*` family value) is deliberately NOT constrained by a
 `validation {}` block here, for the same reason this suite's SCOPE.md
 convention gives for not hardcoding a region allow-list: GCP adds new disk
 type families over time, and a hardcoded closed list would reject a
 legitimately new value until this module is updated. An invalid value is
 still caught — just at `apply`, by the GCP API, not at `plan`.

 `disk_encryption_key` is the CMEK opt-in for a disk: accepted as an
 optional variable, never defaulted to a specific key per this suite's
 SQL/GKE CMEK precedent extended to this module's own disk encryption.
 EOT
 type = list(object({
 boot = optional(bool, false)
 auto_delete = optional(bool, true)
 device_name = optional(string)
 disk_name = optional(string)
 disk_size_gb = optional(number)
 disk_type = optional(string)
 source_image = optional(string)
 source = optional(string)
 source_snapshot = optional(string)
 interface = optional(string, "SCSI")
 mode = optional(string, "READ_WRITE")
 type = optional(string, "PERSISTENT")
 labels = optional(map(string), {})
 resource_policies = optional(list(string), [])
 disk_encryption_key = optional(object({
 kms_key_self_link = optional(string)
 kms_key_service_account = optional(string)
 }))
 }))

 validation {
 condition = length(var.disks) >= 1
 error_message = "disks must contain at least one entry (google_compute_instance_template requires at least one disk)."
 }

 validation {
 condition = length([for d in var.disks: d if d.boot]) == 1
 error_message = "disks must contain exactly one entry with boot = true (the template's boot disk)."
 }

 validation {
 condition = alltrue([
 for d in var.disks: contains(["READ_WRITE", "READ_ONLY"], d.mode)
 ])
 error_message = "disks[*].mode must be one of: READ_WRITE, READ_ONLY."
 }

 validation {
 condition = alltrue([
 for d in var.disks: contains(["SCSI", "NVME"], d.interface)
 ])
 error_message = "disks[*].interface must be one of: SCSI, NVME."
 }

 validation {
 condition = alltrue([
 for d in var.disks: contains(["SCRATCH", "PERSISTENT"], d.type)
 ])
 error_message = "disks[*].type must be one of: SCRATCH, PERSISTENT."
 }
}

# ---------------------------------------------------------------------------
# network_interface (required, repeatable). Modeled as an ordered list for
# the same device-index reasoning as terraform-google-compute-instance:
# network_interfaces[0] is the primary interface, and this module's
# assign_external_ip gate applies to it only.
# ---------------------------------------------------------------------------

variable "network_interfaces" {
 description = <<-EOT
 Networks to attach to instances created from this template — at least one
 entry required. Ordered list: entry 0 is the primary interface;
 `assign_external_ip` below applies to entry 0 only.

 [
 {
 subnetwork = "<google_compute_subnetwork self_link>" # REQUIRED — source from terraform-google-vpc-network's subnetwork output
 network = null # optional; inferred from subnetwork when omitted
 subnetwork_project = null # optional; only needed for a cross-project subnetwork reference
 network_ip = null # optional static internal IP; auto-assigned if omitted
 nic_type = null # GVNIC | VIRTIO_NET | IDPF | MRDMA | IRDMA
 stack_type = null # IPV4_ONLY | IPV4_IPV6 | IPV6_ONLY
 queue_count = null # optional Rx/Tx queue count
 alias_ip_ranges = [] # GKE-style secondary-range aliasing
 }
 ]

 `subnetwork` accepts either the subnetwork's name or its self_link per the
 live schema, but this module's cross-module contract (README §🔌) is
 specifically the **self_link** form emitted by terraform-google-vpc-network —
 do not hand-construct a name-only reference across projects.

 External IP assignment (an `access_config {}` block) is controlled
 separately by `var.assign_external_ip` / `var.external_access_config`
 below — it is NOT a per-entry field in this list, by design.
 EOT
 type = list(object({
 subnetwork = string
 network = optional(string)
 subnetwork_project = optional(string)
 network_ip = optional(string)
 nic_type = optional(string)
 stack_type = optional(string)
 queue_count = optional(number)
 alias_ip_ranges = optional(list(object({
 ip_cidr_range = string
 subnetwork_range_name = optional(string)
 })), [])
 }))

 validation {
 condition = length(var.network_interfaces) >= 1
 error_message = "network_interfaces must contain at least one entry (google_compute_instance_template requires at least one network_interface)."
 }

 validation {
 condition = alltrue([
 for ni in var.network_interfaces: (ni.nic_type == null || contains(["GVNIC", "VIRTIO_NET", "IDPF", "MRDMA", "IRDMA"], ni.nic_type))
 ])
 error_message = "network_interfaces[*].nic_type must be one of: GVNIC, VIRTIO_NET, IDPF, MRDMA, IRDMA (or null to omit)."
 }

 validation {
 condition = alltrue([
 for ni in var.network_interfaces: (ni.stack_type == null || contains(["IPV4_ONLY", "IPV4_IPV6", "IPV6_ONLY"], ni.stack_type))
 ])
 error_message = "network_interfaces[*].stack_type must be one of: IPV4_ONLY, IPV4_IPV6, IPV6_ONLY (or null to omit)."
 }
}

# ---------------------------------------------------------------------------
# Secure-by-default: external IP (this suite's mandatory row for this module,
# matching terraform-google-compute-instance's posture)
# ---------------------------------------------------------------------------

variable "assign_external_ip" {
 description = <<-EOT
 Secure-by-default per this suite's convention: when false (the default), main.tf emits
 NO `access_config {}` block at all on any network_interface — instances
 created from this template have no path to/from the public internet other
 than through NAT, a bastion, or an IAP tunnel the caller provisions
 separately. Set to true to attach a single access_config to
 network_interfaces[0] (the primary interface only).
 EOT
 type = bool
 default = false
}

variable "external_access_config" {
 description = <<-EOT
 Access-config detail applied to network_interfaces[0] when
 `var.assign_external_ip = true`. Ignored (never rendered) when
 `assign_external_ip = false`.

 {
 nat_ip = null # specific external IP; omit for an ephemeral one
 network_tier = "PREMIUM" # PREMIUM | STANDARD | FIXED_STANDARD
 }

 ⚠️ SCHEMA DIVERGENCE from terraform-google-compute-instance: this resource's
 `access_config.public_ptr_domain_name` is COMPUTED-ONLY per the live
 schema (no `optional` flag) — it is deliberately NOT exposed here, unlike
 the compute-instance module's equivalent variable, because setting it on
 an instance TEMPLATE is rejected by the provider.
 EOT
 type = object({
 nat_ip = optional(string)
 network_tier = optional(string, "PREMIUM")
 })
 default = {}

 validation {
 condition = contains(["PREMIUM", "STANDARD", "FIXED_STANDARD"], var.external_access_config.network_tier)
 error_message = "external_access_config.network_tier must be one of: PREMIUM, STANDARD, FIXED_STANDARD."
 }
}

# ---------------------------------------------------------------------------
# service_account — cross-module identity pass-through (plain string, see the
# file header note) + a secure-by-default scopes extension to this suite's
# table (see README.md Design Principles), matching terraform-google-compute-instance.
# ---------------------------------------------------------------------------

variable "service_account_email" {
 description = <<-EOT
 The service account e-mail to attach to instances created from this
 template. Leave null (the default) to use the project's default Compute
 Engine service account. Source this from terraform-google-service-account's
 `email` output — never hardcode a service account email in a calling
 composition.
 EOT
 type = string
 default = null
}

variable "service_account_scopes" {
 description = <<-EOT
 🔒 SECURE-BY-DEFAULT EXTENSION (this module's addition to this suite's
 table — see README.md Design Principles): defaults to `[]` (no legacy
 OAuth scopes granted to the instance's attached identity at all). This
 module always renders exactly one `service_account {}` block — even when
 `service_account_email` is null — specifically so this empty-scopes
 default actually takes effect; omitting the block entirely lets GCP
 attach its own historical default scope set to the default Compute Engine
 service account, which is broader than an explicit empty list. Grant
 access via IAM role bindings on the attached identity instead (e.g.
 terraform-google-project-iam-bindings), per this suite's IAM-is-additive
 philosophy.

 Supply an explicit list (e.g. `["https://www.googleapis.com/auth/cloud-platform"]`)
 only for legacy workloads that specifically require OAuth scope-based
 access instead of IAM roles.
 EOT
 type = list(string)
 default = []
}

# ---------------------------------------------------------------------------
# Remaining top-level scalar/list arguments
# ---------------------------------------------------------------------------

variable "tags" {
 description = <<-EOT
 Network tags attached to instances created from this template —
 consumed by firewall rules' `target_tags` (see terraform-google-firewall-policy),
 NOT the same concept as GCP resource `labels` below. Defaults to an empty
 list.
 EOT
 type = list(string)
 default = []
}

variable "metadata" {
 description = <<-EOT
 Metadata key/value pairs made available within instances created from
 this template (e.g. ssh-keys). Defaults to an empty map. Use
 `metadata_startup_script` below for a startup script specifically.
 EOT
 type = map(string)
 default = {}
}

variable "metadata_startup_script" {
 description = <<-EOT
 An alternative to setting the `startup-script` key inside `var.metadata`,
 mostly to match google_compute_instance's own equivalent field. Replaces
 the startup-script metadata key on created instances — the two mechanisms
 are mutually exclusive; do not set both.
 EOT
 type = string
 default = null
}

variable "can_ip_forward" {
 description = "Whether to allow sending/receiving packets with non-matching source or destination IPs, on instances created from this template. Defaults to false (GCE's own default)."
 type = bool
 default = false
}

variable "min_cpu_platform" {
 description = "Minimum CPU platform for instances created from this template, e.g. \"Intel Ice Lake\" or \"AMD Milan\". Leave null to let GCP choose."
 type = string
 default = null
}

variable "resource_policies" {
 description = <<-EOT
 A list of self_links of resource policies to attach to instances created
 from this template (e.g. a snapshot schedule policy). Currently a max of
 1 is supported by the GCP API. Distinct from the per-disk
 `disks[*].resource_policies` above. Defaults to an empty list.
 EOT
 type = list(string)
 default = []
}

variable "key_revocation_action_type" {
 description = "Action to take when a customer-supplied encryption key is revoked. One of STOP or NONE. Leave null to inherit the provider default (NONE)."
 type = string
 default = null

 validation {
 condition = var.key_revocation_action_type == null ? true: contains(["STOP", "NONE"], var.key_revocation_action_type)
 error_message = "key_revocation_action_type must be one of: STOP, NONE (or null)."
 }
}

# ---------------------------------------------------------------------------
# scheduling (optional single block; always rendered with baked-in defaults
# that match GCE's own defaults, so the empty call is a no-op relative to
# omitting the block entirely) — same in-scope field subset as
# terraform-google-compute-instance; see the file header's scope-decision note for
# what is deliberately excluded.
# ---------------------------------------------------------------------------

variable "scheduling" {
 description = <<-EOT
 The scheduling strategy for instances created from this template,
 mirroring the resource's `scheduling` nested block.

 {
 preemptible = false # default false
 automatic_restart = true # default true; must be false when preemptible/SPOT
 on_host_maintenance = null # MIGRATE | TERMINATE
 provisioning_model = null # STANDARD | SPOT
 instance_termination_action = null # STOP | DELETE — SPOT only
 }

 Sole-tenant node affinity/anti-affinity, sole-tenant node sizing, and
 advanced SPOT-lifecycle fields are out of scope for this v1.0.0 — see the
 file header's scope-decision note.

 Note: GPU-attached instances (see `var.guest_accelerators`) require
 `on_host_maintenance = "TERMINATE"` — this is a live GCP API constraint,
 not enforced by `terraform validate`; an incompatible combination fails
 only at `apply`.
 EOT
 type = object({
 preemptible = optional(bool, false)
 automatic_restart = optional(bool, true)
 on_host_maintenance = optional(string)
 provisioning_model = optional(string)
 instance_termination_action = optional(string)
 })
 default = {}

 validation {
 condition = var.scheduling.on_host_maintenance == null ? true: contains(["MIGRATE", "TERMINATE"], var.scheduling.on_host_maintenance)
 error_message = "scheduling.on_host_maintenance must be one of: MIGRATE, TERMINATE (or null)."
 }

 validation {
 condition = var.scheduling.provisioning_model == null ? true: contains(["STANDARD", "SPOT"], var.scheduling.provisioning_model)
 error_message = "scheduling.provisioning_model must be one of: STANDARD, SPOT (or null)."
 }

 validation {
 condition = var.scheduling.instance_termination_action == null ? true: contains(["STOP", "DELETE"], var.scheduling.instance_termination_action)
 error_message = "scheduling.instance_termination_action must be one of: STOP, DELETE (or null)."
 }
}

# ---------------------------------------------------------------------------
# shielded_instance_config — this suite's mandatory row for this module: secure
# boot, vTPM, and integrity monitoring all default to enabled (the provider's
# own defaults leave secure_boot off; this module flips it on, matching
# terraform-google-compute-instance's precedent).
# ---------------------------------------------------------------------------

variable "shielded_instance_config" {
 description = <<-EOT
 Secure-by-default per this suite's convention: all three Shielded VM protections default
 to enabled.

 {
 enable_secure_boot = true
 enable_vtpm = true
 enable_integrity_monitoring = true
 }

 ⚠️ Shielded VM requires a boot disk image with Shielded VM support —
 verify the `disks` entry with `boot = true` uses a `source_image` on
 GCP's shielded-image list before relying on these defaults; an
 incompatible image fails only at `apply`, not at `plan`.
 EOT
 type = object({
 enable_secure_boot = optional(bool, true)
 enable_vtpm = optional(bool, true)
 enable_integrity_monitoring = optional(bool, true)
 })
 default = {}
}

# ---------------------------------------------------------------------------
# guest_accelerator (optional, repeatable)
# ---------------------------------------------------------------------------

variable "guest_accelerators" {
 description = <<-EOT
 GPU/accelerator cards to attach to instances created from this template.
 Defaults to an empty list (no accelerators).

 [
 { type = "nvidia-tesla-t4", count = 1 }
 ]

 Per the live provider docs, GPU accelerators require
 `var.scheduling.on_host_maintenance = "TERMINATE"` — a live API constraint
 this module does not enforce at plan time (see the `scheduling` variable's
 note).
 EOT
 type = list(object({
 type = string
 count = number
 }))
 default = []
}

# ---------------------------------------------------------------------------
# advanced_machine_features (optional single block; omitted entirely — no
# empty block rendered — unless the caller supplies one). Field names match
# google_compute_instance's equivalent block exactly.
# ---------------------------------------------------------------------------

variable "advanced_machine_features" {
 description = <<-EOT
 Nested-virtualization and CPU-tuning controls. Leave null (the default)
 to render no `advanced_machine_features {}` block at all.

 {
 enable_nested_virtualization = false
 threads_per_core = null # set to 1 to disable SMT
 visible_core_count = null
 turbo_mode = null # "ALL_CORE_MAX" or null
 performance_monitoring_unit = null # STANDARD | ENHANCED | ARCHITECTURAL
 enable_uefi_networking = false
 }
 EOT
 type = object({
 enable_nested_virtualization = optional(bool, false)
 threads_per_core = optional(number)
 visible_core_count = optional(number)
 turbo_mode = optional(string)
 performance_monitoring_unit = optional(string)
 enable_uefi_networking = optional(bool, false)
 })
 default = null

 validation {
 condition = var.advanced_machine_features == null ? true: (var.advanced_machine_features.performance_monitoring_unit == null ? true: contains(["STANDARD", "ENHANCED", "ARCHITECTURAL"], var.advanced_machine_features.performance_monitoring_unit))
 error_message = "advanced_machine_features.performance_monitoring_unit must be one of: STANDARD, ENHANCED, ARCHITECTURAL (or null)."
 }
}

# ---------------------------------------------------------------------------
# Universal tail — labels + timeouts (this suite's universal-tail convention)
# ---------------------------------------------------------------------------

variable "labels" {
 description = <<-EOT
 Labels applied to instances created from this template. Keys must start
 with a lowercase letter and contain only lowercase letters, numbers,
 underscores, or hyphens (max 63 chars); values must match the same
 character set (max 63 chars) — GCP label constraints, enforced below
 since the type system cannot express them.
 EOT
 type = map(string)
 default = {}

 validation {
 condition = alltrue([
 for k, v in var.labels: can(regex("^[a-z][a-z0-9_-]{0,62}$", k)) && can(regex("^[a-z0-9_-]{0,63}$", v))
 ])
 error_message = "labels: keys must start with a lowercase letter and contain only lowercase letters, numbers, underscores, or hyphens (max 63 chars); values must match the same character set (max 63 chars)."
 }
}

variable "timeouts" {
 description = <<-EOT
 Optional create/delete timeouts for the template resource. Per the live
 schema, this resource does NOT support an `update` timeout at all — there
 is nothing to update in-place on a wholly immutable resource, so only
 `create` and `delete` are modeled here (deliberately absent from the type,
 not merely defaulted to null).

 {
 create = "10m"
 delete = "10m"
 }
 EOT
 type = object({
 create = optional(string)
 delete = optional(string)
 })
 default = null
}
