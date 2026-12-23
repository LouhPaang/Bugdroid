#!/bin/sh
# 构建：把 src/bugdroid.in + src/mask.rle 合成单文件 ./bugdroid，再按需打 deb / 源码 zip。
#
#   ./build.sh            script + deb + zip
#   ./build.sh script     只生成 ./bugdroid（只需要 POSIX 工具，Termux 也能跑）
#   ./build.sh deb        生成 dist/bugdroid_<ver>_all.deb（需要 dpkg-deb）
#   ./build.sh zip        生成 dist/bugdroid-<ver>-src.zip（需要 zip）
#
# 版本号只写在 VERSION 一个文件里。
set -eu
cd "$(dirname "$0")"
ROOT=$(pwd)

VER=$(tr -d ' \n' < VERSION)
case $VER in '' | *[!0-9.]*) echo "VERSION 内容无效: '$VER'" >&2; exit 1 ;; esac

targets=${*:-script deb zip}
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/bugdroid-build.XXXXXX") || exit 1
trap 'rm -rf "$STAGE"' 0

need() { command -v "$1" >/dev/null 2>&1 || { echo "需要 $1" >&2; exit 1; }; }

# 逐个 chmod，不用 `chmod a b` 或 `-exec ... {} +`：某些 FUSE / 网络文件系统
# 对多参数 chmod 会静默失败，导致 setgid 位残留，dpkg-deb 会报 bad permissions。
normalize() { # dir  所有目录 0755、文件 0644，可执行位由调用方随后设置
	find "$1" -type d | while IFS= read -r d; do chmod 0755 "$d"; chmod g-s "$d" 2>/dev/null || true; done
	find "$1" -type f | while IFS= read -r f; do chmod 0644 "$f"; done
}

# ---------- script：模板 + 掩码 -> 单文件 ----------
build_script() { # 输出路径
	[ "$(awk 'END { print NR }' src/mask.rle)" -gt 100 ] || { echo "src/mask.rle 异常" >&2; exit 1; }
	sed "s/@VERSION@/$VER/g" src/bugdroid.in |
		awk -v mask=src/mask.rle '
			$0 == "@MASK@" { while ((getline l < mask) > 0) print l; close(mask); next }
			{ print }' > "$1"
	chmod 0755 "$1"
	# 构建冒烟：语法、渲染、内嵌掩码校验
	sh -n "$1"
	sh "$1" --width 40 --color prohibit > /dev/null
	sh "$1" --info > /dev/null
}

do_script() {
	build_script "$STAGE/bugdroid"
	# 内容没变就不动文件，避免无谓的时间戳变化
	if [ -f bugdroid ] && cmp -s "$STAGE/bugdroid" bugdroid; then
		echo "bugdroid 已是最新 ($VER)"
	else
		cp "$STAGE/bugdroid" bugdroid && chmod 0755 bugdroid
		echo "built: bugdroid ($VER, $(wc -c < bugdroid | tr -d ' ') bytes)"
	fi
}

# ---------- deb：只有 3 样东西，没有任何维护者脚本 ----------
do_deb() {
	need dpkg-deb
	do_script
	P=$STAGE/pkg
	mkdir -p "$P/DEBIAN" "$P/usr/bin" "$P/usr/share/man/man1" "$P/usr/share/doc/bugdroid"
	cp bugdroid "$P/usr/bin/bugdroid"
	sed "s/@VERSION@/$VER/g" src/bugdroid.1.in | gzip -9n > "$P/usr/share/man/man1/bugdroid.1.gz"
	cp README.md LICENSE.md NOTICE.md TRADEMARKS.md "$P/usr/share/doc/bugdroid/"
	cp src/copyright "$P/usr/share/doc/bugdroid/copyright"
	gzip -9nc CHANGELOG.md > "$P/usr/share/doc/bugdroid/changelog.gz"
	normalize "$P"
	chmod 0755 "$P/usr/bin/bugdroid"
	# du --exclude 是 GNU 扩展；usr/ 之外没有别的，直接量它
	size=$(du -sk "$P/usr" | cut -f1)
	sed -e "s/@VERSION@/$VER/" -e "s/@SIZE@/$size/" src/control.in > "$P/DEBIAN/control"
	chmod 0644 "$P/DEBIAN/control"
	# --root-owner-group 需要 dpkg 1.19+；老版本（含部分 Termux 移植）会拒绝该选项
	opts='-Zgzip'
	if dpkg-deb --help 2>&1 | grep -q 'root-owner-group'; then opts='--root-owner-group -Zgzip'; fi
	mkdir -p dist
	# shellcheck disable=SC2086
	dpkg-deb $opts --build "$P" "dist/bugdroid_${VER}_all.deb" > /dev/null
	echo "built: dist/bugdroid_${VER}_all.deb"
}

# ---------- zip：源码包，已带生成好的 ./bugdroid，解压即可 sh bugdroid --install ----------
do_zip() {
	need zip
	do_script
	NAME=bugdroid-$VER
	T=$STAGE/$NAME
	mkdir -p "$T/src" "$T/tests"
	cp README.md LICENSE.md CHANGELOG.md VERSION .gitignore build.sh bugdroid \
		NOTICE.md TRADEMARKS.md "$T/"
	cp src/bugdroid.in src/bugdroid.1.in src/control.in src/copyright src/mask.rle src/gen_mask.rs "$T/src/"
	cp tests/smoke.sh "$T/tests/"
	# zip 会保存 Unix 权限位；统一后再打，避免把开发机的 777 / setgid 带进发布包
	normalize "$T"
	for f in build.sh bugdroid tests/smoke.sh; do chmod 0755 "$T/$f"; done
	mkdir -p dist
	rm -f "dist/$NAME-src.zip"
	# -X：不写入 uid/gid 与额外时间戳字段
	(cd "$STAGE" && zip -qrX "$ROOT/dist/$NAME-src.zip" "$NAME")
	# 自检：归档可读，必需文件齐全，官方位图未混入
	unzip -t "dist/$NAME-src.zip" > /dev/null
	for f in bugdroid build.sh VERSION LICENSE.md NOTICE.md TRADEMARKS.md \
		src/bugdroid.in src/mask.rle src/gen_mask.rs src/copyright tests/smoke.sh; do
		unzip -Z1 "dist/$NAME-src.zip" | grep -qx "$NAME/$f" || { echo "源码包缺少 $f" >&2; exit 1; }
	done
	if unzip -Z1 "dist/$NAME-src.zip" | grep -q '\.py$'; then
		echo "源码包混入了 Python 文件" >&2; exit 1
	fi
	if unzip -Z1 "dist/$NAME-src.zip" | grep -q 'android-logo.png'; then
		echo "源码包混入了不应分发的位图" >&2; exit 1
	fi
	echo "built: dist/$NAME-src.zip"
}

for t in $targets; do
	case $t in
	script) do_script ;;
	deb) do_deb ;;
	zip) do_zip ;;
	*) echo "未知目标 '$t'（script | deb | zip）" >&2; exit 2 ;;
	esac
done
