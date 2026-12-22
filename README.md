# kubernetes-lab

- [kubernetes-lab](#kubernetes-lab)
  - [Logical flow](#logical-flow)
  - [Creating a new cluster](#creating-a-new-cluster)
  - [Creating a new application or service (Example)](#creating-a-new-application-or-service-example)
  - [Structure](#structure)
  - [Environment file](#environment-file)
    - [For Terraform](#for-terraform)
    - [For Docker](#for-docker)
  - [To use terraform](#to-use-terraform)
  - [To use flux cli](#to-use-flux-cli)
  - [To use kubectl](#to-use-kubectl)
  - [To use talosctl](#to-use-talosctl)
  - [To use helm cli](#to-use-helm-cli)
  - [To use kyverno cli](#to-use-kyverno-cli)
  - [Upgrading](#upgrading)
  - [Useful commands](#useful-commands)
    - [Tool installs](#tool-installs)
      - [kyverno cli](#kyverno-cli)
  - [Hints and Tips](#hints-and-tips)
  - [Local cluster in Docker](#local-cluster-in-docker)


This is the code repository for the Kubernetes in my homelab. All clusters are deployed as single nodes running Talos Linux using Terraform and FluxCD.

## Logical flow

- Terraform installs and configures Talos
- Terraform creates API key secret for `external-secrets`
- Terraform installs Flux using Helm chart
- Terraform configures repository for Flux
- Terraform configures Flux to target `cluster/name`
- `cluster/name/kustomization.yaml` contains a list of `.yaml` files in `overlay`
- Each `.yaml` file in `overlay` is a Flux Kustomization targeting a folder in `template`
- Each folder in `template` contains a Kubernetes Kustomization and resource manifests
- Terraform is used to refresh secrets, change branch/cluster target and upgrade Flux

<!-- TODO: can the Flux helm chart be included in the repo for self-updating? -->

## Creating a new cluster

- Update `clusters.yaml`:
  - Add a new block to the list of clusters
    - Name it after its environment
    - Add a DNS name pattern without a leading `.`
    - Include any apps or services
    - Add any ports that need exposing
  - Add any new ports to the port list
- Run `.github/scripts/set-clusters.ps1`

## Creating a new application or service (Example)

- Create `template/example/base`
- Define `kustomization.yaml` and required resources (1 per file)
- If environment-specific changes are required, create `template/example/environment`
- Define `kustomization.yaml` with any additional resources and patches (1 per file)
- Run `.github/scripts/set-overlays.ps1`
- Add to desired clusters in `clusters.yaml`
- Run `.github/scripts/set-clusters.ps1`


## Structure

```
├── .github
│   └── actions
|
├── .vscode
│   └── settings.json
|
├── cluster
│   ├── cluster1
│   │   └── kustomization.yaml       # list of flux kustomizations in overlay folder
│   └── cluster2
│       └── kustomization.yaml       
|
├── overlay
│   ├── core-app.yaml                # flux kustomize for app with no environment overlays
│   ├── helm-app
│   │   ├── dev.yaml                 # flux kustomize for app with environment-specific overlays
│   │   ├── staging.yaml
│   │   └── production.yaml
│   └── manifest-app
│       ├── dev
│       ├── staging
│       └── production
|
├── template
│   ├── helm-app
|   |   ├── base
|   │   |   ├── kustomization.yaml   # kubernetes manifests for app
|   |   |   └── resource(s).yaml
|   |   ├── dev
|   │   |   └── kustomization.yaml   # dev environment overlay for app
|   |   ├── staging
|   │   |   └── kustomization.yaml   # staging environment overlay for app
|   |   └── production
|   │       └── kustomization.yaml   # production environment overlay for app
│   ├── manifest-app
|   |   └── base
|   │       ├── kustomization.yaml
|   |       └── resource(s).yaml
│   └── kustomizeconfig.yaml         # config patch to allow Helm values customisation
|
├── terraform
|   ├── data.tf                      
|   ├── flux.tf                      # flux helm deployment and repository bootstrap
|   ├── locals.tf                    
|   ├── outputs.tf
|   ├── patches.tf                   # talos machine config patches
|   ├── providers.tf
|   ├── secrets.tf                   # upload talosconfig and kubeconfig, create token secret for external-secrets to access BWS
|   ├── talos.tf                     # talos cluster config generation and bootstrap
|   └── talosconfig.tpl              # talosconfig yaml template
|
├── .env
├── .gitignore
├── LICENSE
├── README.md
├── renovate.json
├── shell.nix
└── Taskfile.yml
```

## Environment file

### For Terraform

```ini
TF_TOKEN_app_terraform_io=<secret>
BW_ORGANIZATION_ID=<guid>
BW_ACCESS_TOKEN=<secret>
```

### For Docker

```ini
BW_K8S_TOKEN=<secret>
```

## To use terraform
```sh
export TF_WORKSPACE=xxxx
export TF_TOKEN_app_terraform_io=<secret>
export BW_ORGANIZATION_ID=<guid>
export BW_ACCESS_TOKEN=<secret>
cd terraform
terraform init
terraform plan
terraform apply
```

## To use flux cli
```sh
task kubeconfig HOST=xxxx
export KUBECONFIG=kubeconfig/xxxx
flux get all
flux reconcile kustomization app
```

## To use kubectl

```sh
task kubeconfig HOST=xxxx
export KUBECONFIG=kubeconfig/xxxx
kubectl get nodes
```

## To use talosctl

```sh
task talosconfig HOST=xxxx
export TALOSCONFIG=talosconfig/xxxx
talosctl version
```

## To use helm cli
```sh
export KUBECONFIG=kubeconfig/host
helm repo add flux https://fluxcd-community.github.io/helm-charts
helm install flux flux/flux2 --version 2.18.3  --namespace flux-system --create-namespace
helm list -A
```

The example above performs a manual install of Flux if the terraform fails. This can then be imported into the state with:
```sh
terraform import helm_release.flux flux-system/flux
```

## To use kyverno cli

```sh
TODO:
```

## Upgrading

- Check the [compatibility matrix](https://docs.siderolabs.com/talos/latest/getting-started/support-matrix)
- Upgrade Talos - [available versions](https://github.com/siderolabs/talos/releases)
```sh
talosctl upgrade --preserve --image ghcr.io/siderolabs/installer:v1.x.y"
```
- Upgrade Kubernetes - [available versions](https://github.com/siderolabs/kubelet/releases) **you should always go to the latest minor version before a major version upgrade**
```sh
talosctl upgrade-k8s --to 1.x.y
```

## Useful commands

- Get ports that are being listened to by deployment: `kubectl -n <namespace> exec deploy/<name> -- ss -tlnp`
- Test MetalLB L2 advertisement: `sudo arping -I <local-interface> <vip>`

### Tool installs

#### kyverno cli

```sh
KYVERNO_VERSION=v1.20.0
cd /tmp
curl -LO https://github.com/kyverno/kyverno/releases/download/${KYVERNO_VERSION}/kyverno-cli_${KYVERNO_VERSION}_linux_x86_64.tar.gz
tar -xvf kyverno-cli_${KYVERNO_VERSION}_linux_x86_64.tar.gz
sudo cp kyverno /usr/local/bin/
kyverno version
```

## Hints and Tips

- To reattach a Longhorn PV after it is released:
  - Update the PVC definition to include the `volumeName` in the spec
  - Edit the PV definition and remove `metadata/uid` and `spec/claimRef` - Headlamp has a good editor for this

## Local cluster in Docker

- make sure all tools are installed (`task tools`)
- create the local cluster with talosctl and update node config (`task local-up`)
- check that kubectl can connect (`kubectl get nodes`)
- perform the bootstrapping that Terraform would do (`task local-bootstrap`)

If DNS doesn't work, then check the kernel module `br_netfilter`:
- `lsmod | grep br_netfilter`
- `sudo modprobe br_netfilter`
- `echo br_netfilter | sudo tee /etc/modules-load.d/br_netfilter.conf`