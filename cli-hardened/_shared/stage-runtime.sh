#!/bin/sh
set -eu

output=/opt/cli-runtime
runtime=/mnt/runtime
extension_dir=$(php-config --extension-dir)
ini_dir="$output$(php -r 'echo PHP_CONFIG_FILE_SCAN_DIR;')"

mkdir -p "$output$extension_dir" "$ini_dir" "$output/usr/share"
cp -a /usr/share/mime "$output/usr/share/"

library_dependencies() {
    scanelf --needed --nobanner --format '%n %F' "$1" |
        awk 'NF == 2 { print $1 }' | tr ',' ' '
}

# Resolve library dependencies recursively and keep libraries from the pinned runtime.
copy_library() {
    local library="$1" source dependency
    if [ -e "$runtime/lib/$library" ] || [ -e "$runtime/usr/lib/$library" ] ||
       [ -f "$output/lib/$library" ] || [ -f "$output/usr/lib/$library" ]; then
        return
    fi

    source=$(find /lib /usr/lib -name "$library" -print -quit)
    if [ -z "$source" ]; then
        printf 'Could not locate required library %s\n' "$library" >&2
        exit 1
    fi
    cp -L --parents "$source" "$output"
    for dependency in $(library_dependencies "$source"); do
        copy_library "$dependency"
    done
}

while IFS= read -r extension; do
    module="$extension_dir/$extension.so"
    cp "$module" "$output$extension_dir/"
    printf 'extension=%s.so\n' "$extension" >> "$ini_dir/zz-extensions.ini"
    for dependency in $(library_dependencies "$module"); do
        copy_library "$dependency"
    done
done < /tmp/cli-extensions
