# main.tf — terraform-google-instance-template
#
# Standalone module (this suite's definition): single keystone google_compute_
# instance_template named `this`, no natural for_each-managed child
# collection.
#
# ⚠️ lifecycle { create_before_destroy = true } — ADDED DURING INITIAL
# AUTHORING, not part of any standard boilerplate. Rationale: the entire
# google_compute_instance_template resource is immutable (every argument is
# force-new — see variables.tf's file-header gotcha), so ANY configuration
# change here always means "destroy the old template, create a new one."
# Without create_before_destroy, Terraform's default destroy-then-create
# ordering would briefly leave NO template at the name/self_link a consuming
# terraform-google-managed-instance-group depends on, and — combined with a fixed
# `var.name` — risks the new template racing a MIG reference to a
# momentarily-deleted resource. create_before_destroy plus the house
# name_prefix recommendation (see variables.tf) together give a caller a
# genuine zero-downtime rollout path: the new template is created (under a
# freshly generated name) before the old one is destroyed, and a consuming
# MIG's own rolling-update configuration picks up the new self_link/
# self_link_unique on its own schedule. Confirmed this does not conflict
# with any other suite convention: this suite's "record ordering via implicit
# references" convention concerns resource ordering between DIFFERENT resources in
# a graph, not lifecycle behavior on a single resource, and this suite's conventions do
# not otherwise proscribe lifecycle blocks.
#
# Secure-by-default rendering (this suite's mandatory rows for this module,
# matching terraform-google-compute-instance's posture):
# - No `access_config {}` block is rendered on ANY network_interface unless
# var.assign_external_ip = true, and even then only on network_interfaces[0]
# (the primary interface) — see the nested dynamic "access_config" guard
# below, which checks both var.assign_external_ip AND the outer dynamic
# block's own iterator index (network_interface.key == 0).
# - `shielded_instance_config` is always rendered with secure boot, vTPM,
# and integrity monitoring all enabled by default (var.shielded_instance_
# config's own optional(...) defaults carry this — main.tf just renders
# whatever the variable resolves to).
# - `service_account {}` is always rendered (not gated as dynamic/optional)
# specifically so var.service_account_scopes' empty-list secure default
# actually takes effect — omitting the block entirely would let GCP
# attach its own broader default scope set instead.

resource "google_compute_instance_template" "this" {
 name = var.name
 name_prefix = var.name_prefix

 description = var.description
 instance_description = var.instance_description
 machine_type = var.machine_type
 region = var.region

 tags = var.tags
 metadata = var.metadata
 metadata_startup_script = var.metadata_startup_script
 can_ip_forward = var.can_ip_forward
 min_cpu_platform = var.min_cpu_platform
 resource_policies = var.resource_policies
 key_revocation_action_type = var.key_revocation_action_type
 labels = var.labels

 dynamic "disk" {
 for_each = var.disks
 content {
 boot = disk.value.boot
 auto_delete = disk.value.auto_delete
 device_name = try(disk.value.device_name, null)
 disk_name = try(disk.value.disk_name, null)
 disk_size_gb = try(disk.value.disk_size_gb, null)
 disk_type = try(disk.value.disk_type, null)
 source_image = try(disk.value.source_image, null)
 source = try(disk.value.source, null)
 source_snapshot = try(disk.value.source_snapshot, null)
 interface = try(disk.value.interface, null)
 mode = try(disk.value.mode, null)
 type = try(disk.value.type, null)
 labels = try(disk.value.labels, {})
 resource_policies = try(disk.value.resource_policies, [])

 dynamic "disk_encryption_key" {
 for_each = disk.value.disk_encryption_key != null ? [disk.value.disk_encryption_key]: []
 content {
 kms_key_self_link = try(disk_encryption_key.value.kms_key_self_link, null)
 kms_key_service_account = try(disk_encryption_key.value.kms_key_service_account, null)
 }
 }
 }
 }

 dynamic "network_interface" {
 for_each = var.network_interfaces
 content {
 network = try(network_interface.value.network, null)
 subnetwork = network_interface.value.subnetwork
 subnetwork_project = try(network_interface.value.subnetwork_project, null)
 network_ip = try(network_interface.value.network_ip, null)
 nic_type = try(network_interface.value.nic_type, null)
 stack_type = try(network_interface.value.stack_type, null)
 queue_count = try(network_interface.value.queue_count, null)

 # Only network_interfaces[0] (the primary interface) is ever eligible
 # for an access_config block, and only when assign_external_ip = true.
 dynamic "access_config" {
 for_each = (var.assign_external_ip && network_interface.key == 0) ? [var.external_access_config]: []
 content {
 nat_ip = try(access_config.value.nat_ip, null)
 network_tier = try(access_config.value.network_tier, null)
 }
 }

 dynamic "alias_ip_range" {
 for_each = try(network_interface.value.alias_ip_ranges, [])
 content {
 ip_cidr_range = alias_ip_range.value.ip_cidr_range
 subnetwork_range_name = try(alias_ip_range.value.subnetwork_range_name, null)
 }
 }
 }
 }

 service_account {
 email = var.service_account_email
 scopes = var.service_account_scopes
 }

 dynamic "scheduling" {
 for_each = [var.scheduling]
 content {
 preemptible = scheduling.value.preemptible
 automatic_restart = scheduling.value.automatic_restart
 on_host_maintenance = try(scheduling.value.on_host_maintenance, null)
 provisioning_model = try(scheduling.value.provisioning_model, null)
 instance_termination_action = try(scheduling.value.instance_termination_action, null)
 }
 }

 dynamic "shielded_instance_config" {
 for_each = [var.shielded_instance_config]
 content {
 enable_secure_boot = shielded_instance_config.value.enable_secure_boot
 enable_vtpm = shielded_instance_config.value.enable_vtpm
 enable_integrity_monitoring = shielded_instance_config.value.enable_integrity_monitoring
 }
 }

 dynamic "guest_accelerator" {
 for_each = var.guest_accelerators
 content {
 type = guest_accelerator.value.type
 count = guest_accelerator.value.count
 }
 }

 dynamic "advanced_machine_features" {
 for_each = var.advanced_machine_features != null ? [var.advanced_machine_features]: []
 content {
 enable_nested_virtualization = try(advanced_machine_features.value.enable_nested_virtualization, null)
 threads_per_core = try(advanced_machine_features.value.threads_per_core, null)
 visible_core_count = try(advanced_machine_features.value.visible_core_count, null)
 turbo_mode = try(advanced_machine_features.value.turbo_mode, null)
 performance_monitoring_unit = try(advanced_machine_features.value.performance_monitoring_unit, null)
 enable_uefi_networking = try(advanced_machine_features.value.enable_uefi_networking, null)
 }
 }

 dynamic "timeouts" {
 for_each = var.timeouts != null ? [var.timeouts]: []
 content {
 create = try(timeouts.value.create, null)
 delete = try(timeouts.value.delete, null)
 }
 }

 lifecycle {
 create_before_destroy = true
 }
}
