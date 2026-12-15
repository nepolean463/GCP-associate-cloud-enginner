# People Directory — Containerized Web App with Persistent Database

A containerized **People Directory** web application (Python + Flask + Gunicorn) managing `full_name`, `email`, `age`, `address`, and `education` with **persistent storage** so data survives container restarts, pod deletions, and horizontal scaling.

## Architecture (Ephemeral App + Permanent Storage)

```mermaid
flowchart LR
    USER["Browser / API Client (:80)"] --> SVC["Service: people-web (LoadBalancer, 80 -> 8080)"]
    SVC --> P1["Ephemeral Web Pod 1"]
    SVC --> P2["Ephemeral Web Pod 2"]

    P1 -->|"TCP:5432 (DATABASE_URL)"| PG_SVC["Service: postgres"]
    P2 -->|"TCP:5432 (DATABASE_URL)"| PG_SVC
    PG_SVC --> PG["StatefulSet: postgres-0"]
    PG -->|"Mounted /var/lib/postgresql/data"| PVC["PVC: pgdata (GCE Persistent Disk 10Gi)"]
```

> **Why PostgreSQL + PVC instead of SQLite inside the web container?**
> Containers and Kubernetes Pods are ephemeral: anything written inside a container's writable layer is lost when the Pod restarts. Also, SQLite on a `ReadWriteOnce` disk cannot be mounted across multiple nodes simultaneously if you scale `people-web` to 2+ replicas. Separating the stateless web tier (`Deployment`) from a stateful database (`StatefulSet` + `PersistentVolumeClaim`, or **Cloud SQL**) keeps data permanent while allowing web Pods to scale and restart freely.

---

## Features & Endpoints

- **Web UI (`/`):** Add, search, edit, and delete people (`full_name`, `email`, `age`, `education`, `address`). Displays the active **Pod/Host name** and **Database backend** in the header so you can see traffic load-balanced across Pods while data remains intact.
- **Health Check (`/healthz`):** Verifies database connectivity (`SELECT 1`) for Kubernetes `readinessProbe` and `livenessProbe`.
- **REST API:**
  - `GET /api/people?q=...` — List/search people
  - `POST /api/people` — Create person (`JSON`)
  - `GET /api/people/<id>`, `PUT /api/people/<id>`, `DELETE /api/people/<id>`

---

## 1. Run Locally with Docker Compose (Persistent Named Volume)

```bash
cd /home/nepo/gcp-ace/apps/people-directory
docker compose up --build -d
```

Open `http://localhost:8080` and add a few records. Test persistence by destroying and recreating the containers (keeping the `pgdata` volume):
```bash
docker compose down        # Removes containers (DO NOT pass -v)
docker compose up -d
# Refresh http://localhost:8080 -> all people records are still there!
```

*(Single-container SQLite test mode is also supported if `DATABASE_URL` is unset:* `docker run -d -p 8080:8080 -v people_sqlite:/data people-directory:1.0`*)*

---

## 2. Build & Push Container Image to GitHub Container Registry (`ghcr.io`)

```bash
cd /home/nepo/gcp-ace/apps/people-directory

export GHCR_IMAGE="ghcr.io/nepolean463/gcp-associate-cloud-enginner/people-directory:1.0"
docker login ghcr.io -u nepolean463
docker build -t "$GHCR_IMAGE" .
docker push "$GHCR_IMAGE"
```

*(Or push to GCP Artifact Registry with `gcloud builds submit --tag "<REGION>-docker.pkg.dev/<PROJECT_ID>/<REPO>/people-directory:1.0"`.)*

---

## 3. Deploy to GKE with Persistent Disk (`k8s/`)

1. Create the database credentials Secret (set a strong password instead of committing one):
   ```bash
   kubectl create secret generic people-db-secret \
     --from-literal=POSTGRES_DB=people_db \
     --from-literal=POSTGRES_USER=appuser \
     --from-literal=POSTGRES_PASSWORD='<STRONG_PASSWORD>' \
     --from-literal=DATABASE_URL='postgresql://appuser:<STRONG_PASSWORD>@postgres:5432/people_db'
   ```
   *(New GHCR packages default to **Private**, which causes `ImagePullBackOff` on GKE unless you either switch the package to **Public** under GitHub → Packages → Package settings, or create `ghcr-regcred` and attach `imagePullSecrets`:)*
   ```bash
   # Only needed if keeping the GHCR package Private:
   kubectl create secret docker-registry ghcr-regcred \
     --docker-server=ghcr.io \
     --docker-username="nepolean463" \
     --docker-password="<GITHUB_READ_PACKAGES_PAT>"
   # Then uncomment imagePullSecrets in k8s/03-web-deployment.yaml (or patch + rollout restart):
   # kubectl patch deployment people-web -p '{"spec":{"template":{"spec":{"imagePullSecrets":[{"name":"ghcr-regcred"}]}}}}'
   ```
2. Deploy PostgreSQL (`StatefulSet` + 10 GiB GCE Persistent Disk `PVC`) and the 2-replica Web `Deployment` + `LoadBalancer`:
   ```bash
   kubectl apply -f k8s/02-postgres-statefulset.yaml
   kubectl rollout status statefulset/postgres

   kubectl apply -f k8s/03-web-deployment.yaml
   kubectl get svc people-web --watch
   ```
3. Open `http://<EXTERNAL-IP>`, add records, then test persistence by deleting both web and database Pods:
   ```bash
   kubectl delete pod -l app=people-web
   kubectl delete pod postgres-0
   # Kubernetes recreates the Pods and re-attaches the same GCE Persistent Disk PVC — data remains intact!
   ```

---

## 4. Production GCP Upgrade: Managed Cloud SQL

For production on GCP, replace `k8s/02-postgres-statefulset.yaml` with **Cloud SQL for PostgreSQL** (using Private IP or the Cloud SQL Auth Proxy sidecar) and keep the exact same `people-web` container image by pointing `DATABASE_URL` in `people-db-secret` to your Cloud SQL instance.
