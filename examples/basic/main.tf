# Basic example — matches the README Quick Start.
#
# The caller's root module is responsible for configuring the `google` provider (ADC, WIF, or a
# service-account key per our authentication model); this example intentionally omits a
# `provider "google" {}` block for the same reason the module itself omits one.

terraform {
 required_version = ">= 1.12.0"

 required_providers {
 google = {
 source = "hashicorp/google"
 version = "~> 7.0"
 }
 }
}

module "app_template" {
 source = "git::https://github.com/microsoftexpert/terraform-google-instance-template.git?ref=v1.0.0"

 name_prefix = "app-template-"
 machine_type = "e2-medium"

 disks = [
 {
 boot = true
 source_image = "debian-cloud/debian-12"
 disk_size_gb = 20
 }
 ]

 network_interfaces = [
 {
 subnetwork = "https://www.googleapis.com/compute/v1/projects/casey-prod-networking/regions/us-east1/subnetworks/app-subnet-use1"
 }
 ]

 labels = {
 environment = "prod"
 owning_team = "platform"
 }
}

output "template_id" {
 value = module.app_template.id
}

output "template_self_link" {
 value = module.app_template.self_link
}

output "template_self_link_unique" {
 value = module.app_template.self_link_unique
}
