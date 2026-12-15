# Advanced EKS Platform

A production-style **3-tier application on Amazon EKS**: infrastructure as code with Terraform, a CI/CD pipeline on
GitHub Actions, and GitOps delivery with ArgoCD. The app is served over HTTPS at
**https://www.items.aclclouds.online** while the environment is running.

![CI](https://github.com/ahmmedtarek/Advanced-Eks-Platform/actions/workflows/CICD.yaml/badge.svg)

> ## Two repositories, one project
>
> This repository and **[Advanced-Eks-Gitops](https://github.com/ahmmedtarek/Advanced-Eks-Gitops)** are the two halves
> of the same project. They are split on purpose, following the standard GitOps pattern:
>
> | Repository | Owns | Contains |
> |---|---|---|
> | **Advanced-Eks-Platform** (this one) | Infrastructure, application code, CI | Terraform, the Flask and nginx source, Dockerfiles, integration tests, the GitHub Actions pipeline |
> | **[Advanced-Eks-Gitops](https://github.com/ahmmedtarek/Advanced-Eks-Gitops)** | The desired state of the cluster | Kubernetes manifests, ArgoCD application, Helm values, and the cluster bootstrap runbook |
>
> CI in this repo never touches the cluster. It builds and tests images, pushes them to ECR, and commits the new image
> tag to the GitOps repo. ArgoCD then notices the commit and deploys it. Keeping the two apart means every change to
> the cluster is a reviewable git commit, and the pipeline holds no cluster credentials.

## Contents

1. [What this project demonstrates](#what-this-project-demonstrates)
2. [Architecture](#architecture)
3. [Infrastructure](#infrastructure)
4. [Kubernetes layer](#kubernetes-layer)
5. [The application](#the-application)
6. [CI/CD pipeline](#cicd-pipeline)
7. [HTTPS and custom domain](#https-and-custom-domain)
8. [Screenshots](#screenshots)
9. [Security decisions](#security-decisions)
10. [Repository structure](#repository-structure)
11. [Deploy from scratch](#deploy-from-scratch)
12. [Run locally](#run-locally)
13. [Teardown](#teardown)
14. [Cost](#cost)
15. [Known limitations and roadmap](#known-limitations-and-roadmap)

## What this project demonstrates

- **Infrastructure as code:** a VPC, EKS cluster, RDS database, ECR registries and IAM, all in modular Terraform with
  remote state and locking.
- **Secure delivery:** GitHub Actions authenticates to AWS with OIDC (no stored access keys), scans images with Trivy,
  and runs integration tests against a real PostgreSQL before anything is pushed.
- **GitOps:** ArgoCD reconciles the cluster from git, with self-healing enabled.
- **Cloud-native operations:** IRSA, network policies, health probes, autoscaling, and a full monitoring stack.
- **Real HTTPS** on a custom domain using an AWS ALB and an ACM certificate.

## Architecture

### Runtime

```mermaid
flowchart TB
  user["User browser"]
  dns["DNS CNAME<br/>www.items.aclclouds.online"]
  user -->|"HTTPS"| dns --> alb

  subgraph aws["AWS eu-north-1 : VPC 10.0.0.0/16"]
    subgraph pub["Public subnets 10.0.1.0/24 and 10.0.2.0/24"]
      alb["Application Load Balancer<br/>TLS ends here with an ACM certificate<br/>80 redirects to 443"]
      nat["NAT gateway"]
    end
    subgraph priv["Private subnets 10.0.3.0/24 and 10.0.4.0/24"]
      subgraph eks["EKS cluster devops-eks-cluster : 4 x t3.small nodes"]
        fe["frontend pods<br/>nginx on 8080"]
        be["backend pods<br/>Flask + gunicorn on 8000"]
        argo["ArgoCD"]
        mon["Prometheus, Grafana, Alertmanager"]
        lbc["AWS Load Balancer Controller"]
      end
      rds[("RDS PostgreSQL 16<br/>private, encrypted")]
    end
  end

  alb -->|"HTTP 8080, target type ip"| fe
  fe -->|"/api/ proxied to backend:8000"| be
  be -->|"TCP 5432"| rds
  lbc -.->|"creates and manages"| alb
  eks -.->|"outbound via"| nat
```

**Request path.** A browser requests `https://www.items.aclclouds.online`. DNS resolves the name (a CNAME) to the ALB.
The ALB terminates TLS and forwards plain HTTP to a frontend pod. The frontend's nginx serves the static page itself,
and proxies anything under `/api/` to the backend Service (the `/api` prefix is stripped). The Flask backend reads and
writes PostgreSQL on RDS, which is reachable only from inside the VPC.

### Delivery

```mermaid
flowchart LR
  dev["git push to main"] --> gha

  subgraph gha["GitHub Actions: Platform repo"]
    build["Build images"] --> scan["Trivy scan"] --> test["Compose integration tests"]
    test --> oidc["Assume AWS role via OIDC"] --> push["Push to ECR<br/>tagged with commit SHA"]
    push --> upd["Update image tags"]
  end

  upd -->|"commit"| gitops[("Gitops repo")]
  gitops -->|"auto-sync"| argo["ArgoCD in EKS"]
  argo -->|"rolling update"| pods["frontend and backend pods"]
  ecr[("ECR")] -->|"image pull"| pods
  push --> ecr
```

## Infrastructure

Everything below is defined in `Terraform/`. The `environment/dev` root wires the modules together.

### Network (`modules/vpc`)

| Item | Value |
|---|---|
| Region | `eu-north-1` |
| VPC | `10.0.0.0/16` |
| Public subnets | `10.0.1.0/24` (eu-north-1a), `10.0.2.0/24` (eu-north-1b): ALB and NAT gateway |
| Private subnets | `10.0.3.0/24` (eu-north-1a), `10.0.4.0/24` (eu-north-1b): worker nodes and RDS |
| Egress | One internet gateway for public subnets, one NAT gateway for private subnets |
| Subnet tags | `kubernetes.io/role/elb` on public, `kubernetes.io/role/internal-elb` on private, so the load balancer controller can discover them |

### Compute (`modules/eks`, `modules/eks-addons`)

| Item | Value |
|---|---|
| Cluster | `devops-eks-cluster`, Kubernetes 1.35, API authentication mode |
| Worker nodes | Managed node group, `t3.small`, desired 4 (min 1, max 4), in the private subnets |
| Admin access | An EKS access entry for the IAM admin user with the cluster admin access policy |
| Add-ons | VPC CNI with network policy support enabled, EBS CSI driver, metrics-server |
| IRSA | An IAM OIDC provider for the cluster, with separate IAM roles for the EBS CSI driver, the load balancer controller, and the VPC CNI |

### Database (`modules/Rds`, `modules/security-groups`)

| Item | Value |
|---|---|
| Engine | PostgreSQL 16 on `db.t3.micro`, 20 GB gp3, storage encrypted |
| Placement | Private subnets only, not publicly accessible, single AZ |
| Credentials | Generated and stored by RDS in **AWS Secrets Manager** (`manage_master_user_password`). No password exists in code or state files you commit |
| Network access | The database security group allows TCP 5432 only from the two private subnet ranges |
| Backups | 1-day retention. The dev environment is built to be destroyed without a final snapshot |

### Registry (`modules/ecr`)

Two repositories, `frontend` and `backend`, with **immutable tags**, scan-on-push, and a lifecycle rule that expires
untagged images after 14 days. `force_delete` is on so the environment can be destroyed cleanly.

### IAM (`modules/IAM`)

| Role | Purpose |
|---|---|
| `eks-cluster-role` | Lets the EKS control plane manage AWS resources |
| `eks-worker-role` | Worker node permissions (node policy, CNI policy, ECR read-only) |
| `github-actions-role` | Assumed by GitHub Actions through **OIDC**. Trust is limited to this repository's `main` branch, and the permissions are limited to pushing to the two ECR repositories |
| IRSA roles (in `eks-addons`) | One per add-on or controller, each trusting only its own Kubernetes service account |

### Remote state (`bootstrap/`, `modules/backend`)

Terraform state lives in a versioned, encrypted S3 bucket with a DynamoDB lock table. These two resources are
created by the separate `Terraform/bootstrap` root, **not** by the main environment. That way `terraform destroy` on
the environment can never delete the bucket that stores its own state, and the state backend survives every
teardown and rebuild.

## Kubernetes layer

The manifests live in the [GitOps repo](https://github.com/ahmmedtarek/Advanced-Eks-Gitops). In summary:

| Area | What is deployed |
|---|---|
| Namespaces | `app` (workload), `argocd`, `monitoring` |
| Workloads | `frontend` and `backend` Deployments with resource requests and limits, readiness and liveness probes, and rolling updates that never drop below full capacity |
| Autoscaling | A HorizontalPodAutoscaler for each Deployment (1 to 2 replicas), driven by metrics-server |
| Services | Two `ClusterIP` Services (`frontend` on 8080, `backend` on 8000) |
| Ingress | One `Ingress` of class `alb`. The AWS Load Balancer Controller turns it into an internet-facing ALB that routes straight to pod IPs |
| Network policies | Default deny for the `app` namespace, then explicit allows (below) |
| Config | A ConfigMap for the database host and port. A Secret (`rds-secret`) for credentials, created from Secrets Manager by a script |
| RBAC | A service account for the load balancer controller (bound to its IRSA role), and a read-only role |
| Monitoring | `kube-prometheus-stack` (Prometheus, Alertmanager, Grafana, node exporter, kube-state-metrics) on an encrypted gp3 volume |

**Network policy rules (namespace `app`):**

- Everything is denied in both directions by default, except DNS.
- The frontend accepts traffic only from the ALB subnets on 8080, and may only call the backend on 8000.
- The backend accepts traffic only from the frontend on 8000, and may only reach the database subnets on 5432.

## The application

A small items app that proves the whole stack end to end.

| Tier | Technology | Details |
|---|---|---|
| Frontend | nginx serving a static page | Listens on 8080. Proxies `/api/*` to the backend and exposes `/healthz` |
| Backend | Python, Flask, gunicorn, psycopg 3 | Listens on 8000 |
| Database | PostgreSQL 16 on RDS | The `items` table is created automatically on first use |

**Backend endpoints** (reached through the frontend as `/api/...`):

| Method and path | Purpose |
|---|---|
| `GET /health` | Liveness: the process is up (does not touch the database) |
| `GET /ready` | Readiness: runs `SELECT 1`, returns 503 if the database is unreachable |
| `GET /items` | List all items |
| `POST /items` | Create an item from `{"name": "..."}` |

The frontend renders item names as plain text (not HTML), so stored content cannot inject script into the page.

## CI/CD pipeline

Defined in `.github/workflows/CICD.yaml`. It runs on every push to `main` and can also be started manually.

**Job 1: CI**

1. Build the backend and frontend images, tagged with the commit SHA.
2. **Trivy** scans both images and fails the build on fixable CRITICAL vulnerabilities (`--ignore-unfixed`).
3. **Integration tests with Docker Compose.** The stack starts with a real PostgreSQL, and `test/test-integration.sh`
   checks the frontend, the health and readiness endpoints through the nginx proxy, and a real insert and read.
4. **Assume an AWS role through OIDC.** There are no long-lived access keys in GitHub.
5. Log in to ECR and push both images, tagged with the commit SHA.

**Job 2: update-gitops** (runs only if job 1 succeeds)

6. Check out the GitOps repo using a dedicated token secret.
7. Write the new image tags into the two Deployment manifests, commit, and push. ArgoCD detects the commit and rolls
   out the new version.

Other pipeline details: workflow runs are serialised with a concurrency group so older runs are cancelled, and each
job declares only the permissions it needs (the GitOps job has none).

## HTTPS and custom domain

The app is served over HTTPS on a custom hostname. Everything is set up by hand, once, and survives rebuilds
(see [Teardown](#teardown)). These are the steps I followed:

1. **Requested a public certificate in AWS Certificate Manager (ACM)**, in the same region as the load balancer
   (`eu-north-1`), using **DNS validation**.
2. **ACM returned a CNAME record** (a name and a value). Adding it to the domain's DNS proves that I control the
   domain.
3. **Got a free subdomain** under `aclclouds.online`, named **`items.aclclouds.online`**, which comes with a DNS
   management panel.
4. **Added ACM's validation CNAME** to the DNS of `items.aclclouds.online`. After a few minutes the certificate
   status changed to **Issued**. As long as that record stays in place, ACM renews the certificate automatically.
5. **Created `www.items.aclclouds.online`** as a CNAME record and pointed it at the **load balancer's DNS endpoint**
   (the address shown by `kubectl get ingress -n app`).
6. **Referenced the certificate from the Ingress** with annotations, so the AWS Load Balancer Controller builds the
   ALB with the right listeners:

   ```yaml
   alb.ingress.kubernetes.io/listen-ports: '[{"HTTP":80},{"HTTPS":443}]'
   alb.ingress.kubernetes.io/ssl-redirect: '443'
   alb.ingress.kubernetes.io/certificate-arn: <ARN of the issued ACM certificate>
   ```

   The Ingress rule matches the host `www.items.aclclouds.online` and forwards to the `frontend` Service.

**Result:** HTTP on port 80 is redirected to HTTPS on 443, and TLS is terminated at the ALB using the ACM certificate.

**Notes**

- The certificate must include the exact hostname served by the Ingress (`www.items.aclclouds.online`), either as one
  of its domain names or through a wildcard. A mismatch shows up as a browser certificate-name error.
- After a rebuild the ALB gets a new DNS name, so only the `www` CNAME needs updating. The certificate and its
  validation record are not managed by Terraform, so they survive a destroy.
- Traffic between the ALB and the pods inside the VPC is plain HTTP. See the roadmap.

## Screenshots

<!--
  HOW TO ADD OR REPLACE A SCREENSHOT
  1. Save your PNG in docs/images/ using the SAME filename as the placeholder.
  2. Commit and push. This README needs no edit.
  To add an extra image, add a line like:  ![Description](docs/images/your-file.png)
  Details: docs/images/README.md
-->

**The app over HTTPS**

![The app running over HTTPS](docs/images/app-https.png)

**ACM certificate issued**

![ACM certificate with status Issued](docs/images/acm-certificate-issued.png)

**DNS records** (ACM validation CNAME and the `www` CNAME pointing at the load balancer)

![DNS records](docs/images/dns-records.png)

**Load balancer listeners** (80 redirects to 443)

![ALB listeners](docs/images/alb-listeners.png)

**ArgoCD: Synced and Healthy**

![ArgoCD application synced](docs/images/argocd-synced.png)

**CI/CD pipeline run**

![Green GitHub Actions pipeline](docs/images/github-actions-pipeline.png)

**Grafana dashboard**

![Grafana dashboard](docs/images/grafana-dashboard.png)

**Cluster overview**

![kubectl pods and HPA](docs/images/kubectl-overview.png)

## Security decisions

| Area | Decision |
|---|---|
| CI to AWS | OIDC federation: no access keys stored anywhere. The role trusts only this repo's `main` branch and can only push to two ECR repositories |
| Secrets | The database password is generated and held by RDS in Secrets Manager. It never appears in git, and the cluster secret is created from it by a script |
| Pod to AWS | IRSA: each controller gets its own narrowly scoped role instead of using the node's role |
| Network | Nodes and database in private subnets. The database security group admits only the private subnet ranges. Default-deny network policies enforced by the VPC CNI |
| Images | Immutable tags, scan-on-push in ECR, a Trivy gate in CI, and a minimal base image |
| State | Remote state in a versioned, encrypted S3 bucket with locking, managed separately from the environment |
| CI permissions | Per-job `permissions`. The GitOps update job runs with none and uses a dedicated token |
| Frontend | Item names are written to the page as text, never as HTML |

## Repository structure

```text
.
├── .github/workflows/CICD.yaml     # build, scan, test, push, update GitOps repo
├── app/
│   ├── backend/                    # Flask API, requirements, Dockerfile
│   └── frontend/                   # static page, nginx.conf, Dockerfile
├── test/
│   ├── compose.yaml                # frontend + backend + PostgreSQL for integration tests
│   └── test-integration.sh         # end-to-end checks used locally and in CI
├── docs/images/                    # README screenshots (see docs/images/README.md)
└── Terraform/
    ├── bootstrap/                  # S3 state bucket and DynamoDB lock table (run once)
    ├── environment/dev/            # the environment that wires the modules together
    └── modules/
        ├── vpc/                    # network
        ├── eks/                    # cluster, node group, admin access
        ├── eks-addons/             # IRSA, VPC CNI, EBS CSI, metrics-server, LBC role
        ├── IAM/                    # cluster, node and GitHub Actions roles
        ├── Rds/                    # PostgreSQL
        ├── security-groups/        # database security group
        ├── ecr/                    # container registries
        └── backend/                # state bucket and lock table module (used by bootstrap)
```

## Deploy from scratch

Prerequisites: `aws` CLI (authenticated), `terraform`, `kubectl`, `helm`, `jq`, and `docker` for local testing.

**Step 0: state backend (once per AWS account).** The S3 bucket name is globally unique, so if you fork this project,
change `backend-bucket-tf-1234` in `Terraform/modules/backend/main.tf` and in
`Terraform/environment/dev/providers.tf` first.

```bash
cd Terraform/bootstrap
terraform init && terraform apply
```

**Step 1: infrastructure.**

```bash
cd Terraform/environment/dev
terraform init
terraform apply          # roughly 15 to 25 minutes, most of it EKS
```

**Step 2: the cluster components.** Install the load balancer controller, ArgoCD and the monitoring stack, create the
database secret, and register the ArgoCD application. All of this is documented step by step, with verification
commands, in the **[GitOps repo's bootstrap runbook](https://github.com/ahmmedtarek/Advanced-Eks-Gitops#cluster-bootstrap-runbook)**.

**Step 3: images.** ECR is empty after a fresh build, so pods wait in `ImagePullBackOff` until the pipeline runs.
Push a new commit (an empty one is enough). A re-run on the same commit fails at the GitOps update step, because the
tags would be unchanged.

```bash
git commit --allow-empty -m "trigger build" && git push
```

**Step 4: HTTPS and DNS.** Point the `www` CNAME at the new ALB address (see
[HTTPS and custom domain](#https-and-custom-domain)).

## Run locally

The integration test stack starts the app and a throwaway PostgreSQL, so you can try it without AWS:

```bash
cd test
export POSTGRES_DB=postgres POSTGRES_USER=postgres POSTGRES_PASSWORD=postgres
docker compose up -d --build --wait
bash test-integration.sh          # then open http://localhost:8080
docker compose down --volumes
```

## Teardown

Resources that Kubernetes created outside Terraform (the ALB and its security groups) block deletion of the VPC, so
clean up in this order:

```bash
# 1. Stop ArgoCD from recreating things, then remove the ALB
kubectl get application -n argocd
kubectl patch application <name> -n argocd --type merge -p '{"spec":{"syncPolicy":null}}'
kubectl delete ingress --all -n app

# 2. Wait until the ALB is really gone
aws elbv2 describe-load-balancers --region eu-north-1 --query 'LoadBalancers[].LoadBalancerName'   # must be []

# 3. Destroy the environment
cd Terraform/environment/dev && terraform destroy
```

Afterwards, check for anything that keeps billing:

```bash
aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].VolumeId'
aws ec2 describe-nat-gateways --region eu-north-1 --filter Name=state,Values=available
aws ec2 describe-addresses --region eu-north-1 --query 'Addresses[].PublicIp'
```

The state bucket and lock table (managed by `bootstrap/`) and the ACM certificate stay in place, by design.

## Cost

This project is **not free-tier**. While running, you pay for the EKS control plane, four `t3.small` nodes, a NAT
gateway, an Application Load Balancer, and RDS. Run it for demos and destroy it afterwards using the teardown above.
Setting an AWS Budget alert is strongly recommended.

## Known limitations and roadmap

Choices made to keep this a manageable learning project, and what I would do next:

- **Trivy** gates on fixable CRITICAL findings only, and the scanner image is not version-pinned. Next: gate on HIGH
  too and pin the version.
- **Container hardening:** the backend runs as a non-root user, but the frontend nginx image runs as root, and the pods
  have no `securityContext` (read-only filesystem, dropped capabilities).
- **Availability:** the HPAs allow one replica at minimum, there is a single NAT gateway, and RDS is single-AZ with
  one day of backups.
- **Database TLS:** the connection uses the default SSL mode without certificate verification. Next: mount the RDS
  CA bundle and use `verify-full`.
- **Secrets:** the cluster secret is created by a script. Next: External Secrets Operator syncing from Secrets Manager.
- **In-cluster encryption:** TLS ends at the ALB, and traffic to pods is plain HTTP.
- **Terraform automation:** no pipeline yet. Next: `fmt`, `validate`, security scanning and `plan` on pull requests,
  and `apply` on merge.
- **Image tag updates** use `sed`. Next: `yq` or Kustomize for safer edits.
- **ACM certificate and DNS** are created by hand. Next: manage them in Terraform, or use external-dns.
- **Observability:** the stack is installed, but application metrics, custom dashboards and alert rules still need to
  be added.
- **Access:** ArgoCD and Grafana are reachable only through `kubectl port-forward`, and the EKS API endpoint is public.

## Related repository

**[Advanced-Eks-Gitops](https://github.com/ahmmedtarek/Advanced-Eks-Gitops)**: the Kubernetes manifests, ArgoCD
application and cluster bootstrap runbook for this same project.