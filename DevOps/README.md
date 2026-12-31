# Cloud Cost Analyzer: DevSecOps and GitOps on Amazon EKS

[![DevSecOps](https://github.com/Apurwa-Sharma/cloudcost-analyzer/actions/workflows/devsecops.yml/badge.svg?branch=main)](https://github.com/Apurwa-Sharma/cloudcost-analyzer/actions/workflows/devsecops.yml)
![Terraform](https://img.shields.io/badge/Terraform-844FBA?logo=terraform&logoColor=white)
![Amazon EKS](https://img.shields.io/badge/Amazon_EKS-FF9900)
![Docker](https://img.shields.io/badge/Docker-2496ED?logo=docker&logoColor=white)
![Helm](https://img.shields.io/badge/Helm-0F1689?logo=helm&logoColor=white)
![Argo CD](https://img.shields.io/badge/Argo_CD-EF7B4D?logo=argo&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?logo=prometheus&logoColor=white)
![Grafana](https://img.shields.io/badge/Grafana-F46800?logo=grafana&logoColor=white)

This folder takes a three-tier application (React, FastAPI, PostgreSQL) from `git push` to a running release on Amazon EKS with no manual steps. Every change passes automated quality and security checks before it is published, and Argo CD deploys it from Git. Prometheus and Grafana monitor the cluster.

**Highlights**

- **About 6 minutes from push to deployed**, measured from the Git push to the completed Argo CD sync in a timed run.
- **Five required checks** run before any image is published: code quality, secrets, dependencies, containers and static analysis.
- **No AWS access keys stored.** GitHub Actions uses OIDC, and pods use EKS Pod Identity.
- **Infrastructure as code.** Terraform builds the VPC, EKS cluster, ECR repositories and IAM roles.
- **Traceable releases.** Every deployed image is tagged with the Git commit that produced it.
- **Live monitoring.** Prometheus and Grafana track CPU, memory and network use for nodes and pods.

> Want to run it? See the [setup guide](SETUP.md). Looking for the application itself? See the [main README](../README.md).

## Contents

- [Pipeline](#pipeline)
- [AWS architecture](#aws-architecture)
- [Tools](#tools)
- [Folder structure](#folder-structure)
- [1. Containers](#1-containers)
- [2. CI and security checks](#2-ci-and-security-checks)
- [3. Publishing to Amazon ECR](#3-publishing-to-amazon-ecr)
- [4. Infrastructure with Terraform](#4-infrastructure-with-terraform)
- [5. Kubernetes and Helm](#5-kubernetes-and-helm)
- [6. GitOps with Argo CD](#6-gitops-with-argo-cd)
- [7. Monitoring with Prometheus and Grafana](#7-monitoring-with-prometheus-and-grafana)
- [Engineering decisions](#engineering-decisions)
- [Run it yourself](#run-it-yourself)
- [Next improvements](#next-improvements)

## Pipeline

```mermaid
flowchart LR
    Dev([Developer]) -->|git push| GH[GitHub main]

    subgraph Checks["Required checks"]
        direction TB
        Q["Code quality<br/>Oxlint, Ruff"]
        S["Secrets<br/>Gitleaks"]
        D["Dependencies<br/>npm audit, pip-audit"]
        C["Containers<br/>Hadolint, Trivy"]
        A["Static analysis<br/>SonarQube Cloud"]
    end

    GH --> Checks
    Checks -->|all pass| Push[Build and push images]
    Push --> ECR[(Amazon ECR)]
    Push --> Tag[Commit new image tag<br/>to Helm values]
    Tag --> Argo[Argo CD]
    Argo -->|sync| EKS[Amazon EKS]
    ECR -.->|image pull| EKS
    EKS -->|metrics| Prom[Prometheus]
    Prom --> Graf[Grafana]
```

Pull requests run the same checks but never publish images or change the cluster.

## AWS architecture

```mermaid
flowchart TB
    User([User]) -->|HTTP| ALB

    subgraph VPC["VPC across 2 Availability Zones"]
        subgraph Public["Public subnets"]
            ALB[Application Load Balancer]
            NAT[NAT Gateway]
        end
        subgraph Private["Private subnets: EKS worker nodes"]
            FE["Frontend<br/>React on NGINX"]
            BE["Backend<br/>FastAPI"]
            DB[("PostgreSQL 16<br/>StatefulSet")]
        end
    end

    ALB --> FE
    FE -->|/api and /ws| BE
    BE --> DB
    DB --- EBS[(Encrypted gp3 volume)]
    BE --> NAT
    NAT --> AWS[AWS APIs<br/>read-only scan]
    NAT --> Gemini[Gemini API]
```

Worker nodes have no public IP addresses. The load balancer is the only public entry point to the application.

## Tools

| Area | Tools |
| --- | --- |
| Cloud | AWS: EKS, ECR, VPC, IAM, ALB, EBS, S3 |
| Infrastructure as code | Terraform |
| Containers | Docker, Docker Compose |
| CI/CD | GitHub Actions |
| Orchestration and GitOps | Kubernetes, Helm, Argo CD |
| Monitoring | Prometheus, Grafana, Alertmanager |
| Code quality | SonarQube Cloud, Ruff, Oxlint |
| Security | Gitleaks, Trivy, Hadolint, npm audit, pip-audit, OWASP ZAP |

## Folder structure

```text
.
├── .github/workflows/          CI/CD and security workflows
├── backend/Dockerfile          FastAPI image
├── frontend/Dockerfile         React and NGINX image
├── docker-compose.yml          Local environment
└── DevOps/                     You are here
    ├── SETUP.md                Local setup, AWS deployment and cleanup
    ├── argocd/                 Argo CD Application
    ├── helm/cloudcost-analyzer/  Application Helm chart
    ├── kubernetes/             Namespace, storage, Ingress and service accounts
    ├── screenshots/            Monitoring screenshots
    └── terraform/              AWS infrastructure
```

## 1. Containers

Both images use multi-stage builds, so build tools stay out of the final image.

| Image | Build stage | Runtime | File |
| --- | --- | --- | --- |
| Frontend | Node 22 Alpine | NGINX Alpine, port 80 | [frontend/Dockerfile](../frontend/Dockerfile) |
| Backend | Python 3.11 Alpine | Python 3.11 Alpine with Uvicorn, port 8000 | [backend/Dockerfile](../backend/Dockerfile) |

[docker-compose.yml](../docker-compose.yml) runs the full stack locally. The backend waits until PostgreSQL is healthy, only the frontend is published to the host, and the data lives in a named volume.

## 2. CI and security checks

[devsecops.yml](../.github/workflows/devsecops.yml) is the main workflow. It calls one reusable workflow per check, and a single failure stops the release. All files are in [.github/workflows](../.github/workflows/).

| Workflow | What it checks | Fails when |
| --- | --- | --- |
| [code-quality.yml](../.github/workflows/code-quality.yml) | Oxlint for React, Ruff for Python | A lint error is found |
| [secret-scanning.yml](../.github/workflows/secret-scanning.yml) | Gitleaks, with the full Git history checked out | A secret is found |
| [dependency-scan.yml](../.github/workflows/dependency-scan.yml) | `npm audit` and `pip-audit --strict` | A known vulnerability is found |
| [docker-scans.yml](../.github/workflows/docker-scans.yml) | Hadolint for Dockerfiles, Trivy for images | A Dockerfile rule fails, or a HIGH or CRITICAL vulnerability is found |
| [sonar-scan.yml](../.github/workflows/sonar-scan.yml) | SonarQube Cloud static analysis | The analysis job fails |

[dast.yml](../.github/workflows/dast.yml) runs an OWASP ZAP baseline scan against a live URL. It is started manually and reports findings without blocking a release.

## 3. Publishing to Amazon ECR

[docker-push.yml](../.github/workflows/docker-push.yml) runs only on a push to `main`, after all five checks pass. It has two jobs:

1. **Publish.** Signs in to AWS with GitHub OIDC, builds both images with Buildx and pushes them to ECR, tagged with the full commit SHA and `latest`.
2. **Update GitOps.** Writes the new SHA into [values.yaml](helm/cloudcost-analyzer/values.yaml), validates the chart with `helm lint` and `helm template`, then commits the change to `main`.

CI never connects to the cluster. It only changes Git, and Argo CD does the rest.

The GitHub variables and secrets it needs are listed in [step 6 of the AWS setup](SETUP.md#step-6-add-the-github-settings).

## 4. Infrastructure with Terraform

State is stored in an encrypted S3 bucket with native state locking.

| File | What it creates |
| --- | --- |
| [vpc.tf](terraform/vpc.tf) | VPC, 2 public and 2 private subnets, Internet Gateway, NAT Gateway, route tables |
| [security_groups.tf](terraform/security_groups.tf) | ALB and worker node security groups |
| [eks.tf](terraform/eks.tf) | EKS cluster, managed node group (`t3.medium`, 1 to 3 nodes), add-ons, Pod Identity associations |
| [iam.tf](terraform/iam.tf) | Separate roles for the cluster, nodes, EBS CSI driver, load balancer controller and backend |
| [ecr.tf](terraform/ecr.tf) | Frontend and backend repositories with scan on push |

**Security choices**

- The public EKS API endpoint accepts only trusted IP ranges.
- Each Pod Identity role can be used only by one service account, in one namespace, in this cluster.
- The backend role allows only the read calls that the cost scanner makes.
- Node disks and the database volume are encrypted.

## 5. Kubernetes and Helm

The [Helm chart](helm/cloudcost-analyzer/) deploys the application into the `cloudcost` namespace.

| Component | Kind | Service | Storage |
| --- | --- | --- | --- |
| Frontend | Deployment | ClusterIP, port 80 | None |
| Backend | Deployment | ClusterIP, port 8000 | None |
| PostgreSQL 16 | StatefulSet | Headless, port 5432 | 10 GiB encrypted gp3 |

- **Health:** every workload has startup, readiness and liveness probes.
- **Resources:** every container has CPU and memory requests and limits.
- **Routing:** the [Ingress](kubernetes/ingress/frontend-ingress.yaml) creates an internet-facing ALB through the AWS Load Balancer Controller. NGINX forwards `/api` and `/ws` to the backend.
- **Data safety:** the volume uses a `Retain` policy, so deleting the StatefulSet does not delete the data.
- **Secrets:** credentials live in Kubernetes Secrets created outside Git.

## 6. GitOps with Argo CD

The [Argo CD Application](argocd/application.yaml) watches the Helm chart on `main`.

| Setting | Value | Effect |
| --- | --- | --- |
| Automated sync | On | A new commit is deployed without manual action |
| Self-heal | On | Manual changes in the cluster are reverted to match Git |
| Prune | Off | Resources removed from Git are not deleted automatically |

**Rollback** is a normal Git change: revert the image tag commit, and Argo CD restores the previous version.

```bash
git revert IMAGE_TAG_COMMIT
git push origin main
```

## 7. Monitoring with Prometheus and Grafana

The [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack) Helm chart runs in the `monitoring` namespace.

| Component | Job |
| --- | --- |
| Prometheus | Collects and stores metrics |
| Node Exporter | Reports CPU, memory and network use for each node |
| kube-state-metrics | Reports the state of pods, Deployments and volumes |
| Grafana | Shows the metrics on dashboards, with Prometheus as its data source |
| Alertmanager | Installed with the stack, ready for alert routing |

### Cluster overview in Grafana

![Grafana dashboard with CPU, memory, network and pod counts for the EKS cluster](screenshots/grafana-cluster-overview.png)

At the time of this snapshot, the two nodes used **2.7% of CPU** and **30.2% of memory**, but **32 of the 34 available pod slots**. This shows that the next scaling limit is the number of pods per `t3.medium` node, not CPU or memory.

### Pod usage against limits

![Grafana panels with pod CPU and memory use compared with their limits](screenshots/grafana-pod-resources.png)

The CPU and working set panels plot usage together with the limits set in the Helm chart, so it is easy to see how much room each workload has.

### Network traffic by pod in Prometheus

![Prometheus graph with received bytes per second for the backend, frontend and postgres pods](screenshots/prometheus-pod-network.png)

```promql
sum(rate(container_network_receive_bytes_total{namespace="cloudcost"}[5m])) by (pod)
```

Traffic received by the backend jumped from about 130 to 1,000 bytes per second around 19:05 UTC, while PostgreSQL stayed almost flat.

### Scrape targets

![Prometheus target health page with the Grafana and Alertmanager targets up](screenshots/prometheus-targets.png)

Prometheus finds its targets through ServiceMonitors and reports the health of each one.

### PromQL queries used

```promql
# CPU used by the application, as a percentage of all CPU in the cluster
sum(rate(container_cpu_usage_seconds_total{namespace="cloudcost", container!=""}[1m])) / sum(machine_cpu_cores) * 100

# Memory used by each pod
sum(container_memory_usage_bytes{namespace="cloudcost", container!=""}) by (pod)

# Network traffic received and sent by each pod
sum(rate(container_network_receive_bytes_total{namespace="cloudcost"}[5m])) by (pod)
sum(rate(container_network_transmit_bytes_total{namespace="cloudcost"}[5m])) by (pod)
```

The `container!=""` filter prevents double counting, because Kubernetes also reports a total for each pod.

To install the stack, see [step 12 of the AWS setup](SETUP.md#step-12-install-prometheus-and-grafana).

## Engineering decisions

| Decision | Why |
| --- | --- |
| Deploy commit SHA tags, not `latest` | Each release is traceable, and Argo CD can see that the version changed |
| GitHub OIDC instead of access keys | Credentials are short-lived, so there is no key to leak or rotate |
| Pod Identity instead of node permissions | Only the backend pod can read AWS resources, not everything on the node |
| Pull-based deployment | The CI system needs no access to the cluster |
| Tag update pushed with `GITHUB_TOKEN` | GitHub does not start a new workflow for these commits, so the pipeline cannot loop |
| One NAT Gateway | Lower cost for a portfolio project, in exchange for less resilience if its zone fails |

## Run it yourself

The [setup guide](SETUP.md) has complete steps, checks and troubleshooting.

| Goal | Guide |
| --- | --- |
| Run it on your computer with Docker Compose | [Local setup](SETUP.md#local-setup) |
| Deploy it to your own AWS account | [AWS and EKS setup](SETUP.md#aws-and-eks-setup) |
| Install Prometheus and Grafana | [Step 12](SETUP.md#step-12-install-prometheus-and-grafana) |
| Remove everything and stop the costs | [Cleanup](SETUP.md#cleanup) |

> The AWS deployment creates billable resources. Read the cost note and the cleanup steps before you start.

## Next improvements

- Add a domain and HTTPS with Route 53 and AWS Certificate Manager.
- Publish the exact image that Trivy scanned instead of rebuilding it in the publish job.
- Make ECR tags immutable.
- Manage the GitHub OIDC role with Terraform.
- Move the Ingress and service account into the Helm chart, so Argo CD manages everything.
- Move PostgreSQL to Amazon RDS with automated backups.
- Raise the pod limit per node with VPC CNI prefix delegation.
- Add application metrics to FastAPI, and alert rules with notifications.
- Manage the monitoring stack with Argo CD.

## License

[MIT](../LICENSE)
