# Run from the repository root with Docker Desktop, kind, kubectl and Helm.
param([string]$KindPath = 'kind', [string]$HelmPath = 'helm')
$ErrorActionPreference = 'Stop'

function Invoke-LabTool {
    param([string]$Program)
    & $Program @args
    if ($LASTEXITCODE -ne 0) { throw "$Program failed (exit $LASTEXITCODE)" }
}

Push-Location "$PSScriptRoot/.."
try {
    $config = Join-Path $PWD 'kubeconfig'
    $clusters = Invoke-LabTool $KindPath get clusters
    Invoke-LabTool docker build --provenance=false -t team-v-jupyter:lab4 ../lab2
    Invoke-LabTool docker build --provenance=false -t team-v-jupyter:lab4-db ./helm/image
    if ($clusters -contains 'lab4') {
        Invoke-LabTool $KindPath export kubeconfig --name lab4 --kubeconfig $config
    } else {
        Invoke-LabTool $KindPath create cluster --name lab4 --config kind.yaml --kubeconfig $config --wait 300s
    }
    Invoke-LabTool $KindPath load docker-image team-v-jupyter:lab4-db --name lab4
    Invoke-LabTool $HelmPath lint ./helm/team-v-jupyter --strict
    Invoke-LabTool $HelmPath upgrade --install lab4 ./helm/team-v-jupyter `
        --kubeconfig $config --kube-context kind-lab4 --namespace lab4-helm `
        --create-namespace --wait --timeout 10m
    Write-Host 'To open JupyterLab, run ./lab4/scripts/open-helm.ps1 from the repository root.'
} finally {
    Pop-Location
}
