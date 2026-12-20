#!/bin/sh
# Шаблон для GitHub Releases. Версію та суму підставляють під час пакування.
set -eu

fail() {
    printf 'SDD Kit · %s\n' "$1" >&2
    exit 1
}

install_kit() {
    version='@VERSION@'
    expected='@SHA256@'
    case $version in v[0-9]*) ;; *) fail 'Використайте install.sh з опублікованого релізу.' ;; esac
    case $expected in ''|*[!0-9a-f]*) fail 'Некоректна контрольна сума релізу.' ;; esac
    [ "${#expected}" -eq 64 ] || fail 'Некоректна контрольна сума релізу.'
    for tool in curl tar mktemp; do
        command -v "$tool" >/dev/null || fail "Потрібна команда $tool."
    done
    if command -v sha256sum >/dev/null; then
        checksum() { sha256sum; }
    elif command -v shasum >/dev/null; then
        checksum() { shasum -a 256; }
    else
        fail 'Потрібна команда sha256sum або shasum.'
    fi

    # Стандартний ввід зайнятий скриптом, який передає curl.
    if [ "$#" -eq 0 ] && ! ( : </dev/tty ) 2>/dev/null; then
        fail 'Відкрийте термінал або передайте шлях до папки через sh -s -- ./my-project.'
    fi
    [ "$#" -le 1 ] || fail 'Вкажіть лише один шлях до проєкту.'
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/sdd-kit.XXXXXXXX") || fail 'Не вдалося створити тимчасову папку.'
    trap 'rm -rf -- "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    archive=$tmp/sdd-kit.tar.gz
    printf 'SDD Kit · Завантаження %s\n' "$version"
    curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 120 \
        "https://github.com/gwindev/sdd-kit/releases/download/$version/sdd-kit.tar.gz" \
        -o "$archive" || fail 'Не вдалося завантажити архів релізу.'
    actual=$(checksum < "$archive") || fail 'Не вдалося перевірити архів.'
    [ "${actual%% *}" = "$expected" ] || fail 'Сума SHA-256 не збігається. Встановлення скасовано.'
    tar -xzf "$archive" -C "$tmp" || fail 'Не вдалося розпакувати архів.'
    if [ "$#" -eq 0 ]; then
        SDD_INIT_PARENT=. sh "$tmp/init.sh" </dev/tty
    else
        sh "$tmp/init.sh" "$1"
    fi
}

install_kit "$@"
