#!/bin/sh

set -euo pipefail

# Colors
COLOR_RED='\033[0;31m'
COLOR_GREEN='\033[0;32m'
COLOR_YELLOW='\033[0;33m'
COLOR_CLEAR='\033[0m'

# renovate: datasource=github-releases depName=siderolabs/talos
TALOS_VERSION=v1.14.7

# Clear any old generated files
rm -rf alpha.yaml beta.yaml gamma.yaml delta.yaml chi.yaml psi.yaml omega.yaml controlplane.yaml controlplane-premachine.yaml controlplane-precluster.yaml worker.yaml worker-premachine.yaml worker-precluster.yaml nut.worker.yaml nut.controlplane.yaml alpha.yaml.tmp beta.yaml.tmp gamma.yaml.tmp chi.yaml.tmp psi.yaml.tmp omega.yaml.tmp

# If secrets.yaml doesn't exist, create it
if [ ! -f secrets.yaml ]; then
    echo -e "${COLOR_YELLOW}Note: ${COLOR_CLEAR}${COLOR_GREEN}No secrets.yaml found, using 'talosctl gen secrets' to create it...${COLOR_CLEAR}" >&2
    talosctl gen secrets
    yq -i '.nut.user = "k8s"' secrets.yaml
    yq -i ".nut.pass = \"$(LC_ALL=C tr -dc A-Za-z0-9 </dev/urandom | head -c 64; echo)\"" secrets.yaml
    echo -e "${COLOR_RED}Warning: Save your secrets.yaml somewhere safe!${COLOR_CLEAR}" >&2
fi

# Use talosctl to generate the node configs.
# No --talos-version pin: gen config emits the Talos 1.14 multi-document format
# (Kube*Config, UnattendedInstallConfig, DiscoveryIdentityConfig, ...). Note that
# it also emits `SecurityProfileConfig: workloadIsolation: true`; security-profile.yaml
# is merged into that same document (one per node).
talosctl gen config --with-secrets secrets.yaml --config-patch-control-plane @./controlplane/controlplane.common.yaml --output-types controlplane --force -o controlplane-premachine.yaml home https://api.k8s.jacob.network:6443
# gen config (1.12+) emits a default `HostnameConfig: auto: stable` document.
# Drop it so each node's static HostnameConfig (in its patch) applies without an
# "'auto' and 'hostname' cannot be set at the same time" conflict.
yq -i 'del(select(.kind == "HostnameConfig"))' controlplane-premachine.yaml
# The legacy .cluster.secretboxEncryptionSecret rendered [secretbox, identity];
# the default KubeEtcdEncryptionConfig (carrying the same secretbox key from
# secrets.yaml) has only secretbox. Keep the identity fallback for reads.
yq -i 'with(select(.kind == "KubeEtcdEncryptionConfig"); .config.resources[0].providers += [{"identity": {}}])' controlplane-premachine.yaml
talosctl machineconfig patch controlplane-premachine.yaml --patch @machine.common.yaml --patch @filesystem-trim.yaml --patch @cri-metrics.yaml --patch @security-profile.yaml --output controlplane-precluster.yaml
talosctl machineconfig patch controlplane-precluster.yaml --patch @cluster.common.yaml --output controlplane.yaml
rm controlplane-premachine.yaml controlplane-precluster.yaml
talosctl machineconfig patch controlplane.yaml --patch @./controlplane/chi.patch.yaml --output chi.yaml
talosctl machineconfig patch controlplane.yaml --patch @./controlplane/psi.patch.yaml --output psi.yaml
talosctl machineconfig patch controlplane.yaml --patch @./controlplane/omega.patch.yaml --output omega.yaml
rm controlplane.yaml

talosctl gen config --with-secrets secrets.yaml --config-patch-worker @./workers/worker.common.yaml --output-types worker --force -o worker-premachine.yaml home https://api.k8s.jacob.network:6443
# See control-plane note above: drop the default auto HostnameConfig document.
yq -i 'del(select(.kind == "HostnameConfig"))' worker-premachine.yaml
talosctl machineconfig patch worker-premachine.yaml --patch @machine.common.yaml --patch @filesystem-trim.yaml --patch @cri-metrics.yaml --patch @security-profile.yaml --output worker-precluster.yaml
talosctl machineconfig patch worker-precluster.yaml --patch @cluster.common.yaml --output worker.yaml
rm worker-premachine.yaml worker-precluster.yaml
talosctl machineconfig patch worker.yaml --patch @./workers/alpha.patch.yaml --output alpha.yaml
talosctl machineconfig patch worker.yaml --patch @./workers/beta.patch.yaml --output beta.yaml
talosctl machineconfig patch worker.yaml --patch @./workers/gamma.patch.yaml --output gamma.yaml
talosctl machineconfig patch worker.yaml --patch @./workers/delta.patch.yaml --output delta.yaml
talosctl machineconfig patch worker.yaml --patch @./workers/epsilon.patch.yaml --output epsilon.yaml

rm worker.yaml

# Use https://factory.talos.dev to generate an installer image ID
INSTALLER_ID=$(curl -fSsL -X POST --data-binary @./controlplane/schematic.yaml https://factory.talos.dev/schematics | jq -r .id)
WORKER_INSTALLER_ID=$(curl -fSsL -X POST --data-binary @./workers/schematic.yaml https://factory.talos.dev/schematics | jq -r .id)
NVIDIA_INSTALLER_ID=$(curl -fSsL -X POST --data-binary @./workers/schematic.nvidia.yaml https://factory.talos.dev/schematics | jq -r .id)
B550_INSTALLER_ID=$(curl -fSsL -X POST --data-binary @./workers/schematic.b550.yaml https://factory.talos.dev/schematics | jq -r .id)
NVIDIA_B550_INSTALLER_ID=$(curl -fSsL -X POST --data-binary @./workers/schematic.nvidia.b550.yaml https://factory.talos.dev/schematics | jq -r .id)

# Use yq to set the installer image ID in the node configs (UnattendedInstallConfig)
INSTALLER_IMAGE="factory.talos.dev/installer/${B550_INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(INSTALLER_IMAGE))' alpha.yaml
INSTALLER_IMAGE="factory.talos.dev/installer/${B550_INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(INSTALLER_IMAGE))' beta.yaml
GAMMA_INSTALLER_IMAGE="factory.talos.dev/installer/${NVIDIA_B550_INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(GAMMA_INSTALLER_IMAGE))' gamma.yaml
DELTA_INSTALLER_IMAGE="factory.talos.dev/installer/${NVIDIA_INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(DELTA_INSTALLER_IMAGE))' delta.yaml
INSTALLER_IMAGE="factory.talos.dev/installer/${WORKER_INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(INSTALLER_IMAGE))' epsilon.yaml
INSTALLER_IMAGE="factory.talos.dev/installer/${INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(INSTALLER_IMAGE))' omega.yaml
INSTALLER_IMAGE="factory.talos.dev/installer/${INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(INSTALLER_IMAGE))' psi.yaml
INSTALLER_IMAGE="factory.talos.dev/installer/${INSTALLER_ID}:${TALOS_VERSION}" yq -i 'with(select(.kind == "UnattendedInstallConfig"); .installer.image = strenv(INSTALLER_IMAGE))' chi.yaml

# UPS_HOST is upsmon's MONITOR system, so it must be upsname@host; a bare IP
# is read as a UPS name on localhost. The worker UPS (alpha, beta, gamma, the
# NAS and switches) hangs off TrueNAS, which serves it as "ups".
UPS_USER="$(cat secrets.yaml | yq -r .nut.user)" UPS_PASS="$(cat secrets.yaml | yq -r .nut.pass)" UPS_HOST="ups@192.168.1.135" envsubst < nut.yaml.tpl > nut.worker.yaml
UPS_USER="$(cat secrets.yaml | yq -r .nut.user)" UPS_PASS="$(cat secrets.yaml | yq -r .nut.pass)" UPS_HOST="ups@192.168.1.19" envsubst < nut.yaml.tpl > nut.controlplane.yaml

cat alpha.yaml nut.worker.yaml > alpha.yaml.tmp
mv alpha.yaml.tmp alpha.yaml
cat beta.yaml nut.worker.yaml > beta.yaml.tmp
mv beta.yaml.tmp beta.yaml
cat gamma.yaml nut.worker.yaml > gamma.yaml.tmp
mv gamma.yaml.tmp gamma.yaml
# Delta and Epsilon are physically on the same UPS as control plane nodes
cat delta.yaml nut.controlplane.yaml > delta.yaml.tmp
mv delta.yaml.tmp delta.yaml
cat epsilon.yaml nut.controlplane.yaml > epsilon.yaml.tmp
mv epsilon.yaml.tmp epsilon.yaml
cat chi.yaml nut.controlplane.yaml > chi.yaml.tmp
mv chi.yaml.tmp chi.yaml
cat psi.yaml nut.controlplane.yaml > psi.yaml.tmp
mv psi.yaml.tmp psi.yaml
cat omega.yaml nut.controlplane.yaml > omega.yaml.tmp
mv omega.yaml.tmp omega.yaml

# Never silently replace the live registry credentials with YAML nulls.
if ! yq -e '.zot.user and .zot.pass and .zot.user != "" and .zot.pass != ""' secrets.yaml >/dev/null; then
    echo "Missing Zot credentials in secrets.yaml" >&2
    exit 1
fi
# Pull through zot (jacob.pub); containerd falls back to upstream when it's down.
ZOT_USER="$(cat secrets.yaml | yq -r .zot.user)" ZOT_PASS="$(cat secrets.yaml | yq -r .zot.pass)" envsubst < registry.yaml.tpl > registry.yaml
for node in alpha beta gamma delta epsilon chi psi omega; do
    cat ${node}.yaml registry.yaml > ${node}.yaml.tmp
    mv ${node}.yaml.tmp ${node}.yaml
done
rm registry.yaml
