# meruni

使用 Zig 实现面向字符网格的 Mermaid 排版核心库、CLI 与多宿主原生模块（C ABI、LuaJIT / Neovim、Lua 5.4、Node-API），零外部运行时依赖。

## 项目入口

- 环境与依赖：Zig 最低版本以 [build.zig.zon](build.zig.zon) 的 `minimum_zig_version` 为准（本地通过 [mise.toml](mise.toml) 固定同版本）。完整跨入口验收另需 Node.js 24+、Python 3.10+、带 LuaJIT 的 Neovim，以及可选的独立 Lua 5.4（可通过 `LUA54` 指定路径）；文件检查依赖 `hk`（>= 2.17.0）、`uv` 与 `python3`。
- 代码与测试：核心库入口为 `src/meruni.zig`，对象生命周期见 `src/core.zig` 和 [核心设计](docs/core-design.md)，CLI 入口在 `src/main.zig`；C/Lua/Node 绑定在 `bindings/` 与 `include/meruni.h`；Zig 测试位于 `test.zig` 与 `tests/*.zig`，CLI 与宿主验收在 `tests/cli.mjs` 与 `tests/native.lua`；调用示例位于 `examples/`，参考对照、审计与图册生成脚本位于 `scripts/`；快照与测试语料位于 `fixtures/`。
- 本地检查：
  - 只读格式检查：`zig build fmt-check`（就地格式化：`zig build fmt`）
  - 核心单元测试：`zig build test`
  - 全量跨入口验收：`./verify.sh --release=safe`（或 `./scripts/verify-release.sh`）
  - 仓库文件与格式检查：`hk check --all`（`hk install` 启用提交前钩子）
  - 性能基准：`zig build bench`
  - 快捷任务入口：见 [Makefile](Makefile)（`make help` 查看全部构建、验收与参考对照目标）
- 使用与设计说明：入口用法见 [README.md](README.md)，验收流程见 [docs/acceptance.md](docs/acceptance.md)，语法覆盖与差项见 [docs/syntax-parity.md](docs/syntax-parity.md)，图册预览见 [docs/gallery.md](docs/gallery.md)。

## 工作约束

- 修改前阅读相关实现、测试和文档约束；只处理请求范围内的内容，保留已有修改。
- 配置、实现和文档各自维护其拥有的事实，不重复维护版本号、工具参数或文件清单；CLI 版本号从 `build.zig.zon` 经 `build.zig` 注入。
- 检查与修复分开执行。格式化或 hook 修复后审阅差异，不自动暂存文件。
- 验收测试不得覆盖 `fixtures/` 下的基线快照；只有在契约或布局改动经核准后才更新快照与图册。旧快照只用于离线对照，不在核心或绑定中维护旧协议。
- 按改动范围执行验证，报告实际结果、未验证项（如缺失的 Lua 5.4 宿主或未实机运行的平台）和环境限制。

## 项目边界

- **零外部运行时依赖**：构建与渲染不访问网络，Unicode 17.0.0 属性表直接嵌入 `src/unicode/ucd.bin`；`lovely-mermaid@0.3.3` 仅作为离线参考比对工具，不写入运行时依赖。
- **Lua ABI 隔离**：LuaJIT（`bindings/lua.zig` -> `zig-out/lib/meruni_native.so`，Windows 为 `zig-out/bin/meruni_native.dll`）与 Lua 5.4（`bindings/lua54.zig` -> `zig-out/lib/lua54/meruni_native.so`）导出相同符号但 ABI 不兼容，绝不混用搜索路径或链接到同一模块。
- **跨平台边界**：默认 `zig build` 在 Unix 上构建 CLI 及全部 4 个动态库；Windows 目标默认 `-Dbindings=false`，仅构建 CLI 与 C ABI 动态库。Windows 用 `zig build lua` 单独构建 LuaJIT 模块，或用 `-Dbindings=true` 将其纳入默认构建；通过 `bindings/lua51.def` 导入宿主的 LuaJIT，不附带 Lua 运行时。不在未实机运行的平台上宣称运行时验收通过。
- **安全与资源限制**：不执行终端控制字符与双向格式控制字符，链接仅允许受限安全子集；默认通过 `Limits` 限制单次输入字节数与画布格数，调用方需调整预算时通过 `Run.limits` 显式传入；`Viewport` 只限制列数和行数，零不表示缺省。
