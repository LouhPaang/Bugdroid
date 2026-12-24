#!/bin/sh
# bugdroid 回归自检：不写源码树，全部在临时目录里跑。
# 用法：./tests/smoke.sh
# 安装类用例一律用 --bindir 或伪造的 Termux 风格 $PREFIX，绝不碰真实的 /usr/local。
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=$ROOT/bugdroid
MASK=$ROOT/src/mask.rle
VER=$(tr -d ' \n' < "$ROOT/VERSION")
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' 0

pass=0
fail=0
skip=0
ok() { printf 'ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf 'FAIL %s\n' "$1"; fail=$((fail + 1)); }
# 描述变量用不常见的名字：自检函数里常用 a/b/c/d 存退出码，会覆盖 d
# 用例返回 77 表示环境不具备条件而跳过（不算通过）
check() {
	_check_desc=$1; shift
	"$@"; _check_rc=$?
	case $_check_rc in
	0) ok "$_check_desc" ;;
	77) printf 'skip %s\n' "$_check_desc"; skip=$((skip + 1)) ;;
	*) bad "$_check_desc" ;;
	esac
}

nl='
'
ESC=$(printf '\033')

maxw() { awk '{ gsub(/█|▀|▄/, "#"); if (length($0) > m) m = length($0) } END { print m + 0 }'; }

# 伪造 stty：adb shell / 部分 Termux pty 会回 "0 0" 或 "0 24" 这类尺寸。
fake_stty() {
	mkdir -p "$TMP/fakebin"
	printf '#!/bin/sh\necho "%s"\n' "$1" > "$TMP/fakebin/stty"
	chmod 0755 "$TMP/fakebin/stty"
}

# 复制成品并改掉内嵌掩码：$1=输出路径，其余是 awk 程序，可用 n（数据区内行号，头行=0）
mutate() {
	out=$1; shift
	awk -v prog="$*" '
		/^\tcat <<.MASK.$/ { print; inmask = 1; n = -1; next }
		inmask && $0 == "MASK" { inmask = 0 }
		inmask { n++ }
		inmask && n == 3 && prog == "bad3"   { print "999-1000 1-2"; next }
		inmask && n == 3 && prog == "token3" { print "-1-5"; next }
		inmask && n >= 100 && n < 150 && prog == "cut" { next }
		{ print }' "$BIN" > "$out"
}

# 在临时副本里跑构建脚本，不写源码树
build_copy() {
	d=$TMP/buildcopy
	rm -rf "$d" && mkdir -p "$d"
	cp -R "$ROOT/." "$d/"
	rm -rf "$d/dist"
	printf '%s' "$d"
}

# ======================= 渲染行为 =======================

version_ok() {
	[ "$(sh "$BIN" --version)" = "bugdroid $VER" ]
}

info_ok() {
	out=$(sh "$BIN" --info) || return 1
	printf '%s\n' "$out" | grep -q '^bugdroid ' &&
		printf '%s\n' "$out" | grep -q '内嵌 400x472，472 行 .*校验 OK'
}

width_ok() {
	[ "$(sh "$BIN" --width "$1" --color prohibit | maxw)" = "$1" ]
}

plain_ok() {
	o=$(sh "$BIN" --width 30 --color prohibit; printf 'X')
	case $o in *"$ESC"*) return 1 ;; esac
	case $o in *"$nl$nl"X) return 1 ;; esac   # 末尾多打了一个空行
	printf '%s' "$o" | awk '/[ ]$/ { bad = 1 } END { exit bad }'
}

grant_ok() {
	g=$(sh "$BIN" --width 30 --color grant | awk 'END { print NR }')
	p=$(sh "$BIN" --width 30 --color prohibit | awk 'END { print NR }')
	[ "$g" = "$p" ] || return 1
	sh "$BIN" --width 30 --color grant | od -An -tx1 | grep -q '1b'
}

usage_err_ok() {
	sh "$BIN" --color maybe >/dev/null 2>&1; a=$?
	sh "$BIN" --width abc >/dev/null 2>&1; b=$?
	sh "$BIN" --bogus >/dev/null 2>&1; c=$?
	sh "$BIN" --width 40 --bindir "$TMP/x" >/dev/null 2>&1; e=$?   # --bindir 只能配 --install
	[ "$a" = 2 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ "$e" = 2 ]
}

empty_width_ok() {
	sh "$BIN" --width >/dev/null 2>&1; a=$?
	sh "$BIN" --width '' >/dev/null 2>&1; b=$?
	sh "$BIN" --width abc >/dev/null 2>&1; c=$?
	[ "$a" = 2 ] && [ "$b" = 2 ] && [ "$c" = 2 ]
}

clamp_ok() {
	for pair in '10:24' '0:24' '201:200' '99999999999999999999:200'; do
		w=${pair%%:*}; want=${pair##*:}
		sh "$BIN" --width "$w" --color prohibit >"$TMP/clamp.out" 2>"$TMP/clamp.err" || return 1
		grep -q '已钳制' "$TMP/clamp.err" || return 1
		grep -q '已钳制' "$TMP/clamp.out" && return 1
		got=$(maxw < "$TMP/clamp.out")
		[ "$got" = "$want" ] || { printf '  钳制 %s 得到 %s，期望 %s\n' "$w" "$got" "$want"; return 1; }
	done
}

zero_cols_ok() {
	fake_stty '0 0'
	out=$(COLUMNS= PATH="$TMP/fakebin:$PATH" sh "$BIN" --color prohibit) || return 1
	[ -n "$out" ] || return 1
	[ "$(printf '%s\n' "$out" | maxw)" = 63 ]   # 回退 64，再预留一列
}

auto_small_ok() {
	fake_stty '0 24'
	out=$(COLUMNS= PATH="$TMP/fakebin:$PATH" sh "$BIN" --color prohibit) || return 1
	[ "$(printf '%s\n' "$out" | maxw)" = 24 ] || return 1
	fake_stty '0 0'
	COLUMNS= PATH="$TMP/fakebin:$PATH" sh "$BIN" --info 2>/dev/null |
		grep -q 'terminal  : .* 列 x ? 行'
}

shells_ok() { # 不同 shell 输出必须逐字节一致
	ref=$(sh "$BIN" --width 70 --color prohibit | md5sum)
	for s in dash bash; do
		command -v "$s" >/dev/null 2>&1 || continue
		[ "$("$s" "$BIN" --width 70 --color prohibit | md5sum)" = "$ref" ] || { printf '  %s 输出不同\n' "$s"; return 1; }
	done
	command -v bash >/dev/null 2>&1 && { [ "$(bash --posix "$BIN" --width 70 --color prohibit | md5sum)" = "$ref" ] || return 1; }
	return 0
}

# ======================= 掩码与内嵌 =======================

mask_src_ok() { # 源掩码：头 / 行数 / 左右对称
	[ "$(head -1 "$MASK")" = '# bugdroid mask 400x472 (run-length, x0-x1 per run)' ] || return 1
	[ "$(awk 'substr($0,1,1)!="#" {n++} END{print n+0}' "$MASK")" = 472 ] || return 1
	awk 'substr($0,1,1)=="#" {next}
	{
		n=split($0,r," "); s=""
		for(i=n;i>=1;i--){
			split(r[i],ab,"-")
			s=s (s==""?"":" ") sprintf("%d-%d",400-ab[2],400-ab[1])
		}
		if(s!=$0){ print "非对称行 " NR > "/dev/stderr"; bad=1 }
	}
	END{ exit bad }' "$MASK"
}

embedded_ok() { # 成品里内嵌的掩码必须与 src/mask.rle 逐字节一致
	awk '/^\tcat <<.MASK.$/ { on = 1; next } on && $0 == "MASK" { exit } on { print }' "$BIN" |
		cmp -s - "$MASK"
}

fresh_ok() { # 提交的成品必须是模板 + 掩码当前能生成的结果
	d=$(build_copy) && rm -f "$d/bugdroid" && (cd "$d" && ./build.sh script >/dev/null) &&
		cmp -s "$d/bugdroid" "$BIN"
}

corrupt_ok() { # 截断 -> 3，--info 也要 3
	mutate "$TMP/cut.sh" cut
	sh "$TMP/cut.sh" --width 30 >/dev/null 2>&1; a=$?
	sh "$TMP/cut.sh" --info >/dev/null 2>&1; b=$?
	[ "$a" = 3 ] && [ "$b" = 3 ]
}

rownum_ok() { # 报错行号从 1 起：数据区第 3 行 -> "第 3 行"
	mutate "$TMP/bad3.sh" bad3
	sh "$TMP/bad3.sh" --width 30 >/dev/null 2>"$TMP/rownum.err"; a=$?
	[ "$a" = 3 ] && grep -q '第 3 行游程非法' "$TMP/rownum.err"
}

malformed_ok() { # 畸形 token 不能被 split("-") 蒙混过关
	mutate "$TMP/tok3.sh" token3
	sh "$TMP/tok3.sh" --width 30 >/dev/null 2>&1
	[ $? = 3 ]
}

standalone_ok() { # 单文件：孤零零一份，不依赖任何数据文件 / 前缀 / HOME
	rm -rf "$TMP/alone" && mkdir -p "$TMP/alone"
	cp "$BIN" "$TMP/alone/bugdroid"
	(cd "$TMP/alone" && env -i PATH=/usr/bin:/bin HOME=/nonexistent PREFIX=/nonexistent \
		sh ./bugdroid --width 40 --color prohibit) | grep -q '█' &&
	(cd "$TMP/alone" && env -i PATH=/usr/bin:/bin HOME=/nonexistent sh ./bugdroid --info) |
		grep -q '校验 OK'
}

symlink_ok() { # 软链调用不再需要任何解析：照样能跑
	rm -rf "$TMP/lnk" && mkdir -p "$TMP/lnk"
	cp "$BIN" "$TMP/lnk/real" && ln -s real "$TMP/lnk/alias"
	sh "$TMP/lnk/alias" --width 30 --color prohibit | grep -q '█'
}

# ======================= 对齐 =======================
# 把块字符换成 # 后按字节算左右边界；居中的判据是左右空白基本相等。
center_geom() { # 画布宽度 输出文件
	awk -v c="$1" '
	{
		gsub(/█|▀|▄/, "#"); m = length($0); L = 0; R = 0
		for (i = 1; i <= m; i++) { ch = substr($0, i, 1)
			if (ch != " ") { if (L == 0) L = i; R = i } }
		if (L == 0) next
		# 极小宽度下面积平均有半列采样偏差，再叠加 pad 奇偶取整的 1 列，
		# 左右空白差 2 列内都算居中（精确落点另由 align_right_ok 验证）
		d = (L - 1) - (c - R); if (d < 0) d = -d
		if (d > 2) bad = 1
		if (R > c) bad = 1
	}
	END { exit bad }' "$2"
}

center_symmetric_ok() { # 显式 --width 定尺寸，再按可用画布（列数-1）居中
	for c in 40 54 60 80 120; do
		cv=$((c - 1))
		COLUMNS=$c sh "$BIN" --width 24 --center --canvas "$cv" --color prohibit > "$TMP/c.out" || return 1
		center_geom "$cv" "$TMP/c.out" || { printf '  画布 %s 不对称\n' "$cv"; return 1; }
	done
}

center_no_shrink_ok() { # 居中绝不缩小：逐字节等于不居中版本
	for c in 54 60 80; do
		COLUMNS=$c sh "$BIN" --color prohibit > "$TMP/ca.plain" || return 1
		COLUMNS=$c sh "$BIN" --center --color prohibit > "$TMP/ca.out" || return 1
		cmp -s "$TMP/ca.plain" "$TMP/ca.out" || { printf '  %s 列时 --center 改了输出\n' "$c"; return 1; }
		# --canvas N 画布等于终端列数时同样不许动尺寸
		COLUMNS=$c sh "$BIN" --canvas "$c" --color prohibit > "$TMP/ca2.out" || return 1
		cmp -s "$TMP/ca.plain" "$TMP/ca2.out" || return 1
	done
}

center_canvas_clamp_ok() { # 画布超过终端可用列数时钳制，不折行
	COLUMNS=54 sh "$BIN" --center --canvas 999 --color prohibit > "$TMP/ccl.out" 2> "$TMP/ccl.err" || return 1
	grep -q '已钳制为 53' "$TMP/ccl.err" || return 1
	awk '{ gsub(/█|▀|▄/, "#"); if (length($0) > m) m = length($0) } END { exit !(m <= 53) }' "$TMP/ccl.out"
}

center_explicit_ok() { # --width N --center 严格 N 列居中，图像内容与不居中时逐字节相同
	sh "$BIN" --width 40 --color prohibit > "$TMP/ce.plain"
	sh "$BIN" --width 40 --center --canvas 60 --color prohibit > "$TMP/ce.out" || return 1
	center_geom 60 "$TMP/ce.out" || return 1
	# 每行去掉左侧 10 列缩进后，应与不居中版本完全一致
	awk '{ print substr($0, 11) }' "$TMP/ce.out" > "$TMP/ce.strip"
	cmp -s "$TMP/ce.strip" "$TMP/ce.plain"
}

center_err_ok() {
	sh "$BIN" --canvas '' >/dev/null 2>&1; a=$?
	sh "$BIN" --canvas abc >/dev/null 2>&1; b=$?
	sh "$BIN" --center --info >/dev/null 2>&1; c=$?
	sh "$BIN" --canvas 99999999999999999999 >/dev/null 2>&1; d=$?
	[ "$a" = 2 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ "$d" = 2 ] || return 1
	# 画布窄于画面：stderr 提示，stdout 不被污染，pad 归零
	sh "$BIN" --width 40 --center --canvas 30 --color prohibit > "$TMP/cne.out" 2> "$TMP/cne.err" || return 1
	grep -q '无法对齐' "$TMP/cne.err" || return 1
	grep -q '无法对齐' "$TMP/cne.out" && return 1
	[ "$(maxw < "$TMP/cne.out")" = 40 ]
}

center_color_ok() {
	sh "$BIN" --center --canvas 60 --width 40 --color grant > "$TMP/cc.out" || return 1
	head -1 "$TMP/cc.out" | od -An -tx1 | grep -q '1b' || return 1
	tail -1 "$TMP/cc.out" | cat -v | grep -q '\^\[\[0m' || return 1
	[ "$(sh "$BIN" --center --canvas 60 --width 40 --color prohibit | awk 'END { print NR }')" = "$(awk 'END { print NR }' "$TMP/cc.out")" ]
}

align_left_ok() { # --left 就是原来的样子，逐字节一致
	for c in 54 60 80; do
		COLUMNS=$c sh "$BIN" --color prohibit > "$TMP/al.plain" || return 1
		COLUMNS=$c sh "$BIN" --left --color prohibit > "$TMP/al.out" || return 1
		cmp -s "$TMP/al.plain" "$TMP/al.out" || return 1
		# 显式宽度下 --left 也不能偷偷加缩进
		COLUMNS=$c sh "$BIN" --width 40 --color prohibit > "$TMP/al2.plain" || return 1
		COLUMNS=$c sh "$BIN" --width 40 --left --color prohibit > "$TMP/al2.out" || return 1
		cmp -s "$TMP/al2.plain" "$TMP/al2.out" || return 1
	done
}

align_right_ok() { # --right 只平移：去掉缩进后图像逐字节不变，且贴到可用画布右缘
	COLUMNS=54 sh "$BIN" --width 40 --color prohibit > "$TMP/ar.plain" || return 1
	COLUMNS=54 sh "$BIN" --width 40 --right --color prohibit > "$TMP/ar.out" || return 1
	# 可用画布 53，pad = 53-40 = 13
	awk '{ print substr($0, 14) }' "$TMP/ar.out" > "$TMP/ar.strip"
	cmp -s "$TMP/ar.strip" "$TMP/ar.plain" || return 1
	awk '{ gsub(/█|▀|▄/, "#"); n = length($0);
		for (i = 1; i <= n; i++) if (substr($0, i, 1) != " ") { if (i > R) R = i } }
		END { exit !(R == 53) }' "$TMP/ar.out" || return 1   # 恰好贴到 53，不碰最后一列
	# 自动宽度铺满画布时没有平移空间
	COLUMNS=54 sh "$BIN" --color prohibit > "$TMP/ar0.plain"
	COLUMNS=54 sh "$BIN" --right --color prohibit > "$TMP/ar0.out"
	cmp -s "$TMP/ar0.plain" "$TMP/ar0.out"
}

align_conflict_ok() { # 三者互斥，重复同一个幂等；对齐不能配其它动作
	for pair in '--left --center' '--center --right' '--right --left'; do
		sh "$BIN" $pair --color prohibit >/dev/null 2>&1 && return 1
	done
	sh "$BIN" --center --center --color prohibit >/dev/null 2>&1 || return 1
	sh "$BIN" --right --right --color prohibit >/dev/null 2>&1 || return 1
	sh "$BIN" --right --info >/dev/null 2>&1 && return 1
	sh "$BIN" --left --install --bindir "$TMP/nope" >/dev/null 2>&1 && return 1
	return 0
}

align_canvas_ok() { # 画布参数不覆盖对齐模式：--right --canvas=N 仍是居右
	COLUMNS=80 sh "$BIN" --width 40 --right --canvas 60 --color prohibit > "$TMP/ac.out" || return 1
	# 画布 60，pad = 20；去掉缩进与 --width 40 原图一致
	awk '{ print substr($0, 21) }' "$TMP/ac.out" > "$TMP/ac.strip"
	sh "$BIN" --width 40 --color prohibit > "$TMP/ac.plain"
	cmp -s "$TMP/ac.strip" "$TMP/ac.plain" || return 1
	awk '{ gsub(/█|▀|▄/, "#"); n = length($0);
		for (i = 1; i <= n; i++) if (substr($0, i, 1) != " ") { if (i > R) R = i } }
		END { exit !(R == 60) }' "$TMP/ac.out" || return 1
	# 画布参数与动作冲突、空值、非数字
	sh "$BIN" --canvas 60 --info >/dev/null 2>&1 && return 1
	sh "$BIN" --canvas '' >/dev/null 2>&1 && return 1
	sh "$BIN" --canvas >/dev/null 2>&1 && return 1
	sh "$BIN" --right --canvas abc >/dev/null 2>&1 && return 1
	return 0
}

empty_bindir_ok() { # 1.3.0 会静默回退到默认目录
	sh "$BIN" --install --bindir= >/dev/null 2>&1; a=$?
	sh "$BIN" --uninstall --bindir= >/dev/null 2>&1; b=$?
	[ "$a" = 2 ] && [ "$b" = 2 ]
}

custom_root_cleanup_ok() { # --bindir 不以 /bin 结尾时也不能跳过旧残留清理
	P=$TMP/croot/data/data/com.termux/files/usr
	rm -rf "$TMP/croot" && mkdir -p "$P/bin" "$P/usr/share/bugdroid" "$TMP/croot/mybin"
	: > "$P/usr/share/bugdroid/mask.rle"
	PREFIX=$P sh "$BIN" --install --bindir "$TMP/croot/mybin" >/dev/null 2>&1 || return 1
	[ ! -e "$P/usr/share/bugdroid" ] || { echo '  自定义目录时旧残留没清'; return 1; }
	[ -x "$TMP/croot/mybin/bugdroid" ]
}

# ======================= 1.3.5 回归 =======================

relative_bindir_safe_ok() { # P0：相对 --bindir 绝不能删 cwd / 父目录的同名路径
	d=$TMP/rel; rm -rf "$d" && mkdir -p "$d/bin" "$d/usr/share/bugdroid" "$d/share/man/man1"
	: > "$d/usr/share/bugdroid/mask.rle"
	: > "$d/share/man/man1/bugdroid.1"
	: > "$d/别人的文件"
	(cd "$d" && sh "$BIN" --install --bindir ./bin >/dev/null 2>&1) || return 1
	[ -f "$d/usr/share/bugdroid/mask.rle" ] || { echo '  ./bin 删掉了 usr 下的文件'; return 1; }
	[ -f "$d/share/man/man1/bugdroid.1" ] || { echo '  ./bin 删掉了 man 页'; return 1; }
	[ -f "$d/别人的文件" ] && [ -x "$d/bin/bugdroid" ] || return 1
	# ../bin 更不能把手伸到父目录
	p=$TMP/rel2; rm -rf "$p" && mkdir -p "$p/sub" "$p/share/man/man1"
	: > "$p/share/man/man1/bugdroid.1"
	(cd "$p/sub" && sh "$BIN" --install --bindir ../bin >/dev/null 2>&1) || return 1
	[ -f "$p/share/man/man1/bugdroid.1" ] || { echo '  ../bin 删掉了父目录的文件'; return 1; }
	[ -x "$p/bin/bugdroid" ]
}

relative_in_srctree_ok() { # P0：在源码树里用相对 --bindir，usr/ share/ 不能被清
	d=$(build_copy) || return 1
	mkdir -p "$d/usr/share/bugdroid" "$d/share/man/man1" "$d/bin"
	: > "$d/usr/share/bugdroid/mask.rle"
	: > "$d/share/man/man1/bugdroid.1"
	(cd "$d" && sh ./bugdroid --install --bindir ./bin >/dev/null 2>&1) || return 1
	[ -f "$d/usr/share/bugdroid/mask.rle" ] && [ -f "$d/share/man/man1/bugdroid.1" ]
}

readme_center_ok() { # P1：README 不残留 1.3.2 之前的「--center 两侧留白」旧描述与已删的等号写法
	grep -q '两侧留白，永远不会填满最后一列' "$ROOT/README.md" && return 1
	grep -q -e '--canvas=' -e '--center=N' "$ROOT/README.md" && { echo '  README 仍出现已删除的等号写法'; return 1; }
	# README 精简后不再展开居中语义，但位置选项本身不能丢
	for k in '--center' '--right' '--left'; do
		grep -qF -- "$k" "$ROOT/README.md" || { printf '  README 缺少 %s\n' "$k"; return 1; }
	done
	return 0
}

canvas_zero_ok() { # P2：0 / 00 画布要提示，不静默回退
	for c in 0 00; do
		COLUMNS=54 sh "$BIN" --canvas $c --color prohibit > "$TMP/cz.out" 2> "$TMP/cz.err" || return 1
		grep -q '画布 .* 列无效，已钳制为 53' "$TMP/cz.err" || return 1
		grep -q '已钳制' "$TMP/cz.out" && return 1
		[ "$(maxw < "$TMP/cz.out")" = 53 ] || return 1
	done
}

info_fields_ok() { # P2：字段名是 default，另有 installed 指向实际路径
	out=$(sh "$BIN" --info) || return 1
	printf '%s\n' "$out" | grep -q '^  default   : ' || return 1
	printf '%s\n' "$out" | grep -q '^  installed : ' || return 1
	printf '%s\n' "$out" | grep -q '^  install   : ' && return 1
	d=$TMP/ii/bin; rm -rf "$TMP/ii" && mkdir -p "$d"
	sh "$BIN" --install --bindir "$d" >/dev/null 2>&1 || return 1
	PATH="$d:$PATH" sh "$BIN" --info | grep -q "^  installed : $d/bugdroid$" || return 1
}

install_verify_rollback_ok() { # P3：自检失败必须删掉刚就位的 dest
	rm -rf "$TMP/rb" && mkdir -p "$TMP/rb/bin"
	# 只把自检命令替换成 false，保留后面的 rm -f "$dest" 回滚
	sed 's|"$dest" --version 2>/dev/null|false|' "$BIN" > "$TMP/rb/v1.sh"
	sed 's|"$dest" --info >/dev/null 2>&1|false|' "$BIN" > "$TMP/rb/v2.sh"
	for s in v1 v2; do
		rm -f "$TMP/rb/bin/bugdroid"
		sh "$TMP/rb/$s.sh" --install --bindir "$TMP/rb/bin" \
			>/dev/null 2> "$TMP/rb/$s.err"; a=$?
		[ "$a" = 1 ] || { printf '  %s 退出码 %s 不是 1\n' "$s" "$a"; return 1; }
		[ ! -e "$TMP/rb/bin/bugdroid" ] || { printf '  %s 留下了 dest\n' "$s"; return 1; }
		grep -q '装完' "$TMP/rb/$s.err" || return 1
	done
}

# ======================= 1.3.6 回归 =======================

positional_rejected_ok() { # 裸位置参数必须报指定文案
	sh "$BIN" 92 > "$TMP/pr.out" 2> "$TMP/pr.err"; a=$?
	[ "$a" = 2 ] || return 1
	grep -q 'Length or width must be specified.' "$TMP/pr.err" || return 1
	[ ! -s "$TMP/pr.out" ] || return 1
	sh "$BIN" foo >/dev/null 2>&1; b=$?
	[ "$b" = 2 ]
}

short_opts_removed_ok() { # 短选项与别名一律退 2，不给迁移提示
	for o in -V -h -p --plain --no-color -c -w; do
		sh "$BIN" "$o" >/dev/null 2> "$TMP/so.err"; a=$?
		[ "$a" = 2 ] || { printf '  %s 没被拒绝\n' "$o"; return 1; }
		grep -Eq '已移除|请改用|deprecated' "$TMP/so.err" && return 1
	done
	sh "$BIN" --version >/dev/null && sh "$BIN" --help >/dev/null
}

usage_full_names_ok() { # --help 只列全称选项
	u=$(sh "$BIN" --help) || return 1
	printf '%s\n' "$u" | grep -q -- '--width N' || return 1
	printf '%s\n' "$u" | grep -q -- '--length N' || return 1
	printf '%s\n' "$u" | grep -Eq '^  (-V|-h|-p|-c|-w)' && return 1
	return 0
}

docs_full_names_ok() { # README 与 man 页不留短选项写法
	grep -q '^bugdroid 92' "$ROOT/README.md" && return 1
	grep -q -- '-w ' "$ROOT/README.md" && return 1
	grep -q -- 'bugdroid -w' "$ROOT/README.md" && return 1
	for pat in '\-w ' '\-p ' '\-V ' '\-h ' '\-c ' '\-\-plain' '\-\-no\-color'; do
		grep -Fq "$pat" "$ROOT/src/bugdroid.1.in" && return 1
	done
	grep -q -- '--length' "$ROOT/README.md" || return 1
	grep -Fq '\-\-length' "$ROOT/src/bugdroid.1.in" || return 1
	return 0
}

length_ok() { # --length 按原图比例反推宽度，与 --width 逐字节一致
	for n in 20 30 40 60; do
		sh "$BIN" --length "$n" --color prohibit > "$TMP/len.out" || return 1
		w=$(maxw < "$TMP/len.out")
		sh "$BIN" --width "$w" --color prohibit > "$TMP/len.plain" || return 1
		cmp -s "$TMP/len.out" "$TMP/len.plain" || { printf '  --length %s 与 --width %s 不一致\n' "$n" "$w"; return 1; }
		grep -q '█' "$TMP/len.out" || return 1
		r=$(awk 'END { print NR }' "$TMP/len.out")
		[ "$r" -le "$n" ] && [ "$r" -ge "$((n - 3))" ] ||
			{ printf '  --length %s 输出 %s 行\n' "$n" "$r"; return 1; }
	done
	w1=$(sh "$BIN" --length 20 --color prohibit | maxw)
	w2=$(sh "$BIN" --length 40 --color prohibit | maxw)
	[ "$w2" -gt "$w1" ]
}

length_conflict_ok() { # --length 与 --width 互斥
	sh "$BIN" --length 20 --width 40 >/dev/null 2>&1 && return 1
	sh "$BIN" --length 20 --width 40 --color prohibit >/dev/null 2>&1 && return 1
	return 0
}

length_invalid_ok() { # 空值 / 缺参数 / 非数字 / 超长都退 2
	sh "$BIN" --length '' >/dev/null 2>&1; a=$?
	sh "$BIN" --length '' --width 40 >/dev/null 2>&1; b=$?
	sh "$BIN" --length >/dev/null 2>&1; c=$?
	sh "$BIN" --length abc >/dev/null 2>&1; d=$?
	sh "$BIN" --length 99999999999999999999 >/dev/null 2>&1; e=$?
	[ "$a" = 2 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ "$d" = 2 ] && [ "$e" = 2 ]
}

# ======================= 颜色 / 翻转 / 等号写法 =======================

# 取输出第一行里的颜色转义序列（可见化）
first_esc() { head -1 | cat -v | sed -n 's/^\(\^\[\[[0-9;]*m\).*/\1/p'; }

color_forms_ok() { # 四种写法（及函数名大小写 / 空白变体）必须得到同一个颜色；hex 只认全小写
	ref=$(COLORTERM=truecolor sh "$BIN" --width 30 --color '#ff8800' | md5sum)
	for v in 'rgb(255, 136, 0)' 'rgb(255,136,0)' 'RGB( 255 , 136 , 0 )' \
		'hsl(32, 100%, 50%)' 'HSL(32,100%,50%)' 'hwb(32, 0%, 0%)' 'HWB(32,0%,0%)'; do
		got=$(COLORTERM=truecolor sh "$BIN" --width 30 --color "$v" | md5sum)
		[ "$got" = "$ref" ] || { printf '  %s 与 #ff8800 不同\n' "$v"; return 1; }
	done
	[ "$(COLORTERM=truecolor sh "$BIN" --width 30 --color '#ff8800' | first_esc)" = '^[[38;2;255;136;0m' ]
	# 大写 / 混用十六进制一律退 2，且 stderr 明确讲全小写
	for v in '#FF8800' '#Ff8800' '#ff880A'; do
		COLORTERM=truecolor sh "$BIN" --width 30 --color "$v" > "$TMP/cf.out" 2> "$TMP/cf.err"; rc=$?
		[ "$rc" = 2 ] && [ ! -s "$TMP/cf.out" ] && grep -q '全小写' "$TMP/cf.err" ||
			{ printf '  %s 未按大写十六进制拒绝\n' "$v"; return 1; }
	done
}

color_default_ok() { # 不指定颜色时与旧版逐字节相同：truecolor 164;198;57，256 色号 149
	[ "$(COLORTERM=truecolor sh "$BIN" --width 30 --color grant | first_esc)" = '^[[38;2;164;198;57m' ] || return 1
	[ "$(COLORTERM= sh "$BIN" --width 30 --color grant | first_esc)" = '^[[38;5;149m' ] || return 1
	# 同一个绿色按 256 色算法映射，也必须落在 149
	[ "$(COLORTERM= sh "$BIN" --width 30 --color 'rgb(164,198,57)' | first_esc)" = '^[[38;5;149m' ]
}

color_256_ok() { # 无 truecolor 时映射到最近的 xterm 256 色
	for pair in '#ff8800:208' '#000000:16' '#ffffff:231' '#808080:244' '#ff0000:196' '#0000ff:21'; do
		v=${pair%%:*}; want=${pair##*:}
		got=$(COLORTERM= sh "$BIN" --width 30 --color "$v" | first_esc)
		[ "$got" = "^[[38;5;${want}m" ] || { printf '  %s 得到 %s，期望 %s\n' "$v" "$got" "$want"; return 1; }
	done
}

color_math_ok() { # HSL / HWB 换算与边角
	for pair in 'hsl(0, 0%, 50%):128;128;128' 'hsl(120, 100%, 50%):0;255;0' 'hsl(240, 100%, 50%):0;0;255' \
		'hwb(120, 0%, 0%):0;255;0' 'hwb(0, 0%, 100%):0;0;0' 'hwb(0, 100%, 0%):255;255;255' \
		'hwb(32, 100%, 100%):128;128;128' 'hwb(32, 50%, 50%):128;128;128'; do
		v=${pair%:*}; want=${pair##*:}
		got=$(COLORTERM=truecolor sh "$BIN" --width 30 --color "$v" | first_esc)
		[ "$got" = "^[[38;2;${want}m" ] || { printf '  %s 得到 %s，期望 %s\n' "$v" "$got" "$want"; return 1; }
	done
	# 色相边界：0 与 360 合法且等价；超出范围一律退 2，不做折回
	[ "$(COLORTERM=truecolor sh "$BIN" --width 30 --color 'hsl(360, 100%, 50%)' | first_esc)" = '^[[38;2;255;0;0m' ] || return 1
	for v in 'hsl(361, 100%, 50%)' 'hsl(721, 100%, 50%)' \
		'hsl(-1, 100%, 50%)' 'hsl(-328, 100%, 50%)' 'hwb(392, 0%, 0%)' 'hwb(-328, 0%, 0%)'; do
		COLORTERM=truecolor sh "$BIN" --width 30 --color "$v" > "$TMP/cm.out" 2> "$TMP/cm.err"; rc=$?
		[ "$rc" = 2 ] && [ ! -s "$TMP/cm.out" ] && grep -q '不做自动折回' "$TMP/cm.err" ||
			{ printf '  %s 未拒绝或没讲清原因\n' "$v"; return 1; }
	done
	# HSL / HWB 的每个数值参数都只收整数，带小数点一律退 2
	for v in 'hsl(32.5, 100%, 50%)' 'hsl(32., 100%, 50%)' 'hsl(.5, 100%, 50%)' \
		'hsl(360.0, 100%, 50%)' 'hsl(360.1, 100%, 50%)' 'hsl(32, 100.5%, 50%)' \
		'hsl(32, 100%, 50.5%)' 'hsl(32, 100%, .5%)' 'hwb(32.5, 0%, 0%)' \
		'hwb(32, 0.5%, 0%)' 'hwb(32, 0%, 0.5%)'; do
		COLORTERM=truecolor sh "$BIN" --width 30 --color "$v" > "$TMP/cm.out" 2> "$TMP/cm.err"; rc=$?
		[ "$rc" = 2 ] && [ ! -s "$TMP/cm.out" ] && grep -q '不带小数点' "$TMP/cm.err" ||
			{ printf '  %s 未按小数点拒绝\n' "$v"; return 1; }
	done
}

color_implies_grant_ok() { # 指定颜色即强制开启；mode 以后者为准；颜色在 grant 之后保留
	[ -z "$(sh "$BIN" --width 24 | first_esc)" ] || return 1            # 管道里默认无色
	[ -n "$(sh "$BIN" --width 24 --color '#ff8800' | first_esc)" ] || return 1
	[ -n "$(NO_COLOR=1 TERM=dumb sh "$BIN" --width 24 --color '#ff8800' | first_esc)" ] || return 1
	[ -z "$(sh "$BIN" --width 24 --color '#ff8800' --color prohibit | first_esc)" ] || return 1
	[ -n "$(sh "$BIN" --width 24 --color prohibit --color '#ff8800' | first_esc)" ] || return 1
	[ "$(COLORTERM=truecolor sh "$BIN" --width 24 --color '#ff8800' --color grant | first_esc)" = '^[[38;2;255;136;0m' ]
}

color_invalid_ok() { # 一切非法颜色：退 2、stdout 为空、stderr 有说明
	n=0
	while IFS= read -r v; do
		sh "$BIN" --width 24 --color "$v" > "$TMP/ci.out" 2> "$TMP/ci.err"; rc=$?
		[ "$rc" = 2 ] && [ ! -s "$TMP/ci.out" ] && [ -s "$TMP/ci.err" ] ||
			{ printf '  「%s」rc=%s\n' "$v" "$rc"; return 1; }
		n=$((n + 1))
	done <<'EOF'
#fff
#ff88000
#gg8800
#ff88
#FF8800
#Ff8800
#ff880A
ff8800
\#ff8800
rgb(255,136)
rgb(255,136,0,1)
rgb(256,0,0)
rgb(-1,0,0)
rgb(1.5,0,0)
rgb(100%,0%,0%)
rgb(1 2 3)
rgb(1,2,3
rgba(255,136,0,0.5)
hsla(32,100%,50%,1)
hwba(32,0%,0%,1)
hsl(32,100,50%)
hsl(32,101%,50%)
hsl(32,-1%,50%)
hsl(32deg,100%,50%)
hsl(abc,100%,50%)
hsl(392,100%,50%)
hsl(360.1,100%,50%)
hsl(32.0,100%,50.0%)
hsl(32,100%,50.5%)
hsl(-328,100%,50%)
hwb(32.5,0%,0%)
hwb(392,0%,0%)
hwb(-328,0%,0%)
hwb(32,0%)
hwb(32,60%,x%)
lab(1,2,3)
orange
red

EOF
	[ "$n" -ge 25 ] || return 1
	# 缺参数：--color 后面什么都没有
	sh "$BIN" --color >/dev/null 2>&1; [ $? = 2 ]
}

equals_removed_ok() { # 已删除的等号写法：退 2、按未知参数处理、stdout 为空
	for a in --color=grant --color=prohibit '--color=#ff8800' --length=20 --width=40 --center=60 --canvas=60; do
		sh "$BIN" "$a" > "$TMP/eq.out" 2> "$TMP/eq.err"; rc=$?
		[ "$rc" = 2 ] && [ ! -s "$TMP/eq.out" ] && grep -q '未知参数' "$TMP/eq.err" ||
			{ printf '  %s rc=%s\n' "$a" "$rc"; return 1; }
	done
}

canvas_alone_ok() { # 单独 --canvas N 就够：与「居中 + 画布」输出一致，不必再加 --center
	sh "$BIN" --width 40 --canvas 60 --color prohibit > "$TMP/ca.a" || return 1
	sh "$BIN" --width 40 --center --canvas 60 --color prohibit > "$TMP/ca.b" || return 1
	cmp -s "$TMP/ca.a" "$TMP/ca.b" || return 1
	center_geom 60 "$TMP/ca.a" || return 1
	# 与显式对齐组合时以显式的为准：--right 把 40 列画面推到 60 列画布右缘（左侧补 20 列）
	sh "$BIN" --width 40 --color prohibit > "$TMP/ca.plain40"
	sh "$BIN" --width 40 --right --canvas 60 --color prohibit | awk '{ print substr($0, 21) }' | cmp -s - "$TMP/ca.plain40"
}

flip_ok() { # 翻转 = 行倒序，且半块字符上下互换（掩码左右对称，等于旋转 180 度）
	for w in 24 37 60 120; do
		sh "$BIN" --width "$w" --color prohibit > "$TMP/fl.n" || return 1
		sh "$BIN" --width "$w" --versit --color prohibit > "$TMP/fl.f" || return 1
		sed 's/▀/X/g; s/▄/▀/g; s/X/▄/g' "$TMP/fl.n" | awk '{ a[NR] = $0 } END { for (i = NR; i >= 1; i--) print a[i] }' > "$TMP/fl.e"
		cmp -s "$TMP/fl.f" "$TMP/fl.e" || { printf '  --width %s 翻转结果不对\n' "$w"; return 1; }
		cmp -s "$TMP/fl.f" "$TMP/fl.n" && return 1                       # 确实变了
	done
	# 翻两次等于没翻：把翻转结果再按同样规则倒回去，必须等于原图
	sed 's/▀/X/g; s/▄/▀/g; s/X/▄/g' "$TMP/fl.f" | awk '{ a[NR] = $0 } END { for (i = NR; i >= 1; i--) print a[i] }' | cmp -s - "$TMP/fl.n"
}

flip_options_ok() { # 默认不翻转；--versit / --revert 互斥不可叠加；只能用于渲染；可与其他选项组合
	plain=$(sh "$BIN" --width 40 --color prohibit | md5sum)
	flipped=$(sh "$BIN" --width 40 --versit --color prohibit | md5sum)
	[ "$plain" != "$flipped" ] || return 1
	[ "$(sh "$BIN" --width 40 --revert --color prohibit | md5sum)" = "$plain" ] || return 1
	# 两种叠加顺序一律退 2，stdout 不受污染
	for pair in '--versit --revert' '--revert --versit'; do
		sh "$BIN" --width 40 $pair --color prohibit > "$TMP/fo.mix" 2> "$TMP/fo.mixerr"; rc=$?
		[ "$rc" = 2 ] && [ ! -s "$TMP/fo.mix" ] && grep -q '翻转选项冲突' "$TMP/fo.mixerr" ||
			{ printf '  %s 未拒绝\n' "$pair"; return 1; }
	done
	# 重复同一个仍幂等
	[ "$(sh "$BIN" --width 40 --versit --versit --color prohibit | md5sum)" = "$flipped" ] || return 1
	[ "$(sh "$BIN" --width 40 --revert --revert --color prohibit | md5sum)" = "$plain" ] || return 1
	sh "$BIN" --versit --info >/dev/null 2>&1; a=$?
	sh "$BIN" --revert --install --bindir "$TMP/fo" >/dev/null 2>&1; b=$?
	sh "$BIN" --versit --uninstall --bindir "$TMP/fo" >/dev/null 2>&1; c=$?
	[ "$a" = 2 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ ! -e "$TMP/fo" ] || return 1
	# 与对齐组合：翻转只动垂直方向，平移量不变
	sh "$BIN" --width 40 --versit --color prohibit > "$TMP/fo.a"
	sh "$BIN" --width 40 --versit --center --canvas 60 --color prohibit > "$TMP/fo.b" || return 1
	awk '{ print substr($0, 11) }' "$TMP/fo.b" | cmp -s - "$TMP/fo.a" || return 1
	# 与长度、颜色组合
	sh "$BIN" --length 20 --versit --color '#ff8800' | grep -q '█\|▀\|▄' || return 1
	[ "$(sh "$BIN" --length 20 --versit --color prohibit | awk 'END { print NR }')" = "$(sh "$BIN" --length 20 --color prohibit | awk 'END { print NR }')" ]
}

docs_color_flip_ok() { # --help / man / README 都要讲到新选项，--help 不出现等号写法
	h=$(sh "$BIN" --help)
	for k in '--versit' '--revert' '\#ff8800' 'HEX' 'grant' 'prohibit' 'rgb(' 'hsl(' 'hwb('; do
		printf '%s\n' "$h" | grep -qF -- "$k" || { printf '  --help 缺少 %s\n' "$k"; return 1; }
	done
	printf '%s\n' "$h" | grep -q -e '--[a-z]*=' && { echo '  --help 仍出现等号写法'; return 1; }
	# --help 精简掉画布说明后，画布语义仍由 man 页负责
	grep -qF -- '\-\-canvas' "$ROOT/src/bugdroid.1.in" || { echo '  man 缺少 --canvas'; return 1; }
	for f in "$ROOT/README.md" "$ROOT/src/bugdroid.1.in"; do
		for k in 'versit' 'revert' 'hwb' 'hsl' 'rgb'; do
			grep -q -- "$k" "$f" || { printf '  %s 缺少 %s\n' "$f" "$k"; return 1; }
		done
	done
	grep -q -e '--canvas=\|--center=[0-9N]\|--length=[0-9N]' "$ROOT/README.md" && { echo '  README 仍出现已删除的等号写法'; return 1; }
	grep -q '以后者为准' "$ROOT/README.md" "$ROOT/CHANGELOG.md" && { echo '  文档仍写着以后者为准'; return 1; }
	grep -q 'one wins' "$ROOT/src/bugdroid.1.in" && { echo '  man 仍写着后来者生效'; return 1; }
	grep -q -e '超出 360 自动折回' -e '色相（度，超出 360' "$ROOT/README.md" "$ROOT/CHANGELOG.md" && { echo '  文档仍写着色相自动折回'; return 1; }
	grep -q 'wraps at 360' "$ROOT/src/bugdroid.1.in" && { echo '  man 仍写着 wraps at 360'; return 1; }
	for f in "$ROOT/README.md" "$ROOT/CHANGELOG.md" "$ROOT/src/bugdroid.1.in"; do
		grep -q -e 'hsl(32\.0' -e 'hsl(32\.5' -e 'hsl(\.5' "$f" && { printf '  %s 仍出现小数色相示例\n' "$f"; return 1; }
	done
	return 0
}

hex_docs_ok() { # 十六进制一律小写、不加引号；文档只把大写码放在「不支持」语境里
	h=$(sh "$BIN" --help)
	printf '%s\n' "$h" | grep -qF -- '\#ff8800' || { echo '  --help 缺少小写 \#ff8800 示例'; return 1; }
	printf '%s\n' "$h" | grep -q '"#' && { echo '  --help 出现加引号的十六进制'; return 1; }
	grep -qF -- '\#ff8800' "$ROOT/README.md" || { echo '  README 缺少小写 \#ff8800 示例'; return 1; }
	grep -qF -- '\e#rrggbb' "$ROOT/src/bugdroid.1.in" || { echo '  man 缺少 \e#rrggbb'; return 1; }
	for f in "$ROOT/README.md" "$ROOT/src/bugdroid.1.in" "$ROOT/CHANGELOG.md"; do
		grep -q '"#[0-9A-Fa-fR]' "$f" && { printf '  %s 出现加引号的十六进制\n' "$f"; return 1; }
		grep -qF -- '#RRGGBB' "$f" && { printf '  %s 出现大写占位符 #RRGGBB\n' "$f"; return 1; }
		# `#RGB` 只准作为被否定的简写出现，不能当作合法写法列出
		grep -qF -- '#RGB' "$f" && {
			grep -F -- '#RGB' "$f" | grep -q '不支持' || { printf '  %s 把 #RGB 列为合法写法\n' "$f"; return 1; }
		}
	done
	# README 与 CHANGELOG 必须明确写出强制小写
	for f in "$ROOT/README.md" "$ROOT/CHANGELOG.md"; do
		grep -qF -- 'HEX 强制小写' "$f" || { printf '  %s 缺少 HEX 强制小写说明\n' "$f"; return 1; }
	done
	out=$(sh "$BIN" --color 2>&1); rc=$?
	[ "$rc" = 2 ] && printf '%s' "$out" | grep -qF '\#rrggbb' || { echo '  缺参数提示没讲 \#rrggbb'; return 1; }
	return 0
}

# ======================= 安装 =======================

install_bindir_ok() {
	rm -rf "$TMP/ib" && mkdir -p "$TMP/ib"
	out=$(HOME="$TMP/home" sh "$BIN" --install --bindir "$TMP/ib/bin" 2>&1) || { printf '  %s\n' "$out"; return 1; }
	[ -x "$TMP/ib/bin/bugdroid" ] && [ ! -L "$TMP/ib/bin/bugdroid" ] || return 1
	cmp -s "$BIN" "$TMP/ib/bin/bugdroid" || return 1
	printf '%s\n' "$out" | grep -q "bugdroid $VER" || return 1
	printf '%s\n' "$out" | grep -q 'export PATH=' || return 1       # 不在 PATH 里要提示
	[ "$(ls -A "$TMP/ib/bin")" = bugdroid ] || return 1              # 没留临时文件
	# 再装一次（覆盖）必须成功，且结果不变
	HOME="$TMP/home" sh "$BIN" --install --bindir "$TMP/ib/bin" >/dev/null 2>&1 || return 1
	cmp -s "$BIN" "$TMP/ib/bin/bugdroid" || return 1
	# 装下去的那份脱离源文件也能跑
	(cd / && env -i PATH=/usr/bin:/bin HOME=/nonexistent "$TMP/ib/bin/bugdroid" --width 30 --color prohibit) | grep -q '█' || return 1
	# 目录已在 PATH 里就不再提示
	PATH="$TMP/ib/bin:$PATH" sh "$BIN" --install --bindir "$TMP/ib/bin" 2>&1 | grep -q 'export PATH=' && return 1
	sh "$BIN" --uninstall --bindir "$TMP/ib/bin" >/dev/null 2>&1 || return 1
	[ ! -e "$TMP/ib/bin/bugdroid" ]
}

install_termux_ok() { # Termux 风格 $PREFIX：默认落点 + 清 1.2.1 双层 usr + 清 1.2.4 的 share + 替换旧软链
	P=$TMP/data/data/com.termux/files/usr
	rm -rf "$TMP/data" && mkdir -p "$P/bin" "$P/usr/bin" "$P/usr/share/bugdroid" \
		"$P/usr/share/doc/bugdroid" "$P/usr/share/man/man1" "$P/share/bugdroid" \
		"$P/share/doc/bugdroid" "$P/share/man/man1"
	# 复刻 1.2.1：双层 usr + $PREFIX/bin 软链；以及 1.2.4 install.sh 的 share 布局
	printf '#!/bin/sh\necho old\n' > "$P/usr/bin/bugdroid"; chmod 0755 "$P/usr/bin/bugdroid"
	: > "$P/usr/share/bugdroid/mask.rle"; : > "$P/usr/share/doc/bugdroid/README.md"
	: > "$P/usr/share/man/man1/bugdroid.1"
	: > "$P/share/bugdroid/mask.rle"; : > "$P/share/doc/bugdroid/install.sh"
	: > "$P/share/man/man1/bugdroid.1"          # 1.2.4 装的是真文件，不是软链
	: > "$P/share/man/man1/keep.1"              # 别人的 man 页不能动
	ln -s "$P/usr/bin/bugdroid" "$P/bin/bugdroid"
	: > "$P/bin/keep-me"
	# --info 要报出默认落点
	PREFIX=$P HOME="$TMP/home" sh "$BIN" --info | grep -q "default   : $P/bin" || return 1
	PREFIX=$P HOME="$TMP/home" sh "$BIN" --install >/dev/null 2>&1 || return 1
	[ -f "$P/bin/bugdroid" ] && [ ! -L "$P/bin/bugdroid" ] || { echo '  bin/bugdroid 仍是软链'; return 1; }
	[ ! -e "$P/usr" ] || { echo '  双层 usr 没清掉'; return 1; }
	[ ! -e "$P/share/bugdroid" ] && [ ! -e "$P/share/doc/bugdroid" ] || { echo '  share 残留'; return 1; }
	[ ! -e "$P/share/man/man1/bugdroid.1" ] || { echo '  1.2.4 man 页真文件没清'; return 1; }
	[ -e "$P/share/man/man1/keep.1" ] || return 1                   # 别人的 man 页不能动
	[ -e "$P/bin/keep-me" ] || return 1                              # 别人的文件不能动
	[ "$(sh "$P/bin/bugdroid" --version)" = "bugdroid $VER" ] || return 1
	PREFIX=$P HOME="$TMP/home" sh "$BIN" --uninstall >/dev/null 2>&1 || return 1
	[ ! -e "$P/bin/bugdroid" ] && [ -e "$P/bin/keep-me" ]
}

install_by_name_ok() { # 像用户那样：脚本在 PATH 里，直接敲 bugdroid --install（shebang 执行）
	rm -rf "$TMP/byname" && mkdir -p "$TMP/byname/src" "$TMP/byname/cwd"
	cp "$BIN" "$TMP/byname/src/bugdroid"
	(cd "$TMP/byname/cwd" && PATH="$TMP/byname/src:$PATH" HOME="$TMP/home" \
		bugdroid --install --bindir "$TMP/byname/out" >/dev/null 2>&1) || return 1
	cmp -s "$BIN" "$TMP/byname/out/bugdroid"
}

install_pipe_refused_ok() { # 从管道装必须拒绝，且绝不能把系统的 sh 当成自己复制出去
	rm -rf "$TMP/pipe" && mkdir -p "$TMP/pipe/cwd"
	(cd "$TMP/pipe/cwd" && cat "$BIN" | HOME="$TMP/home" sh -s -- --install --bindir "$TMP/pipe/out" >/dev/null 2>"$TMP/pipe.err"); a=$?
	[ "$a" = 1 ] && [ ! -e "$TMP/pipe/out/bugdroid" ] && grep -q '保存成文件' "$TMP/pipe.err"
}

install_unwritable_ok() { # 目标不可写：干净地报错退出 1（root 下无法制造不可写，跳过）
	[ "$(id -u)" != 0 ] || return 77
	mkdir -p "$TMP/ro" && chmod 0555 "$TMP/ro"
	sh "$BIN" --install --bindir "$TMP/ro/bin" >/dev/null 2>&1; a=$?
	chmod 0755 "$TMP/ro"
	[ "$a" = 1 ]
}

install_corrupt_refused_ok() { # 损坏的脚本不能被装进系统
	mutate "$TMP/cut2.sh" cut
	rm -rf "$TMP/ic" && mkdir -p "$TMP/ic"
	sh "$TMP/cut2.sh" --install --bindir "$TMP/ic/bin" >/dev/null 2>&1; a=$?
	[ "$a" = 1 ] && [ ! -e "$TMP/ic/bin/bugdroid" ]
}

# ======================= 掩码生成器 =======================

no_python_ok() { # 源码树里不应再有任何 Python 文件
	[ -f "$ROOT/src/gen_mask.rs" ] || return 1
	find "$ROOT" -name '*.py' -print | grep -q . && return 1
	return 0
}

gen_mask_rust_ok() { # 有 rustc 时：零依赖编译、参数边界，有官方图则重生成比对
	command -v rustc >/dev/null 2>&1 || return 77
	rustc --edition 2021 -O -C strip=symbols "$ROOT/src/gen_mask.rs" \
		-o "$TMP/gen_mask" 2> "$TMP/gm.err" || { cat "$TMP/gm.err" >&2; return 1; }
	"$TMP/gen_mask" --help | grep -q '官方 logo 位图' || return 1
	"$TMP/gen_mask" --bogus >/dev/null 2>&1; a=$?
	"$TMP/gen_mask" --logo >/dev/null 2>&1; b=$?
	"$TMP/gen_mask" --logo="$TMP/nonexistent.png" --out="$TMP/nope.rle" >/dev/null 2>&1; c=$?
	[ "$a" = 2 ] && [ "$b" = 2 ] && [ "$c" = 1 ] || return 1
	[ ! -e "$TMP/nope.rle" ] || return 1
	# 放了官方 logo 位图时，重生成的掩码必须与提交的逐字节一致
	if [ -f "$ROOT/src/android-logo.png" ]; then
		"$TMP/gen_mask" --logo "$ROOT/src/android-logo.png" --out "$TMP/gm.rle" >/dev/null || return 1
		cmp -s "$TMP/gm.rle" "$MASK" || return 1
	fi
	return 0
}

# ======================= 构建产物 =======================

# 更新日志格式：概述 + 固定类别顺序 + 一条一行，不用粗体；最新版本须等于 VERSION
changelog_ok() {
	f=$ROOT/CHANGELOG.md
	[ "$(sed -n 's/^## //p' "$f" | head -1)" = "$VER" ] || { printf '  最新版本不是 %s\n' "$VER"; return 1; }
	out=$(awk '
	BEGIN { split("新增 变更 移除 修复 安全 测试", c, " "); for (i = 1; i <= 6; i++) rank[c[i]] = i }
	NR == 1 { if ($0 !~ /^# /) print "第 1 行必须是一级标题"; next }
	/^$/ { next }
	/^## / {
		if (ver != "" && !sum) print ver " 缺一句话概述"
		if ($0 !~ /^## [0-9]+\.[0-9]+\.[0-9]+$/) print NR ": 版本标题格式"
		ver = $0; sum = 0; last = 0; next
	}
	/^### / { k = substr($0, 5); if (!(k in rank) || rank[k] <= last) print NR ": 类别 " k " 未知或顺序不对"; last = rank[k]; next }
	/^- / { if ($0 ~ /\*\*/) print NR ": 条目含粗体"; next }
	ver == "" { next }
	last == 0 && !sum { sum = 1; next }
	{ print NR ": 非条目行: " $0 }
	END { if (ver != "" && !sum) print ver " 缺一句话概述" }' "$f")
	[ -z "$out" ] || { printf '%s\n' "$out" | sed 's/^/  /'; return 1; }
}

deb_ok() {
	command -v dpkg-deb >/dev/null 2>&1 || return 77
	d=$(build_copy) || return 1
	(cd "$d" && ./build.sh deb >/dev/null 2>&1) || return 1
	deb=$d/dist/bugdroid_${VER}_all.deb
	[ -f "$deb" ] || return 1
	[ "$(dpkg-deb -f "$deb" Version)" = "$VER" ] || return 1
	list=$(dpkg-deb -c "$deb") || return 1
	printf '%s\n' "$list" | grep -q ' ./usr/bin/bugdroid$' || return 1
	printf '%s\n' "$list" | grep -q 'usr/share/man/man1/bugdroid.1.gz' || return 1
	printf '%s\n' "$list" | grep -q 'usr/share/doc/bugdroid/copyright' || return 1
	printf '%s\n' "$list" | grep -q 'usr/share/bugdroid' && return 1     # 没有独立数据文件
	printf '%s\n' "$list" | grep -q 'install.sh' && return 1             # 没有安装脚本
	# 没有任何维护者脚本
	dpkg-deb -I "$deb" | grep -Eq '(postinst|postrm|preinst|prerm)' && return 1
	mkdir -p "$d/x" && dpkg-deb -x "$deb" "$d/x" || return 1
	cmp -s "$d/x/usr/bin/bugdroid" "$BIN" || return 1
	gzip -dc "$d/x/usr/share/man/man1/bugdroid.1.gz" | grep -q "bugdroid $VER" || return 1
	sh "$d/x/usr/bin/bugdroid" --info | grep -q '校验 OK'
}

zip_ok() {
	command -v zip >/dev/null 2>&1 || return 77
	d=$(build_copy) || return 1
	(cd "$d" && ./build.sh zip >/dev/null 2>&1) || return 1
	z=$d/dist/bugdroid-${VER}-src.zip
	unzip -t "$z" >/dev/null || return 1
	rm -rf "$d/unz" && mkdir -p "$d/unz" && unzip -q "$z" -d "$d/unz" || return 1
	u=$d/unz/bugdroid-$VER
	# 源码包解压即用：成品就在里面，装一次就行
	[ -x "$u/bugdroid" ] || return 1
	[ -f "$u/src/gen_mask.rs" ] || return 1
	unzip -Z1 "$z" | grep -q '\.py$' && return 1
	HOME="$TMP/home" sh "$u/bugdroid" --install --bindir "$d/zout" >/dev/null 2>&1 || return 1
	[ "$("$d/zout/bugdroid" --version)" = "bugdroid $VER" ] || return 1
	# 解压出来的源码包要能自己重新构建出一模一样的成品
	cp "$u/bugdroid" "$d/orig-bugdroid" && rm "$u/bugdroid" &&
		(cd "$u" && ./build.sh script >/dev/null 2>&1) && cmp -s "$u/bugdroid" "$d/orig-bugdroid"
}

check '版本号：VERSION 与 --version 一致' version_ok
check '--info 完整且内嵌掩码校验 OK' info_ok
check '--width 24 严格 24 列' 'width_ok' 24
check '--width 60 严格 60 列' 'width_ok' 60
check '--width 200 严格 200 列' 'width_ok' 200
check '无色输出无 ESC / 无多余空行 / 无行尾空格' plain_ok
check '--color grant 不多出一行且带颜色码' grant_ok
check '非法参数退出 2（含 --bindir 单用）' usage_err_ok
check '--width 空值 / 缺参数 / 非数字按参数错误退 2' empty_width_ok
check '上下界钳制给 stderr 提示且不污染 stdout' clamp_ok
check '终端报 0 列时回退 64 列' zero_cols_ok
check '小终端自动宽度与 0 行诊断' auto_small_ok
check 'dash / bash / bash --posix 输出逐字节一致' shells_ok
check '源掩码：头 / 472 行 / 左右对称' mask_src_ok
check '成品内嵌掩码与 src/mask.rle 一致' embedded_ok
check '提交的成品与当前模板构建结果一致' fresh_ok
check '内嵌掩码被截断退出 3（含 --info）' corrupt_ok
check '完整性报错行号从 1 起' rownum_ok
check '畸形游程 token 被拒绝' malformed_ok
check '单文件：脱离一切外部文件、空环境也能跑' standalone_ok
check '经软链调用照样能跑' symlink_ok
check '居中：40/54/60/80/120 列画布左右对称且不越界' center_symmetric_ok
check '居中绝不缩小尺寸：逐字节等于不居中版本' center_no_shrink_ok
check '居中：画布超过终端列数时钳制且不折行' center_canvas_clamp_ok
check '居中：--width N 严格 N 列且图像内容不变' center_explicit_ok
check '居中：空值/非数字/超长/画布过窄都按参数错误处理' center_err_ok
check '居中：--color grant 的 ESC 与重置码位置不变' center_color_ok
check '对齐：--left 与原来的样子逐字节一致' align_left_ok
check '对齐：--right 只平移且贴到可用画布右缘' align_right_ok
check '对齐：三者互斥、重复幂等、不能配其它动作' align_conflict_ok
check '对齐：画布参数不覆盖对齐模式' align_canvas_ok
check '--bindir= 空值按参数错误退 2' empty_bindir_ok
check '自定义 --bindir 不以 /bin 结尾仍清旧残留' custom_root_cleanup_ok
check 'P0 相对 --bindir 不误删 cwd / 父目录' relative_bindir_safe_ok
check 'P0 源码树内相对 --bindir 不清 usr/ share/' relative_in_srctree_ok
check 'P1 README 无「--center 两侧留白」旧描述' readme_center_ok
check 'P2 --canvas=0 / 00 给提示不静默回退' canvas_zero_ok
check 'P2 --info 用 default 字段并报 installed' info_fields_ok
check 'P3 安装自检失败回滚，不留坏 dest' install_verify_rollback_ok
check '四种颜色写法得到同一个颜色，hex 强制全小写' color_forms_ok
check '默认颜色不变：truecolor 164;198;57 / 256 色 149' color_default_ok
check '无 truecolor 时映射到最近的 256 色' color_256_ok
check 'HSL / HWB 换算与白黑归一，色相超范围与小数点一律退 2' color_math_ok
check '指定颜色即强制开启，mode 以后者为准' color_implies_grant_ok
check '非法颜色一律退 2（含 #rgb / 大写 hex / alpha / 百分比 / 颜色名 / 反斜杠）' color_invalid_ok
check '已删除的等号写法全部退 2 按未知参数处理' equals_removed_ok
check '单独 --canvas N 即可（等同居中 + 画布，无需再加 --center）' canvas_alone_ok
check '--versit 上下翻转 = 行倒序 + 半块互换' flip_ok
check '--versit / --revert 互斥不可叠加，只能用于渲染，可与其他选项组合' flip_options_ok
check '--help / man / README 覆盖新选项且不再出现等号写法' docs_color_flip_ok
check '十六进制一律小写不加引号，文档不把大写码列为合法写法' hex_docs_ok
check '裸位置参数报 Length or width must be specified.' positional_rejected_ok
check '短选项与别名全数拒绝，不给迁移提示' short_opts_removed_ok
check '--help 只列全称选项' usage_full_names_ok
check 'README 与 man 页不留短选项写法' docs_full_names_ok
check '--length 按原图比例反推宽度' length_ok
check '--length 与 --width 互斥' length_conflict_ok
check '--length 空值/缺参数/非数字/超长退 2' length_invalid_ok
check '--install --bindir：真文件、自检、可重装、可卸载' install_bindir_ok
check '--install Termux 默认落点 + 清 1.2.x 残留 + 卸载' install_termux_ok
check '--install 经 PATH 直接调用（shebang）' install_by_name_ok
check '--install 从管道运行被拒绝，不会复制系统 sh' install_pipe_refused_ok
check '--install 目标不可写时干净报错' install_unwritable_ok
check '损坏的脚本拒绝安装' install_corrupt_refused_ok
check '源码树无 Python 文件，改带 Rust 生成器' no_python_ok
check 'Rust 生成器零依赖编译、参数边界、有图则重生成比对' gen_mask_rust_ok
check 'CHANGELOG 格式统一（概述 / 固定类别 / 一条一行）' changelog_ok
check 'deb：仅 bin + man + doc，无维护者脚本，内容一致' deb_ok
check '源码 zip：解压即装，且能自己重建成品' zip_ok

printf '\n%s: %d passed, %d failed' "$(basename "$0")" "$pass" "$fail"
[ "$skip" = 0 ] || printf ', %d skipped' "$skip"
printf '\n'
[ "$fail" = 0 ]
