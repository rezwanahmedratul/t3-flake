#!/usr/bin/env bash
set -euo pipefail

repo="pingdotgg/t3code"
api_base="https://api.github.com/repos/${repo}"
channel_filter="${CHANNEL:-all}"
sources_file="${SOURCES_FILE:-}"

case "${channel_filter}" in
  all | stable | nightly) ;;
  *)
    echo "Invalid CHANNEL '${channel_filter}'. Expected: all, stable, or nightly." >&2
    exit 1
    ;;
esac

for cmd in curl jq; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Missing required command: ${cmd}" >&2
    exit 1
  fi
done

to_sri() {
  local digest="$1"
  local hex_hash="${digest#sha256:}"

  if command -v nix >/dev/null 2>&1; then
    nix hash convert --hash-algo sha256 --from base16 --to sri "${hex_hash}"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import base64, sys; print("sha256-" + base64.b64encode(bytes.fromhex(sys.argv[1])).decode())' "${hex_hash}"
  elif command -v xxd >/dev/null 2>&1 && command -v base64 >/dev/null 2>&1; then
    printf 'sha256-%s\n' "$(printf '%s' "${hex_hash}" | xxd -r -p | base64 | tr -d '\n')"
  else
    echo "Missing required command for SRI conversion. Install nix, python3, or xxd+base64." >&2
    exit 1
  fi
}

asset_defs='
  def valid_digest:
    type == "string"
    and test("^sha256:[0-9a-fA-F]{64}$");

  def version:
    .tag_name | ltrimstr("v");

  def desktop_candidates($channel; $system):
    version as $version
    | if $system == "x86_64-linux" then
        [
          (if $channel == "stable" then "T3-Code-x86_64.AppImage" else "T3-Code-Nightly-x86_64.AppImage" end),
          "T3-Code-\($version)-x86_64.AppImage"
        ]
      elif $system == "aarch64-linux" then
        [
          (if $channel == "stable" then "T3-Code-arm64.AppImage" else "T3-Code-Nightly-arm64.AppImage" end),
          "T3-Code-\($version)-arm64.AppImage"
        ]
      else
        ["T3-Code-\($version)-arm64.zip"]
      end;

  def cli_candidates($system):
    version as $version
    | if $system == "x86_64-linux" then
        ["t3-\($version)-linux-x64.tar.gz"]
      elif $system == "aarch64-linux" then
        ["t3-\($version)-linux-arm64.tar.gz"]
      else
        ["t3-\($version)-darwin-arm64.tar.gz"]
      end;

  def ready_asset($candidates):
    . as $release
    | first(
        $candidates[] as $name
        | $release.assets[]?
        | select(.name == $name and (.digest | valid_digest))
      );

  def ready($channel):
    [
      ready_asset(desktop_candidates($channel; "x86_64-linux")),
      ready_asset(desktop_candidates($channel; "aarch64-linux")),
      ready_asset(desktop_candidates($channel; "aarch64-darwin")),
      ready_asset(cli_candidates("x86_64-linux")),
      ready_asset(cli_candidates("aarch64-linux")),
      ready_asset(cli_candidates("aarch64-darwin"))
    ]
    | length == 6;
'

select_ready_release() {
  local releases_json="$1"
  local channel="$2"
  local candidate_tag release_json selected_tag

  candidate_tag="$(
    jq -r --arg channel "${channel}" '
      [
        .[]
        | select(
            if $channel == "stable" then
              .prerelease == false
            else
              .prerelease == true
              and (.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+-" + $channel + "\\.[0-9]{8}\\.[0-9]+$"))
            end
          )
      ][0].tag_name // empty
    ' <<<"${releases_json}"
  )"

  release_json="$(
    jq -c --arg channel "${channel}" "${asset_defs}"'
      [
        .[]
        | select(
            if $channel == "stable" then
              .prerelease == false
            else
              .prerelease == true
              and (.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+-" + $channel + "\\.[0-9]{8}\\.[0-9]+$"))
            end
          )
        | select(ready($channel))
      ][0] // empty
    ' <<<"${releases_json}"
  )"

  if [[ -z "${release_json}" ]]; then
    echo "Could not find a complete ${channel} release in the first 100 GitHub releases." >&2
    exit 1
  fi

  selected_tag="$(jq -r '.tag_name' <<<"${release_json}")"
  if [[ -n "${candidate_tag}" && "${candidate_tag}" != "${selected_tag}" ]]; then
    echo "Newest ${channel} release '${candidate_tag}' is not ready; keeping '${selected_tag}' until all required assets and digests are published." >&2
  fi

  printf '%s\n' "${release_json}"
}

write_release_notes() {
  local channel="$1"
  local release_json="$2"

  if [[ -z "${RELEASE_NOTES_DIR:-}" ]]; then
    return
  fi

  mkdir -p "${RELEASE_NOTES_DIR}"
  # Neutralize GitHub @mentions so copied upstream changelogs do not ping contributors.
  jq -r '(.body // "") | gsub("(?<![A-Za-z0-9_`/])@(?=[A-Za-z0-9])"; "")' <<<"${release_json}" >"${RELEASE_NOTES_DIR}/${channel}.md"
  jq -r '.html_url // ""' <<<"${release_json}" >"${RELEASE_NOTES_DIR}/${channel}.url"
}

build_asset_obj() {
  local release_json="$1"
  local kind="$2"
  local channel="$3"
  local system="$4"
  local asset_json file url digest sri

  if [[ "${kind}" == "desktop" ]]; then
    asset_json="$(
      jq -c --arg channel "${channel}" --arg system "${system}" "${asset_defs}"'
        ready_asset(desktop_candidates($channel; $system)) // empty
      ' <<<"${release_json}"
    )"
  else
    asset_json="$(
      jq -c --arg system "${system}" "${asset_defs}"'
        ready_asset(cli_candidates($system)) // empty
      ' <<<"${release_json}"
    )"
  fi

  if [[ -z "${asset_json}" ]]; then
    echo "Could not find ${channel} ${kind} asset for system '${system}'." >&2
    exit 1
  fi

  file="$(jq -r '.name' <<<"${asset_json}")"
  url="$(jq -r '.browser_download_url' <<<"${asset_json}")"
  digest="$(jq -r '.digest' <<<"${asset_json}")"
  sri="$(to_sri "${digest}")"

  jq -n --arg file "${file}" --arg url "${url}" --arg hash "${sri}" \
    '{file: $file, url: $url, hash: $hash}'
}

build_channel_obj() {
  local channel="$1"
  local release_json="$2"
  local tag version system desktop_obj cli_obj

  tag="$(jq -r '.tag_name' <<<"${release_json}")"
  if [[ -z "${tag}" || "${tag}" == "null" ]]; then
    echo "Could not read ${channel} tag_name from GitHub release payload." >&2
    exit 1
  fi
  version="${tag#v}"

  desktop_obj='{}'
  cli_obj='{}'
  for system in x86_64-linux aarch64-linux aarch64-darwin; do
    desktop_obj="$(jq -c --arg sys "${system}" --argjson item "$(build_asset_obj "${release_json}" desktop "${channel}" "${system}")" '.[$sys] = $item' <<<"${desktop_obj}")"
    cli_obj="$(jq -c --arg sys "${system}" --argjson item "$(build_asset_obj "${release_json}" cli "${channel}" "${system}")" '.[$sys] = $item' <<<"${cli_obj}")"
  done

  jq -n \
    --arg version "${version}" \
    --argjson desktop "${desktop_obj}" \
    --argjson cli "${cli_obj}" \
    '{version: $version, desktop: $desktop, cli: $cli}'
}

curl_auth_args=()
token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
if [[ -n "${token}" ]]; then
  curl_auth_args=(-H "Authorization: Bearer ${token}")
fi

releases_json="$(curl -fsSL "${curl_auth_args[@]}" -H "Accept: application/vnd.github+json" "${api_base}/releases?per_page=100")"

if [[ "${channel_filter}" != "all" ]]; then
  if [[ -z "${sources_file}" || ! -f "${sources_file}" ]]; then
    echo "SOURCES_FILE must point to an existing sources.json when CHANNEL=${channel_filter}." >&2
    exit 1
  fi
  base_json="$(cat "${sources_file}")"
else
  base_json='{}'
fi

declare -A selected_releases=()
for channel in stable nightly; do
  if [[ "${channel_filter}" != "all" && "${channel_filter}" != "${channel}" ]]; then
    continue
  fi
  selected_releases["${channel}"]="$(select_ready_release "${releases_json}" "${channel}")"
done

result_json="${base_json}"
for channel in stable nightly; do
  if [[ -z "${selected_releases[${channel}]:-}" ]]; then
    continue
  fi
  release_json="${selected_releases[${channel}]}"
  write_release_notes "${channel}" "${release_json}"
  channel_obj="$(build_channel_obj "${channel}" "${release_json}")"
  result_json="$(jq --arg channel "${channel}" --argjson data "${channel_obj}" '.[$channel] = $data' <<<"${result_json}")"
done

jq '.' <<<"${result_json}"
