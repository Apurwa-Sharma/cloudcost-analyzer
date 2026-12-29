# PostgreSQL Secret and deployment

Create the `cloudcost-postgres-secret` in the `cloudcost` namespace before deploying the StatefulSet. This procedure prompts locally for the password and sends the generated environment-file content directly to `kubectl`; it does not place credentials in a manifest, command argument, or terminal output.

```bash
read -r -p "PostgreSQL user [postgres]: " POSTGRES_USER
POSTGRES_USER=${POSTGRES_USER:-postgres}
read -r -s -p "PostgreSQL password: " POSTGRES_PASSWORD
printf '\n'
printf 'POSTGRES_USER=%s\nPOSTGRES_PASSWORD=%s\nPOSTGRES_DB=cloudcost\n' \
  "$POSTGRES_USER" "$POSTGRES_PASSWORD" |
  kubectl create secret generic cloudcost-postgres-secret \
    --namespace cloudcost \
    --from-env-file=/dev/stdin
unset POSTGRES_USER POSTGRES_PASSWORD
```

Apply the PostgreSQL resources after the Secret exists:

```bash
kubectl apply -f kubernetes/postgres/service.yaml
kubectl apply -f kubernetes/postgres/statefulset.yaml
```

The PostgreSQL password must be a single line because it is supplied through an environment-file stream. Do not enable shell tracing while entering it.
