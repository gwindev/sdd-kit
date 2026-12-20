#!/bin/sh
# Перевіряємо завантажувач без мережі на локальному архіві з тією ж структурою.
set -eu
CDPATH=''
repo=$(cd -P "$(dirname "$0")/.." && pwd)
root=$(mktemp -d "${TMPDIR:-/tmp}/sdd-kit-download.XXXXXXXX")
root=$(cd -P "$root" && pwd)
trap 'rm -rf -- "$root"' EXIT
trap 'exit 1' HUP INT TERM
TMPDIR=$root/'temp files'
archive=$root/main.tar.gz
export TMPDIR archive
mkdir "$TMPDIR" "$root/bin" "$root/work" "$root/sdd-kit-main"
cp -R "$repo/init.sh" "$repo/kit" "$root/sdd-kit-main/"
tar -czf "$archive" -C "$root" sdd-kit-main

cat > "$root/bin/curl" <<'STUB'
#!/bin/sh
set -eu
while [ "$#" -gt 0 ]; do
    case $1 in
        https://*) url=$1 ;;
        -o) shift; output=$1 ;;
    esac
    shift
done
[ "$url" = 'https://codeload.github.com/gwindev/sdd-kit/tar.gz/refs/heads/main' ] || exit 1
case $mode in
    offline) exit 22 ;;
    damaged) printf 'broken' > "$output" ;;
    *) cp "$archive" "$output" ;;
esac
STUB
chmod +x "$root/bin/curl"
PATH=$root/bin:$PATH
export PATH
cd "$root/work"

run() {
    mode=$1
    export mode
    sh -s -- './my project' < "$repo/install.sh" > "$root/log" 2>&1
}

for fault in offline damaged; do
    if run "$fault"; then exit 1; fi
    [ -z "$(ls -A)" ]
    [ -z "$(ls -A "$TMPDIR")" ]
done
run success
diff -r "$repo/kit" 'my project'
[ -z "$(ls -A "$TMPDIR")" ]
if run repeat; then exit 1; fi
diff -r "$repo/kit" 'my project'
[ -z "$(ls -A "$TMPDIR")" ]
printf 'PASS 4\n'
