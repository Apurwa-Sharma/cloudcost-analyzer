# Backend Secrets and deployment

Create `cloudcost-backend-secret` in the `cloudcost` namespace before deploying the backend. This prompts for the Gemini API key without echoing it and generates a JWT signing secret locally. Secret values are streamed to `kubectl` and are not stored in a manifest or printed. Do not enable shell tracing while entering secrets.

```bash
read -r -s -p "Gemini API key: " GEMINI_API_KEY
printf '\n'
JWT_SECRET="$(openssl rand -hex 32)"
printf 'GEMINI_API_KEY=%s\nJWT_SECRET=%s\n' "$GEMINI_API_KEY" "$JWT_SECRET" |
  kubectl create secret generic cloudcost-backend-secret \
    --namespace cloudcost \
    --from-env-file=/dev/stdin
unset GEMINI_API_KEY JWT_SECRET
```

The Deployment reads PostgreSQL credentials from the existing `cloudcost-postgres-secret`. Its startup wrapper URL-encodes those values when constructing `DATABASE_URL`, so reserved characters in the password remain valid.

Deploy the ServiceAccount, Service, and Deployment after the Secret exists and the Terraform-managed Pod Identity association has been applied:

```bash
kubectl apply -f kubernetes/backend/serviceaccount.yaml
kubectl apply -f kubernetes/backend/service.yaml
kubectl apply -f kubernetes/backend/deployment.yaml
```
