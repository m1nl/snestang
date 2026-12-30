#!/usr/bin/env bash
# Exercise the release script and real Tcl target selection without FPGA tools.
set -euo pipefail

cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp build.sh build.tcl "$work/"
for board in icepi-zero icepi-zero-xl; do
    mkdir -p "$work/src/$board/impl"
    cp "src/$board/build.tcl" "$work/src/$board/"
done
cd "$work"
mkdir -p bin impl/pnr
export PATH="$work/bin:$PATH"
export LD_LIBRARY_PATH=/gowin/lib

cat >bin/gw_sh <<'EOF'
#!/usr/bin/env tclsh
proc set_device args {}
proc add_file args {}
proc set_option {key value} {
    if {$key eq "-output_base_name"} { set ::name $value }
}
proc run {step} {
    if {$step ne "all" || $::mcu ne "serv"} { error "Expected full SERV build" }
    set file [open impl/pnr/$::name.fs w]
    puts $file [join $::argv -]
    close $file
}
set script [lindex $argv 0]
set argv [lrange $argv 1 end]
set argc [llength $argv]
source $script
EOF

cat >bin/diamondc <<'EOF'
#!/usr/bin/env bash
set -eu
[[ $1 == build.tcl && -f $1 && ! -v LD_LIBRARY_PATH ]]
if [[ ${PWD##*/} == icepi-zero-xl ]]; then
    case ${XL_MODE:-} in
        fail) exit 1 ;;
        stale) exit 0 ;;
    esac
fi
echo "${PWD##*/}" >impl/snestang_impl.bit
EOF
chmod +x bin/*

./build.sh --version test
files=(dist/*)
[[ ${#files[@]} == 11 ]]
for target in {nano20k,nano20k_gsu}{,-mistle} mistle_gw5a_25 {primer25k,console60k}-{snes,ds2}; do
    [[ $(<"dist/snestang-$target-test.fs") == "$target" ]]
done
for target in icepi-zero icepi-zero-xl; do
    [[ $(<"dist/snestang-$target-test.bit") == "$target" ]]
done

for mode in fail stale; do
    if XL_MODE=$mode ./build.sh --version=bad >build.log 2>&1; then exit 1; fi
    grep -q 'Building icepi-zero-xl' build.log
    [[ -z $(find dist -name '*-bad.*' -o -name '.build.*') ]]
done
grep -q 'did not produce a new' build.log

XL_MODE=fail ./build.sh --copy-only --version=release/1
for path in "${files[@]}"; do
    cmp "$path" "${path/-test./-release%2F1.}"
done
truncate -s 0 impl/pnr/snestang_nano20k.fs
if ./build.sh --copy-only --version=empty >build.log 2>&1; then exit 1; fi
grep -q 'Missing or empty' build.log
echo "PASS release build"
