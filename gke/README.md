# Google Kubernetes Engine (GKE) Exercises

This directory organizes all **GKE** labs and reference guides under `/home/nepo/gcp-ace/gke/`, with **Cloud Console (GUI)**, **`gcloud` + `kubectl` CLI**, Kubernetes **YAML manifests**, and **Terraform** equivalents.

| Exercise | Lab Guide (GUI, CLI, YAML, Diagram) | Terraform |
| :--- | :--- | :--- |
| Deploying GKE Autopilot Clusters | [`deploying-gke-autopilot-clusters/`](deploying-gke-autopilot-clusters/README.md) | [`deploying-gke-autopilot-clusters/terraform/`](deploying-gke-autopilot-clusters/terraform/README.md) |
| Running a Containerized App on GKE (GSP015) | [`running-containerized-app-gsp015/`](running-containerized-app-gsp015/README.md) | [`running-containerized-app-gsp015/terraform/`](running-containerized-app-gsp015/terraform/README.md) |
| Deploying GKE Autopilot Clusters from Cloud Shell | [`deploying-gke-autopilot-clusters-cloud-shell/`](deploying-gke-autopilot-clusters-cloud-shell/README.md) | [`deploying-gke-autopilot-clusters-cloud-shell/terraform/`](deploying-gke-autopilot-clusters-cloud-shell/terraform/README.md) |

## Structure Convention for GKE Labs

```text
gke/
├── .gitignore
├── README.md
└── <exercise-slug>/
    ├── README.md          # Diagram + GUI + gcloud/kubectl + Terraform walkthrough
    ├── manifests/         # Kubernetes YAML manifests
    └── terraform/         # Declarative Terraform (GKE cluster + k8s resources)
```
