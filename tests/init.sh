#!/bin/sh
set -eu
CDPATH=''
unset SDD_INIT_PARENT
repo=$(cd -P "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/sdd-kit-test.XXXXXXXX")
root=$(cd -P "$tmp" && pwd)
count=0
scenario='підготовка'
cleanup() {
    status=$?
    if [ "$status" -ne 0 ]; then
        printf 'FAIL %s\n' "$scenario" >&2
        if [ -f "$root/log" ]; then cat "$root/log" >&2; fi
    fi
    rm -rf "$root"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

check() {
    scenario=$1
    count=$((count + 1))
    : > "$root/log"
}

reject() {
    if "$init" "$@" </dev/null > "$root/log" 2>&1; then
        printf 'Очікувалась відмова\n' >&2
        exit 1
    fi
}

clone=$root/'copy of kit'
init=$clone/init.sh
HOME=$root/home
export HOME
mkdir -p "$clone" "$HOME" "$root/other/cwd" "$root/tools"
cp "$repo/init.sh" "$init"
cp -R "$repo/kit" "$clone/kit"
cd "$root/other/cwd"

check 'майстер з іншої папки створює проєкт поруч із комплектом'
printf 'My Project\n\n\n' | sh "$init" > "$root/log"
diff -r "$clone/kit" "$root/My Project"
[ ! -e "$root/other/My Project" ]

check 'запуск із папки комплекту та типовий шлях'
(cd "$clone" && printf 'Sibling\n\n\n' | ./init.sh > "$root/log")
diff -r "$clone/kit" "$root/Sibling"

check 'скасування та обрив вводу до підтвердження'
printf 'Demo\n./skip\nn\n' | "$init" > "$root/log"
if printf 'Demo\n./skip\n' | "$init" >> "$root/log" 2>&1; then exit 1; fi
[ ! -e skip ]

check 'повторний запит і власний відносний шлях'
printf '../bad\nDemo\n./occupied\n./nested/a b\nmaybe\ny\n' > "$root/input"
mkdir occupied
printf 'keep' > occupied/.hidden
"$init" < "$root/input" > "$root/log" 2>&1
diff -r "$clone/kit" 'nested/a b'
[ "$(cat occupied/.hidden)" = keep ]

check 'швидкий режим із порожньою папкою й абсолютним шляхом'
mkdir empty
"$init" "$PWD/empty" </dev/null > "$root/log"
diff -r "$clone/kit" empty
reject empty
diff -r "$clone/kit" empty

check 'файл, прихований файл, посилання й некоректні аргументи'
printf 'keep' > file
mkdir real
ln -s real link
ln -s missing broken
reject file
reject occupied
reject link
reject broken
reject ''
reject one two
[ "$(ls -A occupied)" = .hidden ]
[ -z "$(ls -A real)" ]
[ ! -e missing ]

check 'файл у проміжній частині шляху'
reject file/sub/project
grep -q 'Батьківський шлях' "$root/log"
[ "$(cat file)" = keep ]

check 'домашня папка та непідтримувані варіанти тильди'
reject '~'
reject '~user/project'
(HOME=relative; reject '~/project')
grep -q 'Домашню папку' "$root/log"
printf 'Demo\n~\n~user\n~/project\n\n' | "$init" > "$root/log" 2>&1
diff -r "$clone/kit" "$HOME/project"
[ ! -e '~' ]
[ ! -e '~user' ]

# Підміна діє лише під час тесту. Перший файл встигає скопіюватися.
cat > "$root/tools/cp" <<'STUB'
#!/bin/sh
case $1 in
    */CLAUDE.md)
        case $FAULT in
            error) exit 42 ;;
            signal) kill -TERM "$PPID"; exit 0 ;;
            foreign) printf 'keep' > "$DEST/AGENTS.md" ;;
        esac ;;
esac
exec "$REAL_CP" "$@"
STUB
chmod +x "$root/tools/cp"
REAL_CP=$(command -v cp)
export REAL_CP
for mode in error signal foreign; do
    check "збій або зміна папки під час копіювання ($mode)"
    if [ "$mode" = signal ]; then mkdir "$mode"; fi
    if FAULT=$mode DEST="$PWD/$mode" PATH="$root/tools:$PATH" "$init" "$mode" > "$root/log" 2>&1; then exit 1; fi
    case $mode in
        error) grep -q CLAUDE.md "$root/log"; [ ! -e "$mode" ] ;;
        signal) [ -d "$mode" ]; [ -z "$(ls -A "$mode")" ] ;;
        foreign) [ "$(ls -A "$mode")" = AGENTS.md ]; [ "$(cat "$mode/AGENTS.md")" = keep ]; continue ;;
    esac
    "$init" "$mode" >> "$root/log"
    diff -r "$clone/kit" "$mode"
done

check 'встановлення без доступу до ln'
cat > "$root/tools/ln" <<'STUB'
#!/bin/sh
echo 'Hard links are not supported' >&2
exit 1
STUB
chmod +x "$root/tools/ln"
PATH="$root/tools:$PATH" "$init" no-links > "$root/log" 2>&1
diff -r "$clone/kit" no-links

check 'відкат вкладеного шляху до наявної порожньої папки'
mkdir existing
if FAULT=error PATH="$root/tools:$PATH" "$init" existing/a/b/proj > "$root/log" 2>&1; then exit 1; fi
grep -q CLAUDE.md "$root/log"
[ -d existing ]
[ -z "$(ls -A existing)" ]

check 'відкат шляху з повторним роздільником'
if FAULT=error PATH="$root/tools:$PATH" "$init" existing//a/./b/proj > "$root/log" 2>&1; then exit 1; fi
grep -q CLAUDE.md "$root/log"
[ -d existing ]
[ -z "$(ls -A existing)" ]

cat > "$root/tools/mv" <<'STUB'
#!/bin/sh
set -eu
case "$FAULT:$2" in
    conflict:*/CLAUDE.md) printf 'keep' > CLAUDE.md ;;
    move_error:*/.sdd) exit 3 ;;
    skip:*/.sdd) exit 0 ;;
    late:*/.sdd)
        mkdir .sdd
        printf 'keep' > .sdd/data
        printf 'edited' > CLAUDE.md ;;
esac
exec "$REAL_MV" "$@"
STUB
chmod +x "$root/tools/mv"
REAL_MV=$(command -v mv)
export REAL_MV

for mode in move_error skip conflict late; do
    check "відкат під час перенесення файлів ($mode)"
    dest="existing/$mode/sub/project"
    if FAULT=$mode PATH="$root/tools:$PATH" "$init" "$dest" > "$root/log" 2>&1; then exit 1; fi
    grep -q 'Не вдалося розмістити' "$root/log"
    case $mode in
        move_error|skip) [ ! -e "existing/$mode" ] ;;
        conflict)
            [ "$(ls -A "$dest")" = CLAUDE.md ]
            [ "$(cat "$dest/CLAUDE.md")" = keep ] ;;
        late)
            [ "$(cat "$dest/CLAUDE.md")" = edited ]
            [ "$(cat "$dest/.sdd/data")" = keep ]
            [ ! -e "$dest/AGENTS.md" ]
            [ ! -e "$dest/SDD-GUIDE.md" ]
            [ "$(ls -A "$dest/.sdd")" = data ]
            [ "$(ls -A "$dest" | wc -l)" -eq 2 ] ;;
    esac
done
printf 'PASS %s\n' "$count"
