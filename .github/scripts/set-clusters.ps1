#Requires -module powershell-yaml
$InformationPreference = "Continue"
$ErrorActionPreference = "Stop"

$repoRoot = "$PSScriptRoot/../.."

$config = Get-Content "${repoRoot}/clusters.yaml" | ConvertFrom-Yaml

foreach($c in $config.clusters)
{
  Write-Information "Building cluster $($c.name)"

  # Gateway definition
  $templateDir = Join-Path -Path $repoRoot -ChildPath "template"
  $gatewayDir = Join-Path -Path $templateDir -ChildPath "gateway",$c.name
  New-Item -ItemType Directory $gatewayDir -Force | Out-Null

  $listeners = @()
  $zone = $c.dns

  foreach($p in $c.ports)
  {
    $port = $config.ports.$p

    if($p -ge 30000 -and $p -le 32767) { continue } # exclude node ports from gateway

    $l = [ordered]@{
      name = $port.name
      port = $p
      protocol = $port.protocol
      allowedRoutes = @{
        namespaces = @{
          from = "All"
        }
      }
    }
    if($port.hostname)
    {
      $l.add("hostname", "*.${zone}")
    }
    if($port.tls)
    {
      $l.add("tls",@{
        certificateRefs = @(
          [ordered]@{
            kind = "Secret"
            group = ""
            name = "duckdns-cert"
          }
        )
      })
    }

    $listeners += $l
  }

  [ordered]@{
    apiVersion = "gateway.networking.k8s.io/v1"
    kind = "Gateway"
    metadata = [ordered]@{
      name = "gateway"
      namespace = "nginx-gateway"
    }
    spec = @{
      listeners = $listeners
    }
  } | ConvertTo-Yaml | Out-File -NoNewLine -FilePath (Join-Path -Path $gatewayDir -ChildPath "listeners-patch.yaml")
  

  [ordered]@{
    apiVersion = "external-secrets.io/v1"
    kind = "ExternalSecret"
    metadata = [ordered]@{
      name = "duckdns-cert"
      namespace = "nginx-gateway"
    }
    spec = [ordered]@{
      data = @(
        [ordered]@{
          secretKey = "tls.crt"
          remoteRef = [ordered]@{
            key = "tls/$($zone.split(".")[0])/cert"
            decodingStrategy = "Base64"
          }
        },
        [ordered]@{
          secretKey = "tls.key"
          remoteRef = [ordered]@{
            key = "tls/$($zone.split(".")[0])/key"
            decodingStrategy = "Base64"
          }
        }
      )
    }
  } | ConvertTo-Yaml | Out-File -NoNewLine -FilePath (Join-Path -Path $gatewayDir -ChildPath "certificate-patch.yaml")

  $k = [ordered]@{
    apiVersion = "kustomize.config.k8s.io/v1beta1"
    kind = "Kustomization"
    namespace = "nginx-gateway"
    resources = @("../base")
    patches = @(
      @{path = "certificate-patch.yaml"},
      @{path = "listeners-patch.yaml"}
    )
  } 

  $k | ConvertTo-Yaml | Out-File -NoNewLine -FilePath (Join-Path -Path $gatewayDir -ChildPath "kustomization.yaml")

  # Overlay definition
  $overlayDir = Join-Path -Path $repoRoot -ChildPath "overlay"
  $gwOverlayDir = Join-Path -Path $overlayDir -ChildPath "gateway"
  New-Item -ItemType Directory -Path $gwOverlayDir -Force | Out-Null

  [ordered]@{
    apiVersion = "kustomize.toolkit.fluxcd.io/v1"
    kind = "Kustomization"
    metadata = [ordered]@{
      name = "gateway"
      namespace = "flux-system"
    }
    spec = [ordered]@{
      interval = "1h"
      retryInterval = "1m"
      timeout = "5m"
      sourceRef = [ordered]@{
        kind = "GitRepository"
        name = "github"
      }
      path = "./template/gateway/$($c.name)"
      prune = $true
      wait = $true
      dependsOn = @(
        @{
          name = "nginx-gateway-fabric"
        }
      )
    }
  } | ConvertTo-Yaml | Out-File -NoNewLine -FilePath (Join-Path -Path $gwOverlayDir -ChildPath "$($c.name).yaml")

  # Kustomization
  $clusterDir = Join-Path -Path $repoRoot -ChildPath "cluster",$c.name
  New-Item -ItemType Directory -Path $clusterDir -Force | Out-Null

  $ck = [ordered]@{
    apiVersion = "kustomize.config.k8s.io/v1beta1"
    kind = "Kustomization"
    resources = @()
  }

  $services = ($c.apps + $config.services.core) | Sort-Object

  if("*" -in $services)
  {
    $services = Get-ChildItem -Path $templateDir -Directory | Select-Object -ExpandProperty Name | Sort-Object
  }

  foreach($s in $services)
  {
    # Check for cluster overlay
    if(Test-Path (Join-Path -Path $templateDir -ChildPath $s,$c.name,"kustomization.yaml"))
    {
      $overlay = "${s}/$($c.name).yaml"
    }
    # Check for explicit base (edge case)
    elseif (Test-Path "${repoRoot}/overlay/${s}/base.yaml")
    {
      $overlay = "${s}/base.yaml"
    }
    # Use base
    else
    {
      $overlay = "${s}.yaml"
    }
    if(-not (Test-Path "${repoRoot}/overlay/${overlay}"))
    {
      Write-Error "Overlay ${overlay} not found"
    }
    $ck.resources += "../../overlay/${overlay}"
  }

  $ck | ConvertTo-Yaml | Out-File -NoNewLine -FilePath (Join-Path -Path $clusterDir -ChildPath "kustomization.yaml")

}

# Update Taskfile

$local = $config.clusters.Where{ $_.Name -eq "local" }

$mappings = foreach($p in $local.ports)
  {
    if($p -in (80,443) -and $local.apps -notcontains "metallb")
    {
      $x = $p + 30000
    }
    else 
    {
      $x = $p
    }
    "$($p):$($x)/$(if($config.ports.$p.protocol -eq "udp"){"udp"}else{"tcp"})"
  }

$replacement = [String]::Join(",",$mappings)

$config.Port

$replacement = "--exposed-ports ${replacement}"

$taskFile = Join-Path $repoRoot "Taskfile.yml"

(Get-Content $taskFile) -replace "--exposed-ports.+?$", $replacement | Set-Content $taskFile   