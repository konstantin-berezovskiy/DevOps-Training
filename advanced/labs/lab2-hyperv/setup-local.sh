#!/usr/bin/env bash
# ЛР 2, локальный вариант (Hyper-V): OpenTofu и провайдеры для рабочей VM.
#   bash setup-local.sh            повторный запуск безопасен
# Реестры провайдеров Terraform и OpenTofu могут не отвечать из сети учебного центра, поэтому
# всё берётся из выпусков на GitHub (с проверкой SHA256) и кладётся в локальное зеркало провайдеров.
set -euo pipefail
TOFU=1.13.13
PROVIDERS=(            # пространство/тип  версия  репозиторий на GitHub
  "hashicorp/local    2.9.1 opentofu/terraform-provider-local"
  "hashicorp/random   3.9.1 opentofu/terraform-provider-random"
  "hashicorp/http     3.6.3 opentofu/terraform-provider-http"
  "kreuzwerker/docker 4.7.0 kreuzwerker/terraform-provider-docker"
)
MIRROR=/opt/devops-course/tofu-providers
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

fetch() { # репозиторий, тег, файл, файл контрольных сумм
  curl -fsSL --retry 3 -o "$TMP/$3" "https://github.com/$1/releases/download/$2/$3"
  curl -fsSL --retry 3 -o "$TMP/$4" "https://github.com/$1/releases/download/$2/$4"
  (cd "$TMP" && grep -E "[ *]$3\$" "$4" | sha256sum -c --quiet -) || { echo "Контрольная сумма $3 не совпала"; exit 1; }
}

if ! tofu version 2>/dev/null | grep -q "v$TOFU"; then
  fetch opentofu/opentofu "v$TOFU" "tofu_${TOFU}_linux_amd64.tar.gz" "tofu_${TOFU}_SHA256SUMS"
  tar -xzf "$TMP/tofu_${TOFU}_linux_amd64.tar.gz" -C "$TMP" tofu
  sudo install -m 0755 "$TMP/tofu" /usr/local/bin/tofu
fi

install_provider() { # пространство/тип, версия, репозиторий
  local type=${1#*/} zip dir
  zip="terraform-provider-${type}_${2}_linux_amd64.zip"; dir="$MIRROR/registry.opentofu.org/$1"
  [ -f "$dir/$zip" ] && return
  fetch "$3" "v$2" "$zip" "terraform-provider-${type}_${2}_SHA256SUMS"
  sudo install -D -m 0644 "$TMP/$zip" "$dir/$zip"
}
pids=()                # провайдеры и образы скачиваются параллельно
for p in "${PROVIDERS[@]}"; do read -r src ver repo <<<"$p"; install_provider "$src" "$ver" "$repo" & pids+=($!); done
for img in nginx:alpine postgres:17-alpine; do
  docker image inspect "$img" >/dev/null 2>&1 || { docker pull -q "$img" & pids+=($!); }
done
for pid in "${pids[@]}"; do wait "$pid"; done

if [ -f ~/.tofurc ] && ! grep -q "$MIRROR" ~/.tofurc; then
  cp ~/.tofurc ~/.tofurc.bak; echo "Прежний ~/.tofurc сохранён как ~/.tofurc.bak"
fi
cat > ~/.tofurc <<RC
provider_installation {
  filesystem_mirror {
    path = "$MIRROR"
  }
}
RC

tofu version | head -1
echo "Готово: провайдеры в $MIRROR"
