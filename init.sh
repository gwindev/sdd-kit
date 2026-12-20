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

# Готуємо файли окремо, у тій самій файловій системі, що й проєкт.
created=no
stage=''
cleanup() {
    trap '' HUP INT TERM
    if [ -n "$stage" ]; then
        # Перенесення .sdd завершує встановлення. До цього моменту
        # прибираємо лише власні посилання, навіть якщо файл вже замінили.
        if [ -d "$stage/.sdd" ]; then
            for file in AGENTS.md CLAUDE.md SDD-GUIDE.md; do
                if [ ! -L "$file" ] && [ "$file" -ef "$stage/$file" ] && cmp -s "$file" "$src/$file"; then
                    rm -f "$file"
                fi
            done
        fi
        rm -rf "$stage"
    fi
    if [ "$created" = yes ] && [ . -ef "$target" ]; then
        rmdir "$target" 2>/dev/null || :
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ ! -d "$target" ]; then
    mkdir -p "$parent" 2>/dev/null || fail "Не вдалося створити батьківську папку $parent"
    mkdir "$target" 2>/dev/null || fail "Не вдалося створити папку $target"
    created=yes
fi
[ ! -L "$target" ] || fail 'Виявлено символічне посилання. Встановлення скасовано.'
cd -P "$target"
contents=$(ls -Aq)
[ -z "$contents" ] || fail 'Папка вже не порожня. Копіювання скасовано.'
stage=$(mktemp -d .sdd-init.XXXXXXXX) || fail 'Не вдалося створити тимчасову папку.'
mkdir -p "$stage/.sdd/rules" "$stage/.sdd/stages" "$stage/.sdd/templates"
for file do
    cp "$src/$file" "$stage/$file" || fail "Не вдалося скопіювати $file. Встановлення скасовано."
done

# ln без -f не перезаписує файлів, які могли з’явитися під час копіювання.
contents=$(ls -Aq)
[ "$contents" = "$stage" ] || fail 'У папці з’явилися інші файли. Встановлення скасовано.'
ln "$stage/AGENTS.md" "$stage/CLAUDE.md" "$stage/SDD-GUIDE.md" . ||
    fail 'Не вдалося розмістити інструкції у папці проєкту.'
mv -n "$stage/.sdd" .
[ ! -d "$stage/.sdd" ] || fail 'Папка .sdd вже існує. Встановлення скасовано.'
created=no
printf '\n%s✓ SDD Kit встановлено%s\n\n' "$green" "$reset"
printf '1. Відкрийте папку в редакторі\n   %s\n' "$PWD"
printf '2. Прочитайте SDD-GUIDE.md.\n3. Попросіть агента прочитати AGENTS.md і опишіть свій проєкт.\n'
