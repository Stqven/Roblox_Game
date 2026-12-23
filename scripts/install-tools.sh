#!/usr/bin/env bash
# Installs the pinned build and check tools into .tools/ (used locally and in CI).
# To upgrade a tool, change its version and checksums together.
set -euo pipefail
cd "$(dirname "$0")/.."

ROJO=7.8.1
STYLUA=2.7.0
SELENE=0.33.0
LUAU_LSP=1.71.0

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)
    rojo_file=linux-x86_64 rojo_sha=4d451aa970f3c5f2bd28382fab7998c4e4e15c2090ba5dbd59b807d6eeacd863
    stylua_file=linux-x86_64 stylua_sha=0614b17b21f02f8ac6f39723c5a2f1920c3421ecefa4e5a79e0e7a871d821849
    selene_file=linux selene_sha=713a9c35758e51ca008a00f6fdc2bdfe36504a04212f06e63013fa5a6fe41168
    lsp_file=linux-x86_64 lsp_sha=8da6ed202c577bca5907ba40d43eb8f50c8807f427a866622c8831fdc11418c2
    ;;
  Darwin-arm64)
    rojo_file=macos-aarch64 rojo_sha=e593e4745960116d0d869ffd2362d7bda5c2d6ff89ad890867da0f409eac922b
    stylua_file=macos-aarch64 stylua_sha=34490cc709eecb943296cd4604580a723d875d456a61cf7403875bfd49e486dc
    selene_file=macos selene_sha=f320eede54718c3c64239c435aedbecf26bd76fc9841cd5fd5b77622057ac37d
    lsp_file=macos lsp_sha=612629aebc90b80d5925409d42958bacbca4921879ed01474308af1324dea726
    ;;
  Darwin-x86_64)
    rojo_file=macos-x86_64 rojo_sha=e367ce108144d92ecf6bc00e7194c23bf80066aa0728126984b06160ac75cdcc
    stylua_file=macos-x86_64 stylua_sha=c09647cf6c73b12f943b9423503663e5dc993ba9962fb844e515616aaa595e6d
    selene_file=macos selene_sha=f320eede54718c3c64239c435aedbecf26bd76fc9841cd5fd5b77622057ac37d
    lsp_file=macos lsp_sha=612629aebc90b80d5925409d42958bacbca4921879ed01474308af1324dea726
    ;;
  *) echo "Unsupported platform: $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac

mkdir -p .tools

# fetch <output> <sha256> <url>
fetch() {
  curl -fsSL --retry 3 -o "$1" "$3"
  echo "$2  $1" | shasum -a 256 --check --quiet
}

# install <name> <version> <sha256> <url>
install() {
  local stamp=".tools/$1.version"
  if [[ -x ".tools/$1" && "$(cat "$stamp" 2>/dev/null)" == "$2" ]]; then
    return
  fi
  fetch ".tools/$1.zip" "$3" "$4"
  unzip -oqj ".tools/$1.zip" "$1" -d .tools
  chmod +x ".tools/$1"
  rm ".tools/$1.zip"
  echo "$2" > "$stamp"
  echo "Installed $1 $2"
}

gh=https://github.com
install rojo "$ROJO" "$rojo_sha" "$gh/rojo-rbx/rojo/releases/download/v$ROJO/rojo-$ROJO-$rojo_file.zip"
install stylua "$STYLUA" "$stylua_sha" "$gh/JohnnyMorganz/StyLua/releases/download/v$STYLUA/stylua-$stylua_file.zip"
install selene "$SELENE" "$selene_sha" "$gh/Kampfkarren/selene/releases/download/$SELENE/selene-$SELENE-$selene_file.zip"
install luau-lsp "$LUAU_LSP" "$lsp_sha" "$gh/JohnnyMorganz/luau-lsp/releases/download/$LUAU_LSP/luau-lsp-$lsp_file.zip"

# Roblox API types, matched to the luau-lsp version.
types=.tools/globalTypes.d.luau
if [[ "$(cat .tools/types.version 2>/dev/null)" != "$LUAU_LSP" ]]; then
  fetch "$types" cbc2c2694857635f518d4e187e4345d5832c65a9a4bfc9e91c8d67b28e556984 \
    "https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/$LUAU_LSP/scripts/globalTypes.None.d.luau"
  echo "$LUAU_LSP" > .tools/types.version
fi
