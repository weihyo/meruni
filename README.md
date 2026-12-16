# Meruni

Meruni 是面向字符网格的 Mermaid 排版库。把它嵌入编辑器、终端、Markdown 渲染器或 AI Agent，就能在给定的列数和行数内画图，也能从光标所在的字符格找到节点、连线和原始源码。核心用 Zig 实现，不读取终端尺寸，不启动外部进程，不依赖浏览器或网络。

`flowchart LR; A[客户端] -->|请求| B[服务端]` 在 26 列、3 行内的输出：

```text
┌────────┐ 请求 ┌────────┐
│ 客户端 ├─────▶│ 服务端 │
└────────┘      └────────┘
```

[安装和试用](#安装和试用) · [接入宿主](#接入宿主) · [字符图册](docs/gallery.md) · [语法边界](docs/syntax-parity.md) · [核心设计](docs/core-design.md) · [验收记录](docs/acceptance.md) · [变更记录](CHANGELOG.md)

## 选择调用方式

| 场景 | 调用 | 建议保留 |
| --- | --- | --- |
| 生成一次预览 | `render` | `Frame`：文字、角色、样式、链接和诊断 |
| 窗口缩放 | `parse` 一次，每次用新视口调用 `diagram.layout` | `Diagram`：只读模型和原始源码 |
| 分配浮窗、命中测试、跳回源码 | `layout.size`、`layout.hitTest`、`layout.element` | `Layout`：实际尺寸、区域和路径 |
| 重绘或换主题 | `layout.render` 生成字符图；只改颜色时直接使用已有片段 | 重绘保留 `Layout`，换色只需 `Frame` |

CLI 和原生绑定调用同一套核心。宿主负责提取代码块、测量窗口、选择主题和处理排版失败。0.x 期间 API 和 ABI 可能变化。集成时请固定版本，使用配套的头文件、类型声明和动态库。读取 CLI JSON 时先检查 `protocol_version`。

## 安装和试用

Zig 项目直接[导入源码包](#zig)。如果只需要 CLI 或原生库，可以用预编译包，不需要安装 Zig。

### 预编译包

从 [GitHub Releases](https://github.com/weihyo/meruni/releases) 选择同一版本的压缩包和 `SHA256SUMS.txt`。如果还没有对应的版本或平台，请[从源码构建](#从源码构建)。

| 系统 | 文件名后缀 | 包含的入口 |
| --- | --- | --- |
| macOS | Apple Silicon：`aarch64-macos.tar.gz`；Intel：`x86_64-macos.tar.gz` | CLI、C、Node-API、LuaJIT、Lua 5.4 |
| Linux（glibc） | `x86_64-linux-gnu.tar.gz`、`aarch64-linux-gnu.tar.gz` | 同上 |
| Windows x86-64 | `x86_64-windows-gnu.zip` | CLI、C（含 DLL 和导入库）、LuaJIT / Neovim |

在下载目录计算压缩包的 SHA-256，核对清单中**同名文件**的值，匹配后再解压。macOS 用 `shasum -a 256 文件名`，Linux 用 `sha256sum 文件名`，PowerShell 用 `Get-FileHash 文件名 -Algorithm SHA256`。

进入解压后的目录。下面的命令会画出页首的请求图：

```sh
./bin/meruni --columns 26 --rows 3 fixtures/request.mmd
```

```powershell
.\bin\meruni.exe --columns 26 --rows 3 fixtures\request.mmd
```

只用 CLI 时，可以将 `bin` 下的可执行文件复制到 `PATH` 中的目录。原生库的位置和加载方法见[接入宿主](#接入宿主)。

### 在 Neovim 中加载

插件可以只下载 [GitHub Releases](https://github.com/weihyo/meruni/releases) 中的 `meruni-luajit-<标签>-<目标>.so`（Windows 为 `.dll`）。目标名是上表文件名后缀去掉 `.tar.gz` 或 `.zip` 的部分。例如，Apple Silicon 用 `meruni-luajit-v0.1.1-aarch64-macos.so`。独立模块和完整包内的 LuaJIT 模块逐字节相同，不需要 LuaRocks、Node.js 或 Zig。

插件应固定版本和对应平台的 SHA-256，校验成功后再加载。将模块保存在按版本区分的路径下，避免在 Windows 上覆盖已加载的 DLL。随插件分发模块时请附上同一版本的 `meruni-licenses.txt`。

```lua
-- path 是已校验的模块文件的绝对路径，无需改名或修改 package.cpath。
local function load_meruni(path)
  assert(jit, 'Meruni requires a LuaJIT build of Neovim')
  return assert(package.loadlib(path, 'luaopen_meruni_native'))()
end
```

Windows 版使用 Neovim 自带的 `lua51.dll`。不要把 C 库 `meruni.dll` 或独立 Lua 5.4 模块当作 Neovim 模块加载。

### 从源码构建

在仓库根目录使用 [build.zig.zon](build.zig.zon) 指定的 Zig 版本。动态库需要系统 C 库，构建时不下载依赖。默认在 Unix 上构建 CLI 与全部动态库，在 Windows 上只构建 CLI 与 C ABI。Windows 可用 `zig build -Dbindings=true` 加上 LuaJIT 模块。用 `zig build cli`、`zig build abi`、`zig build lua` 可单独构建对应入口；`zig build node` 和 `zig build lua54` 仅适用于 Unix。使用 `-Dbindings=false` 时，默认构建仅安装 CLI 与 C ABI。

```sh
zig build --release=safe
zig-out/bin/meruni --version
zig-out/bin/meruni --columns 26 --rows 3 fixtures/request.mmd
zig-out/bin/meruni --ansi < fixtures/request.mmd
zig-out/bin/meruni --json --columns 120 < fixtures/sequence.mmd
```

不传 `--columns` 和 `--rows` 时按自然尺寸布局。输入源可以是文件路径或 `-`，完整选项见 `--help`。请求图的自然宽度为 27 列，限制为 26 列时连线缩短一格。25 列无法保留全部内容，CLI 返回 `no_fit` 和退出码 2。

## 覆盖范围

Meruni 支持下列十一种图的 Mermaid 语法子集。各图种的限制和参考实现差异见[语法边界](docs/syntax-parity.md)。

| 图种 | 输入样例 | 已实现的范围 |
| --- | --- | --- |
| 流程图 | [多端点](fixtures/flow-multi-endpoints.mmd)、[具名边](fixtures/flow-edge-steps.mmd) | 四向布局、链式边、分支汇合、回边、自环、嵌套子图、显式折叠 `view: collapsed`、混合方向跨框连线、Markdown 多行标签、形状与端点、边 ID、样式和链接 |
| 时序图 | [请求和回复](fixtures/sequence.mmd)、[分组与生命周期](fixtures/sequence-roles.mmd) | 参与者类型和别名、实线与虚线、双向和异步消息、自消息、注释、激活、可配起止/步长编号、控制片段、创建与销毁 |
| 饼图 | [终端比例条](fixtures/pie.mmd) | 标题、非负数据、微小比例和 `showData`；窄屏可缩短条形、换行显示名称 |
| 状态图 | [并行区域](fixtures/state-parallel.mmd)、[跨层转移](fixtures/state-cross-scopes.mmd) | 起止伪状态、别名、复合状态及备注、并行区域、选择、分叉与汇合、跨层成员端口和节点样式 |
| 类图 | [类与关系](fixtures/class.mmd)、[命名空间](fixtures/class-namespace.mmd) | 成员、构造型、注释、泛型、别名、双端关系标记、多重性、样式与链接 |
| 实体关系图 | [实体与基数](fixtures/er.mmd)、[分组](fixtures/er-groups.mmd) | 引号名称、别名、属性及说明、组合键、符号与文字基数、循环、平行关系和分组方向 |
| 思维导图 | [缩进层级](fixtures/mindmap.mmd) | 缩进树、形状标签、节点类与多行文本；图标省略时返回警告 |
| 时间线 | [阶段与事件](fixtures/timeline.mmd) | 标题、分段、时期、多事件、续行及引号内的分隔符 |
| Git 提交图 | [分支与合并](fixtures/gitgraph.mmd) | `LR`/`TB`/`BT` 方向、主分支命名、分支顺序、切换、合并、拣选、标签和提交类型 `●` / `◉` / `⊗` |
| 甘特图 | [季度发布排期](fixtures/eval/gantt-release-schedule.mmd) | 标题、分段、`done`/`active`/`crit`/`milestone` 状态、日期与时长、`after` 多依赖与窄屏压缩 |
| XY 图表 | [吞吐与延迟趋势](fixtures/eval/xychart-throughput-latency.mmd) | `xychart`/`xychart-beta`、类目或数值 X 轴、自动/显式 Y 轴刻度、1/8 亚格精度柱状图与折线叠加 |

### 如何读图

- [分支与汇合](fixtures/flow-merge.mmd)：`╪` 表示两条线直穿或连线穿过框边，不能在此换线；`┼` 表示相连。标签优先放在所属边旁，放不下时列在图下方。图例从 1 编号，`linkStyle` 按源码中展开后的边从 0 编号。
- [多对多连线](fixtures/flow-multi-4x4.mmd)：每对端点都有独立路径。普通 8×8 的 LR 布局在 80 列内优先减少交叉，得到 77 列；限制为 45 列时复用互不重叠的轨道，交叉会增加。
- [动画步骤](fixtures/flow-edge-steps.mmd)：字符图把步骤显示成静态边标签。文本 CLI 将警告写到 stderr，stdout 只输出图形；JSON 和原生对象通过 `diagnostics` 返回警告，能定位时附源码字节范围。

### 视口与预算

`columns` 和 `rows` 各自可省略。省略表示该轴不限，0 表示没有空间。排版器可以缩短连线、折行、压缩轨道或重新排列独立区域，不截断标签，也不擅自折叠子图。放不下时返回 `no_fit`，无法保留连线和归属时返回 `layout_unsupported`。字符宽度按 Unicode 字素簇计算，终端字体对 Emoji 的显示宽度可能不同。

视口不改变资源预算。默认输入最多 4096 字节，单张画布最多 65536 格。Zig 用 `Run.limits`，C 用初始化后的 `meruni_options.limits`，Node 和 Lua 用选项中的 `limits`。CLI 可用 `--max-input-bytes` 和 `--max-cells` 调整这两项。超限会报告 `limit_exceeded` 和具体预算项，详见[资源控制](docs/core-design.md#失败与资源控制)。

## 接入宿主

### Zig

在源码仓库中，进入 `examples/zig`，运行 `zig build run`。这是一个独立项目，默认通过相对路径使用本地源码。[main.zig](examples/zig/main.zig) 只解析一次请求图，再分别测量并绘制 27 列和 26 列的布局。

在自己的 Zig 项目中，选定已发布的标签，用 `zig fetch` 将源码地址和内容哈希写入项目的 `build.zig.zon`。例如：

```sh
zig fetch --save=meruni https://github.com/weihyo/meruni/archive/refs/tags/v0.1.1.tar.gz
```

在调用方的 [build.zig](examples/zig/build.zig) 中，用已有的目标平台和优化级别导入 [meruni 模块](src/meruni.zig)：

```zig
const meruni = b.dependency("meruni", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("meruni", meruni.module("meruni"));
```

只需要一次预览时，调用 `render` 即可：

```zig
const std = @import("std");
const meruni = @import("meruni");

pub fn main() void {
    const run = meruni.Run{ .allocator = std.heap.page_allocator };
    const frame = switch (meruni.render(run, "flowchart LR; A --> B", .{ .columns = 40 })) {
        .ok => |f| f,
        .err => |e| return std.debug.print("{s}\n", .{e.info().code}),
    };
    defer frame.release();
    for (frame.lines()) |line| std.debug.print("{s}\n", .{line.text});
}
```

每个成功返回的对象释放一次。解析会复制输入，布局持有图的引用，字符图独立拥有显示数据。查询返回的切片和迭代器只在所属对象存活时有效。分配器后端须活到最后一个相关对象销毁。需要 ANSI 时，对已有字符图调用 `meruni.ansi.format(allocator, frame, options)`，用同一分配器释放返回的字节。

### C

下文的 C、Node.js 和 Lua 路径以源码构建为准。使用预编译包时，在解压后的根目录运行，去掉 `zig-out/` 前缀。

使用 [meruni.h](include/meruni.h) 和同一构建的动态库。Linux 和 macOS 从 `zig-out/lib` 链接 `libmeruni`；Windows 从 `zig-out/lib` 链接 `meruni.lib`，并将 `zig-out/bin/meruni.dll` 放在应用程序旁。构造函数成功返回 1，失败返回 0 并清空输出句柄。选项传 `NULL` 使用默认值；要覆盖选项，先调用 `meruni_options_init`，再设置 `has_columns`、`columns` 等字段。字符串带长度，不保证以 NUL 结尾。[C 示例](examples/demo.c)演示如何提前释放图和布局，并从字符图读取文本。

### Node.js 和 Lua

Node.js 24+ 使用 `zig-out/lib/meruni_native.node`（Node-API 10）。原生调用返回对象或 `{ error }`。以下示例在两个宽度下复用同一份解析结果：

```js
const meruni = require('./zig-out/lib/meruni_native.node');
const doc = meruni.parse('flowchart LR; A[客户端] -->|请求| B[服务端]');
if (doc.error) throw new Error(doc.error.message);
try {
  for (const columns of [27, 26]) {
    const frame = doc.render({ columns, rows: 3 });
    if (frame.error) console.error(frame.error.code);
    else console.log(frame.lines.map(line => line.text).join('\n'));
  }
} finally {
  doc.close();
}
```

Lua 通过 `require('meruni_native')` 加载，用 `doc:layout({columns = 26})`、`layout:render()` 等方法调用。使用完整包或源码构建的模块时，Neovim / LuaJIT 的搜索路径是 `zig-out/lib/?.so`（Windows 为 `zig-out/bin/?.dll`），独立 Lua 5.4 使用 `zig-out/lib/lua54/?.so`。**两种 Lua 的 ABI 不兼容，不要混用搜索路径。**

Node 和 Lua 的 `Diagram`、`Layout` 可主动 `close()`，重复关闭无副作用。关闭后其他操作返回 `invalid_argument`。`Frame` 是普通宿主值，无需关闭。传入 `palette: 'standard'` 或 `'truecolor'` 时，字符图另含 `ansi`。见 [TypeScript 示例](examples/demo.cts)、[类型声明](examples/meruni-native.d.cts)和 [Lua 示例](examples/demo.lua)。

### 字符图与 JSON

CLI 的 `--json` 成功输出 `{"protocol_version":2,"frame":{…}}`，核心失败输出 `{"protocol_version":2,"error":{…}}` 并以 2 退出。命令行参数和文件读取错误写到 stderr。C、Node 和 Lua 不通过 JSON 中转，也没有协议版本字段。

- `frame.width`、`height` 和命中坐标按字符格计，原点在左上角。`lines` 每行包含 `text` 和 `spans`。
- JSON、Node 和 Lua 的片段是 `[start, end, role, style?]`。前两项是行内 UTF-8 字节区间 `[start, end)`，不是字符格或 JavaScript 字符串下标。Zig 和 C 使用同名字段。
- `style` 是 `styles` 的零基索引，指向 `classes` 和可选的 `href`。Lua 要用 `frame.styles[span[4] + 1]` 读取存在的样式。类定义在 `definitions` 中。核心不访问链接、不运行回调。
- `diagnostics` 记录成功时的提示。失败的 `error` 含 `stage`、`code` 和 `message`，可附 `range`、受限轴或预算详情。源码范围也按零基 UTF-8 字节计算。

## 复验

```sh
zig build fmt-check
zig build test
./verify.sh --release=safe
zig build bench
```

`zig build test` 与 `zig build fmt-check` 只需 Zig（完整快捷目标见 `make help`）。完整验收还需 Node.js 24 或更新版本、Python 3.10+ 和带 LuaJIT 的 Neovim。安装 Lua 5.4 或设置 `LUA54=/path/to/lua5.4` 可检查独立模块；未找到宿主时脚本明确报告跳过。快照来自仓库，验收不会覆盖预期值。`zig build bench` 测量内存中的渲染耗时，详见[验收记录](docs/acceptance.md)。

### 参考项目

```mermaid
flowchart TD
    grok[Grok CLI] -->|最初移植到 TypeScript| lovely[lovely-mermaid]
    grok -.->|设计参考| meruni[Meruni]
    lovely -.->|布局参考与离线对照| meruni
    codex[Codex CLI] -.->|设计参考| meruni
```

- [Grok CLI 的 Mermaid 渲染器](https://github.com/xai-org/grok-build/blob/2bdd1d6a6369de0e8c68132ea4539e9abd9e14a8/crates/codegen/xai-grok-markdown/src/mermaid.rs)：参考分层布局、减少连线交叉的方法和长标签换行。见[与 lovely-mermaid 的关系](docs/syntax-parity.md#grok-cli-与-lovely-mermaid)。
- [lovely-mermaid](https://github.com/xl0/lovely-mermaid)：参考终端布局，用固定版本做离线对照。
- [OpenAI Codex 的 codex-mermaid](https://github.com/openai/codex/tree/rust-v0.177.4/codex-rs/mermaid)：参考窄屏布局、连线验证和终端预览失败时的源码回退。见[同一批样例的实测对比](docs/syntax-parity.md#与-codex-mermaid-对比)。

以上项目都不参与 Meruni 的构建和渲染。以下命令只对照 `lovely-mermaid`：

```sh
ref_dir=$(mktemp -d)
npm install --prefix "$ref_dir" --ignore-scripts --no-audit lovely-mermaid@0.3.3
node scripts/compare-reference.mjs "$ref_dir/node_modules/lovely-mermaid"
```

参考对照同时检查相同布局和已知差异。例如，Meruni 保留 ER 字段说明和类的命名空间，区分 Git 分支交叉与汇合；不会为了逐字符匹配参考包而删去这些信息。实际样例数、窄屏结果与耗时见[验收记录](docs/acceptance.md)。

`python3 scripts/build-gallery.py` 用已审阅的离线快照更新图册和 HTML；`node scripts/eval-complex.mjs` 离线对照 `fixtures/eval/` 中的复杂样例与固化的 `lovely-mermaid@0.3.3` 基线（加 `--write-docs` 更新[复杂图评测报告](docs/eval-complex.md)与 [HTML 对照页](docs/eval-complex.html)）。[历史实测记录](fixtures/verification.txt)

[彩色预览](preview.html)和[复杂图对照](docs/eval-complex.html)可在本地浏览器打开。各平台的运行范围和预编译包验证步骤见[发布验收](docs/acceptance.md#发布演练)。

本项目采用 [MIT 许可证](LICENSE)，参考实现与 Unicode 数据许可见[第三方声明](THIRD_PARTY_NOTICES.md)。
