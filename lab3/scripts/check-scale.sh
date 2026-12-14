#!/usr/bin/env bash
# Эксперимент только в новом временном namespace локального Minikube.
set -euo pipefail
cd "$(dirname "$0")/.."

ns=$(printf '%s\n' '{"apiVersion":"v1","kind":"Namespace","metadata":{"generateName":"lab3-scale-"}}' |
  kubectl --context=minikube create -f - -o jsonpath='{.metadata.name}')
[[ "$ns" == lab3-scale-?* ]] || exit 1
echo "Временный namespace: $ns"
trap 'kubectl --context=minikube delete namespace "$ns" --wait=false' EXIT
k() { kubectl --context=minikube -n "$ns" "$@"; }

# Оба приложения подключаются к одной БД, каждое читает свой Secret.
db_password=$(openssl rand -hex 24)
db_credentials() { printf 'POSTGRES_USER=labuser\nPOSTGRES_PASSWORD=%s\n' "$db_password"; }
db_credentials |
  k create secret generic postgres-secret --from-env-file=/dev/stdin
{
  db_credentials
  printf 'NEXTCLOUD_ADMIN_PASSWORD=%s\n' "$(openssl rand -hex 24)"
} | k create secret generic nextcloud-secret --from-env-file=/dev/stdin
unset db_password

deploy() {
  local dir="manifests/$1"
  k apply -f "$dir/configmap.yaml" -f "$dir/service.yaml" -f "$dir/deployment.yaml"
  k rollout status "deployment/$1" --timeout=360s
}

# Running у PostgreSQL ещё не означает, что он принимает запросы.
tables() {
  k exec deploy/postgres -- sh -ec '
    export PGPASSWORD="$POSTGRES_PASSWORD"
    for i in $(seq 1 30); do
      if psql -X -w -h postgres-service -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc \
        "SELECT count(*) FROM pg_tables WHERE schemaname = current_schema()" 2>/dev/null; then
        exit 0
      fi
      sleep 1
    done
    exit 1'
}

# Проверяем и страницу входа, и запрос с учётными данными администратора.
check_web() {
  k exec deploy/nextcloud -- php -r '
    foreach (["/login", "/ocs/v2.php/cloud/user?format=json"] as $path) {
      $c = curl_init("http://localhost".$path);
      curl_setopt($c, CURLOPT_RETURNTRANSFER, true);
      curl_setopt($c, CURLOPT_TIMEOUT, 12);
      if ($path !== "/login") {
        curl_setopt($c, CURLOPT_HTTPHEADER, ["OCS-APIRequest: true"]);
        curl_setopt($c, CURLOPT_USERPWD, getenv("NEXTCLOUD_ADMIN_USER").":".getenv("NEXTCLOUD_ADMIN_PASSWORD"));
      }
      $body = curl_exec($c);
      $status = curl_getinfo($c, CURLINFO_RESPONSE_CODE);
      echo $path.($status ? " HTTP ".$status : " no HTTP response, curl error ".curl_errno($c));
      if ($path !== "/login") {
        $id = json_decode($body, true)["ocs"]["data"]["id"] ?? null;
        echo $id === getenv("NEXTCLOUD_ADMIN_USER") ? " (authenticated)" : " (not authenticated)";
      }
      echo PHP_EOL;
    }'
}

deploy postgres
tables >/dev/null
deploy nextcloud
echo "До масштабирования"
k get pods
before=$(tables)
echo "Таблиц: $before"
[[ "$before" -gt 0 ]]
check_web

old=$(k get pod -l app=postgres -o name)
k scale deployment/postgres --replicas=0
k wait --for=delete "$old" --timeout=90s
echo "При нуле реплик"
k get service postgres-service
k get endpointslice -l kubernetes.io/service-name=postgres-service
check_web

k scale deployment/postgres --replicas=1
k rollout status deployment/postgres --timeout=120s
after=$(tables)
echo "После возврата к одной реплике"
k get pods
echo "Таблиц: $after"
check_web
[[ "$after" -eq 0 ]]
