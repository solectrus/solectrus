#!/usr/bin/env bash
#
# Runs the Docker image the Dockerfile builds and checks that it works. Nothing
# else starts it: the build pushes it and never runs it.
#
# It also checks the two rules it has (see config/docker_image.rb and
# docker/entrypoint.sh), because they need a container and no spec reaches them.
#
#   bin/image-test.sh            builds it from the Dockerfile
#   bin/image-test.sh IMAGE      uses one that is there already
# Building needs the private key matching the public release key in
# config/image_integrity.rb: either the key itself in IMAGE_SIGNING_KEY or the
# path to its file in IMAGE_SIGNING_KEY_FILE. Without both, the key comes from
# the notes of a Bitwarden item, named in IMAGE_SIGNING_KEY_ITEM.
#
set -euo pipefail

cd "$(dirname "$0")/.."

IMAGE="${1:-}"
if [ -z "${IMAGE}" ]; then
  if [ -z "${IMAGE_SIGNING_KEY:-}${IMAGE_SIGNING_KEY_FILE:-}" ] && command -v bw >/dev/null; then
    # A locked vault asks for the master password and is locked again after
    locked=false
    if ! bw unlock --check >/dev/null 2>&1; then
      locked=true
      BW_SESSION="$(bw unlock --raw)"
      export BW_SESSION
    fi
    IMAGE_SIGNING_KEY="$(bw get notes "${IMAGE_SIGNING_KEY_ITEM:-solectrus-image-signing-key}")"
    if [ "${locked}" = true ]; then
      bw lock >/dev/null
    fi
  fi

  if [ -n "${IMAGE_SIGNING_KEY:-}" ]; then
    # Read by BuildKit from the environment, so the key never touches the disk
    export IMAGE_SIGNING_KEY
    secret="id=image_signing_key,env=IMAGE_SIGNING_KEY"
  elif [ -n "${IMAGE_SIGNING_KEY_FILE:-}" ]; then
    secret="id=image_signing_key,src=${IMAGE_SIGNING_KEY_FILE}"
  else
    echo "Set IMAGE_SIGNING_KEY or IMAGE_SIGNING_KEY_FILE to the private image signing key, or install the Bitwarden CLI" >&2
    exit 1
  fi

  IMAGE=solectrus-image-test
  echo "Building ${IMAGE} ..."
  docker build --secret "${secret}" -t "${IMAGE}" .
fi

SCRATCH="$(mktemp -d)"
trap 'rm -rf "${SCRATCH}"' EXIT
echo 'nothing' >"${SCRATCH}/file"

failures=0

# Runs the Docker image and looks for a pattern in everything it says.
#
#   check "what it does" MATCH|NO-MATCH <pattern> -- <docker run arguments>
check() {
  local name="$1" mode="$2" pattern="$3" output found
  shift 4 # the three above and the --

  output="$(docker run --rm "$@" 2>&1 || true)"
  found=false
  grep -qE "${pattern}" <<<"${output}" && found=true

  case "${mode}:${found}" in
  MATCH:true | NO-MATCH:false)
    printf '  \033[32mok\033[0m   %s\n' "${name}"
    return
    ;;
  esac

  printf '  \033[31mFAIL\033[0m %s\n' "${name}"
  printf '       %s /%s/, got:\n' "${mode}" "${pattern}"
  printf '%s\n' "${output}" | tail -4 | sed 's/^/       > /'
  failures=$((failures + 1))
}
echo ""
echo "The Docker image runs:"

check "the application boots" MATCH 'Rails [0-9]' -- \
  "${IMAGE}" ./bin/rails --version

check "its signed application files" MATCH '^image integrity verified$' -- \
  --entrypoint ruby "${IMAGE}" -e \
  'require "/app/config/boot"; puts "image integrity verified"'

check "no private build signing key" MATCH '^no build signing key$' -- \
  --entrypoint ruby "${IMAGE}" -e \
  'abort "build secret found" if File.exist?("/run/secrets/image_signing_key"); puts "no build signing key"'

# A tool that recreates a container from the configuration of the old one can
# keep the env vars of an older image. The version comes from the file the base
# image writes, so the old value must not arrive.
version="$(docker image inspect "${IMAGE}" \
  --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^COMMIT_VERSION=//p')"

check "its own version at the start" MATCH "^Version ${version}, built on" -- \
  -e COMMIT_VERSION=v0.0.0-stale "${IMAGE}" true

# The application reads the same file (see config/initializers/git.rb). Booting
# it needs a database, so this asks the reader directly.
check "its own version in the application" MATCH "^version=${version}\$" -- \
  --entrypoint ruby -e COMMIT_VERSION=v0.0.0-stale "${IMAGE}" \
  -e 'require "/app/lib/build_info"; puts "version=#{BuildInfo.read["COMMIT_VERSION"]}"'

# The mark of the Docker image lies in it, so nothing may put a file there.
check "its own root belongs to root" MATCH 'Permission denied' -- \
  --entrypoint sh "${IMAGE}" -c 'touch /app/.probe'

# The base image gives the code to root and leaves the app only the folders it
# writes at runtime, so a running container cannot change its own code.
check "its own code belongs to root" MATCH 'Permission denied' -- \
  --entrypoint sh "${IMAGE}" -c 'touch /app/app/.probe'

echo ""
echo "The Docker image refuses:"

# The image starts only with the application files its build signed, checked
# before Rails and its initializers load.
check "a replaced update check" MATCH 'Application files differ from the signed image' -- \
  --mount "type=bind,src=${SCRATCH}/file,dst=/app/app/services/update_check.rb,readonly" \
  "${IMAGE}" ./bin/rails --version

check "an added initializer" MATCH 'Application files differ from the signed image' -- \
  --mount "type=bind,src=${SCRATCH}/file,dst=/app/config/initializers/unlock.rb,readonly" \
  "${IMAGE}" ./bin/rails --version

check "a replaced integrity manifest" MATCH 'Invalid manifest signature' -- \
  --mount "type=bind,src=${SCRATCH}/file,dst=/app/.image-manifest,readonly" \
  "${IMAGE}" ./bin/rails --version

check "the user root" MATCH 'must not run as root' -- \
  --user root "${IMAGE}" ./bin/rails --version

# Read while config/application.rb loads, so a command that never builds the
# application does not reach it. Without the entrypoint as well, because the
# entrypoint is not what holds the name.
check "another name than production" MATCH 'the Docker image runs production' -- \
  --entrypoint ruby -e RAILS_ENV=development \
  "${IMAGE}" -e 'require_relative "/app/config/application"'

# The way a service starts it
check "that name on the way a service starts it" MATCH 'the Docker image runs production' -- \
  -e RAILS_ENV=development "${IMAGE}" ./bin/rails runner 'puts :booted'

echo ""
if [ "${failures}" -gt 0 ]; then
  printf '\033[31m%s check(s) failed\033[0m\n' "${failures}"
  exit 1
fi

printf '\033[32mThe Docker image works\033[0m\n'
