# Meruni 验收

## 验收范围

下表记录 [v0.1.0 的 CI](https://github.com/weihyo/meruni/actions/runs/49737305647) 和[正式发布验收](https://github.com/weihyo/meruni/actions/runs/49740025190)，不把交叉构建当作目标系统上的运行验收。

| 平台 | 已运行的检查 |
| --- | --- |
| macOS arm64 | CI 全入口验收。本地 Apple M5 Pro 使用 ReleaseSafe 运行 CLI、C ABI、Node.js 24 与 26、Neovim 0.13 / LuaJIT 和 Lua 5.4.8，也从解压后的发布候选包运行这些入口 |
| Linux x86-64 | CI 全入口验收、布局和图册检查、TypeScript 严格类型检查、解压后运行 CLI 及原生示例 |
| Windows x86-64 | CI 运行 Zig 测试、CLI 成功与失败路径，以及加载 DLL、查询字符图和检查预算的 C 程序。解压后运行 CLI 与 C 示例 |
| Linux arm64、macOS x86-64 | 本地 ReleaseSafe 交叉构建和包内容检查，未在目标系统运行 |

本地 Lua 5.4.8 使用源码与 [C 运行器](../examples/embed-lua54.c)构建，未复用 LuaJIT 模块。本地还用独立 Zig 项目从候选源码包导入模块，27 列和 26 列的输出都与固定快照一致。

从 v0.1.1 起，Windows CI 还要用官方 Neovim 加载源码构建的 LuaJIT 模块，在 [tests/native.lua](../tests/native.lua) 中对照 CLI、C ABI 和 LuaJIT 结果。发布演练另测从附件直接加载的模块。仅检查 DLL 的导入表不能替代这两项运行验收。

## 发布演练

在 macOS 或 Linux 的仓库根目录运行。打包使用 Zig 和 Python 标准库，不需要 GitHub 写权限。选择空目录保存本次产物，避免混入上一次构建的文件。

```sh
./scripts/check-zig-package.sh
dist=$(mktemp -d)
python3 scripts/package-release.py --output "$dist"
./scripts/check-release.sh "$dist"
```

- [Zig 接入检查](../scripts/check-zig-package.sh)使用 `git archive HEAD` 创建源码包，在临时项目中运行 `zig fetch` 和[调用示例](../examples/zig/main.zig)。它检查提交中的包清单，不包括本地未提交的库改动。
- [打包脚本](../scripts/package-release.py)从当前工作区交叉构建五个目标，生成四个 tar.gz、一个 ZIP 和从包内提取的五个 LuaJIT 模块。独立模块的许可与声明合并在 `meruni-licenses.txt`。所有附件的 SHA-256 记录在 `SHA256SUMS.txt`，发布说明另存为 `RELEASE.md`。版本取自 [build.zig.zon](../build.zig.zon)，发布说明取自 [CHANGELOG.md](../CHANGELOG.md) 对应章节。用 `--tag vX.Y.Z` 可在构建前核对预定标签。
- [制品检查](../scripts/check-release.sh)核对校验和，解压与本机匹配的包，再运行 CLI 和 C 示例。检查要求安装带 LuaJIT 的 Neovim，逐字节比较包内模块与独立附件后，在两个独立进程中按路径加载它们，运行[同一份示例](../examples/demo.lua)并分别对照固定 TSV。Unix 还需 Node.js 24+；设置 `LUA54` 为命令名或绝对路径时另测独立 Lua 5.4。其他架构不能据此算作运行通过。
- 合入待发布提交后，从 GitHub Actions 手动运行 [Release](../.github/workflows/release.yml)。手动运行只演练，不发布。核对 [CI](../.github/workflows/ci.yml)、三个系统的解压运行结果及 `release-dist` 中的文件和说明。正式发布须另行推送与包版本一致的标签，且标签仍指向本次构建的提交。若上传中断，先检查已有草稿和附件；不要覆盖已发布版本。

## 本地检查

在项目根目录运行。脚本读取仓库里的预期值，不重新生成基线。未找到独立 Lua 5.4 时会跳过对应检查；如需强制执行，设置 `LUA54=/path/to/lua5.4`。

```sh
./verify.sh --release=safe --summary all
hk check --all
node scripts/measure-layout.mjs
node scripts/measure-layout.mjs --stability
zig build bench
node scripts/bench-node.mjs
```

- [Zig 测试](../test.zig)与绑定参数测试共 85 项，另有 4 项[元数据对照测试](../scripts/metadata-diff.test.mjs)。[核心对象测试](../tests/core.zig)覆盖十一种图的重复布局、独立释放、并发读取、失败重试、预算、取消和分配失败。
- [CLI 验收](../tests/cli.mjs)读取 142 份固定 JSON：69 张图各测 120 列与 1 列，单边请求图另测 1、26、27、120 列。先对比协议 v2 的字符图与 Node 原生结果，再用[离线转换](../scripts/observations.mjs)核对旧快照的文本、角色、样式、链接和警告。自然宽度减一后，26 张图能重排，其余明确拒绝。另测退出码、标准输出与错误输出、10 份参考快照和 146 条语法记录。
- [几何验收](../tests/geometry.mjs)对普通样例和复杂样例检查自然宽度、40、72、80、120 列及精确视口，另测自环方向、跨框同名节点、共享干线、折叠和隐藏关系。本轮核对 1322 条可见路径实例，包括端点邻接、逐格命中以及路径连续性。[复杂图评测](../scripts/eval-complex.mjs)的 21 张图均通过不变量检查。
- [C 示例](../examples/demo.c)直接编译、链接安装后的头文件与动态库。[Neovim / LuaJIT](../tests/native.lua)从同一份头文件读取 FFI 声明，将 Lua、C 的结构化结果与 CLI 逐字段对照。本轮 142 份一致，另核对了 36 个 C 导出符号。[独立 Lua 5.4](../examples/demo.lua)与 LuaJIT 的示例输出均通过[固定 TSV](../fixtures/lua-parity.tsv)和快照检查。
- [TypeScript 示例](../examples/demo.cts)在两个 Node 主版本上均实际执行，另用 `tsc --strict --noEmit` 检查[类型声明](../examples/meruni-native.d.cts)和示例。执行时擦除类型不能代替静态检查。
- [图册脚本](../scripts/build-gallery.py)从已审阅的快照生成 [Markdown 图册](gallery.md)和 [HTML 预览](../preview.html)。验收不刷新参考数据，不改写 `fixtures/`。

### 新旧输出对照

重构基线是 `da68965` 加上当时工作区的类图优化，不是裸提交。普通与复杂样例共 91 份，每份依次按自然宽度、1、40、60、72、80、120 列和再次自然宽度执行。独立对照 728 次，观察到的结果没有差异。这里比较的是输出和失败类别，不是新旧协议的字段名。

自然宽度减一是另一组检查。原来放不下的两张图现在可重排：[独立类框](../fixtures/class-metadata-identifiers.mmd)在 25 列内排成 23 列，[并行状态](../fixtures/state-metadata-nested.mmd)在 37 列内排成 28 列。两张图都核对了文字、样式和诊断。

对固定种子 42 生成的 3000 张四向流程图、类图和状态图，2980 张成功，20 张流程图返回 `layout_unsupported`。同样的 20 张在固定基线上也返回 `layout_unsupported`。成功结果的 14838 条关系未检出路径缺格、方向反转或端点邻接异常。这项抽查不证明任意拓扑都能排版。

另用临时程序让 Lua 5.4.8 在创建句柄或转换结果时分配失败，并让 Node 在设置对象属性时抛出异常。217 次 Lua 内存错误和 256 次 Node 异常后，已有图和布局均可继续绘制。这不是对 Node 虚拟机耗尽内存的模拟，也不计入 `verify.sh` 的用例数。

## 连接与标记

先看最小复现。沿 A 到 B、C、D 的线分别找到箭头，再从 C 沿回边回到 A。不能只数箭头，断掉一格也可能保留全部箭头。

```sh
printf '%s\n' 'flowchart TD; A --> B & C & D; C --> A' | zig-out/bin/meruni
printf '%s\n' 'flowchart LR; A <--> B; A --> C' | zig-out/bin/meruni
printf '%s\n' 'flowchart LR; A --> B; A <--> C' | zig-out/bin/meruni
```

[拓扑测试](../tests/topology.zig)从最终字符图追线，遇到 `╪` 只能直行。测试会故意删掉一格，确认检查器能检出断线。四个方向、4×4 到 12×12 共 36 张完全二部图，逐一核对 2544 对端点，每对只能出现一次。另测 128 张有向无环图、窄屏轨道复用、跨框门和混合方向的独立链。

下表为重构前的独立审查实验，以 `9305305` 为基线，在改动后重新运行同一批输入。下表是实验记录，不是 `verify.sh` 的用例数。

| 输入集合 | 输入数 | 当时成功数 | 基线问题 → 当时检出数 |
| --- | ---: | ---: | --- |
| 四节点有向图，四方向，排除自环 | 16384 | 14522 | 成功返回但缺少连接：88 → 0 |
| 五节点有向无环图，四方向，固定拓扑序 | 4096 | 4071 | 缺少连接：0 → 0 |
| 四节点图，每条边有唯一短标签 | 10040 | 9714 | 标签残缺：12 → 0 |
| 2 至 5 个分支，改变起点标记 | 5440 | 5440 | 不同标记得到完全相同输出：24 组 → 0 |

这些集合的成功数没有下降。四节点图中仍有 1862 个输入返回 `layout_unsupported`。连通性检查允许在 `┼` 换线，不能排除所有误连；这些结论也不覆盖所有线型、自环、重边与跨框组合。

## 样例与列宽

本轮用仓库里的 70 份普通样例复测。自然宽度和 70、80、100、120 列均成功 70 张，60 列成功 69 张，40 列成功 63 张。其余输入返回 `no_fit`。唯一的提示来自[动画步骤的静态表示](../fixtures/flow-edge-steps.mmd)。

### 官方示例的历史记录

取 [Mermaid 固定提交的语法文档](https://github.com/mermaid-js/mermaid/tree/066bcec0ef73056b44c8a2a7d9b1d3662aee53dc/packages/docs/syntax)，把本地的 `packages/docs/syntax` 路径传给脚本。只提取九份文档中完整的 `mermaid-example` 围栏，不改写输入。不传目录时测仓库的 70 份 `.mmd`，两组数字不能混用。

```sh
node scripts/measure-layout.mjs /path/to/mermaid/packages/docs/syntax
```

| 列宽 | 出图 / 286 | 含警告的图 | 总面积（格） | 交叉 | 弯折 | 图例行 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 自然 | 285 | 5 | 114423 | 51 | 439 | 2 |
| 40 | 250 | 4 | 70995 | 35 | 366 | 2 |
| 60 | 272 | 5 | 95209 | 45 | 409 | 2 |
| 70 | 282 | 5 | 109033 | 50 | 437 | 2 |
| 80 | 285 | 5 | 114157 | 51 | 439 | 2 |
| 100 | 285 | 5 | 114237 | 51 | 439 | 2 |
| 120 | 285 | 5 | 114237 | 51 | 439 | 2 |

本轮没有重跑上表的 286 份外部示例。历史基线自然宽度出图 235 张，80 列出图 232 张。上表中 80 列与自然宽度都只拒绝 `flowchart.md:1201`，该示例含回调。5 张图有警告：动画步骤改为静态标签、折叠子图保持展开、跨组 ER 关系改用分组路径标题、思维导图省略图标。出图数不表示完整的 Mermaid 兼容率。

[测量脚本](../scripts/measure-layout.mjs)检查行与片段能否互相还原、元数据是否指向有效片段，以及列宽足够时输出是否与自然宽度完全一致。面积按成功结果的宽度乘行数累加。仅在 `edge` 片段中数直穿和转角字符，不计边框门。不同列宽下的成功集合不同，不能把总面积变小直接解释为排版更好。

`--stability` 在上述 36 张完全二部图中把 A 的显示名改为 Z 或 ZZ。改为 Z 后，其余 540 个节点位置均不变；改为 ZZ 后，72 个节点移动，最大曼哈顿距离为 1 格。该检查只用单格字符。

## 性能

在同一台机器上交替执行固定基线和重构后的版本，共三轮。下表取三轮中位数的中位数。判定时逐轮检查：同一用例的单次耗时若连续三轮比基线多出 `max(1 微秒, 基线的 10%)` 以上，就阻止发布。最终 19 个 Zig 用例和 10 个 Node 用例均未触发。成功用例与预期拒绝的 1 列用例分开核对，不把失败计为出图提速。

[Zig 基准](../bench.zig)每组至少计时 8 毫秒，取 9 组单次平均耗时的中位数。单次路径含解析、布局、绘制和释放，不含文件读取、进程启动、JSON 和宿主转换。单位为微秒。

| 单次渲染 | 基线 | 重构后 |
| --- | ---: | ---: |
| 单边请求 | 1.446 | 1.891 |
| 时序图 | 3.290 | 3.781 |
| 复杂拓扑类图 | 15.532 | 14.949 |
| 普通 8×8 LR | 121.553 | 107.268 |
| 普通 8×8 TD | 118.862 | 113.288 |
| 跨框 8×8 LR | 150.148 | 133.761 |
| 跨框 8×8 LR，80 列 | 108.396 | 108.731 |

连续调整到 120、40、80、120 列时，第一条路径每次重新解析，第二条使用已解析的 `Diagram`。预先解析的成本在计时区外。算上预先解析，四次排版只需解析一次，少三次。下表单位仍为微秒，布局和绘制单独测 40 列。

| 样例 | 仅解析 | 仅布局 | 仅绘制 | 四次重新解析并出图 | 复用后四次出图 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 时序图 | 1.364 | 1.963 | 0.303 | 15.037 | 9.303 |
| 编译器类图 | 6.962 | 20.663 | 1.013 | 107.831 | 78.861 |

`memory()` 返回阶段峰值和该句柄保留的字节数，不含前一阶段的对象或宿主转换。编译器类图的 `Diagram` 保留 17930 字节；40 列 `Layout` 峰值 306184 字节，返回后保留 17848 字节；独立 `Frame` 保留 24746 字节。布局仍持有图的引用，估算缓存时应将同一张图计算一次。

[Node 基准](../scripts/bench-node.mjs)包含创建宿主对象，预热两组后取 11 组的中位数。运行 `node scripts/bench-node.mjs /path/to/baseline.node` 可在同一进程内交替调用两个模块。脚本先核对实际文本、角色和元数据，再测量耗时。本轮使用 Node.js 26，单位为毫秒。

| 单次调用 | 基线 | 重构后 |
| --- | ---: | ---: |
| 单边请求 | 0.0062 | 0.0066 |
| 混合方向嵌套 | 0.0474 | 0.0464 |
| 普通 8×8 LR | 0.5770 | 0.5108 |
| 普通 8×8 TD | 0.8000 | 0.7369 |
| 跨框 8×8 LR | 0.8027 | 0.7114 |
| 跨框 8×8 LR，80 列 | 0.6863 | 0.6095 |

小图的单次调用没有普遍提速。复用解析结果后，Node 四次重排的时序图耗时从 0.0695 降至 0.0636 毫秒，编译器类图从 0.2605 降至 0.2315 毫秒。宿主仍需为每次输出创建新对象，不能把 Zig 的耗时直接当作编辑器帧延迟。

## 参考包与 Unicode

先运行全量验收，再执行可选参考对照。以下命令把下载和审计输出留在临时目录，不覆盖固定快照。

```sh
ref_dir=$(mktemp -d)
npm install --prefix "$ref_dir" --ignore-scripts --no-audit lovely-mermaid@0.3.3
pkg="$ref_dir/node_modules/lovely-mermaid"
node scripts/compare-reference.mjs "$pkg"
node scripts/audit-syntax.mjs "$pkg/dist/index.js" zig-out/bin/meruni "$ref_dir/audit"
diff -u fixtures/parity/syntax-audit.tsv "$ref_dir/audit/syntax-audit.tsv"
node scripts/probe-combinations.mjs "$pkg/dist/index.js" zig-out/bin/meruni

```

离线复杂图评测（无需下载参考包，直接读取 `fixtures/eval/lovely-0.3.3.json` 基线）：

```sh
node scripts/eval-complex.mjs --check
```

[语法边界](syntax-parity.md)解释哪些差异是有意保留的。构建直接嵌入 Unicode 17.0.0 属性表，无需联网。重建时将[生成器](../src/unicode/generate.mjs)列出的五份 UCD 文本放在同一目录，运行 `node src/unicode/generate.mjs /path/to/ucd`。数据受 [Unicode 许可](../src/unicode/LICENSE.txt)约束。

[历史实测记录](../fixtures/verification.txt) · [语法差分表](../fixtures/parity/syntax-audit.tsv) · [图册](gallery.md) · [复杂图评测](eval-complex.md)
