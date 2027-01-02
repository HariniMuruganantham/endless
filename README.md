# Endless: a DevOps project built around a reading app

[![CI/CD](https://github.com/HariniMuruganantham/endless/actions/workflows/ci-cd.yml/badge.svg)](https://github.com/HariniMuruganantham/endless/actions/workflows/ci-cd.yml)
[![CodeQL](https://github.com/HariniMuruganantham/endless/actions/workflows/codeql.yml/badge.svg)](https://github.com/HariniMuruganantham/endless/actions/workflows/codeql.yml)
[![Uptime](https://github.com/HariniMuruganantham/endless/actions/workflows/uptime.yml/badge.svg)](https://github.com/HariniMuruganantham/endless/actions/workflows/uptime.yml)
![Docker](https://img.shields.io/badge/Docker-2496ED?logo=docker&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?logo=kubernetes&logoColor=white)
![Helm](https://img.shields.io/badge/Helm-0F1689?logo=helm&logoColor=white)
![Next.js](https://img.shields.io/badge/Next.js-16-000000?logo=nextdotjs)
![Neon](https://img.shields.io/badge/Neon-Postgres-00E599)
![Vercel](https://img.shields.io/badge/Vercel-000000?logo=vercel)

This is a **DevOps and DevSecOps project**. It covers the path from a commit to a running service: CI/CD, Docker images, a registry, Kubernetes, Helm, security checks, monitoring and rollback.

## Screenshots

| To be read | Bookshelf |
|---|---|
| ![To be read page](docs/screenshots/to-be-read.png) | ![Bookshelf page](docs/screenshots/bookshelf.png) |

## Architecture

There are two separate ways to run the app.

```mermaid
flowchart LR
  dev([Developer]) -->|push| gh[GitHub]

  subgraph prod[Production: automated]
    gh --> ci[GitHub Actions<br/>tests, audit, secret scan]
    ci -->|approval gate| vc[Vercel]
    vc --> smoke[Smoke test and OWASP ZAP]
    up[Uptime workflow] -.checks.-> vc
  end

  subgraph local[Local: manual]
    img[docker build] -->|push| hub[(Docker Hub)]
    hub --> helm[helm install] --> k8s[minikube<br/>migrate job, 2 pods, service]
  end

  dev --> img
  vc --> db[(Neon Postgres)]
  k8s --> db
  user([User]) --> vc
```

## Toolchain

| Area | What it does |
|---|---|
| CI | Unit and integration tests, dependency audit, build, SBOM, secret scan, CodeQL |
| CD | Deploys `main` to Vercel behind an approval gate, then smoke tests the exact commit |
| Security | Actions pinned to commit SHAs, Dependabot, OWASP ZAP baseline, threat model |
| Operations | Uptime checks that open an issue, rollback workflow, runbooks |
| Containers | Multi-stage `Dockerfile`, non-root user |
| Kubernetes | Plain manifests in `k8s/`, Helm chart in `helm/endless/` with a migration hook |

The container image and the chart are built and deployed by hand; the pipeline does not build them yet.

## Docker image

The [`Dockerfile`](Dockerfile) builds in three stages, so build tools and dev dependencies stay out of the final image.

```mermaid
flowchart LR
  deps[deps<br/>npm ci] --> build[build<br/>next build, standalone] --> run[runtime<br/>node:22-alpine, non-root]
```

- `output: 'standalone'` in `next.config.mjs` copies only the files the server needs.
- The same image runs the web server (`node server.js`) and the database migration (`node scripts/migrate.mjs`).
- No secrets are baked in. `.dockerignore` excludes `.env` files, and settings are passed at run time.

```bash
docker build -t YOUR_USER/endless:1.0.0 .
```

## Registry

Images are stored on Docker Hub. The tag is the release version, and it is what Helm deploys and rolls back to, so use a new tag for every change.

```bash
docker login -u YOUR_USER
docker push YOUR_USER/endless:1.0.0
```

## Kubernetes

The manifests in [`k8s/`](k8s) target a local minikube cluster.

```mermaid
flowchart LR
  you([Browser]) -->|port-forward| svc[Service :80] --> p1[Pod :3000] & p2[Pod :3000]
  sec[[Secret endless-env]] -.-> p1 & p2 & job[Migration Job]
  p1 & p2 & job --> db[(Neon Postgres)]
```

| File | Purpose |
|---|---|
| `deployment.yaml` | 2 replicas, readiness and liveness probes, resource limits, non-root, no added privileges |
| `service.yaml` | One stable address for the pods |
| `migrate-job.yaml` | Creates and updates the database tables |
| `ingress.yaml` | Optional host name and TLS |
| `secret.example.yaml` | Template for `DATABASE_URL` and `AUTH_SECRET`; never commit the real one |

To apply the plain manifests instead of using Helm, replace `REGISTRY` with your Docker Hub user in the deployment and job, then:

```bash
kubectl apply -f k8s/secret.yaml -f k8s/migrate-job.yaml
kubectl wait --for=condition=complete job/endless-migrate --timeout=120s
kubectl apply -f k8s/deployment.yaml -f k8s/service.yaml
```

## Helm

The chart in [`helm/endless/`](helm/endless) templates the same resources. [`values.yaml`](helm/endless/values.yaml) holds the settings: replicas, image, secret name, ingress and resources. The migration runs as a `pre-install` and `pre-upgrade` hook, so new pods roll out only after it succeeds.

```bash
minikube start
minikube image load YOUR_USER/endless:1.0.0   # only if the cluster cannot pull it
kubectl create secret generic endless-env \
  --from-literal=DATABASE_URL='YOUR_NEON_URL' \
  --from-literal=AUTH_SECRET='AT_LEAST_32_RANDOM_CHARACTERS'

helm install endless helm/endless --set image.repository=YOUR_USER/endless --set image.tag=1.0.0
kubectl port-forward svc/endless 3000:80

helm upgrade endless helm/endless --reuse-values --set image.tag=1.0.1
helm rollback endless        # back to the previous release; the database is not rolled back
helm uninstall endless
```

## CI/CD

GitHub Actions runs on pull requests and on `main`.

```mermaid
flowchart LR
  a[Tests] --> b[Audit] --> c[Build and SBOM] --> d[Secret scan] --> e{main and<br/>approval} --> f[Deploy to Vercel] --> g[Smoke test] --> h[OWASP ZAP]
```

| Workflow | Job |
|---|---|
| `ci-cd.yml` | Verifies every change; deploys `main` |
| `codeql.yml` | Static security analysis |
| `dependency-review.yml` | Blocks pull requests that add high severity vulnerabilities |
| `uptime.yml` | Checks the site every 30 minutes and opens an issue if it is down |
| `rollback.yml` | Restores an earlier Vercel deployment |

Repository secrets used by the deploy: `VERCEL_TOKEN`, `NEON_API_KEY`, `NEON_ORG_ID`, `ADMIN_PASSWORD`, and `VERCEL_TEAM_ID` for team accounts.

The pipeline deploys to Vercel. The Docker image and Helm release are built and deployed by hand.

## Documentation

- [`docs/DEVOPS.md`](docs/DEVOPS.md): pipeline, controls and runbooks
- [`docs/THREAT-MODEL.md`](docs/THREAT-MODEL.md): risks, controls and known gaps
- [`SECURITY.md`](SECURITY.md): how to report a problem
