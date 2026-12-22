# bugdroid

> **这是一个非官方的粉丝项目。** 与 Google LLC、Open Handset Alliance、Android Open Source
> Project 均无关联，未获其赞助、认可或背书。详见 [NOTICE](NOTICE) 与
> [TRADEMARKS.md](TRADEMARKS.md)。

把 Android™ 小绿人（Bugdroid）画进任何终端。**不是手敲的字符画**：掩码由 2014
扁平版机器人形象位图逐像素采样而来，比例与真机形象一致。

Android 是 Google LLC 的商标；机器人形象依 Creative Commons 3.0 Attribution
授权使用，归属声明见 [NOTICE](NOTICE)。

```
                   █                       █
                   ▀█▄                   ▄█▀
                     ▀█▄▄▄▄▄███████▄▄▄▄▄█▀
                   ▄▄█████████████████████▄▄
                 ▄███████████████████████████▄
               ▄█████▀▀▀▀█████████████▀▀▀▀█████▄
             ▄███████    █████████████    ███████▄
             █████████████████████████████████████
            ███████████████████████████████████████
            ███████████████████████████████████████

   ▄▄▄      ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄      ▄▄▄
 ▄██████    ███████████████████████████████████████    ██████▄
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
█████████   ███████████████████████████████████████   █████████
▀████████   ███████████████████████████████████████   ████████▀
 ▀█████▀    ███████████████████████████████████████    ▀█████▀
            ███████████████████████████████████████
            ███████████████████████████████████████
            ███████████████████████████████████████
            ▀█████████████████████████████████████▀
              ▀▀▀▀▀████████▀▀▀▀▀▀▀▀▀▀▀▀████████▀▀▀▀▀
                   ████████         ████████
                   ████████         ████████
                   ████████         ████████
                   ████████         ████████
                   ████████         ████████
                    ███████         ███████
                    ▀▀███▀▀         ▀▀███▀▀
```

## 安装

**只有一个文件：`bugdroid`。** 掩码就内嵌在里面，没有数据文件、没有软链、没有别的安装脚本。

```sh
sh bugdroid --install
```

就这一行。它会把自己复制到 PATH 目录并自检：

| 环境 | 装到哪 |
|---|---|
| Termux | `$PREFIX/bin/bugdroid`（本来就在 `PATH`） |
| root | `/usr/local/bin/bugdroid` |
| 普通用户 | `~/.local/bin/bugdroid`（不在 `PATH` 时会告诉你要加的那一行） |

想装到别处：`sh bugdroid --install --bindir ~/bin`。

卸载：

```sh
bugdroid --uninstall        # 或 sh bugdroid --uninstall
```

拿到文件的方式不限：源码包解压后顶层就是 `bugdroid`；单独下载这一个文件也行
（`curl -fLO <地址>/bugdroid`）。注意要**先存成文件再 `sh bugdroid --install`**，
不支持 `curl … | sh`（脚本得有个文件才能复制自己，检测到管道会直接拒绝）。

**从 1.2.x 升级**：直接再跑一次 `sh bugdroid --install`。它会清掉旧版留下的
`$PREFIX/usr` 双层目录、`share/bugdroid`、`share/man/man1/bugdroid.1` 和软链，
不用先手动卸。

### Debian / Ubuntu / Kali（想走包管理器）

```sh
sudo apt install ./bugdroid_<版本>_all.deb
```

deb 里只有主程序、man 页和文档，没有任何 `postinst` / `postrm`。Termux 请用上面的
`sh bugdroid --install`，不要对它用 `dpkg -i`（Termux 的 dpkg 会把 `./usr` 当成只读的 `/usr`）。

### 不想安装

```sh
sh bugdroid            # 直接跑，一个文件就够
```

## 特性

- 纯 POSIX `sh` + `awk`，**不依赖 Python**，Termux、Debian、Ubuntu、Android toybox 通吃。
  构建期重新生成掩码的 `src/gen_mask.rs` 也已改为纯 Rust 标准库单文件，零 crate、零网络。
- 单文件，约 27 KB；另有 `Architecture: all` 的 deb 可选。
- `--left` / `--center` / `--right` 三种水平对齐：只平移、绝不缩小，尺寸由你用 `-w N` 决定。
- 渲染前校验内嵌掩码：头声明的宽高、实际行数、每行游程的范围与顺序。
  文件被截断或改坏时报错退出 3，安装也会拒绝，而不是默默画出半截机器人。
- 半块字符（`▀ ▄ █`）配合 1:2 字符格，像素保持正方形，横向不变形。
- 覆盖率按面积积分，边缘平滑；左右镜像对称化，消除位图抗锯齿的单边偏差。
- 颜色三档：`auto` / `grant` / `prohibit`；`auto` 遵循 `NO_COLOR`、`TERM=dumb`、
  非终端三种约定，`COLORTERM` 支持 truecolor 时用 24 位，否则 256 色。

## 用法

```sh
bugdroid                     # 铺满当前终端（24–200 列自动钳制）
bugdroid 92                  # 指定宽度
bugdroid -w 56               # 选项形式
bugdroid --width=120         # 等号形式
bugdroid --left              # 居左（与不加选项相同）
bugdroid --center            # 居中平移（尺寸不变）
bugdroid --right             # 居右平移（尺寸不变）
bugdroid -w 40 --center      # 自己定 40 列宽，再居中
bugdroid --center=60         # 指定 60 列画布（也可写 --canvas=60）
bugdroid --color prohibit    # 强制无色（管道、日志、截图）
bugdroid --color grant       # 强制上色（即使输出被重定向）
bugdroid -c                  # -c 等同 --color grant
bugdroid --info              # 运行环境信息
bugdroid --version
bugdroid --help
```

| 选项 | 说明 |
|---|---|
| `-w, --width N`、`--width=N` | 字符宽度，24–200，越界钳制并在 stderr 提示 |
| `--left` | 居左，与不加选项逐字节相同 |
| `--center` | 水平居中，只平移、尺寸不变 |
| `--right` | 水平居右，只平移、尺寸不变 |
| `--center=N`、`--canvas=N` | 指定画布宽度（上限为终端列数−1），三者通用 |
| `--color grant`、`--color=grant`、`-c` | 强制开启颜色 |
| `--color prohibit`、`--color=prohibit` | 强制关闭颜色 |
| `-p, --plain`、`--no-color` | 等同 `--color prohibit` |
| `--install`、`--uninstall` | 安装 / 卸载自己（见上） |
| `--bindir DIR` | 与上面两项连用，指定目录 |
| `--info` | 版本、默认安装目录、掩码校验、shell、awk、终端、locale |
| `-V, --version` | 版本 |
| `-h, --help` | 帮助 |

宽度语义：

- 显式指定 `N` 就严格渲染 `N` 列，不再偷偷 `-1`；只有自动铺满终端时预留一列。
- `24`–`200` 之外的显式值会钳制到边界，并在 **stderr** 给一行提示（stdout 仍是
  干净的图形，可放心接管道）；自动宽度的钳制是设计行为，不提示。
- `--width=`、`-w ''` 这类显式空值按参数错误退 2，不会静默回退成自动宽度。
- 终端尺寸来源（`COLUMNS` / `stty size` / `tput cols`）若给出 `0`、非数字或
  超大值，一律回退 64 列再预留一列。`adb shell` 与部分 Termux pty 会回 `0 0`，
  裸跑 `bugdroid` 不会因此失败。
- **折行风险**：`-w 92` 在 92 列终端上正好填满最后一列，部分终端实现会触发
  行内折行。保守做法是省略宽度让它自动铺满，或自己写 `-w $((COLUMNS-1))`。
  对齐选项本身不会让画面变小，单独 `--center` 并没有「两侧留白」效果（见下）。

对齐语义：

- **`--left` / `--center` / `--right` 都只做水平平移，绝不改变画面宽度。** 尺寸
  完全沿用原有语义：自动宽度 = 终端列数 − 1，显式 `-w N` 严格 `N` 列。图像逐字节不变，
  只是整块挪位。三者互斥，重复同一个无害；不能与 `--info` / `--install` / `--uninstall` 连用。
- `--left` 与不加任何选项逐字节相同，就是原来的样子。
- 画布默认取终端列数 **− 1**（为最后一列预留，避免 `--right` 贴边时折行）；
  `--center=N` / `--canvas=N` 指定画布，超过上限会钳制并给 stderr 提示。
  缩进量分别是 `left=0`、`center=(画布−画面)/2`、`right=画布−画面`，
  总占宽不超过画布。`--center=N` 是历史写法，单独用时等价于 `--center` 加画布；
  `--canvas=N` 只设画布、不改变已选的对齐模式。
- 因为默认自动宽度已经占满画布，单独跑 `bugdroid --center` 或 `--right` **看不出变化**
  （输出与不居中逐字节相同）—— 这是对的，不是失效。要看到留白，自己定宽度：
  `bugdroid -w 40 --center` / `bugdroid -w 40 --right`（40 列小人挪到 54 列终端中间 / 右侧）。
- 画布窄于画面时只给一行 stderr 提示、不平移、也不缩小；`--center=` / `--canvas=`、
  非数字、超长数字一律退 2。`--canvas=0` / `00` 属无效画布，会钳制到可用列数
  并给 stderr 提示，不静默回退。

退出码：`0` 正常，`1` 安装/卸载失败，`2` 参数错误，`3` 内嵌掩码损坏
（`--info` 也遵守：异常时照样打印全部信息，但以 3 退出，方便脚本判断文件是否完整）。

`--info` 示例：

```
bugdroid 1.3.6
  binary    : /home/me/.local/bin/bugdroid
  default   : /home/me/.local/bin
  installed : /home/me/.local/bin/bugdroid
  mask      : 内嵌 400x472，472 行 1279 段游程，校验 OK
  shell     : dash
  awk       : GNU Awk 5.1.0
  terminal  : 92 列 x 40 行, 颜色 truecolor
  locale    : zh_CN.UTF-8 (UTF-8 OK)
```

## 支持范围

| 环境 | 状态 | 说明 |
|---|---|---|
| Termux (Android, aarch64) | 已验证 | `sh bugdroid --install` 装进 `$PREFIX/bin` |
| Debian / Ubuntu / Kali | 已验证 | dash + gawk 与 dash + mawk 两种组合 |
| 其他 Linux 发行版 | 预期可用 | 任意 POSIX sh + awk 即可 |
| Android `adb shell` | 预期可用 | 需要 toybox `awk`（Android 12+ 多数具备） |
| macOS | 未验证 | BSD awk 与 BSD 工具链理论上可行，未实测 |
| Windows 原生终端 | 不支持 | 需 WSL / MSYS2 / Cygwin 之类的 POSIX 层 |

运行时只用 `sh` 内建与 `awk`、`stty`/`tput`、`head`/`sed`/`cut` 这类基础工具；
`--install` 另外用到 `cp`/`mv`/`chmod`/`mkdir`。

## 比例（量自原图，按包围盒归一化）

| 项目 | 数值 |
|---|---|
| 臂展 : 总高 | 0.847 |
| 头宽 / 总宽 | 0.63 |
| 头高 / 头宽 | 0.40（扁圆顶，不是半圆） |
| 眼径 / 总宽 | 0.062 |
| 双眼中心 | ±0.133 |
| 颈缝 / 总高 | 0.0265 |
| 腿宽 / 总宽 | 0.14 |

## 构建

```sh
./tests/smoke.sh          # 回归自检，不写源码树（安装类用例只写临时目录）
./build.sh                # 生成 ./bugdroid、dist/*.deb、dist/*-src.zip
./build.sh script         # 只生成 ./bugdroid（仅需 POSIX 工具，Termux 也行）
```

版本号只写在 `VERSION` 一个文件里。`./bugdroid` 是**生成物**：由 `src/bugdroid.in`
（程序模板）和 `src/mask.rle`（掩码）合成，并随源码一起提交，这样解压源码包就能直接
`sh bugdroid --install`。改程序请改 `src/bugdroid.in`，再 `./build.sh script`；
测试会校验提交的 `bugdroid` 与当前模板一致。

掩码由 **`src/gen_mask.rs`** 从 `src/android-logo.png` 重新采样生成（该图不随仓库分发，
请自行放置绿色 Android 机器人形象位图，并遵守 [NOTICE](NOTICE) 的署名行）。
生成器是**纯 Rust 标准库单文件、零依赖、零网络**，不需要 Cargo，也不需要 Python：

```sh
rustc -O -C strip=symbols --edition 2021 src/gen_mask.rs -o /tmp/gen_mask
/tmp/gen_mask --logo src/android-logo.png --out src/mask.rle
./build.sh script                      # 重新内嵌
```

自带 PNG 解码（CRC32 / zlib DEFLATE / 5 种行滤波 / 1·2·4·8 位深、
灰度·RGB·调色板·灰度+alpha·RGBA、非隔行）与 Adler-32 校验；
生成器会校验位图尺寸、包围盒、降采样倍率与左右对称，写出前再自检一次游程，
并用临时文件 + `rename` 原子替换。默认参数就是上面两条路径，也可写
`--logo=X` / `--out=X`。参数错误退 2，IO / 解码 / 自检失败退 1。

**输出与原先的 Python + Pillow 生成器逐字节一致**：用 11 种 PNG 变体
（RGB / RGBA / L / LA / 调色板，含 1 位调色板、compress_level 0 与 9）
对照过，掩码内容完全相同。运行时渲染器依旧是纯 `sh` + `awk`，不引入任何 Rust 依赖。

## 目录结构

```
bugdroid-<版本>/
├── bugdroid            # 成品：单文件，可直接运行 / --install（生成物）
├── VERSION             # 版本号唯一来源
├── build.sh            # 生成 ./bugdroid，并按需打 deb / 源码 zip
├── tests/smoke.sh      # 回归自检
├── LICENSE.md          # AGPL-3.0 全文
├── NOTICE              # 归属声明与许可边界（CC BY 3.0 署名行）
├── TRADEMARKS.md       # 非官方声明、命名与贡献规则
├── CHANGELOG.md
└── src/
    ├── bugdroid.in     # 程序模板（改这里）
    ├── mask.rle        # 掩码 400x472
    ├── gen_mask.rs     # 位图 -> 游程掩码（纯 Rust 标准库，零依赖）
    ├── bugdroid.1.in   # man 页模板
    ├── control.in      # deb 控制文件模板
    └── copyright
```

## 关于 Google

这是自己写着玩的小工具，跟 Google 没关系，也没有谁给我背书。

但小绿人是 Google 的。Google 把这个形象按 CC BY 3.0 放了出来，
允许复制和修改，只要带上下面这行字。

```
The Android robot is reproduced or modified from work created and shared
by Google and used according to terms described in the Creative Commons
3.0 Attribution License.
```

## License

- 源码、脚本、测试与文档：**AGPL-3.0**（GNU Affero General Public License v3.0），
  见 [LICENSE.md](LICENSE.md)
- 掩码数据与内嵌剪影：**CC BY 3.0**，见 [NOTICE](NOTICE)
- 商标与命名规则：见 [TRADEMARKS.md](TRADEMARKS.md)

Fork / 改名请自带名称与图标，并保留 `NOTICE` 里的署名行。
