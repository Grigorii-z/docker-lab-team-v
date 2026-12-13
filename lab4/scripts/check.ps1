# -RestartJupyter stops active kernels. Reopen the port-forward after a restart.
# -RestartPostgres compares the rows created by postgres.ipynb before and after a Pod change.
param([switch]$RestartJupyter, [switch]$RestartPostgres)
$ErrorActionPreference = 'Stop'

function Invoke-LabKubectl {
    & kubectl --kubeconfig "$PSScriptRoot/../kubeconfig" --context kind-lab4 -n lab4-helm @args
    if ($LASTEXITCODE -ne 0) { throw "kubectl failed (exit $LASTEXITCODE)" }
}

foreach ($app in 'lab4-postgres', 'lab4-jupyter') {
    Invoke-LabKubectl rollout status "deployment/$app" --timeout=10m
}
Invoke-LabKubectl wait --for=condition=Ready pod -l app.kubernetes.io/instance=lab4 --timeout=10m
Invoke-LabKubectl get 'deployments,pods,services,pvc' -l app.kubernetes.io/instance=lab4
Invoke-LabKubectl logs deployment/lab4-jupyter -c workspace-init

# Check credentials without printing their values.
$checkPostgres = @'
: ${POSTGRES_PASSWORD:?} ${NOTEBOOK_PASSWORD:?}
if printenv JUPYTER_TOKEN >/dev/null || printenv PGPASSWORD >/dev/null; then
    echo Unexpected Jupyter credentials in PostgreSQL >&2
    exit 1
fi
'@
Invoke-LabKubectl exec deployment/lab4-postgres '--' sh -ec ($checkPostgres -replace "`r", '')

if ($RestartJupyter) {
    $before = Invoke-LabKubectl exec deployment/lab4-jupyter -c jupyter '--' sha256sum postgres.ipynb
    Invoke-LabKubectl rollout restart deployment/lab4-jupyter
    Invoke-LabKubectl rollout status deployment/lab4-jupyter --timeout=300s
    $after = Invoke-LabKubectl exec deployment/lab4-jupyter -c jupyter '--' sha256sum postgres.ipynb
    if ($before -ne $after) { throw 'Notebook changed after restart' }
    Write-Host 'Notebook persisted across Pod replacement: OK'
}

# Run inside Jupyter so the check works even without a local port-forward.
$check = @'
import json
import os
from urllib.request import Request, urlopen
import psycopg

if not os.environ.get('PGPASSWORD') or 'POSTGRES_PASSWORD' in os.environ or 'NOTEBOOK_PASSWORD' in os.environ:
    raise RuntimeError('Unexpected Jupyter credentials')

request = Request('http://127.0.0.1:8888/api/contents/postgres.ipynb',
                  headers={'Authorization': 'token ' + os.environ['JUPYTER_TOKEN']})
with urlopen(request, timeout=10) as response:
    notebook = json.load(response)
if notebook['type'] != 'notebook' or not notebook['content']['cells']:
    raise RuntimeError('Expected a nonempty notebook')
print('Jupyter API: postgres.ipynb OK')

with psycopg.connect(connect_timeout=10) as conn:
    db, user, writable = conn.execute(
        'SELECT current_database(), current_user, has_schema_privilege(%s, %s)',
        ('notebook', 'CREATE')
    ).fetchone()
if db != os.environ['PGDATABASE'] or user != 'notebook' or not writable:
    raise RuntimeError('Unexpected database, role or schema privileges')
print(f'PostgreSQL: database={db}, user={user}, schema=notebook')
'@
Invoke-LabKubectl exec deployment/lab4-jupyter -c jupyter '--' python -c $check

if ($RestartPostgres) {
    $query = @'
import hashlib
import psycopg

with psycopg.connect(connect_timeout=10) as conn:
    if not conn.execute('SELECT to_regclass(%s)', ('notebook.test_data',)).fetchone()[0]:
        raise RuntimeError('Run sections 1-3 of postgres.ipynb first')
    rows = conn.execute('SELECT id, value, created_at FROM notebook.test_data ORDER BY id').fetchall()
    if not rows:
        raise RuntimeError('The test table is empty')
    checksum = hashlib.sha256(repr(rows).encode()).hexdigest()
    print(f'rows={len(rows)}, sha256={checksum}')
'@
    $selector = 'app.kubernetes.io/instance=lab4,app.kubernetes.io/component=postgres'
    $oldPod = Invoke-LabKubectl get pod -l $selector -o name
    $before = Invoke-LabKubectl exec deployment/lab4-jupyter -c jupyter '--' python -c $query
    Write-Host "Before: $oldPod $before"
    Invoke-LabKubectl rollout restart deployment/lab4-postgres
    Invoke-LabKubectl rollout status deployment/lab4-postgres --timeout=10m
    $newPod = Invoke-LabKubectl get pod -l $selector -o name
    $after = Invoke-LabKubectl exec deployment/lab4-jupyter -c jupyter '--' python -c $query
    Write-Host "After:  $newPod $after"
    if ($oldPod -eq $newPod) { throw 'PostgreSQL Pod was not replaced' }
    if ($before -ne $after) { throw 'Table changed after restart' }
    Write-Host 'PostgreSQL data persisted across Pod replacement: OK'
}
