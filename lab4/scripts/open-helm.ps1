# Keep this terminal open while using the notebook.
$ErrorActionPreference = 'Stop'
$k = @('--kubeconfig', "$PSScriptRoot/../kubeconfig", '--context', 'kind-lab4', '-n', 'lab4-helm')
$encoded = kubectl @k get secret lab4-jupyter-secret -o jsonpath='{.data.JUPYTER_TOKEN}'
if ($LASTEXITCODE -ne 0 -or -not $encoded) { throw 'Cannot read the Jupyter token' }

# Keep the token outside the packaged chart, in a file ignored by Git.
$token = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded))
Set-Content "$PSScriptRoot/../helm/secret.local.yaml" "JUPYTER_TOKEN: $token" -Encoding ascii
Write-Host 'Open http://127.0.0.1:8081/lab/tree/postgres.ipynb'
Write-Host 'Token: lab4/helm/secret.local.yaml'
kubectl @k port-forward --address 127.0.0.1 service/lab4-jupyter 8081:8888
if ($LASTEXITCODE -ne 0) { throw 'Port forwarding stopped' }
