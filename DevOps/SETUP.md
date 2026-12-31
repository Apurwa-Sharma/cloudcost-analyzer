# Setup guide: Cloud Cost Analyzer

This guide shows how to run the project on your computer, deploy it to your own AWS account and remove it safely.

For the architecture, pipeline and results, see the [DevOps README](README.md).

## Contents

- [Local setup](#local-setup): run the application with Docker Compose. No Kubernetes needed.
- [AWS and EKS setup](#aws-and-eks-setup): deploy to your own AWS account in 12 steps.
- [Cleanup](#cleanup): remove everything, so that you stop paying for it.

## Local setup

This runs the full application on your computer with Docker Compose. You do not need Kubernetes.

### 1. Install the tools

- [Git](https://git-scm.com/downloads)
- [Docker Desktop](https://www.docker.com/products/docker-desktop/), which includes Docker Compose v2
- A [Gemini API key](https://aistudio.google.com/apikey)
- AWS CLI with a configured profile, only if you want to run a real AWS scan

On Windows, run the commands in **Git Bash** or WSL. Start Docker Desktop, then check:

```bash
git --version
docker --version
docker compose version
```

### 2. Get the code

```bash
git clone https://github.com/Apurwa-Sharma/cloudcost-analyzer.git
cd cloudcost-analyzer
```

Run every command below from this folder.

### 3. Create the environment files

Compose reads two files. Git ignores both, so your secrets stay on your computer.

These commands create them with random passwords. If you already have these files, edit them instead, because the commands overwrite them.

```bash
DB_PASSWORD=$(openssl rand -hex 16)

cat > .env <<EOT
POSTGRES_PASSWORD=${DB_PASSWORD}
EOT

cat > backend/.env <<EOT
GEMINI_API_KEY=your_gemini_api_key_here
GEMINI_MODEL=gemini-3.8-flash
DATABASE_URL=postgresql://postgres:${DB_PASSWORD}@cloud-postgres:5432/cloudcost
JWT_SECRET=$(openssl rand -hex 32)
AWS_REGION=ap-south-1
EOT
```

Open `backend/.env` and replace `your_gemini_api_key_here` with your key.

| Variable | File | Needed | Purpose |
| --- | --- | --- | --- |
| `POSTGRES_PASSWORD` | `.env` | Yes | Password for the PostgreSQL container |
| `DATABASE_URL` | `backend/.env` | Yes | Must contain the same password and the host `cloud-postgres` |
| `JWT_SECRET` | `backend/.env` | Yes | Signs login tokens |
| `GEMINI_API_KEY` | `backend/.env` | For analysis | Calls the Gemini API |
| `GEMINI_MODEL` | `backend/.env` | No | Defaults to `gemini-3.8-flash` |
| `AWS_REGION` | `backend/.env` | No | Region selected by default. Falls back to `us-east-1` for AWS calls |
| `AWS_PROFILE` | `backend/.env` | No | Set it only if you use a named AWS profile |

> `backend/.env.example` uses `localhost` as the database host. That is correct when you run the backend without Docker. Inside Compose, the host must be `cloud-postgres`.

### 4. Allow AWS scans (optional)

Sign up, login and history work without AWS access. Loading regions and running an analysis need it.

The containers cannot see your AWS profile by default. To share it as read-only, create `docker-compose.override.yml` in the repository root. Compose loads this file automatically. Keep it out of Git.

```yaml
services:
  backend:
    volumes:
      - ~/.aws:/root/.aws:ro
```

Use a profile with read-only access. The exact permissions are listed under `backend_scanner` in [iam.tf](terraform/iam.tf).

### 5. Start the application

```bash
docker compose up -d --build
```

The first build takes a few minutes. Then open `http://localhost` and create an account.

### 6. Check that it works

```bash
docker compose ps
```

You should see `cloud-postgres` (healthy), `cloud-cost-backend` and `cloud-cost-frontend`, all running.

| Check | Command | Expected result |
| --- | --- | --- |
| Frontend | `curl -I http://localhost` | `200 OK` |
| Backend and database | `docker compose exec backend wget -qO- http://127.0.0.1:8000/health` | `"database":"connected"` |
| Database tables | `docker compose exec cloud-postgres psql -U postgres -d cloudcost -c '\dt'` | `users` and `analyses` |

### 7. View logs

```bash
docker compose logs -f              # all services, Ctrl+C to exit
docker compose logs --tail 50 backend
```

<details>
<summary><b>Troubleshooting common problems</b></summary>

| Problem | Cause | Fix |
| --- | --- | --- |
| `Cannot connect to the Docker daemon` | Docker Desktop is not running | Start it and wait until it is ready |
| `Set POSTGRES_PASSWORD in root .env` | The root `.env` file is missing | Repeat step 3 |
| `port is already allocated` on 80 | Another program uses port 80 | Stop that program, or change `"80:80"` to `"8080:80"` in `docker-compose.yml` and open `http://localhost:8080` |
| `password authentication failed` | The passwords in the two files differ, or the database was created with an older password | Make them match. PostgreSQL sets the password only when the volume is first created, so also see step 8 |
| Backend cannot find or reach the database | `DATABASE_URL` uses `localhost` | Change the host to `cloud-postgres` |
| `JWT_SECRET is not configured` | The variable is empty | Set it in `backend/.env` |
| `GEMINI_API_KEY is not configured` | The variable is empty | Set it in `backend/.env` |
| `CREDENTIALS_NOT_CONFIGURED` | The container has no AWS access | Follow step 4 |

After you change an environment file, run `docker compose up -d` again to apply it.

</details>

### 8. Stop the application

```bash
docker compose stop    # pause, keep containers and data
docker compose down    # remove containers, keep data
```

Accounts and history are kept in the `postgres_data` volume, so they return the next time you start.

> [!WARNING]
> `docker compose down -v` also deletes the `postgres_data` volume. All local accounts and analysis history are permanently lost. Use it only when you want an empty database.

## AWS and EKS setup

This deploys the project into **your own** AWS account.

> [!IMPORTANT]
> This creates resources that cost money every hour, even when idle: an EKS cluster, two EC2 nodes, a NAT Gateway, a load balancer and EBS volumes. Set an AWS budget alert first, and follow [Cleanup](#cleanup) when you finish.

**Before you start**

- Fork this repository, clone your fork, and enable workflows in its **Actions** tab.
- Install AWS CLI v2, Terraform 1.10 or newer, kubectl and Helm. Use a kubectl version within one minor version of the cluster (1.37).
- Use a Linux, macOS or WSL terminal, and run all commands from the repository root.
- Keep the same terminal open, because later steps reuse its variables.
- Stay in `ap-south-1` if you can. For another region, also change `region` and the ECR addresses in [values.yaml](helm/cloudcost-analyzer/values.yaml) and `region` in the [load balancer controller values](kubernetes/ingress/aws-load-balancer-controller-values.yaml).

### Step 1. Connect to your AWS account

Use an IAM identity, never the root user. It must be able to manage EKS, EC2, VPC, IAM, ECR, S3 and CloudWatch Logs. In a personal test account, `AdministratorAccess` is the simplest choice.

```bash
aws configure
export AWS_REGION=ap-south-1
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export GH_OWNER=your-github-username
export GH_REPO=cloudcost-analyzer

aws sts get-caller-identity
echo "Account: $ACCOUNT_ID  Region: $AWS_REGION"
```

Check that the account number is the one you expect before you continue.

### Step 2. Create the Terraform state bucket

Terraform records what it built in an S3 bucket. S3 also handles state locking, so DynamoDB is not needed.

```bash
export TF_BUCKET="cloudcost-tfstate-${ACCOUNT_ID}"

aws s3api create-bucket --bucket "$TF_BUCKET" --region "$AWS_REGION" \
  --create-bucket-configuration LocationConstraint="$AWS_REGION"
aws s3api put-bucket-versioning --bucket "$TF_BUCKET" \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$TF_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

For `us-east-1`, leave out the `--create-bucket-configuration` line.

### Step 3. Create the infrastructure

Only your IP address should reach the cluster API. Put it in a variables file, which Git ignores:

```bash
cat > DevOps/terraform/terraform.tfvars <<EOT
aws_region                           = "${AWS_REGION}"
cluster_endpoint_public_access_cidrs = ["$(curl -s https://checkip.amazonaws.com)/32"]
EOT
```

> [!WARNING]
> By default, the load balancer accepts traffic from the whole internet, and anyone who opens the site can sign up and scan your AWS account. For a private test, change `cidr_ipv4` in the `alb_http` and `alb_https` rules of [security_groups.tf](terraform/security_groups.tf) to your own IP with `/32`.

Initialize with your own bucket, review the plan, then apply it:

```bash
terraform -chdir=DevOps/terraform init \
  -backend-config="bucket=${TF_BUCKET}" \
  -backend-config="region=${AWS_REGION}"
terraform -chdir=DevOps/terraform validate
terraform -chdir=DevOps/terraform plan -out=create.tfplan
terraform -chdir=DevOps/terraform apply create.tfplan
```

This usually takes 15 to 25 minutes. It also creates the two ECR repositories, `cloudcost-frontend` and `cloudcost-backend`.

<details>
<summary>Other settings you can change in <code>terraform.tfvars</code></summary>

| Variable | Default |
| --- | --- |
| `cluster_name` | `cloudcost-analyzer` |
| `kubernetes_version` | `1.37` |
| `node_instance_type` | `t3.medium` |
| `node_group_desired_size` | `2` |
| `node_group_min_size` and `node_group_max_size` | `1` and `3` |
| `node_disk_size_gb` | `20` |
| `eks_control_plane_log_retention_days` | `30` |

This guide assumes the default cluster name. All variables are in [variables.tf](terraform/variables.tf).

</details>

### Step 4. Connect to the cluster

```bash
aws eks update-kubeconfig --region "$AWS_REGION" --name cloudcost-analyzer
kubectl get nodes
```

You should see two nodes with status `Ready`.

### Step 5. Let GitHub Actions push to ECR

GitHub signs in to AWS with OIDC, so no access key is stored. This role is not part of the Terraform code, so create it once.

**Add GitHub as an identity provider.** Skip this if your account already has it.

```bash
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com
```

**Find your repository's OIDC subject.** Repositories created after 15 July 2026, including new forks, have numeric IDs in it. Copy the `sub_claim_prefix` value that this command returns:

```bash
gh api "repos/${GH_OWNER}/${GH_REPO}/actions/oidc/customization/sub"
```

This needs the [GitHub CLI](https://cli.github.com/), signed in with `gh auth login`. The value looks like `repo:owner@123456/repo@456789`, or `repo:owner/repo` for older repositories.

```bash
export OIDC_PREFIX="paste-the-sub_claim_prefix-here"
```

**Create the role.** Only the `main` branch of your repository can use it, and it can only push to the two project repositories.

```bash
cat > /tmp/trust.json <<EOT
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {
      "Federated": "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"
    },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
        "token.actions.githubusercontent.com:sub": "${OIDC_PREFIX}:ref:refs/heads/main"
      }
    }
  }]
}
EOT

cat > /tmp/ecr-push.json <<EOT
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:CompleteLayerUpload",
        "ecr:GetDownloadUrlForLayer",
        "ecr:InitiateLayerUpload",
        "ecr:PutImage",
        "ecr:UploadLayerPart"
      ],
      "Resource": [
        "arn:aws:ecr:${AWS_REGION}:${ACCOUNT_ID}:repository/cloudcost-frontend",
        "arn:aws:ecr:${AWS_REGION}:${ACCOUNT_ID}:repository/cloudcost-backend"
      ]
    }
  ]
}
EOT

aws iam create-role --role-name cloudcost-github-actions \
  --assume-role-policy-document file:///tmp/trust.json
aws iam put-role-policy --role-name cloudcost-github-actions \
  --policy-name ecr-push --policy-document file:///tmp/ecr-push.json
echo "arn:aws:iam::${ACCOUNT_ID}:role/cloudcost-github-actions"
```

### Step 6. Add the GitHub settings

In your repository, open **Settings > Secrets and variables > Actions**.

| Type | Name | Value |
| --- | --- | --- |
| Variable | `AWS_REGION` | `ap-south-1` |
| Variable | `AWS_ROLE_ARN` | The role ARN printed in step 5 |
| Variable | `ECR_FRONTEND_REPOSITORY` | `cloudcost-frontend` |
| Variable | `ECR_BACKEND_REPOSITORY` | `cloudcost-backend` |
| Variable | `SONAR_PROJECT_KEY` | From your SonarQube Cloud project |
| Variable | `SONAR_ORGANIZATION` | From your SonarQube Cloud organization |
| **Secret** | `SONAR_TOKEN` | A token from your SonarQube Cloud account |

In SonarQube Cloud, turn off **Automatic Analysis** for the project, because the pipeline runs the analysis itself. If `main` is a protected branch, allow GitHub Actions to push to it, or the image tag update will fail.

### Step 7. Point the files at your account and publish

The repository contains IDs from the original AWS account. Replace them with yours:

```bash
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
VPC_ID=$(terraform -chdir=DevOps/terraform output -raw vpc_id)
ALB_SG=$(terraform -chdir=DevOps/terraform output -raw alb_security_group_id)
SUBNETS=$(terraform -chdir=DevOps/terraform output -json public_subnet_ids | tr -d '[]" \n')

sed -i.bak -E "s|repository: .*/(cloudcost-[a-z]+)|repository: ${REGISTRY}/\1|" \
  DevOps/helm/cloudcost-analyzer/values.yaml
sed -i.bak "s|repoURL: .*|repoURL: https://github.com/${GH_OWNER}/${GH_REPO}.git|" \
  DevOps/argocd/application.yaml
sed -i.bak "s|^vpcId: .*|vpcId: ${VPC_ID}|" \
  DevOps/kubernetes/ingress/aws-load-balancer-controller-values.yaml
sed -i.bak -E "s#(/subnets: ).*#\1${SUBNETS}#; s#(/security-groups: ).*#\1${ALB_SG}#" \
  DevOps/kubernetes/ingress/frontend-ingress.yaml
find DevOps -name '*.bak' -delete

git diff
```

Review the changes, then push. This also starts the pipeline that builds your first images:

```bash
git add DevOps
git commit -m "Configure deployment for my AWS account"
git push origin main
```

Wait for the **DevSecOps** workflow to pass. Then check the images and get the new tag commit:

```bash
aws ecr list-images --repository-name cloudcost-frontend --region "$AWS_REGION"
aws ecr list-images --repository-name cloudcost-backend --region "$AWS_REGION"
git pull
```

### Step 8. Create the namespace, storage and Secrets

```bash
kubectl apply -f DevOps/kubernetes/namespace.yaml
kubectl apply -f DevOps/kubernetes/storageclass-gp3.yaml
kubectl apply -f DevOps/kubernetes/backend/serviceaccount.yaml
```

Create the two Secrets. The values go straight to the cluster and are never written to Git.

```bash
printf 'POSTGRES_USER=postgres\nPOSTGRES_PASSWORD=%s\nPOSTGRES_DB=cloudcost\n' \
  "$(openssl rand -hex 24)" |
  kubectl create secret generic cloudcost-postgres-secret \
    --namespace cloudcost --from-env-file=/dev/stdin

printf 'Gemini API key: '; read -r -s GEMINI_API_KEY; echo
printf 'GEMINI_API_KEY=%s\nJWT_SECRET=%s\n' "$GEMINI_API_KEY" "$(openssl rand -hex 32)" |
  kubectl create secret generic cloudcost-backend-secret \
    --namespace cloudcost --from-env-file=/dev/stdin
unset GEMINI_API_KEY

kubectl get storageclass gp3
kubectl get secrets -n cloudcost
```

### Step 9. Install the AWS Load Balancer Controller

Version 3.8.0 matches the IAM policy in this repository. Terraform has already created its IAM role.

```bash
kubectl apply -f DevOps/kubernetes/ingress/aws-load-balancer-controller-serviceaccount.yaml
helm repo add eks https://aws.github.io/eks-charts
helm repo update
helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --version 3.8.0 --namespace kube-system \
  -f DevOps/kubernetes/ingress/aws-load-balancer-controller-values.yaml
kubectl rollout status deployment/aws-load-balancer-controller -n kube-system
```

Continue when you see `successfully rolled out`.

### Step 10. Install Argo CD and deploy the application

```bash
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=300s

kubectl apply -f DevOps/argocd/application.yaml
```

Argo CD can read a public repository without a password. For a private one, add the repository credentials to Argo CD first.

To open the dashboard, run these commands, visit `https://localhost:8080` and sign in as `admin`:

```bash
kubectl get secret argocd-initial-admin-secret -n argocd \
  -o jsonpath='{.data.password}' | base64 -d; echo
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

### Step 11. Open the application

```bash
kubectl apply -f DevOps/kubernetes/ingress/frontend-ingress.yaml
kubectl get application cloudcost-analyzer -n argocd
kubectl get pods,pvc,ingress -n cloudcost
```

- The application should be `Synced` and `Healthy`.
- The frontend, backend and `postgres-0` pods should be `Running`.
- The PostgreSQL volume claim should be `Bound`.

Get the address and open it in a browser. A new load balancer can take a few minutes to respond.

```bash
echo "http://$(kubectl get ingress frontend-ingress -n cloudcost \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
```

The site uses plain HTTP, so do not reuse a real password.

<details>
<summary><b>Troubleshooting the AWS deployment</b></summary>

| Problem | Check |
| --- | --- |
| `Not authorized to perform sts:AssumeRoleWithWebIdentity` in GitHub Actions | The `sub` value in the role must match your repository exactly. Repeat step 5 |
| `kubectl` times out | Your IP address may have changed. Update `terraform.tfvars`, then plan and apply again |
| `ImagePullBackOff` | Compare the repository and tag in `values.yaml` with the images in ECR |
| `CreateContainerConfigError` | A Secret is missing. Repeat step 8 |
| `postgres-0` is `Pending` | Check that the `gp3` StorageClass exists, then run `kubectl describe pvc -n cloudcost` |
| The Ingress has no address | `kubectl logs -n kube-system deployment/aws-load-balancer-controller` |
| The backend cannot scan AWS | Check that the `cloudcost-analyzer-backend` service account exists, then run `kubectl rollout restart deployment/backend -n cloudcost` |

</details>

### Step 12. Install Prometheus and Grafana

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
kubectl create namespace monitoring

helm install kind-prometheus prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --set prometheus.service.type=NodePort \
  --set prometheus.service.nodePort=30000 \
  --set grafana.service.type=NodePort \
  --set grafana.service.nodePort=31000 \
  --set alertmanager.service.type=NodePort \
  --set alertmanager.service.nodePort=32000 \
  --set prometheus-node-exporter.service.type=NodePort \
  --set prometheus-node-exporter.service.nodePort=32001
```

Check that all pods are `Running`:

```bash
kubectl get pods -n monitoring
kubectl get svc -n monitoring
```

**Open the dashboards.** The worker nodes are private, so use port forwarding. If you run `kubectl` on your own computer:

```bash
kubectl port-forward svc/kind-prometheus-kube-prome-prometheus -n monitoring 9090:9090 &
kubectl port-forward svc/kind-prometheus-grafana -n monitoring 31000:80 &
```

Open Prometheus at `http://localhost:9090` and Grafana at `http://localhost:31000`.

<details>
<summary><b>If you run <code>kubectl</code> on an EC2 instance</b></summary>

Add `--address=0.0.0.0`, so that your browser can reach the instance:

```bash
kubectl port-forward svc/kind-prometheus-kube-prome-prometheus -n monitoring 9090:9090 --address=0.0.0.0 &
kubectl port-forward svc/kind-prometheus-grafana -n monitoring 31000:80 --address=0.0.0.0 &
```

In the security group of the EC2 instance, allow ports `9090` and `31000` **only from your own IP** (`/32`). Then open `http://EC2_PUBLIC_IP:9090` and `http://EC2_PUBLIC_IP:31000`.

> [!WARNING]
> Prometheus has no login, and both pages use plain HTTP. Never open these ports to `0.0.0.0/0`. Remove the rules when you finish.

</details>

**Sign in to Grafana** as `admin`, with this password:

```bash
kubectl get secret kind-prometheus-grafana -n monitoring \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

**Import the dashboard.** In Grafana, open **Dashboards > New > Import**, enter ID [`15661`](https://grafana.com/grafana/dashboards/15661), and choose **Prometheus** as the data source.

To stop port forwarding, run `jobs`, then `kill %1 %2` with the job numbers shown.

## Cleanup

> [!CAUTION]
> These steps permanently delete the application, its database and the infrastructure. **They cannot be undone.** Back up anything you need first.

Follow the order below. Kubernetes created the load balancer and the database volume, so Terraform does not know about them and will not remove them.

### 1. Confirm the target

Set the region again if you opened a new terminal. Make sure that both commands show the account and cluster you want to delete.

```bash
export AWS_REGION=ap-south-1
aws sts get-caller-identity
kubectl config current-context
```

### 2. Back up the database

```bash
kubectl exec -n cloudcost postgres-0 -- \
  sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > cloudcost-backup.sql
tail -n 5 cloudcost-backup.sql
```

The end of the file should say `PostgreSQL database dump complete`. The backup contains user emails and password hashes, so store it safely and do not commit it.

### 3. Remove the Argo CD Application

Do this first. While it exists, self-healing recreates whatever you delete.

```bash
kubectl delete application cloudcost-analyzer -n argocd
```

This stops GitOps only. The pods and the database keep running.

### 4. Remove the load balancer

Keep the AWS Load Balancer Controller running until this finishes, because it is what deletes the ALB.

```bash
kubectl delete ingress frontend-ingress -n cloudcost
aws elbv2 describe-load-balancers --region "$AWS_REGION" \
  --query 'LoadBalancers[].LoadBalancerName' --output table
```

The website is now offline. Continue when the project's load balancer is no longer listed.

### 5. Remove monitoring and Argo CD

If you installed Prometheus and Grafana in step 12, remove them. This deletes all saved metrics and any dashboards you imported.

```bash
helm uninstall kind-prometheus -n monitoring
kubectl delete namespace monitoring
```

If you turned on persistent storage for the stack, check `kubectl get pv` first. Volumes that use the `gp3` StorageClass are kept, and you must delete them as in step 9.

Then remove Argo CD:

```bash
kubectl delete -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl delete namespace argocd
```

### 6. Remove the application

First, write down the ID of the EBS volume for the claim `postgres-data-postgres-0`, which holds the database. You need it in step 9.

```bash
kubectl get pv -o custom-columns='CLAIM:.spec.claimRef.name,VOLUME:.spec.csi.volumeHandle,POLICY:.spec.persistentVolumeReclaimPolicy'
```

The next command deletes all application pods, both Secrets and the database volume claim. The EBS volume itself remains because its policy is `Retain`. It still holds the data and still costs money.

```bash
kubectl delete namespace cloudcost
helm uninstall aws-load-balancer-controller -n kube-system
```

### 7. Delete the container images

Terraform cannot delete an ECR repository that still contains images. These commands delete both repositories and **every image in them**:

```bash
aws ecr delete-repository --repository-name cloudcost-frontend --region "$AWS_REGION" --force
aws ecr delete-repository --repository-name cloudcost-backend --region "$AWS_REGION" --force
```

### 8. Destroy the infrastructure

This deletes the EKS cluster, nodes, NAT Gateway, VPC and IAM roles. Read the plan before you apply it.

```bash
terraform -chdir=DevOps/terraform plan -destroy -out=destroy.tfplan
terraform -chdir=DevOps/terraform apply destroy.tfplan
```

If it stops with an error, fix the cause and run both commands again. Do not delete the state bucket, because Terraform still needs it.

### 9. Delete the database volume

> [!CAUTION]
> This deletes the last copy of the database in AWS. Check your backup from step 2 first. To keep the data, skip this step, but the volume will continue to cost money.

Use the volume ID from step 6:

```bash
aws ec2 describe-volumes --volume-ids YOUR_VOLUME_ID --region "$AWS_REGION"
aws ec2 delete-volume --volume-id YOUR_VOLUME_ID --region "$AWS_REGION"
```

### 10. Check that nothing billable is left

```bash
aws eks list-clusters --region "$AWS_REGION"
aws ec2 describe-instances --region "$AWS_REGION" \
  --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].[InstanceId,InstanceType,State.Name]' --output table
aws ec2 describe-nat-gateways --region "$AWS_REGION" \
  --filter Name=state,Values=pending,available,deleting \
  --query 'NatGateways[].[NatGatewayId,State]' --output table
aws elbv2 describe-load-balancers --region "$AWS_REGION" \
  --query 'LoadBalancers[].LoadBalancerName' --output table
aws ec2 describe-volumes --region "$AWS_REGION" \
  --query 'Volumes[].[VolumeId,Size,State]' --output table
aws ec2 describe-addresses --region "$AWS_REGION" \
  --query 'Addresses[].[PublicIp,AllocationId]' --output table
aws logs describe-log-groups --region "$AWS_REGION" \
  --log-group-name-prefix /aws/eks/cloudcost-analyzer \
  --query 'logGroups[].logGroupName' --output table
```

Nothing from this project should be listed. Other projects in the same account will also appear, so **do not delete anything you do not recognise**. Check the AWS Billing page again after a day or two.

**Optional leftovers:** the S3 state bucket, the `cloudcost-github-actions` role and the GitHub identity provider cost little or nothing. Delete the bucket only after the destroy has fully succeeded. Keep the identity provider if other projects use it.
