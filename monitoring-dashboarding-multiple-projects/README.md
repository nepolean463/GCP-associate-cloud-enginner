# Working Directory — Monitoring and Dashboarding Multiple Projects

Working directory directly under `/home/nepo/gcp-ace/monitoring-dashboarding-multiple-projects/` for the **Logging and Monitoring in Google Cloud: Monitoring and Dashboarding Multiple Projects** lab (CLI environment helper `env.sh` plus optional declarative Terraform configuration).

## Resources Created

| Resource | Project | Purpose |
| :--- | :--- | :--- |
| `google_project_service` | All 3 projects | Enables `monitoring.googleapis.com` and `compute.googleapis.com` |
| `google_compute_firewall` | Worker 1 & Worker 2 | Allows inbound `tcp:80` traffic to `http-server` tag |
| `google_compute_instance` | Worker 1 & Worker 2 | Creates `worker-1-server` (`stage=dev`) and `worker-2-server` (`stage=test`) with Nginx |
| `google_monitoring_monitored_project` | Monitoring Project | Links Worker 1 and Worker 2 into the centralized Metrics Scope |
| `google_monitoring_group` | Monitoring Project | Creates `Frontend Servers` (`component="frontend"`) and subgroup `Frontend Dev` (`stage="dev"`) |
| `google_monitoring_uptime_check_config` | Monitoring Project | Creates 1-minute HTTP `/` uptime check against the `Frontend Servers` group |
| `google_monitoring_notification_channel` / `alert_policy` | Monitoring Project | Optional email alert on uptime failure when `alert_email` is set |
| `google_monitoring_dashboard` | Monitoring Project | Creates `Developer's Frontend` with `Dev Server Uptime` and CPU utilization widgets |

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your 3 lab Project IDs and Zone

terraform init
terraform plan
terraform apply
```

> [!NOTE]
> The user running `terraform apply` must hold IAM permissions across all three projects (`roles/monitoring.admin` on the Monitoring Project and `roles/compute.admin` + `roles/monitoring.editor` on Worker 1 and Worker 2, or `roles/owner` across all three lab projects).

## Cleanup

```bash
terraform destroy
```

For full GUI and `gcloud` CLI walkthroughs, see [../monitoring-dashboarding-multiple-projects-cli-lab.md](../monitoring-dashboarding-multiple-projects-cli-lab.md).
