#!/bin/sh
set -eu
CDPATH=''

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

ask() {
    printf '%s\n› ' "$1"
    read -r answer || fail 'Введення перервано. Встановлення скасовано.'
}

# Перевіряємо шлях без створення папок до підтвердження.
check_target() {
    case $1 in
        ''|-*|*[[:cntrl:]]*) printf 'Вкажіть шлях до папки.\n' >&2; return 1 ;;
        /*) target=$1 ;;
        '~/'*)
            case ${HOME:-} in
                /*) target=${HOME%/}/${1#*/} ;;
                *) printf 'Домашню папку не визначено. Вкажіть повний шлях.\n' >&2; return 1 ;;
            esac ;;
        '~'*) printf 'Вкажіть шлях у форматі ~/my-project або повний шлях до папки.\n' >&2; return 1 ;;
        *) target=$PWD/$1 ;;
    esac
    while [ "$target" != / ]; do
        case $target in
            */) target=${target%/} ;;
            */.) target=${target%?} ;;
            *) break ;;
        esac
    done
    if [ -L "$target" ]; then
        printf 'Виберіть папку без символічного посилання.\n' >&2
        return 1
    fi
    if [ -e "$target" ]; then
        if [ ! -d "$target" ] || ! contents=$(ls -Aq "$target") || [ -n "$contents" ]; then
            printf 'Виберіть нову або порожню папку, без прихованих файлів.\n' >&2
            return 1
        fi
    fi
    parent=${target%/*}
    parent=${parent:-/}
    ancestor=$parent
    while [ ! -d "$ancestor" ]; do
        if [ -e "$ancestor" ] || [ -L "$ancestor" ]; then
            printf 'Батьківський шлях не є папкою — %s\n' "$ancestor" >&2
            return 1
        fi
        ancestor=${ancestor%/*}
        ancestor=${ancestor:-/}
    done
    if [ -d "$parent" ]; then
        parent=$(cd -P "$parent" && pwd) || return 1
        target=${parent%/}/${target##*/}
    fi
}

[ "$#" -le 1 ] || fail 'Використання: ./init.sh [шлях]'
src=$(cd -P "$(dirname "$0")/kit" && pwd) || fail 'Не знайдено папку kit поруч із init.sh.'
accent='' green='' reset=''
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then
    accent=$(printf '\033[1;36m')
    green=$(printf '\033[32m')
    reset=$(printf '\033[0m')
fi

if [ "$#" -eq 0 ]; then
    printf '%sSDD Kit%s · Ініціалізація нового проєкту\n\n' "$accent" "$reset"
    while :; do
        ask 'Назва проєкту'
        case $answer in
            ''|.|..|.git|*/*|*\\*|*[[:cntrl:]]*) printf 'Введіть назву без роздільників шляху.\n' >&2 ;;
            *) name=$answer; break ;;
        esac
    done
    kit_dir=${src%/*}
    default_path=${SDD_INIT_PARENT:-${kit_dir%/*}}/$name
    while :; do
        ask "Папка проєкту [$default_path]"
        if check_target "${answer:-$default_path}"; then break; fi
    done

    printf '\n%sПроєкт%s     %s\n%sПапка%s      %s\n\n' "$accent" "$reset" "$name" "$accent" "$reset" "$target"
    printf '%s\n' 'Буде скопійовано' \
        '  AGENTS.md та CLAUDE.md   Інструкції для агентів' \
        '  .sdd/                    Правила, етапи та шаблони' \
        '  SDD-GUIDE.md             Посібник розробника' ''
    while :; do
        ask 'Розпочати встановлення? [Y/n]'
        case $answer in
            ''|y|Y|[Yy][Ee][Ss]|т|Т|так|Так) break ;;
            n|N|[Nn][Oo]|н|Н|ні|Ні) printf 'Встановлення скасовано.\n'; exit 0 ;;
            *) printf 'Натисніть Enter для згоди або введіть n для скасування.\n' >&2 ;;
        esac
    done
else
    target=$1
fi

# Обидва режими повторно перевіряють ціль безпосередньо перед копіюванням.
check_target "$target" || exit 1
cd -P "$src"
set -- AGENTS.md CLAUDE.md SDD-GUIDE.md \
    .sdd/rules/*.md .sdd/stages/*.md .sdd/templates/*.md
for file do
    [ -f "$file" ] && [ ! -L "$file" ] || fail "Перевірте файл комплекту $file"
done

# Відкат обмежений першою й останньою папками, які створив цей запуск.
first_created=''
created=''
create_target() {
    path=$target
    while [ ! -d "$path" ]; do
        part=${path##*/}
        case $part in
            ''|.) ;;
            ..) fail 'Вкажіть шлях без переходу через відсутню папку.' ;;
            *) set -- "$part" "$@" ;;
        esac
        path=${path%/*}
        path=${path:-/}
    done
    for part do
        path=${path%/}/$part
        mkdir "$path" 2>/dev/null || fail "Не вдалося створити папку $path"
        first_created=${first_created:-$path}
        created=$path
    done
}

stage=''
publishing=no
cleanup() {
    trap '' HUP INT TERM
    if [ -n "$stage" ]; then
        # До перенесення .sdd прибираємо тільки вже перенесені незмінені файли.
        if [ "$publishing" = yes ] && [ -d "$stage/.sdd" ]; then
            for file in AGENTS.md CLAUDE.md SDD-GUIDE.md; do
                if [ ! -e "$stage/$file" ] && [ ! -L "$file" ] && [ -f "$file" ] &&
                   cmp -s "$file" "$src/$file"; then
                    rm -f "$file"
                fi
            done
        fi
        rm -rf "$stage"
    fi
    while [ -n "$created" ]; do
        rmdir "$created" 2>/dev/null || break
        [ "$created" != "$first_created" ] || break
        created=${created%/*}
    done
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ ! -d "$target" ]; then create_target; fi
[ ! -L "$target" ] || fail 'Виявлено символічне посилання. Встановлення скасовано.'
cd -P "$target"
contents=$(ls -Aq)
[ -z "$contents" ] || fail 'Папка вже не порожня. Копіювання скасовано.'
stage=$(mktemp -d .sdd-init.XXXXXXXX) || fail 'Не вдалося створити тимчасову папку.'
mkdir -p "$stage/.sdd/rules" "$stage/.sdd/stages" "$stage/.sdd/templates"
for file do
    cp "$src/$file" "$stage/$file" || fail "Не вдалося скопіювати $file. Встановлення скасовано."
done

# mv -n може пропустити наявний файл навіть з кодом 0. Перевіряємо
# також джерело. Папка .sdd переходить останньою й завершує встановлення.
contents=$(ls -Aq)
[ "$contents" = "$stage" ] || fail 'У папці з’явилися інші файли. Встановлення скасовано.'
publishing=yes
for file in AGENTS.md CLAUDE.md SDD-GUIDE.md .sdd; do
    if ! mv -n "$stage/$file" . || [ -e "$stage/$file" ]; then
        fail "Не вдалося розмістити $file у папці проєкту. Встановлення скасовано."
    fi
done
created=''
printf '\n%s✓ SDD Kit встановлено%s\n\n' "$green" "$reset"
printf '1. Відкрийте папку в редакторі\n   %s\n' "$PWD"
printf '2. Прочитайте SDD-GUIDE.md.\n3. Попросіть агента прочитати AGENTS.md і опишіть свій проєкт.\n'
