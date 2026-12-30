#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$(readlink -f "$0")")"

usage() {
    echo "Usage: ./build.sh [--version NAME | --version=NAME] [--copy-only]"
    echo "Build all SERV board and controller variants into dist/."
    echo "--version sets the filename label (default: git describe --tags --always --dirty)."
    echo "--copy-only labels existing bitstreams without rebuilding or checking their versions."
}

copy_only=false
unset version
while (( $# )); do
    case $1 in
        --version|--version=*)
            if [[ -v version ]]; then
                echo "Specify --version only once." >&2
                exit 2
            fi
            if [[ $1 == --version ]]; then
                if (( $# < 2 )) || [[ $2 == --* ]]; then
                    usage >&2
                    exit 2
                fi
                shift
                version=$1
            else
                version=${1#--version=}
            fi
            ;;
        --copy-only) copy_only=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done

if [[ ! -v version ]]; then
    version=$(git describe --tags --always --dirty)
fi
if [[ ! $version =~ ^[A-Za-z0-9._+/-]+$ ]]; then
    echo "Invalid version name: $version" >&2
    exit 2
fi
file_version=${version//\//%2F}

if ! "$copy_only"; then
    for tool in gw_sh diamondc; do
        if ! command -v "$tool" >/dev/null; then
            echo "Missing build tool on PATH: $tool" >&2
            exit 1
        fi
    done
fi

# Publish only after every board has produced a usable bitstream.
mkdir -p dist
stage=$(mktemp -d dist/.build.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT

build_target() {
    local target=$1 bit=$2
    shift 2
    if ! "$copy_only"; then
        echo "Building $target ($version)"
        touch "$stage/start"
        "$@"
        if [[ ! $bit -nt $stage/start ]]; then
            echo "$target did not produce a new $bit" >&2
            exit 1
        fi
    fi
    if [[ ! -f $bit || ! -s $bit ]]; then
        echo "Missing or empty build output: $bit" >&2
        exit 1
    fi
    cp -- "$bit" "$stage/snestang-$target-$file_version.${bit##*.}"
}

build_gowin() {
    # build.tcl defaults to SERV.
    build_target "$1${2:+-$2}" "impl/pnr/snestang_$1${2:+_$2}.fs" gw_sh build.tcl "$@"
}

build_diamond() (
    cd "src/$1"
    # Keep gowin_wrap's libraries out of Diamond and skip the board scripts' programming step.
    unset LD_LIBRARY_PATH LD_PRELOAD QT_QPA_PLATFORM_PLUGIN_PATH QT_QPA_PLATFORM QT_XCB_GL_INTEGRATION
    diamondc build.tcl
)

for board in nano20k nano20k_gsu; do
    build_gowin "$board"
    build_gowin "$board" mistle
done
build_gowin mistle_gw5a_25
for board in primer25k console60k; do
    build_gowin "$board" snes
    build_gowin "$board" ds2
done
for board in icepi-zero icepi-zero-xl; do
    build_target "$board" "src/$board/impl/snestang_impl.bit" build_diamond "$board"
done

mv -v -- "$stage"/*.fs "$stage"/*.bit dist/
