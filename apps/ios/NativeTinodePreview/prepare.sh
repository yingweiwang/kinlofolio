#!/bin/sh
set -eu

if [ "$#" -ne 3 ]; then
    printf '%s\n' 'Usage: prepare.sh TINODE_CHECKOUT NEW_BUILD_DIRECTORY API_KEY_FILE' >&2
    exit 2
fi

support=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
kinlofolio=$(CDPATH='' cd -- "$support/../../.." && pwd)
upstream=$(CDPATH='' cd -- "$1" && pwd)
key_file=$3
if [ "$(git -C "$upstream" rev-parse HEAD)" != "$(git -C "$upstream" rev-parse 'ce741d04^{commit}')" ]; then
    printf '%s\n' 'Use the Tinode checkout at commit ce741d04.' >&2
    exit 2
fi
mkdir -- "$2"
build_dir=$(CDPATH='' cd -- "$2" && pwd)
git -C "$upstream" archive HEAD | tar -xf - -C "$build_dir"
cp "$kinlofolio/apps/ios/App/KinlofolioApp.swift" "$build_dir/Tinodios/KinlofolioHost.swift"
cp "$support/EmbeddedTinodeView.swift" "$build_dir/Tinodios/"
cp "$kinlofolio/ThirdParty/TinodeSDK/TinodeSDK/model/ClientMessages.swift" "$build_dir/TinodeSDK/model/"
patch -s -d "$build_dir" -p1 < "$support/tinode.patch"
patch -s -d "$build_dir" -p1 < "$support/kinlofolio.patch"
python3 - "$build_dir/TinodiosDB/SharedUtils.swift" "$key_file" <<'PYTHON'
import pathlib
import re
import sys

settings = pathlib.Path(sys.argv[1])
key = pathlib.Path(sys.argv[2]).read_text().strip()
if not re.fullmatch(r"[A-Za-z0-9_+/=-]+", key):
    raise SystemExit("The API key file contains an invalid value.")
source, count = re.subn(
    r'(private static let kApiKey = )"[^"]+"',
    lambda match: match[1] + '"' + key + '"',
    settings.read_text(),
)
if count != 1:
    raise SystemExit("Could not find the API key setting.")
settings.write_text(source)
settings.chmod(0o600)
PYTHON
"${RUBY:-ruby}" "$support/configure_project.rb" "$build_dir" "$kinlofolio"
