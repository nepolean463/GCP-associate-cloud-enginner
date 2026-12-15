# Terraform Equivalent — CBL139: Working with Cloud Build

This directory provisions the GCP prerequisites for **CBL139: Working with Cloud Build** (`cloudbuild.googleapis.com`, `artifactregistry.googleapis.com`, and the `quickstart-docker-repo` Artifact Registry Docker repository) and includes the sample build files under `app/` ([MOP & GUI/CLI Guide](../../working-with-cloud-build-cbl139-cli-lab.md)).

## Files

| Path | Purpose |
| :--- | :--- |
| `versions.tf` | Terraform & `hashicorp/google` provider configuration |
| `variables.tf` | Input variables (`project_id`, `region`, `repository_id`) |
| `main.tf` | Enables required APIs (`google_project_service`) and creates `quickstart-docker-repo` (`google_artifact_registry_repository`) |
| `outputs.tf` | Outputs `repository_url` and `image_tag_uri` |
| `terraform.tfvars.example` | Sample lab variable values |
| `app/` | Ready-to-run `quickstart.sh`, `Dockerfile`, `cloudbuild.yaml`, and `cloudbuild2.yaml` |

## Usage

1. Provision the APIs and Artifact Registry repository with Terraform:
   ```bash
   cp terraform.tfvars.example terraform.tfvars   # Set your Project ID and assigned region
   export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"

   terraform init
   terraform plan
   terraform apply
   ```
2. Build and push the image from `app/` using Cloud Build:
   ```bash
   cd app
   chmod +x quickstart.sh
   REGION="$(terraform -chdir=.. output -raw repository_url | sed 's/-docker\.pkg\.dev.*//')"

   # Task 2: Direct Dockerfile build
   gcloud builds submit --tag "$(terraform -chdir=.. output -raw image_tag_uri)"

   # Task 3: Custom build config (override _REGION if not us-east1)
   gcloud builds submit --config cloudbuild.yaml --substitutions="_REGION=${REGION}"
   ```
3. Clean up the Artifact Registry repository when done:
   ```bash
   cd ..
   terraform destroy
   ```
