# Changelog

## 1.3.7

新增自定义颜色（HEX、RGB、HSL 以及 HWB）与姿态功能，并删除所有 `--选项=值` 写法。

### 新增
- `--color` 接受颜色值：`#rrggbb`、`rgb(R, G, B)`、`hsl(H, S%, L%)`、`hwb(H, W%, B%)`，一律写成单独的参数，例如 `--color \#ff8800`
- HEX 强制小写，仅限于六位，不支持 `#RGB`；非法值退 2
- RGB 只支持 0–255 的整数，不支持 `rgb()` 里的百分比与颜色名、`rgba()` 加透明度；非法值退 2 并在 stderr 说明原因
- HSL / HWB 只支持 0-360 的整数，不支持自动归一化；非法值退 2
- 指定颜色即强制开启（等同 `grant` 加自定义颜色），不受 `NO_COLOR`、`TERM=dumb`、管道影响；若写 `--color prohibit` 则关闭，若写 `--color grant` 则沿用已选颜色
- 终端不支持 truecolor 时，自定义颜色映射到最近的 xterm 256 色（在 6×6×6 色立方与 24 级灰阶里取最近）
- `--versit` 上下翻转 180 度，`--revert` 还原，两者不得叠加；默认不翻转

### 变更
- `--canvas N` 取代 `--canvas=N`，与 `--width N`、`--length N` 一致
- 颜色值经 stdin 交给 awk 解析，避免 `awk -v` 解释反斜杠错误
- 帮助、man 页、README 同步新选项与示例

### 移除
- `--color=grant`、`--color=prohibit`、`--length=N`、`--width=N`、`--center=N`、`--canvas=N`；输入一律按未知参数退 2，不给迁移提示
- `--center=N` 不再保留为历史别名，改用 ` --canvas N`

### 测试
- `tests/smoke.sh` 增至 67 项
- 新增默认颜色逐字节不变，指定颜色即强制开启，以及 256 色映射，HSL / HWB 换算，非法值等用例。
- 新增 `--versit` / `--revert` 的用例，可与对齐 / 长度 / 颜色组合，不能用于 `--info` / `--install` / `--uninstall`
- 新增等号写法全部被拒绝、文档只列新写法的用例

## 1.3.6

命令行收紧为只接受全称选项，取消位置参数宽度（不兼容旧写法），并新增 `--length`。

### 新增
- `--length N` / `--length=N`：按输出行数指定大小，由内嵌掩码的宽高比反推宽度，再套用与 `--width` 相同的 24–200 钳制
- `--length` 与 `--width` 互斥；空值、非数字、超长数字一律退 2

### 变更
- `--width` / `--width=N` 成为唯一指定宽度的方式
- `--help` 的用法行去掉 `[宽度]`，尺寸语义段补上长度说明
- 帮助、man 页、README、构建冒烟与源码包自检统一改用全称写法

### 移除
- 短选项 `-V`、`-h`、`-p`、`-c`、`-w` 与别名 `--plain`、`--no-color`；输入一律按未知参数退 2，不给迁移提示
- 位置参数形式的宽度：`bugdroid 92` 现在直接退 2，stderr 提示 `Length or width must be specified.`

### 测试
- `tests/smoke.sh` 增至 57 项
- 新增裸位置参数的报错文案、短选项全部被拒绝、`--help` 与文档只列全称的用例
- 新增 `--length` 反推宽度、`--length=N` 与 `--length N` 等价、长度与宽度互斥、长度非法值的用例

## 1.3.5

修掉一组安装 / 诊断边角，其中 P0 是会误删文件的安全问题。

### 变更
- `--info` 的 `install` 字段改名 `default`，新增 `installed` 行显示 `command -v bugdroid` 的实际路径，找不到则显示 `(未在 PATH 中找到)`；man 页与 README 示例同步

### 修复
- `--canvas=0`（含 `0` / `00`）不再静默回退为终端可用列数：与超上限钳制一样向 stderr 提示「画布 N 列无效，已钳制为 X」，stdout 不受污染
- 安装自检失败不回滚：`mv` 就位后若 `--version` / `--info` 自检失败（例如装到 noexec 目录），先 `rm -f "$dest"` 再报错退出 1，不在 PATH 里留一个跑不起来的文件
- README 前后矛盾：删掉 1.3.2 改语义后残留的「直接用 `--center`（两侧留白，永远不会填满最后一列）」，改为指向「看不出变化」的正确描述；折行风险段只保留省略宽度 / `-w $((COLUMNS-1))`

### 安全
- 修复相对 `--bindir` 误删当前目录：`install_root("./bin")` 返回 `"."`，`cleanup_legacy "."` 于是在 cwd 执行删除，`../bin` 更会伸到父目录
- `install_root` 现在只接受以 `/bin` 结尾的绝对路径，`cleanup_legacy` 另加 `/*` 前置判断作双保险
- 相对 `--bindir` 依旧能安装，但不再清理任何相对根；需要清旧残留时退回默认绝对安装根

### 测试
- `tests/smoke.sh` 增至 50 项
- 新增相对 `--bindir` 不误删 cwd / 父目录、源码树内相对安装不清 `usr/` `share/`、README 旧描述断言、`--canvas=0` 提示、`--info` 字段与 `installed` 路径
- 新增把自检命令替换成 `false` 的变异副本，验证安装回滚的两处路径

## 1.3.4

掩码生成器从 Python + Pillow 换成纯 Rust 标准库。

### 新增
- 生成器自带 PNG 解码：chunk CRC32、zlib 头 / Adler-32、DEFLATE 三种块（stored / fixed / dynamic Huffman）、5 种行滤波（含 Paeth）、1/2/4/8 位深、灰度 / RGB / 调色板 / 灰度+alpha / RGBA、非隔行
- 不支持 16 位与 Adam7 隔行，遇到会明确报错而不是静默画错

### 变更
- 掩码生成器从 Python + Pillow 换成纯 Rust 标准库：删除 `src/gen_mask.py`，新增 `src/gen_mask.rs`，零 crate、零网络、不需要 Cargo，`rustc -O --edition 2021 src/gen_mask.rs -o gen_mask` 即可编译
- 运行时渲染器仍是纯 `sh` + `awk`，只有重新生成掩码时才涉及 Rust
- 采样、左右镜像对称化、2x2 降采样二值化、RLE 与写出前自检（行数、游程范围与顺序、左右对称、非空）逐项对齐旧生成器
- 用整数运算实现 Python `round()` 的 ties-to-even，避免浮点舍入分歧；输出仍是临时文件 + `rename` 原子替换
- `build.sh` 的源码 zip 改带 `gen_mask.rs`，并断言归档里没有任何 `.py`；README、目录结构、`.gitignore` 同步

### 测试
- `tests/smoke.sh` 增至 43 项
- 新增 Rust 生成器编译与参数边界用例（有 `rustc` 时；若同时放了官方 logo 位图，还会重生成掩码并与 `src/mask.rle` 比对）
- 新增源码树 / 源码 zip 无 Python 文件的断言
- 逐字节等价验证：11 种 PNG 变体（RGB / RGBA / L / LA / 调色板，含 1 位调色板、compress_level 0 与 9）与旧 Python + Pillow 生成器输出完全一致；用生成的掩码重新 `build.sh script` 内嵌，`--info` 校验 OK 且可正常渲染

## 1.3.3

补齐三种水平对齐：`--left`、`--center`、`--right`。

### 新增
- 三种水平对齐选项：`--left`、`--center`、`--right`，三者互斥，重复同一个幂等，冲突退 2；对齐选项不能与 `--info` / `--install` / `--uninstall` 连用
- 通用画布参数 `--canvas=N`；`--center=N` 保留为历史别名，单独用时等价于 `--center` 加画布，与 `--right` 连用时只设画布、不覆盖对齐模式

### 变更
- 1.3.2 的布尔 `center` 泛化成 `align`（left / center / right），`resolve_center` 改名 `resolve_align`，新增 `set_align` 统一检查冲突
- 三种对齐都是纯平移，绝不改变 `cols`：`left` pad=0、`center` pad=(c−cols)/2、`right` pad=c−cols；`--left` 与不加任何选项逐字节相同
- 画布上限由「终端列数」改为「终端列数 − 1」，为最后一列预留余量，`--right` 贴到画布右缘时也不会填满终端最后一列而触发折行
- `--help`、man 页、README 重写为「对齐语义」：三者互斥、`--left` 与原样相同、铺满时看不出变化属预期、要留白请自己 `-w N`

### 测试
- `tests/smoke.sh` 增至 41 项
- 新增 `--left` 逐字节一致、`--right` 只平移且精确贴到可用画布右缘、三者互斥与幂等、画布参数不覆盖对齐模式
- 钳制与对称性用例同步到新的画布上限

## 1.3.2

修正 `--center` 的语义：居中只平移，不是缩小。

### 变更
- `--center` 语义修正：居中只平移，不是缩小。尺寸沿用原有宽度语义（自动 = 终端列数 − 1，显式 `-w N` 严格 N 列），`resolve_center` 只算 `pad`
- `bugdroid --center` 与 `bugdroid` 输出逐字节一致：默认自动宽度几乎占满终端，没有可平移空间，这是预期行为而非失效；想看到留白请自己定宽度，如 `bugdroid -w 40 --center`
- 画布默认取终端列数；`--center=N` 超过终端列数时钳制并给 stderr 提示，避免 `pad + cols` 越过最后一列造成折行
- 画布窄于画面时提示「尺寸保持不变」，不平移也不缩小
- `--help`、man 页、README 重写居中说明，明确「尺寸不变」与「要留白请 `-w`」

### 移除
- 1.3.1 里「自动宽度缩到画布 80%」和「宽度与画布对齐奇偶」的逻辑

### 测试
- `tests/smoke.sh` 增至 37 项
- 新增「居中绝不缩小尺寸」（三种终端宽度逐字节比对）与「画布超过终端列数时钳制且不折行」
- 对称性用例改为显式 `-w 24` 组合

## 1.3.1

添加居中显示，并补掉 1.3.0 升级路径上的三个边角。

### 新增
- `--center` / `--center=N`：在每行左侧补 `(画布 - 画面)/2` 个空格，图像本身逐字节不变，只是整块平移。画布默认取终端列数；不带 `-w` 时画面缩到画布 80%（仍限 24–200），带 `-w N` 则严格按 N 列居中
- 居中输出总占宽不超过画布，因此不会填满终端最后一列，顺带规避显式宽度在等宽终端上的行内折行风险
- `run_awk` 增加第 5 个参数 `pad`，渲染与校验仍共用同一个 awk 程序

### 变更
- `--center` 的参数态度与 `--width` 对齐：`--center=`、非数字、超长数字一律退 2；不能与 `--info` / `--install` / `--uninstall` 连用；画布窄于画面时给 stderr 提示、不平移、不污染 stdout
- `--help`、man 页、README 补充居中语义、示例与折行风险说明

### 修复
- 1.2.4 的 man 页真文件漏删：旧 `cleanup_legacy` 只在 `[ -L ]` 时删 `$r/share/man/man1/bugdroid.1`，而 1.2.4 的 `install.sh` 装的是普通文件，升级 / 卸载后会留下孤儿；现在无条件删除这一份（不碰 deb 装的 `.gz`），并把 `share/man/man1`、`share/man`、`share/doc`、`share` 补进空目录收尾
- `--install --bindir=` 空值不再静默回退到默认目录，按参数错误退 2
- `--bindir` 不以 `/bin` 结尾时不再跳过旧版清理：安装根退回默认落点

### 测试
- `tests/smoke.sh` 增至 36 项
- 新增 40 / 60 / 80 / 120 列画布对称性、自动 80% 宽度、显式宽度内容逐字节一致、参数错误、颜色码位置
- 新增上述三个升级清理回归

## 1.3.0

安装改成「一个文件」：`sh bugdroid --install`。同时把项目结构整理了一遍。

### 新增
- 掩码内嵌进主程序，成品是单个 `bugdroid` 文件（约 24 KB）
- `--install` / `--uninstall` / `--bindir DIR`：程序自己复制自己到 PATH 目录（Termux `$PREFIX/bin`，root `/usr/local/bin`，其他 `~/.local/bin`），用 `mv` 原子替换，装完用 `--version` / `--info` 自检
- 掩码损坏的文件拒绝安装；从管道运行会被拒绝（此时 `$0` 是 `sh`，不能把系统的 sh 当成自己复制出去）
- 升级自动清理 1.2.x 残留：1.2.1 的 `$PREFIX/usr` 双层目录、`$PREFIX/bin/bugdroid` 软链、1.2.4 `install.sh` 铺的 `share/bugdroid`
- 退出码 `1`：安装 / 卸载失败

### 变更
- deb 只剩主程序 + man 页（gzip）+ 文档；源码包顶层自带生成好的 `bugdroid`，解压即可安装
- 版本号唯一来源改为根目录 `VERSION`（原先 `control`、脚本、man 页、测试各写一份）
- `src/bugdroid.in`（模板）+ `src/mask.rle` + `build.sh` 生成成品；`control` / man 页改为模板
- `build.sh` 合并了 `make-source.sh`：`./build.sh [script|deb|zip]`
- 渲染器内部：掩码校验与渲染合并成同一个 awk 程序（`mode=check|render`），`--info` 与渲染共用同一套校验，去掉 shell 里重复的 `mask_size` / `mask_rows`；awk 函数不再依赖全局 `a` / `b` / `x0` / `x1`；主流程拆成 `parse_args` / `cmd_*` / `main`
- 渲染输出与 1.2.4 逐字节一致（24–200 列、有色 / 无色均已比对）
- 退出码 `3` 现在只表示内嵌掩码损坏

### 移除
- `mask.rle` 数据文件、数据文件查找、符号链接解析，以及 `install.sh`
- deb 的 `postinst` / `postrm`（它们存在的唯一理由是给 Termux 补软链）
- `pkg/` 下与 `src/`、根目录重复的 `mask.rle`、README、changelog 副本

### 测试
- `tests/smoke.sh` 重写为 29 项：保留全部渲染与完整性用例；安装类用例改测 `--install`（真文件无软链、重装、卸载、Termux 风格 `$PREFIX`、旧版残留清理、管道拒绝、损坏拒绝）
- 新增单文件独立运行、dash / bash / bash --posix 输出一致、成品与模板一致、deb 无维护者脚本、源码包解压后能自己重建成品

## 1.2.4

新增一键安装，去掉手动 `dpkg-deb -x` + `ln -s` 的全部步骤。

### 新增
- `install.sh`：解压源码包后 `sh install.sh` 即可安装，`sh install.sh --uninstall` 即可卸载；也支持指定 deb 路径、HTTP(S) URL 或自动在常见下载目录里找最新 deb
- 安装前自动清理旧版残留：1.2.1 时代 `dpkg-deb -x ... "$PREFIX"` 产生的 `$PREFIX/usr/...` 与 `$PREFIX/bin/bugdroid` 软链
- 安装完成后跑 `--version` / `--info` 冒烟，并要求 `integrity ... OK`；安装器自身留到 `$ROOT/share/doc/bugdroid/install.sh`，方便日后卸载

### 变更
- 采用扁平布局：Termux 装到 `$PREFIX/bin` + `$PREFIX/share`，Debian 系装到 `~/.local/bin` + `~/.local/share`；主程序第一段数据查找 `$bindir/../share/bugdroid/mask.rle` 直接命中，因此不需要软链，也不会再出现 `$PREFIX/usr/usr` 双层目录
- `build.sh` 把 `install.sh` 复制进 deb 的文档目录；`make-source.sh` 把它纳入源码包、规范化权限并加入完整性自检
- README 安装章节改为一键安装优先，旧 `dpkg-deb -x` 方案降级为「仅供排错」，落点表区分四种装法

### 测试
- `tests/smoke.sh` 增到 23 项：覆盖源码模式 / deb 模式 / 自动搜索模式安装、扁平布局与无软链、旧双层 usr 残留清除、一键卸载、源码包含 `install.sh`

## 1.2.3

补掉 1.2.1 起遗留的终端尺寸与参数边界问题。

### 变更
- `term_cols` 统一校验三种尺寸来源，0 / 非数字 / 超长值一律回退 64 列；`--info` 的终端行数同样不再显示 0 行
- 显式宽度的上下界钳制会在 stderr 提示实际取值（`-w 10` → 24、`-w 201` → 200），stdout 不受污染；超长数字先按上界处理，避免 `[ -gt 200 ]` 整数溢出
- 完整性校验增加原始 token 正则，要求严格匹配 `^[0-9]+-[0-9]+$`
- 自动宽度的钳制移到 `-1` 之后，24 列终端得到 24 而不是被钳回后失去预留列
- `--help` 与 README 写明显式宽度填满终端最后一列的折行风险，给出自动铺满或 `-w $((COLUMNS-1))` 的保守用法；`--help` 同步说明钳制提示、空值态度与宽度严格语义

### 修复
- 终端报 0 列时裸跑直接失败：`stty size` 回 `0 0`（adb shell、部分 Termux pty）或 `tput cols` 回 0 时，旧代码先算 `0-1 = -1` 才进数字校验，于是报「宽度必须是数字」退出 2
- `--width=` 与 `-w ''` 静默变成自动宽度：引入「是否显式给过宽度」标志，显式空值按参数错误退 2，与 `-w abc` 一致
- 完整性报错行号偏 1–2 行：旧代码既用 0 基下标、又在内层 `break` 后让外层 `y++` 多走一步，改用专门的 `badrow` 记录后输出 1 基行号
- 畸形游程串如 `-1-5` 会被 `split(s,"-")` 吞成空 / 1 / 5，单靠数值比较可能放过

### 测试
- `tests/smoke.sh` 增到 20 项：伪造 `stty` 覆盖 `0 0` / `0 24`，新增空值、钳制提示与 stdout 纯净、行号、畸形 token、超长数字等回归

## 1.2.2

审查后的健壮性修复与回归自检。

### 新增
- 加载掩码时校验头声明宽高、实际行数与每行游程的范围和顺序，截断或改坏时报错退出 3，不再默默画出半截机器人；`--info` 增加 `integrity` 行，发现行数不符同样以 3 退出
- 生成器 `gen_mask.py`：Pillow 依赖提示、位图 / 包围盒 / 降采样倍率校验、游程与左右对称自检、原子写入，以及 `--logo` / `--out` 参数

### 变更
- `readlink` / `dirname` 去掉 GNU `--` 写法以兼容 Android toybox；`--info` 的数据路径规范化，不再出现 `..`；`px(0, y)` 的无用形参改为 `px(y)`
- `--color=grant` 与 `--color=prohibit` 统一走同一分支；`-c` 补进 `--help` 与 man 页；`Depends` 补 `original-awk` / `busybox-static`
- `build.sh` 改为在临时目录组装包体并统一权限，不再用 `sed -i` 改脏源码树，不再用 GNU 扩展 `du --exclude`；`--root-owner-group` 按 dpkg 能力自动降级；结尾加渲染 + `--info` 冒烟
- 文档：修正 `--info` 示例里残留的 1.1.0、包体大小、工具清单、目录结构，补 Termux 的 awk 安装说明与显式宽度语义

### 修复
- 显式宽度不再偷偷 -1（`-w 24` 现在真的是 24 列），只有自动铺满终端时预留一列
- 无色模式末尾不再多打一个空行；重置码改附在最后一行行尾
- `make-source.sh` 的 `find -o ... -delete` 优先级导致 tmp 漏删，改为临时目录搭树 + 权限规范化 + `zip -X`，并自检归档完整性

### 测试
- 新增 `tests/smoke.sh`：14 项回归，覆盖宽度、颜色、退出码、掩码对称性、文档一致性与构建链

## 1.2.1

修复 Termux 上装不上（`error creating directory './usr': Read-only file system`）。

### 变更
- `postinst` / `postrm` 改为按「文件实际在哪」判断：候选根依次取 `DPKG_ROOT`、Termux 默认前缀、`$PREFIX`，命中 `usr/bin/bugdroid` 才补 / 删 `bin` 软链；不再用 `dirname` 从路径反推安装根（那套办法在 Termux 下会算错一级）
- README 增加 Termux 专用安装步骤：用 `dpkg-deb -x ... "$PREFIX"` 摊开再建软链，并说明可用 `dpkg -i --instdir="$PREFIX"` 走 dpkg 数据库，失败则回退

### 修复
- Termux 上装不上。根因：Termux 的 dpkg 把包内 `./` 解析成 `/`，`./usr` 落在只读的系统根上；桌面 Debian 的 `./` 就是 `/`，所以同一个包在两边行为不同
- 版本号同步修正为 1.2.1

## 1.2.0

合并为单一通用包，不再维护 Debian / Termux 两份 deb。

### 新增
- `postinst`：用 `dpkg-query -L` 反查安装路径，剥掉 `/usr/bin/bugdroid` 得到安装根；非 `/usr` 根（即 Termux 的 `$PREFIX`）时在 `$PREFIX/bin` 补软链，并补一条 `$PREFIX/share/man/man1/bugdroid.1` 相对软链
- `postrm`：`purge` 时清理上述软链，仅删符号链接，不碰真文件

### 变更
- 合并为单一通用包，不再维护 Debian / Termux 两份 deb；包体统一为 `/usr` 布局，只产出一个 `bugdroid_<ver>_all.deb`
- 版本号改为单一来源：只写 `control`，`build.sh` 同步进脚本 `VERSION` 与 man 页

### 移除
- `dist/termux/` 双包产线与 `build.sh` 的第二段打包逻辑

### 修复
- 1.1.1 遗留的版本号不一致（脚本内仍写 1.1.1）

## 1.1.1

修复与健壮性。

### 新增
- 颜色判定补齐 `NO_COLOR` 与 `TERM=dumb` 约定；`--color grant` 可覆盖二者
- `--info` 增加 `invoked` 行显示调用路径

### 变更
- `--info` 在数据文件缺失时改为返回 3（信息仍完整打印）
- 文档补充支持范围矩阵与跨平台约束

### 修复
- 符号链接调用时找不到掩码：`$0` 现在会逐级 `readlink` 解析到真实路径
- `auto` 颜色模式永远判成无色：`color_mode_effective` 在命令替换中运行，函数内的 `[ -t 1 ]` 实际测的是管道，改为在主 shell 先取 `stdout_tty`
- 构建脚本在解包场景下报 `dpkg-deb: control directory has bad permissions 2755`：打包前逐个 `chmod` 规范化目录权限并显式清除 setgid 位

## 1.1.0

CLI 规范化。

### 新增
- `--info`：输出二进制路径、掩码路径与尺寸、shell、awk 实现与版本、安装前缀、终端行列数、生效颜色模式、locale 编码
- `--width=N` 等号形式
- 数据文件查找增加 `~/.local/share/bugdroid/mask.rle` 回退，支持免 root 安装

### 变更
- 颜色控制改为子参数：`--color grant` / `--color prohibit`，另支持 `--color=grant` 写法；非法取值直接报错退出 2，不再静默忽略
- `-p` / `--plain` / `--no-color` 统一映射到 `--color prohibit`
- 统一退出码：0 正常、2 参数错误、3 数据文件缺失
- `--help` 补充退出码与示例

### 修复
- 宽度非数字时报错，而不是回退默认值

## 1.0.0

首个可用版本。

### 新增
- 400×472 游程掩码，由官方 2014 扁平版 logo 逐像素采样生成
- 半块字符渲染，面积平均覆盖率，左右镜像对称化
- 纯 POSIX `sh` + `awk` 实现，无 Python 依赖
- 打包为 `Architecture: all` 的 deb，提供 Debian（`/usr`）与 Termux（`$PREFIX`）两种布局
