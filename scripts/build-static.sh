#!/usr/bin/env bash
# Download upstream mlocate-0.26, apply patches/, and cross-compile static musl binaries.
set -euo pipefail

TRIPLET="${1:?Usage: $0 <musl-triplet>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VER="0.26"
TAR_NAME="mlocate-${VER}.tar.xz"
TAR_SHA256="3063df79fe198fb9618e180c54baf3105b33d88fe602ff2d8570aaf944f1263e"
DL_DIR="$ROOT/dl"
SRC_DIR="$ROOT/build/src-$TRIPLET"
BUILD_DIR="$ROOT/build/$TRIPLET"
DIST_DIR="$ROOT/dist/$TRIPLET"

mkdir -p "$DL_DIR"
rm -rf "$SRC_DIR" "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$SRC_DIR" "$BUILD_DIR" "$DIST_DIR"

if [ ! -f "$DL_DIR/$TAR_NAME" ]; then
	for url in \
		"https://src.fedoraproject.org/repo/pkgs/mlocate/${TAR_NAME}/539e6f86bf387358aa2b14d5f880e49a/${TAR_NAME}" \
		"https://releases.pagure.org/mlocate/${TAR_NAME}"; do
		if curl -fsSL --retry 3 -o "$DL_DIR/$TAR_NAME" "$url"; then
			break
		fi
	done
fi
echo "${TAR_SHA256}  ${DL_DIR}/${TAR_NAME}" | sha256sum -c -

tar -xJf "$DL_DIR/$TAR_NAME" --strip-components=1 -C "$SRC_DIR"

for p in "$ROOT"/patches/*.patch; do
	[ -f "$p" ] || continue
	echo "Applying $(basename "$p")..."
	patch -d "$SRC_DIR" -p1 < "$p"
done

# 2012 admin/config.sub predates aarch64-linux-musl and muslsf triplets
if [ -f /usr/share/misc/config.sub ]; then
	cp /usr/share/misc/config.sub "$SRC_DIR/admin/config.sub"
	cp /usr/share/misc/config.guess "$SRC_DIR/admin/config.guess"
fi

cd "$BUILD_DIR"
"$SRC_DIR/configure" \
	--host="$TRIPLET" \
	--prefix=/usr \
	--localstatedir=/srv/var \
	--disable-nls \
	CC="${TRIPLET}-gcc" \
	AR="${TRIPLET}-ar" \
	RANLIB="${TRIPLET}-ranlib" \
	CFLAGS="-Os -fno-pie -ffunction-sections -fdata-sections -fno-asynchronous-unwind-tables -fcommon" \
	LDFLAGS="-no-pie -static -Wl,--gc-sections" \
	ac_cv_path_SORT=sort \
	mitr_cv_sys_proc_mounts=/proc/self/mounts \
	groupname=root

make -j"$(nproc)" AR="${TRIPLET}-ar" RANLIB="${TRIPLET}-ranlib" groupname=root

"${TRIPLET}-strip" --strip-all -R .comment -R .note src/locate src/updatedb
cp src/locate src/updatedb "$DIST_DIR/"
cp "$SRC_DIR/COPYING" "$DIST_DIR/" 2>/dev/null || true

for bin in "$DIST_DIR/locate" "$DIST_DIR/updatedb"; do
	info="$(file "$bin")"
	echo "$info"
	case "$info" in
		*"statically linked"*|*"static-pie linked"*) ;;
		*) echo "ERROR: $bin is not statically linked" >&2; exit 1 ;;
	esac
done
