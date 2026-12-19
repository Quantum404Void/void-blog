-- Batch optimize 47 published blog posts (strip duplicate H1, tag bare code fences,
-- unwrap prose code blocks in duilib-static-build, upgrade blockquote callouts & KaTeX,
-- polish descriptions, sync word_count, and rebuild posts_fts).

UPDATE posts
SET description = '一条面向真实交付的 Rust 学习与使用路径：Cargo、所有权、错误处理、测试、并发、CLI、Web 服务和 Python 扩展。',
    content = '学习 Rust 最容易走向两个极端：只背所有权概念，迟迟不写完整程序；或者直接挑战异步 Web 服务，在生命周期、trait 和错误类型之间失去方向。更有效的方式是沿着真实交付路径学习：**项目结构 → 数据建模 → 错误处理 → 测试 → 并发 → 与现有生态集成**。

本文以稳定版工具链为基线。安装、语法和 Cargo 行为应以 [Rust 官方安装页](https://www.rust-lang.org/tools/install)、[The Rust Programming Language](https://doc.rust-lang.org/book/) 和 [Cargo Book](https://doc.rust-lang.org/cargo/) 为准。

## 安装与创建项目

官方推荐使用 `rustup` 管理工具链。安装后先检查版本：

```bash
rustc --version
cargo --version
rustup show
```

创建一个二进制项目：

```bash
cargo new log-analyzer
cd log-analyzer
cargo run
```

Cargo 同时承担依赖管理、编译、测试、文档和发布任务：

```text
Cargo.toml  →  依赖与项目元数据
src/main.rs →  二进制入口
src/lib.rs  →  可复用库入口
tests/      →  集成测试
benches/    →  基准测试（通常配合第三方框架）
```

常用命令应尽早形成肌肉记忆：

```bash
cargo check     # 快速类型检查，不生成最终二进制
cargo test      # 运行测试
cargo fmt       # 格式化
cargo clippy    # 静态检查
cargo build --release
cargo doc --open
```

## 用类型表达约束

Rust 项目不应把所有输入都保留为 `String`。例如日志级别只有有限状态，可以用枚举：

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Level {
    Info,
    Warn,
    Error,
}

struct Record {
    level: Level,
    message: String,
}
```

这样，后续代码不需要反复判断 `"error"`、`"ERROR"` 或拼写错误。Rust 的 enum 可以携带数据，适合表达协议状态、任务结果和领域事件。

当值可能不存在时使用 `Option<T>`，当操作可能失败时使用 `Result<T, E>`。这两个类型会迫使调用方显式处理缺失和失败，而不是依赖 null 或异常在远处爆炸。

## 所有权：先理解移动，再理解借用

Rust 中每个值都有所有者。值被移动后，原变量通常不能再使用：

```rust
let name = String::from("rust");
let moved = name;
// println!("{name}"); // 编译错误：所有权已移动
println!("{moved}");
```

函数只需要读取数据时，传借用而不是转移所有权：

```rust
fn count_errors(records: &[Record]) -> usize {
    records.iter().filter(|record| record.level == Level::Error).count()
}
```

`&[Record]` 表示只读切片，调用者仍拥有原数据。需要修改时使用 `&mut T`，但同一时刻对同一数据的可变访问受到严格限制。先掌握“谁拥有数据、函数需要读还是改”，大多数生命周期问题就不会神秘。

## 错误处理不要只用字符串

命令行程序可以从标准库错误开始：

```rust
use std::{fs, io, path::Path};

fn read_input(path: &Path) -> Result<String, io::Error> {
    fs::read_to_string(path)
}
```

应用层需要组合多种错误时，可以定义领域错误或使用社区库。关键原则是：

- 库代码返回结构化错误，让调用者决定如何处理；
- CLI 或服务入口负责添加上下文并转换为用户可理解的信息；
- 不要在可恢复路径中大量使用 `unwrap()`；
- 不要吞掉错误后返回空结果。

`?` 运算符不是忽略错误，而是把错误沿当前函数签名向上传播。

## 迭代器通常比索引循环更安全

Rust 的迭代器是零成本抽象的重要组成部分。下面的代码读取日志、过滤错误并统计关键词：

```rust
fn count_timeout_errors(records: &[Record]) -> usize {
    records
        .iter()
        .filter(|record| record.level == Level::Error)
        .filter(|record| record.message.contains("timeout"))
        .count()
}
```

迭代器减少手动索引和边界处理，也更容易并行化或替换数据源。性能判断仍应依赖 benchmark 和 profiler，而不是假设链式调用一定更快。

## 测试与文档是工具链的一部分

单元测试可以和实现放在同一模块：

```rust
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts_only_error_records() {
        let records = vec![
            Record { level: Level::Info, message: "ready".into() },
            Record { level: Level::Error, message: "failed".into() },
        ];
        assert_eq!(count_errors(&records), 1);
    }
}
```

公开 API 的 `///` 文档注释可以包含可执行示例，`cargo test` 会运行文档测试。这让示例与代码演进保持同步，是 Rust 工具链非常实用的特性。[Rustdoc Book](https://doc.rust-lang.org/rustdoc/)

## 并发：先用线程和消息，再引入 async

CPU 密集任务可从标准线程开始：

```rust
use std::thread;

let worker = thread::spawn(|| expensive_parse());
let result = worker.join().expect("worker panicked");
```

如果任务主要等待网络、磁盘或大量连接，async runtime 更合适。但 async 不是“自动更快”：

| 场景 | 优先选择 |
| --- | --- |
| 少量 CPU 密集任务 | 线程池 / 数据并行 |
| 大量网络连接 | async runtime |
| 简单 CLI | 同步代码 |
| GPU 推理 | 设备运行时 + 明确的请求调度 |

不要在第一次学习所有权时同时引入 async、宏框架和复杂 trait。先写同步版本并建立测试，再根据性能数据演进。

## 写一个可交付的 CLI

一个生产级 CLI 至少应包含：

1. 明确的参数和 `--help`；
2. 非零退出码表示失败；
3. 错误写入 stderr，结果写入 stdout；
4. 可测试的库逻辑与很薄的 `main`；
5. `cargo build --release` 的发布构建。

推荐结构：

```text
src/main.rs  → 参数解析、输出、退出码
src/lib.rs   → 解析、转换、领域逻辑
tests/       → 从用户视角调用二进制或库
```

这种边界比“把所有代码写进 main”更容易复用到 Web 服务或 Python 扩展中。

## 在 Python 项目中使用 Rust

AI 和数据项目通常不需要迁移整个 Python 代码库。可以只把性能热点下沉：

```rust
use pyo3::prelude::*;

#[pyfunction]
fn count_bytes(input: &[u8]) -> usize {
    input.len()
}

#[pymodule]
fn fastops(module: &Bound<''_, PyModule>) -> PyResult<()> {
    module.add_function(wrap_pyfunction!(count_bytes, module)?)?;
    Ok(())
}
```

[PyO3](https://pyo3.rs/) 提供 Rust/Python 绑定，[maturin](https://www.maturin.rs/) 可以构建 wheel。正确流程是先 profiling，再迁移热点，并用相同输入验证结果一致性。

## Web 服务与可观测性

Rust Web 服务的框架选择会变化，工程原则相对稳定：

- 配置从环境变量或配置文件读取，不把密钥编译进二进制；
- 为请求设置超时、大小上限和取消机制；
- 使用结构化日志与 request ID；
- 对数据库连接池和下游调用设置容量边界；
- 健康检查区分“进程存活”和“依赖可用”；
- 优雅停机时停止接收新请求并等待在途任务。

Rust 的类型系统无法替代这些生产设计，但可以让状态与错误边界更明确。

## 依赖与供应链

crates.io 是 Rust 的公共包注册表，Cargo.lock 用于记录精确依赖版本。应用项目通常应提交 Cargo.lock；库项目是否提交需结合官方 Cargo FAQ 与项目策略。[Cargo FAQ](https://doc.rust-lang.org/cargo/faq.html)

引入依赖前至少检查：

- 最近发布时间和维护状态；
- 文档、测试和最低支持 Rust 版本；
- feature 是否默认引入不需要的能力；
- 是否包含 `unsafe`，其边界是否清晰；
- 许可证是否符合项目要求。

截至 2026 年 7 月 13 日，crates.io Summary API 返回约 29.9 万个 crate。生态丰富意味着选择多，也意味着需要主动管理依赖，而不是按下载量盲选。[crates.io API](https://crates.io/api/v1/summary)

## 推荐学习顺序

```text
Cargo 与基础语法
      ↓
所有权、借用、集合
      ↓
Option / Result / 错误设计
      ↓
trait、泛型、模块与测试
      ↓
CLI 或文件处理项目
      ↓
线程 / async / Web / FFI（按需求选择）
```

最重要的不是一次学完语言，而是完成一个边界清楚的小工具：读取真实输入、返回真实错误、有测试、能构建 release。完成这个闭环后，再进入 async、宏和跨语言集成，Rust 的规则会从“编译器阻碍”变成设计反馈。

## 参考资料

- [Rust 官方网站与安装](https://www.rust-lang.org/tools/install)
- [The Rust Programming Language](https://doc.rust-lang.org/book/)
- [The Cargo Book](https://doc.rust-lang.org/cargo/)
- [Rust Standard Library](https://doc.rust-lang.org/std/)
- [Rustdoc Book](https://doc.rust-lang.org/rustdoc/)
- [Rust by Example](https://doc.rust-lang.org/rust-by-example/)
- [crates.io Summary API](https://crates.io/api/v1/summary)
- [PyO3](https://pyo3.rs/) 与 [maturin](https://www.maturin.rs/)
',
    word_count = 2057
WHERE slug = 'practical-rust-from-first-project-to-production';

UPDATE posts
SET description = 'Rust 不会取代 Python，但正在 AI 基础设施、模型服务、Tokenizer、边缘计算与 Python 原生扩展中形成稳定位置。本文基于 Rust 官方调查、crates.io、Android、Linux 与 Hugging Face 的一手资料分析原因与边界。',
    content = '如果把“AI 编程语言”理解成训练模型和写 Notebook，Python 仍然是事实标准。Rust 的机会不在于复制 Python，而在于承接 AI 系统中越来越重要的另一层：**高性能、可并发、可部署、需要长期稳定运行的基础设施**。

这里的“主流”需要限定范围。Rust 不是所有 AI 工作负载的第一选择，但它正在模型服务、数据处理、推理组件、Tokenizer、CLI、边缘计算、Python 原生扩展和安全敏感系统中形成稳定位置。

## AI 系统不只有模型代码

一个生产级 AI 服务通常包含多种工作负载：

```text
数据接入 → 清洗与切分 → 特征/Token 处理 → 模型推理 → API 服务 → 观测与调度
   I/O        CPU 密集          CPU/SIMD        GPU/CPU       高并发        长期运行
```

Python 擅长研究迭代和生态编排，但真正消耗 CPU、内存和网络资源的部分经常由 C、C++、CUDA 或 Rust 实现。Rust 的价值是把接近 C/C++ 的控制力，与现代包管理、类型系统和内存安全结合起来。

Rust 官方将语言目标概括为 performance、reliability 和 productivity：无垃圾回收器的可预测性能、所有权与类型系统带来的内存/线程安全，以及 Cargo 提供的构建和依赖管理。这三个特征恰好对应 AI 基础设施的核心约束。[Rust 官方网站](https://www.rust-lang.org/)

## 内存安全从“语言偏好”变成工程指标

AI 服务会解析外部输入、处理二进制模型、共享缓存并运行大量并发任务。越靠近系统边界，越容易暴露越界访问、use-after-free、数据竞争和资源泄漏。

Google 在 Android 安全团队 2022 年的总结中披露：Android 内存安全漏洞占比从 2019 年的 76% 下降到 2022 年的 35%；当时 Android 新增 Rust 代码中没有发现内存安全漏洞。这个数据不能证明 Rust 消灭了全部漏洞，但说明“新代码优先使用内存安全语言”可以改变真实产品的漏洞结构。[Google Security Blog](https://security.googleblog.com/2022/12/memory-safe-languages-in-android-13.html)

Linux 内核也已经提供官方 Rust 文档与内核 Rust API 文档。内核采用 Rust 并不代表现有 C 代码会被整体重写，而是说明 Rust 已进入对性能、兼容性和安全边界要求极高的工程环境。[Linux Kernel Rust 文档](https://docs.kernel.org/rust/)

## 所有权模型适合高并发服务

Rust 编译器要求开发者明确数据的所有者、借用关系和跨线程共享方式。学习成本确实存在，但这套约束会在代码进入生产前阻止一类并发错误。

在模型网关或推理服务中，常见状态包括：

- 模型与 Tokenizer 的只读共享；
- 请求级上下文和取消信号；
- 限流器、缓存与连接池；
- 后台批处理任务和流式响应。

Rust 的 `Arc`、channel、`Send`/`Sync` 约束与 async/await 并不会自动写出高性能系统，却能让跨线程边界在代码审查时更加明确。相比依赖运行时约定，编译期约束更适合长期维护的基础设施。

## Python 与 Rust 不是二选一

更现实的架构是分层协作：

| 层 | 常见选择 | 原因 |
| --- | --- | --- |
| 研究、训练脚本 | Python | 模型与数据科学生态成熟 |
| 性能热点 | Rust / C++ / CUDA | 控制内存、SIMD、并行和设备调用 |
| API 与网关 | Rust / Go / Java | 高并发、稳定延迟、可观测性 |
| Python 原生扩展 | Rust + PyO3/maturin | 保留 Python API，热点下沉到原生代码 |
| 边缘与 CLI | Rust | 单文件分发、较小运行时依赖 |

[PyO3](https://pyo3.rs/) 允许用 Rust 编写 Python 原生模块，[maturin](https://www.maturin.rs/) 负责构建和发布 Python 包。Hugging Face Tokenizers 的官方文档也说明其核心实现使用 Rust，并提供 Python、Node.js 和 Ruby 等绑定；这是“Rust 做核心，其他语言做接口”的典型案例。[Hugging Face Tokenizers](https://huggingface.co/docs/tokenizers/index)

## 社区数据说明 Rust 已进入生产阶段

Rust 官方发布的 2024 State of Rust Survey 有 9,450 人开始填写、7,310 人完成。报告中的关键结果包括：

- 53% 的 Rust 用户几乎每天使用 Rust，比上一年提高 4 个百分点；
- 53% 的受访者认为自己已经能高效使用 Rust，高于 2023 年的 47%；
- 38% 的受访者在工作中大部分代码使用 Rust，高于上一年的 34%；
- 45% 表示所在组织对 Rust 有非琐碎使用，比 2023 年提高 7 个百分点；
- 82% 的工作用户表示 Rust 帮助公司实现了目标。

这些数字来自 Rust 社区调查，样本明显偏向已经接触 Rust 的人，不能外推为所有开发者的占比。但它们能说明 Rust 用户正在从试用转向持续、生产性的使用。[2024 State of Rust Survey](https://blog.rust-lang.org/2025/02/13/2024-State-Of-Rust-Survey-results/)

截至 2026 年 7 月 13 日，crates.io 官方 Summary API 返回约 29.9 万个 crate、累计约 3616 亿次下载。累计下载包含自动构建、缓存和重复下载，不能等同于独立用户数；更可靠的含义是包生态和机器消费规模已经很大。[crates.io API](https://crates.io/api/v1/summary)

## Rust 的代价必须正视

Rust 并不是免费的性能升级：

1. 所有权、生命周期和 trait 需要学习时间；
2. 泛型与 async 错误信息可能复杂；
3. 编译速度仍是官方调查中最常见的生产力限制之一；
4. GPU 训练生态和研究工具仍远不如 Python/CUDA 成熟；
5. 小型一次性脚本用 Rust 往往得不偿失。

因此，判断是否采用 Rust 不应从“语言热度”出发，而应从边界出发：这个组件是否性能敏感、是否长期运行、是否并发复杂、是否处理不可信输入、是否需要跨平台单文件分发？满足的条件越多，Rust 的收益越明显。

## 一个务实的采用路径

不要先重写整个 AI 系统。更稳妥的顺序是：

1. 用 profiler 找到 Python 或现有服务的真实热点；
2. 选择边界清晰的模块，例如 Token 切分、文本预处理、文件扫描或协议解析；
3. 用 Rust 实现并保持原有 API，通过 PyO3、HTTP 或进程管道接入；
4. 对吞吐、P95/P99 延迟、内存峰值和错误率做前后对比；
5. 只有收益覆盖维护成本时才扩大范围。

AI 时代的主流不会只有一种语言。Python 继续负责表达模型与实验，CUDA 和专用内核负责设备计算，Rust 则越来越适合把这些能力组织成可靠的软件产品。它真正的竞争力不是“更快的语法”，而是让性能、安全与工程约束在同一套工具链里成立。

## 参考资料

- [Rust Programming Language](https://www.rust-lang.org/)
- [2024 State of Rust Survey Results](https://blog.rust-lang.org/2025/02/13/2024-State-Of-Rust-Survey-results/)
- [crates.io Summary API](https://crates.io/api/v1/summary)
- [Memory Safe Languages in Android 13](https://security.googleblog.com/2022/12/memory-safe-languages-in-android-13.html)
- [Rust in the Linux Kernel](https://docs.kernel.org/rust/)
- [Hugging Face Tokenizers](https://huggingface.co/docs/tokenizers/index)
- [PyO3](https://pyo3.rs/) 与 [maturin](https://www.maturin.rs/)
',
    word_count = 1872
WHERE slug = 'why-rust-is-becoming-mainstream-in-the-ai-era';

UPDATE posts
SET description = '全面评测 21 款第三方 Agent Skills，涵盖 Vue 生态、前端设计、构建工具、实用工具四大分类。从安装配置到实际使用场景，带你了解每个 Skill 的功能特点、最佳实践与使用心得。',
    content = '## 引言

在现代软件开发中，AI Agent 已经不再只是对话机器人——它正在深入我们的 IDE，成为真正的编码伙伴。Agent Skills 机制让 AI 助手能够根据任务类型动态加载专门的「技能」，从而提供更精准、更专业的辅助。这一理念由 Anthropic 于 2025 年 10 月正式发布，目前已发展为开放标准（agentskills.io），被 Claude Code、Cursor、Codex、Warp、OpenCode 等众多平台广泛采用。

Agent Skills 的核心设计采用**渐进式披露（Progressive Disclosure）**策略：第一层只加载约 100 tokens 的元数据（name + description）用作索引；第二层在任务匹配时加载完整的 SKILL.md 指令（通常 < 5000 tokens）；第三层按需加载脚本、模板等附属资源。这意味着你可以安装大量 Skills 而不会撑爆上下文窗口。

目前我的 IDE 中安装了 **21 款第三方 Agent Skills**，覆盖了 Vue 生态、前端设计、构建工具、CSS 动画、图标检索、演示文稿等多个领域。经过一段时间的深度使用，我想把这些 Skills 分类整理出来，结合官方文档和社区评测，分享功能特点、使用体验和实际应用场景。

---

## 一、技能总览

21 款第三方 Skills 按功能可以分为四大类：

| 分类 | 包含 Skills | 核心价值 |
|------|------------|----------|
| **Vue 生态** | vue, vue-best-practices, vue-router-best-practices, vue-testing-best-practices, vueuse-functions, pinia, nuxt | Vue 开发全链路覆盖 |
| **前端设计 & UX** | frontend-design, impeccable, design-taste-frontend, web-design-guidelines, web-dev, css-animations | 从视觉设计到代码实现的完整工具链 |
| **构建工具 & 框架** | vite-plus, unocss, vitepress, bun-runtime | 构建标准化、原子化 CSS 与文档站建设 |
| **实用工具** | better-icons, find-skills, skill-creator, slidev | 图标检索、技能发现、技能创建、演示文稿 |

---

## 二、Vue 生态 Skills（7 款）

### 2.1 vue

**简介**：Vue 3 Composition API 核心知识 Skill。涵盖 `<script setup>` 语法、`defineProps` / `defineEmits` / `defineModel` 宏、响应式系统（ref / reactive / computed / watch）、以及内置组件（Transition / Teleport / Suspense / KeepAlive）。社区版本的 Vue Expert Skill 综合了 133 个 Claude Code 子智能体的知识，横跨 12 个主要领域——从核心响应式到 SSR、插件开发、性能优化等。

**核心能力**：
- 理解 Vue 的响应式依赖追踪机制，知道何时使用 `ref()` vs `reactive()`，以及为什么要避免解构导致响应式丢失
- 自动使用 Composition API 惯例编写组件，理解 `<script setup>` 语法糖
- 合理的组件架构：执行 provide/inject 避免 prop drilling、使用 slot 组合模式、renderless 组件和 composable 封装

**实际场景**：从零搭建一个带搜索、分页、排序的表格组件时，AI 能直接生成类型安全的 `defineProps<T>()`、正确的 `defineModel` 双向绑定和 `computed` 过滤逻辑，不需要你反复解释 Vue 3 的基础用法。

### 2.2 vue-best-practices

**简介**：强制性推荐 Composition API + `<script setup>` + TypeScript 作为标准方案。当检测到 Options API 写法时会主动建议迁移。

**核心能力**：
- 新代码统一使用 `<script setup lang="ts">` 风格
- 建议使用 `defineModel` 替代手写 `v-model` 双向绑定 props
- 提醒添加 `generic` 类型参数到 `defineProps`

**实际场景**：维护一个 Vue 2 遗留项目逐步迁移到 Vue 3 时，这个 Skill 能确保所有新代码遵循 Vue 3 最佳实践，避免「用 Vue 2 思维写 Vue 3 代码」。

### 2.3 vue-router-best-practices

**简介**：Vue Router 4 模式与最佳实践，覆盖导航守卫、路由参数、组件生命周期交互。

**核心能力**：
- 生成带类型安全的路由配置 `RouteRecordRaw`
- 正确处理 `onBeforeRouteUpdate` 和 `onBeforeRouteLeave` 导航守卫
- 嵌套路由与命名 `<router-view>` 的正确用法

**实际场景**：实现「离开当前页面时提示保存」功能，AI 自动生成 `onBeforeRouteLeave` + confirm 弹窗的完整逻辑。

### 2.4 vue-testing-best-practices

**简介**：Vue.js 测试完整指南，涵盖 Vitest、Vue Test Utils、组件测试、Mock 策略和 Playwright E2E 测试。

**核心能力**：
- 根据组件类型推荐正确的测试策略：纯逻辑用 Vitest 单元测试，交互用 Vue Test Utils 组件测试，端到端流程用 Playwright
- 正确处理异步组件和 Suspense 的测试场景
- 为 Pinia Store 生成包含 `setActivePinia(createPinia())` 和 `vi.mock` 的完整测试用例

### 2.5 vueuse-functions

**简介**：适时应用 VueUse 组合式函数构建更简洁的 Vue / Nuxt 功能。

**核心能力**：
- 自动识别可用 VueUse 替代的手写逻辑（如 `useStorage` 替代手写 localStorage + watch）
- 推荐最适合场景的 composable 函数
- 暗色模式：`useDark()` + `useToggle()` 三行代码搞定

### 2.6 pinia

**简介**：Pinia 官方 Vue 状态管理库，类型安全且可扩展。

**核心能力**：
- 清晰的 Store 结构（state / getters / actions），自动推断类型
- Setup Store 和 Options Store 两种写法的互相转换
- 合理的状态切片策略和 store 间依赖处理

### 2.7 nuxt

**简介**：Nuxt 全栈 Vue 框架，覆盖 SSR、自动导入、文件路由、`useFetch` / `useAsyncData` 等。

**核心能力**：
- 自动处理 SSR 安全（服务端状态泄露）和客户端水合（hydration）问题
- 生成 Nuxt 4 目录结构的最佳实践代码
- Server Routes 的正确用法和缓存策略

:::tip Vue 生态总结
这 7 款 Skills 覆盖了 Vue 开发的全生命周期：组件编写 → 路由 → 状态管理 → 测试 → 元框架。组合使用后，Vue 项目的开发效率有质的提升——AI 不再只是「会写 Vue 语法」，而是真正「懂 Vue 架构」。
:::

---

## 三、前端设计 & UX Skills（6 款）

### 3.1 frontend-design

**简介**：Anthropic 官方出品，Agent Skills 生态中安装量最高的 Skill（211K+）。核心目标是解决 AI 生成 UI "千篇一律"的问题——Inter 字体、白底紫渐变、无脑圆角、卡片套卡片。

Anthropic 官方博客指出，这一问题的根源在于**分布收敛（Distributional Convergence）**：LLM 在采样时会倾向于训练数据中的高频安全模式。如果不给明确的美学方向，Claude 就会从高概率中心采样，产出「AI 味」十足的界面。

**核心能力**：
- **设计思维阶段**：先确定 Purpose（解决什么问题）、Tone（极简 brutalist 还是极繁 maximalist）、Differentiation（什么让人过目不忘），再开始写代码
- **字体**：禁止使用 Inter、Roboto、Arial、system fonts，推荐有独特个性的字体搭配（display font + body font 高低对比）
- **色彩**：主色占 60-70%，配锐利强调色，禁用均匀分布的调色板
- **动效**：聚焦高影响力时刻——一次精心编排的页面加载 + 交错渐现（animation-delay）胜过分散在各处的微交互
- **空间**：不对称布局、叠加、对角线流动、打破网格的元素

**社区评价**："没有 frontend-design，Claude 生成的是功能性但平庸的 Bootstrap 风格 UI；装上它，立刻有了设计师品味——有意义的字体层级、正确的比例、不再随机的色彩强调。"

### 3.2 impeccable

**简介**：由前 Google/Verily 设计工程师 Paul Bakaus 构建的开源 Skill，被社区称为「给 Claude Code 装上设计语言的工具」。包含 **23 个命令**、7 大设计支柱，以及浏览器内实时编辑模式。

**核心命令**：
- `/audit` — 可访问性、性能、响应式质量检查
- `/critique` — UX 审查：视觉层次、清晰度、情感共鸣
- `/polish` — 发布前最终打磨（对齐、间距、细节）
- `/distill` — 剥离到本质，删除不产生价值的复杂度
- `/bolder` / `/quieter` — 增强过于安全的 / 弱化过于激进的设计
- `/animate` — 添加有目的的动效（而非装饰性抖动）
- `/colorize` — 为单色界面引入战略性色彩
- `/delight` — 添加令人愉悦的微交互
- `/harden` — 错误处理、i18n、边界情况
- `/overdrive` — 技术性大胆效果（着色器、弹簧物理、滚动驱动的揭示）
- `/teach-impeccable` — 一次性收集设计上下文，保存到项目根目录的 `.impeccable.md`

**7 大设计支柱**：Typography（字体）、Color（色彩）、Spatial Design（空间）、Responsiveness（响应式）、Interactions（交互）、Motion（动效）、UX Writing（UX 文案）。

**社区评价**：ChaseAI 评测指出，"AI 没有品味的原因是大多数 prompt 也没有品味。当你告诉 Claude ''让它更好看'' 时，你让它在猜。当你告诉 Claude ''运行 impeccable /bolder with three variants'' 时，你给了它设计师的词汇和结构化操作。这就是 impeccable 的全部价值。"

### 3.3 design-taste-frontend

**简介**：「高级 UI/UX 工程师」定位的 Skill，通过工程化的规则主动覆盖 LLM 的统计性设计偏见。

**核心能力**：
- **DESIGN_VARIANCE: 8**（1=完美对称，10=艺术性混沌），默认偏好高设计差异度
- **确定性字体规则**：展示/标题用 `text-4xl md:text-6xl tracking-tighter leading-none`，正文用 `text-base leading-relaxed max-w-[65ch]`
- **反 AI 紫色禁令**：最大 1 个强调色，饱和度 < 80%，禁止 AI 常见紫/蓝渐变
- **反 emoji 政策**：禁止 emoji，用 Radix/Phosphor 图标替代
- **CSS Grid 优先**：禁止复杂的 flexbox 百分比数学（`w-[calc(33%-1rem)]`），用 `grid grid-cols-3 gap-6`
- **Viewport 稳定性**：禁止 `h-screen` 全高 Hero，用 `min-h-[100dvh]` 避免移动端 Safari 布局跳动
- **RSC 安全**：全局状态仅限 Client Component，交互式 UI 必须以 `''use client''` 隔离
- **依赖检查 [强制]**：使用任何第三方库前必须先检查 `package.json`，缺失时输出安装命令

### 3.4 web-design-guidelines

**简介**：审查 UI 代码是否符合 Web Interface Guidelines 标准（由 Vercel Labs 社区维护），用于无障碍审计、UX 检查等。

**核心能力**：
- 自动检测无障碍问题：对比度不足、缺少 aria 标签、键盘导航缺失、`<input>` 缺少关联 `<label>`
- 检查 UX 最佳实践：点击区域不小于 44px、错误提示关联 `aria-describedby`、表单提交按钮可辨识
- 提供 WAI-ARIA 合规建议

### 3.5 web-dev

**简介**：创建具有高设计质量的生产级 Web 界面，适合"从零构建"场景——全新网站、页面、WebApp。

**核心能力**：
- 自动生成完整项目结构
- 注重代码质量与设计一致性
- 适合快速原型和 MVP 构建

### 3.6 css-animations

**简介**：CSS 动画适配器模式 Skill，解决 CSS 动画在预览和渲染中需要「确定性 seek」的问题。

**核心能力**：
- 精细控制 CSS-only 动画的时序（animation-delay、animation-fill-mode、animation-play-state）
- 使用 CSS 自定义属性 + `animation-delay: calc(var(--index) * 100ms)` 实现交错动画
- 与 GSAP / Anime.js 协同使用

:::warning 设计 Skills 工作流建议
设计类 Skills 的最佳使用方式是**链式调用**：先用 `/teach-impeccable` 收集上下文，再用 frontend-design 出方案，用 `/critique` 审查，最后用 `/polish` 打磨。单独使用任何一个效果都远不如组合。
:::

---

## 四、构建工具 & 框架 Skills（4 款）

### 4.1 vite-plus

**简介**：将前端仓库对齐到标准 Vite+ 工作流，包括 `vp` CLI、`vite-plus/test` 等。

**核心能力**：
- 自动化项目标准化：将 package.json scripts 对齐到 `vp` 规范
- 统一 CI、测试、打包、Hook 流程
- 用 Vite+ 等价物替换直接调用的包管理器和 Vitest 命令

### 4.2 unocss

**简介**：UnoCSS 即时原子 CSS 引擎，Tailwind CSS 的超集。支持 Wind、Icons、Attributify 等预设。

**核心能力**：
- 配置 rules、shortcuts 和 variants
- UnoCSS Icons 预设实现按需加载图标，无需引入整个 @iconify 包
- 从 Tailwind 迁移到 UnoCSS 的完整指导

### 4.3 vitepress

**简介**：VitePress 静态站点生成器，由 Vite + Vue 驱动，适合搭建文档站点。

**核心能力**：
- 配置侧边栏、导航栏、主题
- 编写带 Vue 组件的 Markdown 文档
- 带 Props 表格和 Live Demo 的组件文档模板

### 4.4 bun-runtime

**简介**：Bun 作为运行时、包管理器、打包器和测试运行器的使用指导。Anthropic 官方 Claude Code 插件之一。

**核心能力**：
- 包安装速度是 npm/pnpm 的 25-30 倍
- 内置 TypeScript 和 JSX 支持，零配置
- CI 从 npm 切换到 Bun 后，构建时间从数分钟缩短到数十秒
- Bun 与 Node 原生模块的兼容性注意事项及 workaround

---

## 五、实用工具 Skills（4 款）

### 5.1 better-icons

**简介**：Agent Skills 生态的 Iconify 搜索工具，覆盖 200+ 图标库。支持自然语言搜索：描述「moon icon with stars」即可获取多个候选 SVG，无需知道图标名称或浏览图标库。

### 5.2 find-skills

**简介**：Agent Skills 的「搜索引擎」。根据你的需求描述，自动从 claude-plugins.dev 等注册中心的数千个 Skills 中检索并推荐合适的 Skill。社区版本的 skills-discovery 已被安装 6.5K 次，支持跨平台（Claude Code、Cursor、Codex 等）。

### 5.3 skill-creator

**简介**：Anthropic 官方出品的 Skill 创建工具（SKILL.md 引导式生成器），来自 anthropics/skills 仓库。Claude Code 中位于 `document-skills@anthropic-agent-skills` 插件内。

Anthropic 官方指南给出了 5 步创建流程：
1. 明确需求：这个 Skill 解决什么具体问题？（好例子：「从 PDF 中提取财务数据并格式化为 CSV」 坏例子：「帮我处理财务」）
2. 写 name：小写加连字符（如 `pdf-editor`、`brand-guidelines`）
3. 写 description：description 是唯一影响 Skill 触发判断的字段，需要包含具体动词、触发场景和能力边界
4. 写 SKILL.md 主体：使用 Markdown 标题、列表、代码块的层次化结构
5. 上传并验证：放入 `.agents/skills/` 目录自动生效

**社区评价**："Skill Creator 在整个生态中的角色好比 Webpack 之于前端——虽然你手动也能写 SKILL.md，但用它创建可以确保格式合规、触发条件准确、评估标准完整。"

### 5.4 slidev

**简介**：Slidev 面向开发者的 Web 幻灯片 Skill，用 Markdown + Vue 组件制作演示文稿。支持代码高亮、逐行动画、演讲者模式、录屏和 PDF 导出。

---

## 六、安装与管理

### 安装方式

Agent Skills 的安装因平台而异，但都极为简单：

**Claude Code**：
```bash
/plugin marketplace add anthropics/skills
/plugin install document-skills@anthropic-agent-skills
```

**Cursor / Codex / OpenCode 等共享平台**（安装到 `.agents/skills/`）：
```bash
npx skills-installer add @anthropics/claude-code/frontend-design
```

**Claude.ai**：付费计划用户的所有 Skills 自动内置可用。

### 管理原则

- **按需安装，7-10 个为最佳范围**：Skills 越多，触发匹配精度越低
- **设计类 + 编码类搭配**：每个前端项目建议至少 2 个设计类 Skill + 核心框架 Skill
- **定期审查**：项目结束后移除不再相关的领域 Skill
- **善用 find-skills**：遇到新需求先搜索，大概率有现成方案

---

## 七、使用心得与总结

### Skills 的核心价值：上下文专业化

Skills 机制最大的价值不是替代 Prompt，而是在需要时提供**刚好够用的领域知识**。同一个「写 Vue 组件」的任务，加载 vue + vue-best-practices 后 AI 自动使用 TypeScript 类型注解、`<script setup>` 语法、类型安全的 props 定义——而这些规则不需要你每次写进 Prompt。

Anthropic 官方将 Skills 定位为"可复用的专业知识包"，而非一次性 Prompt。这个定位非常精准：Skills 的本质是把反复使用的专业指导封装为按需加载的模块，避免每次都从零描述业务规范。

### 设计 Skills 的独特价值

frontend-design + impeccable + design-taste-frontend 这一设计 Skill 链的使用，让开发者——即使是"非设计师"——也能产出有辨识度的界面。其中 impeccable 的 `/audit` 和 `/critique` 命令尤为实用：焦点管理、空状态引导、加载骨架屏、按钮层级权重——这些容易被忽略的细节，AI 在 Skill 加持下能够系统性检查。

### 工具链标准化的长期收益

vite-plus 和 bun-runtime 这类工具 Skills 让项目配置从"翻阅文档 + StackOverflow"变成自动对齐标准。标准化工作流的核心价值不在"少写几行配置"，而在**保证一致性**——新成员拉取代码后，开发体验与老成员完全一致。

### 黄金法则

1. **不要贪多**：7-10 个 Skill 是最佳范围
2. **设计+编码搭配**：每个前端项目至少配 2 个设计类 + 核心框架 Skill
3. **定期清理**：完成对应阶段后移除不再需要的领域 Skill
4. **链式调用**：设计类 Skills 配合使用效果远超单独使用

### 最终建议

Agent Skills 生态正在快速发展——从 Anthropic 2025 年 10 月发布 Skills 机制，到 12 月开放为标准（agentskills.io），再到 2026 年社区涌现数百个插件和数千个 Skills，不过短短半年。

如果你刚开始接触 Agent Skills，强烈建议从 **vue + vue-best-practices + frontend-design + impeccable** 四件套开始——这四款的组合体验最成熟、社区验证最充分。当你熟悉了它们的运作方式后再逐步扩展到其他领域 Skills。
',
    word_count = 4170
WHERE slug = 'ide-skills-guide';

UPDATE posts
SET description = '读懂 Linux 内核源码的三件套：巨大的 struct 组合代替继承、函数指针表实现虚派发、container_of 宏从嵌入成员找回完整对象。',
    content = '> Linux 内核如今已超过 4000 万行代码，是人类历史上规模最大的开源协作项目之一。这 4000 万行里，藏着同一套反复出现的骨架：巨大的 struct、嵌套的函数指针、神秘的 `container_of` 宏。搞懂它们，你就摸到了这座庞然大物的脊梁。

---

## 一、struct 是内核的"对象"

C 没有类，内核用 struct 模拟一切。

以网络层为例，`struct sk_buff` 是一个描述网络数据包的巨型结构体，源码里长达 200+ 字段。它承载了数据包从网卡驱动到 TCP 栈再到用户空间的全程生命周期。

```c
// include/linux/skbuff.h（简化）
struct sk_buff {
    struct sk_buff      *next;
    struct sk_buff      *prev;

    ktime_t             tstamp;
    struct net_device   *dev;

    unsigned int        len, data_len;
    __u16               protocol;

    unsigned char       *head, *data, *tail, *end;
    // ... 200+ 个字段
};
```

再看字符设备驱动：

```c
// include/linux/cdev.h
struct cdev {
    struct kobject          kobj;
    struct module           *owner;
    const struct file_operations *ops;  // ← 函数指针表
    struct list_head        list;
    dev_t                   dev;
    unsigned int            count;
};
```

`cdev` 嵌套了 `kobject`（设备模型基类）、`list_head`（侵入式链表节点）、`file_operations`（操作函数表）。这三种模式几乎贯穿整个内核，值得单独展开。

---

## 二、函数指针：内核的"虚函数表"

内核大量使用函数指针结构体实现多态，最典型的是 `file_operations`：

```c
// include/linux/fs.h（节选）
struct file_operations {
    struct module *owner;
    loff_t  (*llseek)   (struct file *, loff_t, int);
    ssize_t (*read)     (struct file *, char __user *, size_t, loff_t *);
    ssize_t (*write)    (struct file *, const char __user *, size_t, loff_t *);
    long    (*unlocked_ioctl)(struct file *, unsigned int, unsigned long);
    int     (*open)     (struct inode *, struct file *);
    int     (*release)  (struct inode *, struct file *);
    // ...
};
```

驱动开发者只需要填充自己关心的字段：

```c
static const struct file_operations mydev_fops = {
    .owner   = THIS_MODULE,
    .open    = mydev_open,
    .read    = mydev_read,
    .write   = mydev_write,
    .release = mydev_release,
};
```

当用户调用 `read(fd, buf, len)`，内核路径是：

```text
sys_read()
  → vfs_read()
    → file->f_op->read()   ← 函数指针调用，分发到驱动
      → mydev_read()
```

这就是内核的"动态派发"。不同类型的文件（字符设备、块设备、socket、管道……）共享同一套 VFS 接口，靠函数指针实现差异化行为。

类似的还有：

| 结构体 | 用途 |
|--------|------|
| `struct net_device_ops` | 网卡驱动操作集 |
| `struct inode_operations` | 文件系统 inode 操作 |
| `struct bus_type` | 总线驱动模型 |
| `struct platform_driver` | platform 总线驱动 |
| `struct irq_chip` | 中断控制器抽象 |

---

## 三、侵入式链表与 container_of

内核链表是"侵入式"的：不是链表持有数据，而是数据结构里嵌入链表节点。

```c
// include/linux/list.h
struct list_head {
    struct list_head *next, *prev;
};
```

你的结构体这样用：

```c
struct task_struct {
    // ...
    struct list_head    tasks;      // 进程链表节点
    struct list_head    children;   // 子进程链表
    struct list_head    sibling;    // 兄弟进程链表
    // ...
};
```

所有进程通过 `tasks` 链表串在一起。遍历时你拿到的是 `list_head *`，但你需要整个 `task_struct`——这时候就需要 `container_of`。

### container_of 的魔法

```c
// include/linux/kernel.h
#define container_of(ptr, type, member) ({          \
    void *__mptr = (void *)(ptr);                   \
    ((type *)(__mptr - offsetof(type, member))); })
```

三个参数：
- `ptr`：指向嵌入成员的指针
- `type`：外层结构体类型
- `member`：该成员在结构体中的字段名

原理：利用 `offsetof` 算出成员在结构体内的偏移，用指针减去偏移，得到结构体首地址。

```text
内存布局：
┌─────────────────────────┐ ← task_struct 首地址（我们要找的）
│  ...其他字段...           │
│  pid                    │
│  ...                    │
├─────────────────────────┤ ← tasks 的地址（ptr 指向这里）
│  tasks.next             │
│  tasks.prev             │
├─────────────────────────┤
│  ...后续字段...           │
└─────────────────────────┘

container_of(ptr, struct task_struct, tasks)
= ptr - offsetof(struct task_struct, tasks)
= task_struct 首地址 ✓
```

实际使用时，内核封装了 `list_entry`（本质是 `container_of` 的别名）和便捷的遍历宏：

```c
// 遍历所有进程（init_task 是进程 0）
struct task_struct *task;
list_for_each_entry(task, &init_task.tasks, tasks) {
    printk("pid=%d comm=%s\n", task->pid, task->comm);
}
```

`list_for_each_entry` 展开后就是循环 + `container_of`，将链表节点指针还原为完整结构体。

---

## 四、三者如何协作：以字符驱动为例

```c
// 完整的字符设备驱动骨架
struct mydev_data {
    struct cdev     cdev;       // ← 嵌入 cdev，用于 container_of
    struct list_head list;      // ← 嵌入链表节点
    int             minor;
    // 私有数据...
};

static int mydev_open(struct inode *inode, struct file *file)
{
    struct mydev_data *data;

    // inode->i_cdev 指向 cdev 成员
    // container_of 找回外层的 mydev_data
    data = container_of(inode->i_cdev, struct mydev_data, cdev);

    file->private_data = data;  // 存到 file，后续 read/write 直接用
    return 0;
}

static const struct file_operations mydev_fops = {
    .owner   = THIS_MODULE,
    .open    = mydev_open,
    // ...
};
```

整个流程：
1. 注册时把 `mydev_data.cdev` 注册到内核，内核记住 `cdev *`
2. 用户 `open()` 时内核找到对应 `cdev *`，调用 `ops->open`
3. 驱动用 `container_of` 从 `cdev *` 找回整个 `mydev_data`，拿到私有数据

这是内核里最常见的模式，`i2c_client`、`platform_device`、`net_device` 都是这么玩的。

---

## 五、为什么这样设计？

**没有 vtable overhead**：函数指针结构体是纯 C 实现的虚表，没有 C++ RTTI 开销，适合对性能和内存极其敏感的内核环境。

**侵入式链表零额外分配**：节点嵌在对象里，不需要为链表额外 malloc 节点，减少碎片，也减少缓存 miss（数据和链表指针在同一块内存）。

**container_of 零运行时开销**：`offsetof` 在编译期计算，运行时只有一次减法，性能与直接指针相当。

**统一接口，无限多态**：同一个 `file_operations` 接口，背后可以是 ext4、tmpfs、/proc、socket——VFS 不需要知道细节，函数指针搞定一切。

---

## 小结

Linux 内核用三个 C 语言技巧构建了完整的面向对象体系：

- **struct 嵌套**：组合代替继承，`kobject` 是所有设备的"基类"
- **函数指针表**：`file_operations`/`inode_operations` 等是编译期确定的虚函数表
- **container_of**：从嵌入成员指针找回完整对象，是侵入式数据结构的核心手段

读懂这三件套，内核里大量"魔法"代码就变得直白了。下次看到 `container_of`，不要慌——减一个偏移，如此而已。
',
    word_count = 1359
WHERE slug = 'linux-kernel-skeleton-struct-funcptr-container_of';

UPDATE posts
SET description = '从编译器视角解析 Astro 5 的 Islands 架构实现原理，Content Layer API 的 Vite 插件机制，Server Islands 的流式渲染，以及如何在 Cloudflare Workers + D1 边缘环境下榨干性能。',
    content = '> 本文不是入门教程。如果你已经用过 Astro 建过站，想知道它底层**为什么**这样工作——这篇文章给你答案。

---

## 一、Islands 架构的本质：不是"孤岛"，是编译期的 hydration 声明

"Islands Architecture" 这个词是 Jason Miller 在 2020 年提出的，但 Astro 把它落地成了一套严格的编译时合约。很多人的理解停留在"静态 HTML 里嵌了几个交互组件"，这个描述准确但肤浅。

### Astro 编译器做了什么

`.astro` 文件经过编译后产出两样东西：
1. 一段 **服务端渲染函数**（用于生成 HTML）
2. 零个或多个 **hydration manifest 条目**

当你写：

```astro
---
import Counter from ''./Counter.tsx''
---
<Counter client:load />
```

Astro 编译器（`@astrojs/compiler`，基于 Go + WASM）会：

1. 在 SSR 阶段渲染 `<Counter>` 的**初始 HTML**（调用框架的 `renderToString`）
2. 生成一个 `<astro-island>` 自定义元素包裹它：
   ```html
   <astro-island
     uid="abc123"
     component-url="/_astro/Counter.abc123.js"
     component-export="default"
     renderer-url="/@id/@astrojs/react/client.js"
     props=''{"initialCount":0}''
     stra="load"
   >
     <!-- 服务端渲染的初始 HTML -->
     <div>Count: 0</div>
   </astro-island>
   ```
3. 在 `<head>` 注入 `astro-islands` 的 runtime（约 1KB），负责扫描并 hydrate 这些自定义元素

关键点：**`client:*` 指令不是运行时的属性，而是 Vite 构建阶段的代码分割信号**。Astro 的 Vite 插件会把每个带 `client:*` 的组件作为独立 entry point，生成对应的 chunk。没有 `client:*` 的组件，其 JS 代码**不会出现在任何 bundle 里**。

### hydration 时机的控制

| 指令 | 触发时机 | 底层机制 |
|------|----------|----------|
| `client:load` | 页面加载完成 | `requestIdleCallback` 或 `setTimeout(0)` |
| `client:idle` | 浏览器空闲 | `requestIdleCallback`，fallback `setTimeout(200)` |
| `client:visible` | 进入视口 | `IntersectionObserver` |
| `client:media` | 媒体查询匹配 | `matchMedia().addEventListener` |
| `client:only` | 仅客户端渲染 | 跳过 SSR，直接 hydrate |

`astro-islands` runtime 的核心逻辑（简化版）：

```js
class AstroIsland extends HTMLElement {
  async connectedCallback() {
    const strategy = this.getAttribute(''stra'')
    if (strategy === ''load'') {
      await this.hydrate()
    } else if (strategy === ''visible'') {
      const io = new IntersectionObserver(async (entries) => {
        if (entries[0].isIntersecting) {
          io.disconnect()
          await this.hydrate()
        }
      })
      io.observe(this)
    }
    // ...
  }
}
```

### 与 Next.js RSC 的本质差异

这是一个值得深究的对比，两者解决了同一个问题（减少客户端 JS），但路径完全不同：

| | Astro Islands | Next.js RSC |
|---|---|---|
| **边界声明** | 组件级别，`client:*` | 文件级别，`"use client"` |
| **数据流向** | Server → HTML → Client hydrate | Server Component tree，props 序列化跨边界 |
| **框架耦合** | 框架无关（React/Vue/Svelte 混用） | React 专有（RSC Protocol） |
| **默认行为** | 默认全静态，客户端交互是例外 | 默认服务端，`"use client"` 推入客户端 |
| **Hydration 粒度** | 精确到每个 island | 整个 Client Component 子树 |
| **状态共享** | 无框架内置方案（需 nanostores 等） | Context / Zustand 可跨 RSC 边界 |

:::tip 关键洞见
RSC 的 `"use client"` 是一个"往下传染"的标记——一旦标记，整个子树都跑在客户端。而 Astro 的 `client:*` 是一个"精确注射"——只有这一个组件被 hydrate，它的子组件如果没有 `client:*` 就不会被 hydrate（除非框架自己处理）。
:::

---

## 二、Content Layer API 内部机制：为什么它比 glob() 快

### v1（Content Collections）vs v2（Content Layer）的根本区别

Astro v1/v2 的 Content Collections 本质上是 `Astro.glob()` 的类型安全包装——在构建时扫描文件系统，把所有 `.md`/`.mdx` 文件读入内存，然后校验 schema。

Astro v3 引入 Content Layer，根本性的改变是**引入了持久化缓存层**（`.astro/content.db`，SQLite）。

```text
Astro v1 Content Collections:
构建启动 → 扫描所有文件 → 全量读取 → 全量校验 → 生成类型

Astro v5 Content Layer:
构建启动 → 检查文件 mtime → 只处理变更文件 → 增量写入 SQLite → 生成类型
```

对于有 500 篇文章的博客，冷启动可能差不多，但热构建（只改了一篇文章）速度差异可以是 10x 以上。

### Loader 机制

`defineCollection` 现在接受一个 `loader` 参数：

```ts
// astro.config.mjs
import { defineCollection, z } from ''astro:content''
import { glob } from ''astro/loaders''

const blog = defineCollection({
  loader: glob({ pattern: ''**/*.md'', base: ''./src/content/blog'' }),
  schema: z.object({
    title: z.string(),
    pubDate: z.date(),
    tags: z.array(z.string()).default([]),
  }),
})
```

内置的 `glob` loader 使用 `chokidar` 监听文件变化，在 dev 模式下增量更新缓存。

**自定义 loader 从外部 API 拉数据**：

```ts
// src/loaders/notion-loader.ts
import type { Loader } from ''astro/loaders''

export function notionLoader(databaseId: string): Loader {
  return {
    name: ''notion-loader'',
    async load({ store, meta, logger }) {
      // meta 存储上次同步的 cursor，实现增量同步
      const lastSyncTime = meta.get(''lastSync'')
      
      logger.info(`Loading Notion database ${databaseId}`)
      
      const pages = await fetchNotionPages(databaseId, {
        filter: lastSyncTime ? {
          timestamp: ''last_edited_time'',
          last_edited_time: { after: lastSyncTime }
        } : undefined
      })
      
      for (const page of pages) {
        store.set({
          id: page.id,
          data: transformNotionPage(page),
          // rendered 字段：提供预渲染的 HTML
          rendered: {
            html: await renderNotionBlocks(page.id),
            metadata: { headings: [] }
          }
        })
      }
      
      meta.set(''lastSync'', new Date().toISOString())
    }
  }
}
```

:::tip 关键洞见
`store.set()` 写入的是 SQLite，不是内存。这意味着即使 Astro 构建进程重启，缓存依然有效。Content Layer 的增量构建是**真正意义上的增量**，而不是进程级别的内存缓存。
:::

### schema 验证：构建时 vs 运行时

Content Layer 的 schema 验证发生在**loader 调用时**（构建期），而不是你访问数据时。这意味着：

- 类型错误在 `astro build` 时就爆出来，不会到运行时
- 但 `z.transform()` 的副作用（比如计算 readingTime）也在构建期执行，结果被持久化

```ts
schema: z.object({
  content: z.string(),
  // 这个 transform 在构建期执行一次，结果存入 SQLite
  readingTime: z.string().transform(content => 
    Math.ceil(content.split(/\s+/).length / 200) + '' min''
  )
})
```

---

## 三、Server Islands：不是 RSC，是"延迟的 SSR 片段"

Astro 5 的 Server Islands（`server:defer`）解决了一个具体问题：**有些内容是个性化的（用户相关），但你不想因为它阻塞整个页面的 SSR**。

### 实现原理

```astro
---
import UserCart from ''./UserCart.astro''
---
<UserCart server:defer>
  <div slot="fallback">Loading cart...</div>
</UserCart>
```

编译后的行为：
1. 服务端首次渲染：`<UserCart>` 被替换成 fallback 内容 + 一个 `<script>` 标签
2. 这个 script 在浏览器执行时，向服务端发起一个 `GET /_server-islands/UserCart?props=...` 请求
3. 服务端单独渲染 `UserCart.astro`，返回 HTML 片段
4. 浏览器用这个 HTML 替换 fallback

```text
初始响应 (TTFB 快):
<div>Loading cart...</div>
<script>fetch(''/_server-islands/UserCart?...'')</script>

浏览器请求后替换:
<div class="cart">3 items</div>
```

### 与 RSC Suspense 的对比

| | Server Islands (`server:defer`) | RSC + Suspense |
|---|---|---|
| **传输格式** | 纯 HTML 片段 | RSC Payload（特殊序列化格式） |
| **框架依赖** | 无（Astro 原生） | React 专有 |
| **状态同步** | 无（每次全量渲染片段） | React 状态树可以 partial update |
| **适用场景** | 个性化静态片段 | 需要客户端状态的动态内容 |

:::tip 关键洞见
Server Islands 是"先给你完整 HTML，再补个性化片段"的模式。它不能替代需要实时状态同步的 RSC 场景，但对于"用户头像"、"购物车数量"这类**读多写少**的个性化内容，它比 RSC 更简单、更框架无关。
:::

---

## 四、构建产物分析：partial hydration 如何影响 bundle

### 用 `--verbose` 看 hydration 地图

```bash
astro build --verbose 2>&1 | grep "hydration"
```

更直接的方式是分析 `.astro/chunks/` 目录：

```bash
# 查看所有被 hydrate 的组件
ls .astro/chunks/ | grep -v "pages\|layouts\|astro"

# 分析 bundle 大小
du -sh dist/_astro/*.js | sort -h
```

典型的 Astro 项目构建产物：

```text
dist/
├── _astro/
│   ├── hoisted.abc123.js      # 页面级 <script> 标签内容
│   ├── Counter.def456.js      # client:load 的 React 组件
│   └── SearchModal.ghi789.js  # client:visible 的 Vue 组件
└── index.html                 # 几乎全是静态 HTML
```

注意：每个 island 有独立的 JS chunk，但它们**共享 framework runtime**。如果你有 10 个 React island，React 的 runtime 只被加载一次（通过 `modulepreload`）。

### Tree-shaking 在 Astro 中的特殊性

Astro 的 tree-shaking 有两个层次：

1. **组件级别**：没有 `client:*` 的组件，其完整的客户端 JS 不进 bundle
2. **框架级别**：如果你只用了 `client:only`（跳过 SSR），那么框架的 SSR 部分（`react-dom/server`）也不进 server bundle

```ts
// astro.config.mjs
export default defineConfig({
  integrations: [
    react({
      // 只有这些组件需要 SSR，其他 React 组件用 client:only
      // 这样可以减小 server bundle
      include: [''**/interactive/*.tsx'']
    })
  ]
})
```

### 真正影响 LCP 的不是 bundle size，是 hydration blocking

一个常见误区：认为减少 JS 体积就能提升 LCP。实际上，LCP 是**最大内容元素渲染完成的时间**，和 JS hydration 无关（除非你的最大元素依赖 JS 渲染）。

Astro 对 LCP 的真正贡献是：**初始 HTML 就包含完整内容**，浏览器不需要等 JS 执行就能渲染最大元素。

---

## 五、Cloudflare Workers + D1 集成：adapter 做了什么

### `@astrojs/cloudflare` adapter 的工作原理

```ts
// astro.config.mjs
import cloudflare from ''@astrojs/cloudflare''

export default defineConfig({
  output: ''server'', // 或 ''hybrid''
  adapter: cloudflare({
    mode: ''directory'', // 或 ''advanced''
    functionPerRoute: false,
  })
})
```

adapter 在 `astro build` 后做了这些事：

1. 把每个 SSR 路由的处理函数包装成 **Workers fetch handler**：
   ```js
   // dist/_worker.js（简化）
   export default {
     async fetch(request, env, ctx) {
       const url = new URL(request.url)
       // 路由分发
       if (url.pathname === ''/blog/[slug]'') {
         return handleBlogPost(request, env, ctx)
       }
       // fallback 到静态资源
       return env.ASSETS.fetch(request)
     }
   }
   ```

2. 将构建产物组织成 Cloudflare Pages Functions 的目录结构（`mode: ''directory''`）或单文件 Worker（`mode: ''advanced''`）

3. 注入 `getRuntime()` 辅助函数，用于在 Astro 组件里访问 Workers runtime

### D1 访问

```astro
---
// src/pages/blog/[slug].astro
const runtime = Astro.locals.runtime
const db = runtime.env.DB  // D1 binding，在 wrangler.toml 里配置

const post = await db.prepare(
  ''SELECT * FROM posts WHERE slug = ?''
).bind(Astro.params.slug).first()

if (!post) return Astro.redirect(''/404'')
---
```

`wrangler.toml` 配置：
```toml
[[d1_databases]]
binding = "DB"
database_name = "my-blog"
database_id = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```

### Edge Runtime 限制与替代方案

Workers 运行在 V8 isolate，不是 Node.js。常见的坑：

| Node.js API | Workers 替代 |
|-------------|-------------|
| `crypto.createHash()` | `crypto.subtle.digest()` (Web Crypto API) |
| `Buffer.from()` | `new Uint8Array()` 或 `TextEncoder` |
| `fs.readFile()` | 不支持，文件在构建期处理 |
| `process.env` | `import.meta.env`（构建期）或 `env` binding（运行时） |
| `path.join()` | URL 字符串操作，或 polyfill |

```ts
// ❌ 在 Workers 里不工作
import { createHash } from ''crypto''
const hash = createHash(''sha256'').update(data).digest(''hex'')

// ✅ Web Crypto API
const hashBuffer = await crypto.subtle.digest(''SHA-256'', 
  new TextEncoder().encode(data))
const hashArray = Array.from(new Uint8Array(hashBuffer))
const hash = hashArray.map(b => b.toString(16).padStart(2, ''0'')).join('''')
```

### Workers KV 缓存 SSR 结果

对于低频更新的页面，可以用 KV 缓存整个 SSR 输出：

```ts
// src/middleware/index.ts
import type { MiddlewareHandler } from ''astro''

export const onRequest: MiddlewareHandler = async (context, next) => {
  const { runtime } = context.locals
  const cacheKey = `ssr:${context.url.pathname}`
  
  // 尝试命中缓存
  const cached = await runtime.env.KV.get(cacheKey)
  if (cached) {
    return new Response(cached, {
      headers: { ''Content-Type'': ''text/html'', ''X-Cache'': ''HIT'' }
    })
  }
  
  const response = await next()
  const html = await response.text()
  
  // 缓存 10 分钟
  await runtime.env.KV.put(cacheKey, html, { expirationTtl: 600 })
  
  return new Response(html, response)
}
```

---

## 六、性能数据：为什么更快，不只是"更快"

### 典型 Lighthouse 分数范围

基于社区实测数据（内容型博客，非 SPA）：

| 指标 | Astro（纯静态） | Next.js（App Router） | Astro（SSR + Cloudflare） |
|------|---------------|----------------------|--------------------------|
| LCP | 0.8-1.2s | 1.5-2.5s | 1.0-1.8s |
| TBT | < 50ms | 100-300ms | < 80ms |
| CLS | 0 | 0.05-0.1 | 0 |
| Performance Score | 95-100 | 75-90 | 90-98 |

这些数字不是绝对的，取决于内容复杂度和图片优化程度。

### 本质原因分析

**LCP 差异**：Next.js App Router 即使是服务端组件，也需要在浏览器端执行 React 的 hydration（reconciliation）才能变成可交互的。这个过程会阻塞主线程，延迟 LCP 元素的渲染完成时机（即使 HTML 已经在，LCP 的"渲染完成"在浏览器眼里有时与交互就绪有关）。

**TBT 差异**：TBT（Total Blocking Time）直接反映 JS 执行对主线程的占用。Next.js 需要 hydrate 整个应用（即使用 RSC 减少了 payload），而 Astro 只 hydrate 标记了 `client:*` 的组件，JS 执行总量少一个数量级。

:::tip 关键洞见
Astro 的性能优势不来自"更好的压缩"或"更快的网络"，而来自**结构性的 JS 减少**。一个没有任何 `client:*` 的 Astro 页面，发送到浏览器的 JS 只有 `astro-islands` runtime 的约 1KB，无论页面有多少组件。
:::

---

## 七、真实踩坑记录

### 坑 1：`client:visible` 与 IntersectionObserver 的内存泄漏

**场景**：列表页有几十个 `client:visible` 的卡片组件，用户快速滚动后内存占用持续增长。

**原因**：`astro-islands` runtime 在 hydration 完成后会调用 `io.disconnect()`，但如果组件在 hydration 过程中被**从 DOM 移除**（比如虚拟滚动、路由切换），observer 没有机会 disconnect，持有对 DOM 节点的引用。

**修复方式**：
```js
// 使用 client:visible 时，如果父容器会被销毁，改用 client:load
// 或者给父容器加 key，强制重建而不是复用
```

更根本的做法是避免在会被频繁卸载的容器里用 `client:visible`。

### 坑 2：`import.meta.env` 在 Cloudflare Workers 里的行为差异

在 Node.js 环境（开发模式）：
```ts
import.meta.env.SECRET_KEY  // 来自 .env 文件，构建期注入
```

在 Cloudflare Workers（生产）：
```ts
import.meta.env.SECRET_KEY  // 只包含构建期已知的值
// 运行时的 secrets 必须通过 env binding 访问：
Astro.locals.runtime.env.SECRET_KEY
```

**具体表现**：你在 `.dev.vars`（Workers 本地开发的 secrets 文件）里设置了变量，`wrangler dev` 下 `import.meta.env` 能读到，但部署到生产后就变成 `undefined`。正确做法是所有运行时 secrets 都通过 `runtime.env` 访问。

### 坑 3：Content Collections 的 slug 生成规则

Astro 默认从文件路径生成 slug：

```text
src/content/blog/2024/hello-world.md → slug: "2024/hello-world"
src/content/blog/你好世界.md → slug: "ni-hao-shi-jie"  # pinyin 转换！
```

Unicode 文件名会被转换成 pinyin（用的是 `pinyin-pro`），这个行为在 v3 之前没有文档说明，导致用中文文件名的用户 URL 发生意外变化。

**解决方案**：显式在 frontmatter 里设置 `slug` 字段，不依赖自动生成：
```yaml
---
title: 你好世界
slug: hello-world-zh  # 明确指定
---
```

在 Content Layer（v5）里，`id` 替代了 `slug` 的角色，行为更可预测：直接用文件路径（不做 unicode 转换），但路径分隔符 `/` 会保留在 id 里。

### 坑 4：`getStaticPaths` 在 hybrid 模式下的陷阱

当 `output: ''hybrid''` 时，大多数路由是静态的，但有些是 SSR 的（用 `export const prerender = false`）。

陷阱：如果一个动态路由同时有 `getStaticPaths`**和** `export const prerender = false`，Astro 会**忽略** `getStaticPaths` 并把它当 SSR 路由处理——不报错，静默降级。

```astro
---
// ❌ 这个 getStaticPaths 会被忽略！
export const prerender = false
export async function getStaticPaths() {
  return [{ params: { slug: ''hello'' } }]
}
---
```

Astro 应该在这种情况下报警告，但目前（v5.7）不会。排查方式：检查 `dist/` 目录，看是否生成了对应的静态 HTML 文件。

---

## 总结

Astro 5 的核心哲学是**把尽可能多的工作推到构建期**，让运行时（无论是浏览器还是 Edge Worker）做的事情尽可能少。Islands 架构是这个哲学在客户端 hydration 上的体现，Content Layer 是在数据处理上的体现，Server Islands 则是在个性化内容上的折中方案。

在 Cloudflare Workers 边缘环境下，这套哲学与平台的"无状态、快冷启动"特性高度契合——大部分请求命中 CDN 缓存或只执行少量数据库查询，Worker isolate 的冷启动成本因此被最小化。

如果你在用 Astro 构建内容驱动的站点，值得花时间真正理解这些机制，而不只是跟着文档走。很多"为什么我的页面变慢了"的问题，根源都在于对 hydration 边界或构建时 vs 运行时的误解。
',
    word_count = 3649
WHERE slug = 'astro-complete-guide-2025';

UPDATE posts
SET description = 'System prompt 怎么写、Few-shot 怎么设计、Chain-of-Thought 原理，以及常见失败模式和调试方法。',
    content = '> TL;DR：LLM 不是指令跟随机器，是概率下一词预测器。理解这一点，才能写出真正有效的 prompt。

## 认知基础：LLM 是什么

LLM（大语言模型）的本质是**概率模型**：给定前文，预测下一个 token 的概率分布。它从海量文本学到的是"什么样的文字在统计上应该接在这段文字后面"，而不是在执行你的指令。

这个认知影响一切后续的 prompt 设计决策。

## System Prompt 的作用域与局限

System prompt 是对话开始时设置的"角色说明"，在 Chat 格式下位于 `system` role。

**它能做什么：**
- 设定角色和语气（"你是一个严格的代码审查员"）
- 建立输出格式约定（"始终用 JSON 回复"）
- 提供领域背景知识
- 设定行为边界

**它做不到的：**
- 完全阻止越狱（jailbreak）
- 保证长对话中指令始终被遵循（指令遗忘）
- 覆盖训练时形成的深层倾向（sycophancy）

```markdown
# 好的 System Prompt 结构
You are a senior backend engineer specializing in Go.

## Your role
- Review code for correctness, performance, and idioms
- Point out potential race conditions and nil pointer issues

## Output format
For each issue found:
1. **Severity**: [Critical/Major/Minor]
2. **Location**: file:line
3. **Issue**: brief description
4. **Fix**: concrete suggestion

## Constraints
- Only comment on actual problems, not style preferences
- If the code looks correct, say "LGTM" with a brief reason
```

## Instruction Following vs Role Playing vs In-context Learning

三种不同的机制，适合不同场景：

| 方式 | 原理 | 适合场景 |
|------|------|---------|
| Instruction Following | 直接描述任务要求 | 明确的单步任务 |
| Role Playing | 让模型扮演某角色 | 需要特定风格/视角 |
| In-context Learning | 给例子让模型归纳 | 有规律但难描述的任务 |

## Zero-shot / One-shot / Few-shot

**选择逻辑：**

```python
# Zero-shot：任务简单或模型能力强时
prompt = "将以下英文翻译为中文：Hello, world!"

# One-shot：给一个示例校准风格
prompt = """
翻译风格示例：
EN: The system encountered an unexpected error.
CN: 系统遭遇意外错误。

请翻译：The connection timed out after 30 seconds.
"""

# Few-shot：任务有微妙规律时
prompt = """
判断以下句子情感（考虑反讽）：

"这个产品真是太棒了，我的电脑崩了三次。" -> 负面
"虽然外观普通，但性能超出预期。" -> 正面
"又是一个让人热血沸腾的周一早晨。" -> 负面（反讽）

请判断：这次更新解决了旧 bug，又引入了两个新 bug。
"""
```

**Few-shot 的注意事项：**
- 例子数量：3-8 个通常足够，过多反而混淆
- 例子质量 > 数量：边缘案例比重复普通例子更有价值
- 顺序影响：模型对最后几个例子权重更高

## Chain-of-Thought（CoT）：让模型先想再说

CoT 核心思路：强迫模型生成中间推理步骤，而不是直接输出答案。

```markdown
# 不带 CoT（容易出错的复杂推理）
Q: 一家店有 23 个苹果，卖了 20 个，又进货了 6 个，现在有多少？
A: 9

# 带 CoT（更准确）
Q: 一家店有 23 个苹果，卖了 20 个，又进货了 6 个，现在有多少？
请一步步思考。
A: 
初始：23 个
卖出：23 - 20 = 3 个
进货：3 + 6 = 9 个
答案：9 个
```

**Zero-shot CoT**：简单加一句 "Let''s think step by step" 或 "请一步步思考" 就能显著提升推理质量。

**Self-consistency**：对同一问题生成多条推理路径，投票选最常见答案，准确率更高。

## Structured Output

强制模型输出结构化数据，减少解析不确定性。

**方法一：JSON mode（OpenAI API）**
```python
response = client.chat.completions.create(
    model="gpt-4o",
    response_format={"type": "json_object"},
    messages=[
        {"role": "system", "content": "你是数据提取器，始终返回 JSON"},
        {"role": "user", "content": f"从以下文本提取人名和日期：{text}"}
    ]
)
```

**方法二：Function Calling / Tool Use**
```python
tools = [{
    "type": "function",
    "function": {
        "name": "extract_person",
        "description": "提取人物信息",
        "parameters": {
            "type": "object",
            "properties": {
                "name": {"type": "string"},
                "age": {"type": "integer"},
                "occupation": {"type": "string"}
            },
            "required": ["name"]
        }
    }
}]
```

**方法三：Prompt 约束**（不依赖 API 特性）

要求输出严格的 JSON 格式，不要添加任何额外文字，直接输出 JSON 对象。

## 参数实际意义

```python
# Temperature：控制随机性
# 0.0 = 贪心解码，总选概率最高的词（适合代码、事实查询）
# 0.7 = 适度随机（适合写作、对话）
# 1.0+ = 高随机性（适合创意、头脑风暴）
temperature = 0.7

# Top_p（nucleus sampling）：只从累计概率达到 p 的词集中采样
# 与 temperature 类似效果，通常只用一个
top_p = 0.9

# 实践建议：
# - 代码生成：temperature=0, top_p=1
# - 文本摘要：temperature=0.3
# - 创意写作：temperature=0.8-1.0
# - 不要同时调 temperature 和 top_p
```

## 常见失败模式

### 1. 幻觉（Hallucination）
模型生成听起来正确但实际错误的信息。
- **对策**：要求模型引用来源；对事实敏感的任务加 RAG；要求模型表达不确定性

### 2. 指令遗忘（Instruction Drift）
长对话中模型逐渐忽略 system prompt 中的约束。
- **对策**：重要指令在 user message 中重复；定期重置对话；使用 sliding window 时保留 system 部分

### 3. 越狱（Jailbreak）
通过角色扮演、假设情景等绕过安全限制。
- **对策**：输出层二次审查；不要把安全完全依赖 prompt；使用模型自带的安全过滤

### 4. Sycophancy（讨好倾向）
模型倾向于同意用户，即使用户是错的。

```python
# 对策：明确要求批判性审查
system_prompt = """你是严格的代码审查员。即使用户认为代码没问题，
你也必须独立评估，发现问题就直说。不要因为用户的判断而改变你的结论。"""
```

## 调试方法

**A/B 测试 prompt：**
```python
import anthropic

def eval_prompt(system_prompt, test_cases):
    client = anthropic.Anthropic()
    scores = []
    for case in test_cases:
        response = client.messages.create(
            model="claude-3-5-sonnet-20241022",
            max_tokens=1000,
            system=system_prompt,
            messages=[{"role": "user", "content": case["input"]}]
        )
        score = evaluate_with_llm(response.content[0].text, case["expected"])
        scores.append(score)
    return sum(scores) / len(scores)

score_v1 = eval_prompt(prompt_v1, test_cases)
score_v2 = eval_prompt(prompt_v2, test_cases)
print(f"V1: {score_v1:.2f}, V2: {score_v2:.2f}")
```

**用更强模型评估弱模型输出：**
```python
def evaluate_with_llm(output, expected_criteria):
    judge_prompt = f"""
评估以下输出是否满足标准（1-5分）：

输出：{output}

标准：{expected_criteria}

只输出数字 1-5，不要解释。
"""
    response = strong_model.complete(judge_prompt)
    return int(response.strip())
```

## 实用模板

```markdown
# 通用 System Prompt 框架
## 角色
你是 [具体角色描述]。

## 任务
你的主要任务是 [任务描述]。

## 输出格式
[具体格式要求，最好给示例]

## 约束条件
- [限制1]
- [限制2]
- 如果遇到 [边界情况]，则 [处理方式]

## 示例（可选）
Input: [示例输入]
Output: [示例输出]
```

## 总结

Prompt Engineering 的本质是**设计信息环境**，让模型的概率分布偏向你想要的输出。关键原则：

1. **明确 > 隐晦**：不要期望模型猜测你的意图
2. **示例 > 描述**：给一个例子胜过描述十条规则
3. **结构化输出**：减少后处理的不确定性
4. **CoT 推理**：复杂任务让模型先想再说
5. **测试驱动**：建立评估集，量化 prompt 改进效果
',
    word_count = 1713
WHERE slug = 'llm-prompt-engineering';

UPDATE posts
SET description = 'Retrieval-Augmented Generation 不只是「向量数据库 + LLM」，分块策略、召回质量、重排序、缓存才是工程核心。',
    content = '> RAG 的入门门槛很低，但要做好很难。大多数教程止步于"向量数据库 + LLM"，而生产级 RAG 的核心是分块策略、召回质量和重排序。

## 为什么需要 RAG

LLM 存在三个核心局限：

1. **知识截止**：训练数据有时间限制，无法获取最新信息
2. **私有数据**：企业内部文档、代码库、知识库 LLM 没见过
3. **幻觉问题**：无相关知识时模型会"编"答案

RAG（Retrieval-Augmented Generation）通过在推理时动态检索相关文档，将这些内容注入到上下文中，让模型基于事实回答。

## RAG 全链路

```text
文档 -> [处理] -> [分块] -> [Embedding] -> [向量数据库]
                                              |
用户问题 -> [查询改写] -> [检索] -> [重排序] -> [LLM生成] -> 回答
```

### 阶段一：文档处理

```python
from langchain_community.document_loaders import PyPDFLoader
from langchain_text_splitters import RecursiveCharacterTextSplitter
import re

def clean_document(text: str) -> str:
    text = re.sub(r''\n{3,}'', ''\n\n'', text)
    text = re.sub(r''- \d+ -'', '''', text)
    return text.strip()
```

### 阶段二：分块策略

分块是 RAG 质量的关键决策，没有银弹。

**固定大小分块（Fixed-size）：**
```python
splitter = RecursiveCharacterTextSplitter(
    chunk_size=512,       # token 数
    chunk_overlap=64,     # 重叠区域
    separators=["\n\n", "\n", "。", ".", " ", ""]
)
chunks = splitter.split_documents(docs)
```

**语义分块（Semantic Chunking）：**
```python
from langchain_experimental.text_splitter import SemanticChunker
from langchain_openai import OpenAIEmbeddings

splitter = SemanticChunker(
    OpenAIEmbeddings(),
    breakpoint_threshold_type="percentile",
    breakpoint_threshold_amount=95
)
```

**层级分块（Hierarchical）：**
```text
文档
├── 章节摘要（大块，用于召回范围定位）
│   ├── 段落（中块，主要检索单元）
│   │   └── 句子（小块，精确引用）
```

**chunk_overlap 的作用：**
- 防止关键信息被切割在两个 chunk 的边界
- 通常设为 chunk_size 的 10-20%
- 代价是存储增加和潜在重复检索

**选择建议：**
| 场景 | 推荐方案 |
|------|---------|
| 通用文档 | RecursiveCharacterTextSplitter，512 tokens，overlap 64 |
| 代码 | 按函数/类分割，保留完整语义单元 |
| 结构化文档（FAQ）| 按问答对分割 |
| 多语言 | 字符级分割而非 token 级 |

### 阶段三：Embedding 模型选择

```python
# OpenAI text-embedding-3-small（性价比高）
from openai import OpenAI
client = OpenAI()
response = client.embeddings.create(
    model="text-embedding-3-small",  # 1536 维，$0.02/1M tokens
    input=["your text here"]
)
embedding = response.data[0].embedding

# BGE（BAAI，开源，中文效果好）
from sentence_transformers import SentenceTransformer
model = SentenceTransformer(''BAAI/bge-large-zh-v1.5'')
embedding = model.encode("你的文本", normalize_embeddings=True)
```

| 模型 | 维度 | 特点 |
|------|------|------|
| text-embedding-3-small | 1536 | 便宜，效果好 |
| text-embedding-3-large | 3072 | 更准确，贵 3x |
| BGE-large-zh | 1024 | 中文最强开源 |
| E5-mistral-7b | 4096 | 英文 SOTA，本地运行 |

### 阶段四：向量数据库

```python
# Qdrant（推荐，功能强，开源可自部署）
from qdrant_client import QdrantClient
from qdrant_client.models import Distance, VectorParams, PointStruct

client = QdrantClient(url="http://localhost:6333")
client.create_collection(
    collection_name="docs",
    vectors_config=VectorParams(size=1536, distance=Distance.COSINE)
)

points = [
    PointStruct(id=i, vector=emb, payload={"text": chunk, "source": "doc.pdf"})
    for i, (emb, chunk) in enumerate(zip(embeddings, chunks))
]
client.upsert(collection_name="docs", points=points)
```

```sql
-- pgvector（已有 PostgreSQL 的首选）
CREATE EXTENSION vector;
CREATE TABLE embeddings (
    id SERIAL PRIMARY KEY,
    content TEXT,
    embedding vector(1536),
    metadata JSONB
);
CREATE INDEX ON embeddings USING ivfflat (embedding vector_cosine_ops);
```

| 数据库 | 适合场景 |
|--------|---------|
| Qdrant | 生产部署，功能丰富 |
| pgvector | 已用 PostgreSQL，简化架构 |
| Chroma | 本地开发，简单易用 |
| Pinecone | 全托管，无运维 |
| Weaviate | 需要混合检索（向量+BM25） |

### 阶段五：检索策略

**稠密检索（Dense Retrieval）：**
```python
query_embedding = embed(user_query)
results = qdrant_client.search(
    collection_name="docs",
    query_vector=query_embedding,
    limit=10
)
```

**稀疏检索（BM25）：**
```python
from rank_bm25 import BM25Okapi

corpus = [chunk.split() for chunk in all_chunks]
bm25 = BM25Okapi(corpus)
scores = bm25.get_scores(query.split())
```

**混合检索（Hybrid Search）：**
```python
def hybrid_search(query: str, alpha: float = 0.5):
    """alpha=1: 纯向量, alpha=0: 纯BM25"""
    dense_results = dense_search(query, top_k=20)
    sparse_results = bm25_search(query, top_k=20)
    
    # RRF (Reciprocal Rank Fusion) 融合
    scores = {}
    k = 60
    for rank, doc in enumerate(dense_results):
        scores[doc.id] = scores.get(doc.id, 0) + alpha / (rank + k)
    for rank, doc in enumerate(sparse_results):
        scores[doc.id] = scores.get(doc.id, 0) + (1-alpha) / (rank + k)
    
    return sorted(scores.items(), key=lambda x: x[1], reverse=True)
```

### 阶段六：重排序（Reranker）

```python
from sentence_transformers import CrossEncoder

reranker = CrossEncoder(''BAAI/bge-reranker-large'')

def rerank(query: str, candidates: list, top_k: int = 3):
    pairs = [(query, doc) for doc in candidates]
    scores = reranker.predict(pairs)
    ranked = sorted(zip(candidates, scores), key=lambda x: x[1], reverse=True)
    return [doc for doc, _ in ranked[:top_k]]
```

**为什么需要重排序：**
- 向量检索：快，但精度受限于 embedding 质量
- Cross-encoder：慢（O(n)），但精度高
- 典型做法：向量检索 top-50，cross-encoder 重排取 top-3

### 阶段七：LLM 生成

```python
def generate_answer(query: str, contexts: list) -> str:
    context_str = "\n\n---\n\n".join(contexts)
    
    prompt = f"""基于以下参考资料回答问题。如果参考资料中没有相关信息，
请直接说明，不要编造内容。

参考资料：
{context_str}

问题：{query}

回答："""
    
    response = openai_client.chat.completions.create(
        model="gpt-4o",
        messages=[{"role": "user", "content": prompt}],
        temperature=0.1
    )
    return response.choices[0].message.content
```

## 评估指标

```python
# RAGAS 框架（专为 RAG 评估设计）
from ragas import evaluate
from ragas.metrics import faithfulness, answer_relevancy, context_recall, context_precision
from datasets import Dataset

data = {
    "question": ["什么是 RAG？"],
    "answer": ["RAG 是检索增强生成..."],
    "contexts": [["RAG 全称 Retrieval-Augmented Generation..."]],
    "ground_truth": ["RAG 是一种结合检索和生成的 AI 技术"]
}

result = evaluate(Dataset.from_dict(data), metrics=[
    faithfulness, answer_relevancy, context_recall, context_precision
])
```

**关键指标：**
- **Recall@K**：Ground truth 文档在 top-K 检索结果中出现的比例
- **MRR（Mean Reciprocal Rank）**：首个相关文档排名的倒数均值
- **Faithfulness**：答案与检索到的上下文的一致性

## 常见工程坑

**1. 噪声文档污染：**
```python
def quality_filter(doc: str) -> bool:
    if len(doc) < 100:
        return False
    if doc.count(''\n'') / len(doc) > 0.3:
        return False
    return True
```

**2. 召回与上下文窗口冲突：**
```python
import tiktoken
enc = tiktoken.get_encoding("cl100k_base")

def fit_to_context(docs: list, max_tokens: int = 3000) -> list:
    result, total = [], 0
    for doc in docs:
        tokens = len(enc.encode(doc))
        if total + tokens > max_tokens:
            break
        result.append(doc)
        total += tokens
    return result
```

**3. Embedding 缓存：**
```python
import hashlib, redis, json

cache = redis.Redis()

def cached_embed(text: str) -> list:
    key = f"embed:{hashlib.md5(text.encode()).hexdigest()}"
    cached = cache.get(key)
    if cached:
        return json.loads(cached)
    embedding = embed_api(text)
    cache.setex(key, 86400, json.dumps(embedding))  # 24h TTL
    return embedding
```

## 生产级优化

**查询改写（Query Rewriting）：**
```python
def rewrite_query(original_query: str) -> list:
    prompt = f"""为以下问题生成 3 个不同的搜索查询，覆盖不同表述方式：
问题：{original_query}
输出 JSON 数组，每个元素是一个查询字符串。"""
    variants = llm.json_complete(prompt)
    return [original_query] + variants
```

**HyDE（Hypothetical Document Embedding）：**
```python
def hyde_search(query: str) -> list:
    hypothetical = llm.complete(
        f"写一段简短的文字来回答：{query}（即使你不确定，也要给出合理的内容）"
    )
    hyde_embedding = embed(hypothetical)
    return vector_search(hyde_embedding, top_k=10)
```

**多路召回合并：**
```python
from concurrent.futures import ThreadPoolExecutor, as_completed

def multi_recall(query: str) -> list:
    results = []
    with ThreadPoolExecutor() as executor:
        futures = {
            executor.submit(dense_search, query): "dense",
            executor.submit(bm25_search, query): "bm25",
            executor.submit(hyde_search, query): "hyde",
        }
        for future in as_completed(futures):
            results.append((futures[future], future.result()))
    return rrf_fusion(results)
```

## 架构总结

```text
                    +-----------------+
用户问题 ---------->|   查询改写       |
                    +--------+--------+
                             |  多个变体
              +--------------+--------------+
              v              v              v
         稠密检索          BM25           HyDE
              +--------------+--------------+
                             | RRF 融合 top-50
                             v
                    +-----------------+
                    | Cross-encoder   | 重排序 top-3
                    |   Reranker      |
                    +--------+--------+
                             |
                             v
                    +-----------------+
                    |   LLM 生成       | temperature=0.1
                    +--------+--------+
                             |
                          最终答案
```

RAG 的核心不是技术选型，而是**数据质量 + 评估体系**。没有好的评估，你不知道改动是否真的有效。
',
    word_count = 1606
WHERE slug = 'rag-system-design';

UPDATE posts
SET description = 'merge 会了，但 rebase 总搞错？bisect 找 bug 提交？interactive rebase 整理历史？这篇一次说清楚。',
    content = '> Git 的基础操作网上到处是，但 rebase 踩坑、bisect 不会用、interactive rebase 懵逼才是大多数开发者的真实状态。

## merge vs rebase 的本质区别

**merge：** 创建一个新的合并提交，保留完整历史分支结构。

```text
     A---B---C  feature
    /         \
D---E---F---G---H  main（merge 后）
```

**rebase：** 把 feature 上的提交一个个"重放"到 main 的最新提交之后，历史是线性的。

```text
             A''--B''--C''  feature（rebase 后）
            /
D---E---F---G  main
```

**选择逻辑：**

| 场景 | 用哪个 |
|------|--------|
| 同步主线到 feature branch | `rebase` |
| 合并 feature 到 main | 看团队约定 |
| PR 合并 | `squash merge` 或 `rebase merge` |
| hotfix 合并到多个分支 | `cherry-pick` |

## rebase 正确使用

### 基本流程

```bash
git checkout feature/login
git fetch origin
git rebase origin/main

# 如果有冲突：
# 1. 解决冲突
# 2. git add <resolved-files>
# 3. git rebase --continue
# 4. 如果想放弃：git rebase --abort
```

### rebase 的黄金禁忌

**永远不要 rebase 已经 push 到远程的公共分支。**

原因：rebase 会改变提交的 SHA，导致其他人的本地历史与远程不一致，造成灾难性的合并冲突。

```bash
# 危险操作（不要做）
git checkout main
git rebase feature/new-api  # 改写了 main 的历史！

# 安全操作
git checkout feature/new-api
git rebase main  # 只改写自己的 feature 分支
```

## Interactive Rebase：整理提交历史

```bash
# 整理最近 5 个提交
git rebase -i HEAD~5
```

编辑器打开后每行代表一个提交：

```text
pick a1b2c3d 添加用户登录功能
pick e4f5g6h 修复登录 bug
pick i7j8k9l 添加单元测试
pick m1n2o3p 修改注释拼写
pick q4r5s6t WIP: 半成品代码

# 命令说明：
# pick   = 保留此提交
# reword = 保留但修改提交信息
# edit   = 暂停以修改内容
# squash = 合并到上一个提交（保留提交信息）
# fixup  = 合并到上一个提交（丢弃本提交信息）
# drop   = 删除此提交
```

**squash 合并示例：**
```text
pick a1b2c3d 添加用户登录功能
squash e4f5g6h 修复登录 bug
squash i7j8k9l 添加单元测试
drop m1n2o3p 修改注释拼写
drop q4r5s6t WIP: 半成品代码
# 结果：一个干净的提交"添加用户登录功能（含测试）"
```

## cherry-pick：精准摘取提交

```bash
# 从另一个分支摘取单个提交
git cherry-pick <commit-sha>

# 摘取一个范围（不含起点）
git cherry-pick A..B

# 摘取一个范围（含起点）
git cherry-pick A^..B

# 保留原始作者信息
git cherry-pick -x <commit-sha>

# 有冲突时
git cherry-pick --continue  # 解决后继续
git cherry-pick --abort      # 放弃
```

**典型使用场景：**

```bash
# hotfix 需要同步到 release 分支
git log main --oneline -5
# abc1234 fix: 修复 XSS 漏洞（需要 cherry-pick）
# def5678 feat: 新增 dark mode（不需要）

git checkout release/2.1
git cherry-pick abc1234
git push origin release/2.1
```

## bisect：二分查找 bug 引入的提交

这是很多人不知道的神器，能在有几百个提交的历史中快速定位引入 bug 的提交。

```bash
git bisect start
git bisect bad              # 当前版本有 bug
git bisect good v1.0.0      # 某个已知正常的版本

# Git 自动 checkout 中间的提交，测试后标记：
git bisect bad    # 有 bug
git bisect good   # 没有 bug

# 几次后 Git 精确定位到引入 bug 的提交
git bisect reset  # 完成，重置
```

**自动化 bisect（推荐）：**

```bash
# 写一个测试脚本（退出码 0=good, 非0=bad）
cat > /tmp/test.sh << ''EOF''
#!/bin/bash
npm test -- --testPathPattern="login" 2>/dev/null
EOF
chmod +x /tmp/test.sh

git bisect start
git bisect bad HEAD
git bisect good v2.0.0
git bisect run /tmp/test.sh
# Git 全自动完成二分查找
```

## reflog：后悔药

reflog 记录了 HEAD 的所有移动历史，是找回"丢失"提交的救命工具。

```bash
git reflog
# HEAD@{0}: commit: 添加功能 X
# HEAD@{1}: reset: moving to HEAD~3  <- 这里 reset 了
# HEAD@{2}: commit: 添加功能 W

# 找回被 reset 丢弃的提交
git checkout HEAD@{2}  # 查看
git branch recovery HEAD@{2}  # 创建分支保存

# 撤销错误的 rebase
git reflog | grep "rebase"
git reset --hard HEAD@{N}
```

## worktree：同时工作在多个分支

```bash
# 不用 stash，直接开多个工作目录
git worktree add ../hotfix hotfix/critical-bug
cd ../hotfix
git commit -am "fix: 修复关键 bug"
git push

cd -  # 回到主目录，继续原来的工作

git worktree remove ../hotfix
```

## submodule vs subtree

```bash
# submodule：引用另一个仓库的特定提交
git submodule add https://github.com/xxx/lib.git libs/lib
git submodule update --init --recursive  # 克隆时需要

# subtree：把另一个仓库的内容合并进来
git subtree add --prefix=libs/lib https://github.com/xxx/lib.git main --squash
git subtree pull --prefix=libs/lib https://github.com/xxx/lib.git main --squash
```

**选择：** 不需要向上游推送改动用 subtree；需要独立开发并推回上游用 submodule。

## 团队工作流对比

**GitHub Flow：**
```text
main ---------------------------------------- (永远可部署)
      └── feature/xxx -------- PR --------┘
```

**Git Flow：**
```text
main ---------------------------------------- (版本发布)
develop ------------------------------------- (集成)
         └── feature/xxx -----------------┘
hotfix -- (从 main 分出，修完合回 main 和 develop)
release -- (从 develop 分出，修 bug，合回两者)
```

**Trunk-based Development：**
```text
main -------- (直接提交或极短命 feature 分支，<= 1天)
```
需要强大的 CI/CD 和 feature flags，是 Google、Meta 的选择。

## hooks：自动化质量保障

```bash
# .git/hooks/pre-commit（提交前自动 lint）
#!/bin/bash
set -e
npx eslint --ext .js,.ts src/ || exit 1
npx tsc --noEmit || exit 1
```

```bash
# .git/hooks/commit-msg（校验提交信息格式）
#!/bin/bash
COMMIT_MSG=$(cat "$1")
PATTERN="^(feat|fix|docs|style|refactor|test|chore|perf)(\(.+\))?: .{1,72}$"
if ! echo "$COMMIT_MSG" | grep -qE "$PATTERN"; then
    echo "提交信息格式错误！正确格式：type(scope): description"
    exit 1
fi
```

**使用 husky 管理 hooks（推荐）：**
```bash
npm install --save-dev husky lint-staged
npx husky init
```

```json
{
  "lint-staged": {
    "*.{js,ts}": ["eslint --fix", "git add"],
    "*.{json,md}": ["prettier --write", "git add"]
  }
}
```

## 常用别名和配置

```ini
# ~/.gitconfig
[alias]
    lg = log --oneline --graph --decorate --all
    st = status -sb
    unstage = reset HEAD --
    undo = reset --soft HEAD~1
    wip = commit -am "WIP"

[pull]
    rebase = true  # git pull 默认用 rebase

[push]
    default = current  # 默认推送当前分支
```
',
    word_count = 1388
WHERE slug = 'git-advanced-workflow';

UPDATE posts
SET description = '会 docker run 不够，Dockerfile 最佳实践、多阶段构建、Compose 编排、镜像瘦身才是日常真正需要的。',
    content = '> 很多人会 `docker run`，但 Dockerfile 写得一塌糊涂，镜像动辄 2GB，CI 跑几分钟。这篇聚焦日常真正有用的实践。

## 容器 vs 虚拟机

容器不是"轻量级虚拟机"，本质上是**带隔离的进程**。

| 技术 | 隔离机制 | 启动时间 | 开销 |
|------|---------|---------|------|
| 容器 | Linux namespace + cgroup | < 1秒 | 极低 |
| 虚拟机 | Hypervisor + 独立内核 | 数十秒 | 较高 |

- **namespace**：隔离进程、网络、文件系统、用户
- **cgroup**：限制 CPU、内存、IO 资源使用

容器共享宿主机内核，这是它轻量的原因，也是安全边界比 VM 弱的原因。

## Dockerfile 最佳实践

### 层缓存利用

```dockerfile
# 糟糕：每次代码变化都重新安装依赖
FROM node:20-alpine
WORKDIR /app
COPY . .
RUN npm install
RUN npm run build

# 好：先复制依赖文件，利用缓存
FROM node:20-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --only=production
COPY . .
RUN npm run build
```

**缓存失效规则：** 某层失效，其后所有层都失效。把变化频率低的放前面（依赖 > 配置 > 源代码）。

### .dockerignore

```text
node_modules/
.git/
.env
*.log
dist/
coverage/
.DS_Store
```

减少构建上下文大小，防止 node_modules（数百MB）被发送到 Docker daemon。

### 非 root 用户运行

```dockerfile
FROM node:20-alpine
WORKDIR /app

COPY package*.json ./
RUN npm ci --only=production

RUN addgroup -S appgroup && adduser -S appuser -G appgroup
COPY --chown=appuser:appgroup . .

USER appuser

EXPOSE 3000
CMD ["node", "server.js"]
```

## 多阶段构建

多阶段构建是**缩小镜像体积最有效的方法**。

```dockerfile
# Go 应用：编译 + 运行分离
FROM golang:1.22-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -o server ./cmd/server

FROM scratch
COPY --from=builder /app/server /server
COPY --from=builder /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
ENTRYPOINT ["/server"]
# 最终镜像：~10MB（而不是 ~800MB 的 golang 镜像）
```

```dockerfile
# Node.js 前端应用
FROM node:20-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80
# 最终镜像：~25MB
```

## 镜像瘦身技巧

```dockerfile
# 1. 使用 slim 基础镜像
FROM python:3.12-slim  # ~130MB vs python:3.12 的 ~900MB

# 2. 合并 RUN 层（减少层数）
# 不好的写法（3层）
RUN apt-get update
RUN apt-get install -y curl
RUN rm -rf /var/lib/apt/lists/*

# 好的写法（1层）
RUN apt-get update && \
    apt-get install -y --no-install-recommends curl && \
    rm -rf /var/lib/apt/lists/*

# 3. 不要缓存 pip 包
RUN pip install -r requirements.txt --no-cache-dir

# 4. 只安装需要的包
RUN apt-get install -y --no-install-recommends libpq-dev && \
    rm -rf /var/lib/apt/lists/*
```

## Docker Compose

```yaml
# docker-compose.yml
version: ''3.9''

services:
  app:
    build:
      context: .
      dockerfile: Dockerfile
    ports:
      - "3000:3000"
    environment:
      - NODE_ENV=production
      - DATABASE_URL=postgresql://user:pass@db:5432/mydb
    depends_on:
      db:
        condition: service_healthy
    volumes:
      - ./uploads:/app/uploads
    restart: unless-stopped
    deploy:
      resources:
        limits:
          memory: 512M
          cpus: ''0.5''

  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: mydb
      POSTGRES_USER: user
      POSTGRES_PASSWORD: pass
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U user -d mydb"]
      interval: 5s
      timeout: 5s
      retries: 5

  redis:
    image: redis:7-alpine
    command: redis-server --appendonly yes
    volumes:
      - redis_data:/data

volumes:
  postgres_data:
  redis_data:
```

```bash
docker compose up -d           # 后台启动
docker compose down            # 停止并删除容器
docker compose logs -f app     # 实时查看日志
docker compose exec app bash   # 进入容器
docker compose build --no-cache
```

## 网络模式

```bash
# bridge（默认）：容器间用服务名互相通信
# 在 compose 中，服务名就是 DNS 名
# app 访问 db：postgresql://db:5432/xxx

# host：容器直接使用宿主机网络
docker run --network host nginx

# 自定义网络
docker network create mynet
docker run --network mynet --name service1 image1
docker run --network mynet --name service2 image2
# service2 可以 ping service1
```

## 数据持久化

```bash
# Volume（推荐用于持久数据）
docker volume create mydata
docker run -v mydata:/app/data myimage
# volume 由 Docker 管理，路径在 /var/lib/docker/volumes/

# Bind Mount（推荐用于开发时挂载代码）
docker run -v $(pwd)/src:/app/src myimage

# 备份 volume
docker run --rm -v mydata:/data -v $(pwd):/backup alpine \
    tar czf /backup/mydata-backup.tar.gz -C /data .

# 恢复
docker run --rm -v mydata:/data -v $(pwd):/backup alpine \
    tar xzf /backup/mydata-backup.tar.gz -C /data
```

## 常见坑

### PID 1 信号处理

```dockerfile
# shell 形式（sh 是 PID 1，不转发信号给 node）
CMD node server.js

# exec 形式（node 直接是 PID 1，接收 SIGTERM）
CMD ["node", "server.js"]

# 使用 tini（需要僵尸进程回收时）
FROM node:20-alpine
RUN apk add --no-cache tini
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "server.js"]
```

### 时区问题

```dockerfile
# Alpine
RUN apk add --no-cache tzdata && \
    cp /usr/share/zoneinfo/Asia/Shanghai /etc/localtime && \
    echo "Asia/Shanghai" > /etc/timezone && \
    apk del tzdata

# 或通过环境变量
ENV TZ=Asia/Shanghai
```

### 编码问题

```dockerfile
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8
```

## 生产实践

```bash
# 资源限制
docker run \
    --memory 512m \
    --memory-swap 512m \
    --cpus 0.5 \
    --pids-limit 100 \
    myimage

# 重启策略
docker run --restart unless-stopped myimage

# 日志驱动
docker run \
    --log-driver json-file \
    --log-opt max-size=10m \
    --log-opt max-file=3 \
    myimage
```

## 调试技巧

```bash
# 进入运行中的容器
docker exec -it <container_id> bash

# 查看容器详细信息
docker inspect <container_id>
docker inspect <container_id> | jq ''.[0].NetworkSettings''

# 查看日志
docker logs -f --tail 100 <container_id>

# 资源使用
docker stats --no-stream

# 事件监听
docker events --filter type=container
```

## 与 GitHub Actions 集成

```yaml
# .github/workflows/docker.yml
name: Build and Push

on:
  push:
    branches: [main]

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Set up Docker Buildx
        uses: docker/setup-buildx-action@v3
      
      - name: Login to Docker Hub
        uses: docker/login-action@v3
        with:
          username: ${{ secrets.DOCKERHUB_USERNAME }}
          password: ${{ secrets.DOCKERHUB_TOKEN }}
      
      - name: Build and push
        uses: docker/build-push-action@v5
        with:
          context: .
          push: true
          tags: myuser/myapp:${{ github.sha }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
```
',
    word_count = 1260
WHERE slug = 'docker-practical-guide';

UPDATE posts
SET description = 'Anthropic 官方开源的 Agent Skills 标准仓库，127k stars，解析 SKILL.md 规范、17 个示例 skill 的设计模式，以及如何在 Claude Code / Claude.ai / API 中使用',
    content = 'Anthropic 在 GitHub 上维护着一个名为 [anthropics/skills](https://github.com/anthropics/skills) 的仓库，目前已获得 127k stars、14.9k forks。这不是一个普通的工具库，而是一套**让 Claude 具备可扩展能力的标准化规范**。

## 什么是 Agent Skills？

官方给出的定义非常简洁：

> Skills are folders of instructions, scripts, and resources that Claude loads dynamically.

Skills 是文件夹，而不是代码包。里面装的是**指令、脚本和资源**，Claude 在需要的时候动态加载。这个设计理念很重要：不是让 Claude 调用 API，而是让 Claude 读懂"该怎么做"的说明书。

这种设计背后有一个深刻的洞察：LLM 的能力瓶颈不在于不会推理，而在于**不知道当前任务应该遵循什么规范、调用什么工具、按照什么流程走**。Skills 就是填补这个空白的机制。

## 仓库结构

anthropics/skills 仓库分为三个核心部分：

```text
anthropics/skills/
├── skills/          # 17 个示例 skill，直接可用
├── spec/            # SKILL.md 格式规范文档
└── template/        # 创建新 skill 的起始模板
```

### skills/ 目录：17 个示例

官方提供了以下 17 个示例 skill，覆盖了从创意设计到工程开发的多个场景：

| Skill | 用途 |
|-------|------|
| `algorithmic-art` | 算法生成艺术作品 |
| `brand-guidelines` | 品牌规范管理 |
| `canvas-design` | Canvas 画布设计 |
| `claude-api` | Claude API 使用指南 |
| `doc-coauthoring` | 文档协作写作 |
| `docx` | Word 文档生成 |
| `frontend-design` | 前端设计规范 |
| `internal-comms` | 内部沟通写作 |
| `mcp-builder` | MCP server 开发 |
| `pdf` | PDF 文件处理 |
| `pptx` | PowerPoint 生成 |
| `skill-creator` | 创建新 skill |
| `slack-gif-creator` | Slack GIF 制作 |
| `theme-factory` | 主题设计工厂 |
| `web-artifacts-builder` | Web 制品构建 |
| `webapp-testing` | Web 应用测试 |
| `xlsx` | Excel 文件处理 |

值得注意的是，许可证方面，大多数 skill 采用 **Apache 2.0** 协议开源，但部分文档类 skill 是 **source-available**（可见但有限制），使用前需要确认。

### spec/ 目录：规范文档

spec 目录定义了 SKILL.md 的标准格式，是整个 skills 生态系统的"宪法"。

### template/ 目录：起始模板

提供了一个最小化的 skill 模板，用于快速创建新 skill。

## SKILL.md 格式详解

每个 skill 的核心是一个 `SKILL.md` 文件。格式如下：

```markdown
---
name: my-skill-name
description: A clear description of what this skill does and when to use it
---

# My Skill Name

[具体指令内容]

## Examples

[示例用法]

## Guidelines

[使用规范和限制]
```

### Frontmatter 字段

YAML frontmatter 中 `name` 和 `description` 是**必填字段**：

- **`name`**：skill 的唯一标识符，用于引用和安装
- **`description`**：这是最关键的字段——**它是 agent 决定是否调用这个 skill 的唯一依据**

这里有一个微妙但极其重要的设计：description 不是给人看的文档，而是给 Claude 看的**调用判断依据**。当 Claude 面对一个任务时，它会扫描所有已安装 skill 的 description，根据语义匹配决定是否加载某个 skill。

这意味着一个好的 description 需要：
1. 准确描述 skill 能做什么
2. 清晰说明在什么情况下应该使用
3. 也可以说明什么情况下**不**应该使用（negative examples）

### 正文部分

SKILL.md 的正文是给 Claude 的操作指令，通常包含：
- **核心能力说明**：这个 skill 能做什么
- **工作流程**：步骤化的操作指南
- **示例**：具体的输入输出示例
- **约束条件**：禁止事项和边界情况

## 三个精选 Skill 解析

### 1. webapp-testing：决策树驱动的测试自动化

`webapp-testing` skill 教 Claude 使用 Playwright 进行 Web 应用自动化测试。它的设计亮点是**决策树结构**：

```text
收到测试任务
├── 有测试框架？
│   ├── 是 → 集成到现有框架
│   └── 否 → 初始化 Playwright
├── 有 spec 文件？
│   ├── 是 → 读懂再写
│   └── 否 → 从零创建
└── 运行后失败？
    ├── selector 问题 → 用 locator 策略
    └── 异步问题 → 加 waitFor
```

这种决策树设计让 Claude 面对任意测试场景时都有清晰的行动路径，而不是"随机应变"。

### 2. mcp-builder：MCP Server 开发完整指南

`mcp-builder` skill 是构建 [Model Context Protocol](https://modelcontextprotocol.io) server 的详细指南。它涵盖：

- MCP 协议基础（Tools、Resources、Prompts 三种能力）
- TypeScript SDK 使用方式
- 标准 server 结构模板
- 常见工具类型的实现模式（文件操作、API 调用、数据库查询）
- 调试和测试方法

这个 skill 本身就是一个"教 Claude 教别人"的设计——它让 Claude 具备了指导开发者构建 MCP 服务的能力。

### 3. skill-creator：用 skill 创建 skill

`skill-creator` 是 anthropics/skills 中最元级别的 skill——它教 Claude 如何**创建新的 skill**。

它包含：
- SKILL.md 格式规范的详细说明
- 好的 description 怎么写（以及常见错误）
- 指令编写的最佳实践
- skill 的测试方法

这种递归设计体现了 Anthropic 的一个思路：让 skill 系统能够自我增殖和完善。

## 三种使用方式

### 方式一：Claude Code Plugin（推荐）

如果你在使用 Claude Code（即 claude.ai 的代码模式），可以通过插件市场安装：

```bash
# 添加 anthropics/skills 作为插件源
/plugin marketplace add anthropics/skills

# 安装示例 skill 集合
/plugin install example-skills@anthropic-agent-skills
```

安装后，Claude Code 会自动感知这些 skill，并在相关任务时动态加载。

### 方式二：Claude.ai 界面

Claude.ai 已经对付费用户开放了自定义 skill 功能。你可以：
1. 在 Claude.ai 的设置中找到"Skills"选项
2. 上传你的 SKILL.md 文件
3. Claude 在对话中会自动检测并使用已安装的 skill

### 方式三：API 集成

通过 Anthropic 的 Skills API，可以在自己的应用中集成 skill：

```python
# Skills API Quickstart 示例
import anthropic

client = anthropic.Anthropic()

# 在 system prompt 中注入 skill 内容
with open(''skills/webapp-testing/SKILL.md'', ''r'') as f:
    skill_content = f.read()

response = client.messages.create(
    model="claude-opus-4-5",
    max_tokens=4096,
    system=f"You have access to the following skill:\n\n{skill_content}",
    messages=[{"role": "user", "content": "请帮我写一个登录页面的 E2E 测试"}]
)
```

## 设计洞察

### 1. Description 是 agent 的感知器官

整个 skill 系统中最核心的设计决策是：**description 是 agent 选择 skill 的唯一依据**。

这不是偶然的设计，而是深思熟虑的架构选择：
- 它迫使 skill 作者写出精准的语义描述
- 它让 Claude 的 skill 选择过程透明可预测
- 它与 RAG 系统的"检索"逻辑一脉相承

### 2. 黑盒调用脚本

skills 中包含的脚本（Python、Shell 等）是**黑盒调用**的。Claude 不会去读懂脚本的实现细节，它只需要知道"在什么情况下调用这个脚本，传什么参数，期望什么输出"。

这是一个重要的设计原则：**把执行逻辑下沉到脚本，把决策逻辑留给 LLM**。

### 3. 明确的禁止事项

优秀的 skill 不只告诉 Claude 能做什么，还明确说明**不能做什么**。比如 `webapp-testing` 中会说明：
- 不要修改被测试的应用代码
- 不要在没有确认的情况下删除测试文件
- 不要假设测试环境的状态

这种负向约束对 LLM 尤其重要——因为 LLM 天然倾向于"尽力完成任务"，有时候会越权操作。

## 如何写一个好的 Skill

基于 anthropics/skills 的设计模式，总结几条写好 skill 的原则：

**1. Description 第一**
description 写好了，skill 成功了一半。要能在 2-3 句话内说清楚：这个 skill 做什么、什么时候用、不适合用在哪里。

**2. 流程要有分支**
真实任务不是线性的。好的 skill 用决策树覆盖各种情况，而不是假设只有"happy path"。

**3. 具体胜于抽象**
"用合适的方式处理文件"不如"用 Python pathlib 读取文件，encoding 用 utf-8"。LLM 面对具体指令时表现更稳定。

**4. 约束要明确**
告诉 Claude 什么不能做，和告诉它什么能做同样重要。

**5. 用示例说话**
一个好的 input/output 示例，胜过三段解释文字。

---

anthropics/skills 仓库的意义不只在于提供了 17 个现成工具，更在于它定义了一套**可复用、可分发的 agent 能力规范**。随着 Skills 生态的发展，我们可能会看到一个类似 npm 的 skill 市场——任何人都可以发布自己的 skill，任何 Claude 都可以安装使用。

这是 AI 能力模块化的开始。
',
    word_count = 2081
WHERE slug = 'anthropics-skills-guide';

UPDATE posts
SET description = '基于 Andrej Karpathy 对 LLM 编程助手的观察，forrestchang 提炼出一个 CLAUDE.md 文件，4 条原则解决 AI 编码的典型失控问题：乱猜假设、过度设计、乱改代码、目标不清',
    content = 'Andrej Karpathy 在 X（前 Twitter）上的一条帖子，催生了一个 107k stars 的 GitHub 仓库。

[forrestchang/andrej-karpathy-skills](https://github.com/forrestchang/andrej-karpathy-skills) 由 Jiayuan（forrestchang，同时是 Multica 项目作者）创建，将 Karpathy 对 AI 编程工具的犀利批评提炼成了四条 CLAUDE.md 规则。这个仓库的核心问题是：**为什么现在的 AI 编程助手总是让人抓狂？怎么修？**

## Karpathy 为什么批评现在的 AI 编程工具

Karpathy 不是在无脑批评，他本人就是 AI 领域最顶尖的工程师之一，曾在 OpenAI 担任研究科学家，也是特斯拉 Autopilot 的前负责人。他的批评来自真实的使用体验，每一条都戳在痛点上。

他的原始帖子（@karpathy，推文 ID：2015883857489522876）中写道：

> "The models make wrong assumptions on your behalf and just run along with them without checking. They don''t manage their confusion, don''t seek clarifications, don''t surface inconsistencies, don''t present tradeoffs, don''t push back when they should."

翻译过来是：模型会替你做错误的假设，然后一路往下跑，也不检查。它们不管理自己的困惑，不主动寻求澄清，不指出矛盾，不呈现权衡，不在该抵抗的时候抵抗。

这句话精准描述了我们都遇到过的场景：你给了一个模糊的需求，AI 没问你就开始写代码，写了一大堆，但方向错了。

## 四个典型问题

Karpathy 归纳了 AI 编程助手的几个核心问题：

### 问题一：乱猜假设，不求确认

> "The models make wrong assumptions on your behalf and just run along with them without checking."

LLM 非常擅长"看起来在执行任务"。当需求不清晰时，它不会停下来问，而是选择一个看起来合理的解释，然后全速运行。这种"自信执行"的风格在需求明确时是优点，在需求模糊时是灾难。

### 问题二：过度设计，代码膨胀

> "They really like to overcomplicate code and APIs, bloat abstractions, don''t clean up dead code... implement a bloated construction over 1000 lines when 100 would do."

AI 有一种奇怪的本能：把简单的事情做复杂。100 行能解决的问题，它可能给你写 1000 行，附带一堆你没要求的抽象层、工厂模式、策略模式。这不是能力的体现，是认知过载的副产品——LLM 见过太多"企业级代码"，把复杂度当作质量的代理指标。

### 问题三：误伤无关代码

> "They still sometimes change/remove comments and code they don''t sufficiently understand as side effects, even if orthogonal to the task."

这是最让开发者头疼的问题之一。你叫 AI 修一个 bug，它顺手删了几行注释、改了几个变量名，理由是"优化了可读性"。在代码库中这是极其危险的行为——你不知道哪些看起来无关的改动会引发连锁反应。

### 问题四：目标不清，循环失控

Karpathy 也看到了 LLM 的潜力所在：

> "LLMs are exceptionally good at looping until they meet specific goals... Don''t tell it what to do, give it success criteria and watch it go."

LLM 特别擅长"为了达成目标反复迭代"。但如果你给的是模糊的操作指令而不是清晰的成功标准，这个循环能力反而会变成失控的来源。

## CLAUDE.md 四条原则逐一解析

forrestchang 将 Karpathy 的观察提炼为四条可操作的规则，写进了一个 `CLAUDE.md` 文件。

### 原则一：Think Before Coding（先想后写）

**对应问题**：乱猜假设，不求确认

**核心内容**：
- 在写代码之前，显式声明你对任务的理解和假设
- 如果存在歧义，**主动问清楚**，不要自己脑补
- 列出多个可能的实现方案及其权衡，再决定用哪个

这条规则改变了 LLM 的默认行为模式——从"接到任务立刻执行"变成"先理解，再执行"。

实际上，这也是好的软件工程师的习惯：在键盘上敲第一行代码之前，先在脑子里（或者白板上）把问题想清楚。

**效果**：让 AI 暴露它的假设，你可以在它走错之前纠正。

### 原则二：Simplicity First（简单优先）

**对应问题**：过度设计，代码膨胀

**核心内容**：
- 写最简单的能解决问题的代码
- 不要实现没有被明确要求的功能
- 不要添加未被要求的抽象层
- 不要"顺手"重构

这条规则直接对抗 LLM 的"复杂化冲动"。它的哲学来源是 YAGNI（You Aren''t Gonna Need It）和 UNIX 哲学：每个模块只做一件事，做好这一件事。

**效果**：得到更短、更直接的代码，更容易 review，更容易维护。

### 原则三：Surgical Changes（外科手术式修改）

**对应问题**：误伤无关代码

**核心内容**：
- 只修改任务直接要求修改的代码
- 不要"顺便"修改看起来不相关的东西
- 不要删除你没有完全理解的注释或代码
- 如果发现了其他需要修改的地方，报告出来，不要自行修改

"外科手术式"这个比喻很精准：外科医生做手术，只处理目标部位，绝对不会因为"发现旁边有个不好看的地方"就顺手切掉。

**效果**：代码库的意外变动大幅减少，diff 更干净，review 更容易。

### 原则四：Goal-Driven Execution（目标驱动执行）

**对应问题**：目标不清，循环失控（以及正向利用 LLM 的循环能力）

**核心内容**：
- 把任务转化为**可验证的成功标准**
- 给 LLM 目标，而不是步骤
- 让它自主决定如何达成目标
- 通过测试用例、断言、具体的输出格式来定义"完成"

这条规则是四条中最反直觉的，也是最有力量的。

Karpathy 说得很清楚："Don''t tell it what to do, give it success criteria and watch it go."（不要告诉它做什么，给它成功标准，然后看它运行。）

比较两种指令方式：

**指令式（不推荐）**：
> "先读取 users 表，然后过滤出 active=true 的用户，然后按 created_at 排序，然后取前 10 条，然后格式化成 JSON..."

**目标式（推荐）**：
> "返回最近注册的 10 个活跃用户，格式为 JSON 数组，每个元素包含 id、name、email 字段。用 pytest 测试：给定测试数据库有 20 个用户（15 活跃），函数应返回长度为 10 的数组，且所有元素的 active 字段为 true。"

第二种方式利用了 LLM 的循环能力：它会不断尝试，直到写出通过测试的代码。

**效果**：释放 LLM 的 agent 能力，同时用可验证的目标约束其行为。

## 如何安装和使用

### 方式一：Claude Code Plugin

```bash
/plugin marketplace add forrestchang/andrej-karpathy-skills
```

安装后，这些规则会自动注入到 Claude Code 的系统 prompt 中。

### 方式二：单项目 CLAUDE.md

在项目根目录添加 `CLAUDE.md` 文件：

```bash
curl -o CLAUDE.md https://raw.githubusercontent.com/forrestchang/andrej-karpathy-skills/main/CLAUDE.md
```

Claude Code 会自动读取项目根目录的 `CLAUDE.md`，将其内容作为额外的系统指令。

### 方式三：Cursor 规则文件

对于 Cursor 用户：

```bash
mkdir -p .cursor/rules
curl -o .cursor/rules/karpathy-guidelines.mdc https://raw.githubusercontent.com/forrestchang/andrej-karpathy-skills/main/CLAUDE.md
```

Cursor 的 `.mdc` 规则文件和 CLAUDE.md 在功能上是等价的——都是"给 AI 看的行为约束文件"。

## 和 anthropics/skills 的关系

理解这两个仓库的关系，有助于更清晰地认识"给 Claude 的指令文件"这个生态：

| | anthropics/skills | forrestchang/andrej-karpathy-skills |
|--|--|--|
| **目标** | 能力增强 | 行为约束 |
| **内容** | 教 Claude 怎么做特定任务 | 规范 Claude 的编码行为模式 |
| **类比** | 技能培训课程 | 职业道德准则 |
| **适用范围** | 特定任务场景 | 所有编码任务 |

两者都是"给 Claude 的指令文件"，但层次不同：
- anthropics/skills 是**领域知识**：我要做 Web 测试，加载 `webapp-testing` skill
- karpathy-skills 是**行为规范**：我在做任何编码任务，都应该遵守这四条原则

两者可以叠加使用，互不冲突。

## 为什么"给成功标准"比"给指令"更有效

Goal-Driven Execution 是这套规则中最值得深入思考的部分。

**指令式指导的问题**在于：它要求人类提前想好所有细节，然后把思维过程翻译成 AI 能理解的步骤序列。这既耗时，又容易出错——你的步骤描述一旦有歧义，AI 会按照它自己的理解执行，而不是你的意图。

**目标式指导的优势**在于：
1. **降低认知负担**：你只需要想清楚"什么算完成"，不需要想清楚"怎么完成"
2. **利用 LLM 的规划能力**：LLM 其实很擅长把目标分解成步骤，这是它的强项
3. **可验证性**：成功标准是客观的，测试要么通过要么不通过，没有"差不多完成"

这和 OKR 的思路很像：定义关键结果（Key Results），而不是指定行动步骤（Action Items）。

## 踩坑提醒

这套规则非常有用，但有几个需要注意的地方：

**1. 偏保守，简单任务不必全套用**

"Think Before Coding"要求 AI 先列出假设和方案，对于简单任务会显得冗余。如果你只是要它写一个格式化日期的工具函数，直接要结果更高效。

**2. "Surgical Changes"可能让 AI 错过明显问题**

有时候你叫 AI 修 bug，顺路发现了一个明显的代码质量问题，但"Surgical Changes"原则会让它保持沉默。解决办法是：在任务描述中加一句"如果你发现其他潜在问题，请报告但不要自行修改"。

**3. 目标式指导需要你能描述"成功"**

Goal-Driven Execution 的前提是你知道什么是成功。如果你自己也不确定想要什么结果（探索性任务），这条原则就不太适用。

**4. 不同工具的支持程度不同**

这套规则最适合 Claude Code，因为 Claude Code 原生支持 `CLAUDE.md`。在 ChatGPT、Gemini 等工具中使用，需要手动复制粘贴规则内容到 system prompt。

---

Karpathy 的批评和 forrestchang 的 CLAUDE.md 提醒我们：**工具的能力和工具的行为是两回事**。LLM 已经具备了强大的编码能力，但如果没有正确的行为约束，这个能力就像一辆没有方向盘的赛车——跑得很快，但不知道会撞到哪里。

四条原则的本质是：**把 AI 从"急于完成任务的执行者"变成"谨慎推理的协作者"**。这不是限制 AI 的能力，而是让能力发挥在正确的方向上。
',
    word_count = 2685
WHERE slug = 'karpathy-claude-code-guidelines';

UPDATE posts
SET description = '基础 TS 会了但类型总是 any？条件类型、映射类型、模板字面量类型、infer 关键字才是 TS 的真正威力。',
    content = '> TypeScript 不是"带类型的 JavaScript"，类型系统本身是一门图灵完备的编程语言。掌握高级类型，能让很多运行时错误在编译时被捕获。

## 类型 vs 接口

```typescript
// interface：可以声明合并
interface User { name: string; }
interface User { age: number; }  // 自动合并，不报错
// User 现在是 { name: string; age: number }

// type：不能声明合并，但更灵活
type StringOrNumber = string | number;
type Callback = (x: number) => void;
type Tuple = [string, number, boolean];
```

**选择原则：**
- 对象形状的公共 API（库）：用 `interface`（允许用户扩展）
- 联合类型、函数类型、复杂类型操作：用 `type`

## 联合类型 + 交叉类型

```typescript
// 联合类型（OR）
type ID = string | number;

// 交叉类型（AND）：合并多个类型
type Admin = User & { permissions: string[] };

// Discriminated Union（判别联合）：最有用的模式
type Shape =
  | { kind: ''circle''; radius: number }
  | { kind: ''rect''; width: number; height: number }
  | { kind: ''triangle''; base: number; height: number };

function area(shape: Shape): number {
  switch (shape.kind) {
    case ''circle'':
      return Math.PI * shape.radius ** 2;
    case ''rect'':
      return shape.width * shape.height;
    case ''triangle'':
      return 0.5 * shape.base * shape.height;
  }
}
```

## 类型守卫

```typescript
// is 守卫
function isString(x: unknown): x is string {
  return typeof x === ''string'';
}

// in 守卫
interface Cat { meow(): void }
interface Dog { bark(): void }
function makeSound(animal: Cat | Dog) {
  if (''meow'' in animal) {
    animal.meow();  // TypeScript 知道是 Cat
  } else {
    animal.bark();
  }
}

// asserts 守卫
function assertNonNull<T>(val: T | null | undefined): asserts val is T {
  if (val == null) throw new Error(''Expected non-null value'');
}

const user: User | null = getUser();
assertNonNull(user);
user.name;  // 确认非 null
```

## 条件类型

```typescript
// 基本语法
type IsString<T> = T extends string ? ''yes'' : ''no'';
type A = IsString<string>;  // ''yes''
type B = IsString<number>;  // ''no''

// Distributive 特性（分配律）
// 当 T 是联合类型时，条件类型分别应用于每个成员
type ToArray<T> = T extends unknown ? T[] : never;
type C = ToArray<string | number>;  // string[] | number[]

// 非分配版本（用元组包裹）
type ToArrayNonDist<T> = [T] extends [unknown] ? T[] : never;
type D = ToArrayNonDist<string | number>;  // (string | number)[]
```

## infer：从类型中提取子类型

`infer` 是条件类型中声明临时类型变量的关键字。

```typescript
// ReturnType 的实现
type ReturnType<T> = T extends (...args: any[]) => infer R ? R : never;
type Fn = () => { name: string; age: number };
type Result = ReturnType<Fn>;  // { name: string; age: number }

// Parameters 的实现
type Parameters<T> = T extends (...args: infer P) => any ? P : never;
type Params = Parameters<(x: number, y: string) => void>;  // [number, string]

// Awaited 的实现
type Awaited<T> = T extends Promise<infer U> ? Awaited<U> : T;
type Unwrapped = Awaited<Promise<Promise<string>>>;  // string

// 提取数组元素类型
type ElementType<T> = T extends (infer E)[] ? E : never;
type Elem = ElementType<string[]>;  // string

// 提取构造函数参数
type ConstructorParams<T> = T extends new (...args: infer P) => any ? P : never;
```

## 映射类型

```typescript
// 基本语法
type Readonly<T> = { readonly [K in keyof T]: T[K] };
type Partial<T> = { [K in keyof T]?: T[K] };
type Required<T> = { [K in keyof T]-?: T[K] };  // -? 去除可选

// Pick 的实现
type Pick<T, K extends keyof T> = { [P in K]: T[P] };
type User = { name: string; age: number; email: string };
type UserPreview = Pick<User, ''name'' | ''email''>;  // { name: string; email: string }

// Omit 的实现
type Omit<T, K extends keyof any> = Pick<T, Exclude<keyof T, K>>;

// 值转换
type Nullable<T> = { [K in keyof T]: T[K] | null };

// 键重映射（as 子句，TS 4.1+）
type Getters<T> = {
  [K in keyof T as `get${Capitalize<string & K>}`]: () => T[K]
};
type UserGetters = Getters<User>;
// { getName: () => string; getAge: () => number; getEmail: () => string }
```

## 模板字面量类型

```typescript
// 基本
type Greeting = `Hello, ${string}!`;

// 联合类型展开
type Direction = ''top'' | ''bottom'' | ''left'' | ''right'';
type CSSMargin = `margin-${Direction}`;
// "margin-top" | "margin-bottom" | "margin-left" | "margin-right"

// 事件名生成
type EventName<T extends string> = `on${Capitalize<T>}`;
type ClickEvent = EventName<''click''>;  // ''onClick''

// 路由参数提取（递归条件类型）
type ExtractRouteParams<T extends string> =
  T extends `${string}:${infer Param}/${infer Rest}`
    ? Param | ExtractRouteParams<`/${Rest}`>
    : T extends `${string}:${infer Param}`
    ? Param
    : never;

type Params = ExtractRouteParams<''/users/:id/posts/:postId''>;
// ''id'' | ''postId''
```

## 泛型约束和默认值

```typescript
// 约束
function getProperty<T, K extends keyof T>(obj: T, key: K): T[K] {
  return obj[key];
}
getProperty({ name: ''Alice'', age: 30 }, ''name'');  // 返回 string
// getProperty({ name: ''Alice'' }, ''foo'');          // 编译错误

// 默认值
interface ApiResponse<T = unknown> {
  data: T;
  status: number;
  message: string;
}
type DefaultResponse = ApiResponse;       // T = unknown
type UserResponse = ApiResponse<User>;    // T = User
```

## const assertion

```typescript
// 没有 as const：推断为宽泛类型
const config = { host: ''localhost'', port: 3000, env: ''development'' };
// config.env 的类型是 string

// 有 as const：字面量类型，readonly
const config = { host: ''localhost'', port: 3000, env: ''development'' } as const;
// config.env 的类型是 ''development''（字面量类型）

// 数组 as const 变成只读元组
const routes = [''/home'', ''/about'', ''/contact''] as const;
type Route = typeof routes[number];  // ''/home'' | ''/about'' | ''/contact''
```

## satisfies 操作符（TS 4.9+）

```typescript
type Theme = {
  colors: Record<string, string | [number, number, number]>;
};

// satisfies：验证类型但保留具体推断
const theme = {
  colors: {
    primary: ''#3B82F6'',
    secondary: [59, 130, 246],
  }
} satisfies Theme;

// 推断保留了具体类型
theme.colors.primary.toUpperCase();  // 知道是 string
theme.colors.secondary[0];           // 知道是 number
```

## 实用工具类型自己实现

```typescript
// DeepPartial：深度可选
type DeepPartial<T> = {
  [K in keyof T]?: T[K] extends object ? DeepPartial<T[K]> : T[K];
};

// Flatten：展平嵌套数组类型
type Flatten<T> = T extends Array<infer U> ? Flatten<U> : T;
type FlatType = Flatten<number[][][]>;  // number

// UnionToIntersection：联合转交叉
type UnionToIntersection<U> =
  (U extends any ? (x: U) => void : never) extends (x: infer I) => void ? I : never;
type Result = UnionToIntersection<{ a: string } | { b: number }>;
// { a: string } & { b: number }

// Mutable：去除 readonly
type Mutable<T> = { -readonly [K in keyof T]: T[K] };
```

## 类型安全的事件系统

综合运用以上知识的实战例子：

```typescript
// 定义事件映射
interface EventMap {
  click: { x: number; y: number };
  keydown: { key: string; code: string };
  resize: { width: number; height: number };
  message: { data: unknown; origin: string };
}

type EventName = keyof EventMap;

class TypedEventEmitter {
  private handlers: {
    [K in EventName]?: Array<(event: EventMap[K]) => void>;
  } = {};

  on<K extends EventName>(
    event: K,
    handler: (event: EventMap[K]) => void
  ): void {
    if (!this.handlers[event]) {
      (this.handlers[event] as any) = [];
    }
    (this.handlers[event] as any[]).push(handler);
  }

  emit<K extends EventName>(event: K, data: EventMap[K]): void {
    this.handlers[event]?.forEach(handler => handler(data));
  }
}

// 使用
const emitter = new TypedEventEmitter();

emitter.on(''click'', (e) => {
  console.log(e.x, e.y);  // TypeScript 知道 e 是 { x: number; y: number }
});

emitter.emit(''click'', { x: 100, y: 200 });  // 类型安全
// emitter.emit(''click'', { key: ''Enter'' });  // 编译错误
```

## 总结

TypeScript 类型系统的威力在于：

1. **条件类型**：根据输入类型做分支决策
2. **infer**：从复杂类型中提取子类型
3. **映射类型**：批量转换对象类型
4. **模板字面量**：基于字符串生成类型

真正的目标不是"通过编译"，而是让类型系统**在编码阶段就告诉你哪里会出错**。类型体操只是手段，类型安全才是目的。
',
    word_count = 1405
WHERE slug = 'typescript-advanced-patterns';

UPDATE posts
SET description = '遇到性能问题不知道从哪下手？这篇建立系统化的排查思路，从 CPU/内存/IO/网络逐层分析。',
    content = '> 性能问题的排查从来不是"运行一个命令"，而是系统性地缩小问题范围。

## 方法论：USE 方法

每个资源（CPU、内存、IO、网络）都检查三个维度：

- **U**tilization：使用率（该资源有多忙？）
- **S**aturation：饱和度（是否有请求在排队等待？）
- **E**rrors：错误（是否有操作失败？）

从宏观到微观：先确定瓶颈在哪个资源层，再深入该层排查。

## CPU 分析

### 基础工具

```bash
# top：实时概览
# 关键指标：us（用户态）、sy（内核态）、wa（IO等待）、si（软中断）
top -H  # 显示线程级别

# 负载均值的含义
# Load Average: 1.23, 0.87, 0.65 （1分钟, 5分钟, 15分钟）
# 单核 CPU：load=1 表示满载，>1 表示有任务在排队
# 4核 CPU：load=4 才是满载
# 经验法则：load / 核数 > 0.7 需要关注
nproc   # 查看核数
uptime  # 查看负载均值
```

```bash
# mpstat：多核 CPU 详情
apt install sysstat
mpstat -P ALL 1  # 每秒刷新，显示所有核

# 输出示例
# CPU  %usr  %sys  %iowait  %idle
# all  45.2   8.1     12.3   34.4
# 0    89.1  10.9      0.0    0.0  <- 某个核跑满了
```

```bash
# 上下文切换分析
vmstat 1
# r: 运行队列（等待 CPU 的进程数），持续 > 核数说明 CPU 紧张
# b: 阻塞进程数（等待 IO）
# cs: 每秒上下文切换次数，过高（>10万）说明线程太多

pidstat -w -p <PID> 1  # 进程级上下文切换
```

### perf：性能分析利器

```bash
# 安装
apt install linux-perf

# 采样 CPU 热点（30秒）
perf record -g -F 99 -p <PID> sleep 30
perf report  # 交互式查看

# 全系统热点
perf top -g  # 实时显示热函数

# 统计特定事件
perf stat -e cache-misses,cache-references,instructions,cycles ./your_program
```

### 火焰图

```bash
# 1. 用 perf 采集
perf record -g -F 99 -p <PID> sleep 60
perf script > out.perf

# 2. 用 FlameGraph 生成 SVG
git clone https://github.com/brendangregg/FlameGraph
./FlameGraph/stackcollapse-perf.pl out.perf > out.folded
./FlameGraph/flamegraph.pl out.folded > flamegraph.svg
# 宽度代表 CPU 时间占比，越宽越值得优化
```

## 内存分析

```bash
# free：内存使用概览
free -h
# Mem: total 16G, used 8G, free 2G, buff/cache 6G, available 8G
# "available" 才是实际可用（包含可回收的 cache），不是 free

# vmstat：虚拟内存统计
vmstat 1
# si/so: swap in/out（非零说明内存紧张，性能急剧下降）

# 进程内存详情
cat /proc/<PID>/smaps | grep -E "^(Pss|Rss|Size)" | \
    awk ''{sum[$1]+=$2} END{for(k in sum)print k, sum[k]/1024, "MB"}''
# RSS: 实际占用物理内存
# PSS: 按比例分配共享内存后的大小（更准确）
```

### OOM Killer

```bash
# OOM 被触发时的日志
dmesg | grep -i "oom\|killed process"
journalctl -k | grep -i oom

# 输出示例：
# Out of memory: Kill process 12345 (java) score 892 or sacrifice child
# Killed process 12345 (java) total-vm:4096MB, anon-rss:3800MB

# 调整 OOM 优先级（-1000 到 1000，越高越先被杀）
echo 500 > /proc/<PID>/oom_score_adj   # 提高被杀概率
echo -500 > /proc/<PID>/oom_score_adj  # 降低被杀概率
```

### 内存泄漏定位

```bash
# valgrind（C/C++）
valgrind --leak-check=full --track-origins=yes ./program

# Python：tracemalloc
import tracemalloc
tracemalloc.start()
# ... 运行一段时间
snapshot = tracemalloc.take_snapshot()
top_stats = snapshot.statistics(''lineno'')
for stat in top_stats[:10]:
    print(stat)
```

## IO 分析

```bash
# iostat：磁盘 IO 统计
iostat -xz 1
# %util: 磁盘利用率（接近100%说明磁盘是瓶颈）
# await: 平均等待时间（ms），SSD 应 <1ms，HDD 应 <10ms
# r/s, w/s: 每秒读写次数（IOPS）

# iotop：进程级 IO
iotop -o  # 只显示有 IO 的进程
iotop -a  # 显示累计 IO 而非速率

# 打开文件
lsof -p <PID>
```

### Page Cache 机制

```bash
# Linux 大量使用 Page Cache 加速 IO
cat /proc/meminfo | grep -E "Cached|Buffers|Dirty|Writeback"
# Dirty: 待写入磁盘的脏页
# Writeback: 正在写入磁盘的页

# 手动清理 cache（测试场景）
echo 3 > /proc/sys/vm/drop_caches

# 调整脏页刷新策略
sysctl -w vm.dirty_ratio=10
sysctl -w vm.dirty_background_ratio=5
```

## 网络分析

```bash
# ss：替代 netstat，更快
ss -tunap  # 显示 TCP/UDP 连接
ss -s      # 连接统计

# TIME_WAIT 大量堆积
ss -tan state time-wait | wc -l
# 解决方案
sysctl -w net.ipv4.tcp_tw_reuse=1
sysctl -w net.ipv4.tcp_fin_timeout=30

# 网络吞吐监控
iftop -i eth0  # 实时带宽
nethogs        # 进程级流量
```

### TCP 状态机

```text
CLOSED -> LISTEN -> SYN_RCVD -> ESTABLISHED -> FIN_WAIT_1 -> FIN_WAIT_2 -> TIME_WAIT -> CLOSED
                                             |
                                        CLOSE_WAIT -> LAST_ACK -> CLOSED
```

常见异常状态：
- 大量 `CLOSE_WAIT`：服务端没有正常关闭连接（代码 bug）
- 大量 `TIME_WAIT`：短连接太多，考虑连接池
- 大量 `SYN_RECV`：可能遭受 SYN Flood 攻击

## 系统调用追踪

```bash
# strace：跟踪进程的系统调用
strace -p <PID>
strace -c ./program                      # 统计频次
strace -e trace=open,read,write ./program
strace -T ./program                      # 显示每个调用耗时

# ltrace：跟踪库函数调用
ltrace -p <PID>
ltrace -e malloc+free ./program
```

## 调优手段

### sysctl 参数

```bash
# 网络优化
sysctl -w net.core.somaxconn=65535
sysctl -w net.ipv4.tcp_max_syn_backlog=65535
sysctl -w net.core.rmem_max=16777216
sysctl -w net.core.wmem_max=16777216

# 持久化
echo "net.core.somaxconn=65535" >> /etc/sysctl.conf
sysctl -p
```

### ulimit

```bash
ulimit -n 65535  # 文件描述符数量

# 持久化 /etc/security/limits.conf
echo "* soft nofile 65535" >> /etc/security/limits.conf
echo "* hard nofile 65535" >> /etc/security/limits.conf
```

### CPU 亲和性

```bash
taskset -c 0,1 ./program      # 绑定到 core 0 和 1
taskset -p -c 2,3 <PID>       # 修改运行中进程

# NUMA 架构优化
numactl --cpunodebind=0 --membind=0 ./program
```

## 实际案例：iowait 高导致响应慢

**现象：** Web 服务响应时间从正常 50ms 飙升到 2s+，偶发性。

**排查过程：**

```bash
# Step 1: top 查看全局
# wa: 67%  <- iowait 极高，IO 是瓶颈

# Step 2: iostat 定位磁盘
iostat -xz 1
# sda: %util 99.1%, await 234ms  <- sda 磁盘几乎满载

# Step 3: iotop 定位进程
iotop -o
# 12345  java   123 MB/s  56 MB/s  <- Java 进程疯狂写 IO

# Step 4: lsof 查看写的是什么文件
lsof -p 12345 | grep REG
# /var/log/app/app.log (size: 45GB)  <- 日志文件巨大

# 根因：日志级别错误设置为 DEBUG，产生大量日志
# 解决：改回 INFO + 配置 logrotate + 使用异步日志
```

## 常用命令速查表

| 目的 | 命令 |
|------|------|
| CPU 总览 | `top`, `htop` |
| 多核详情 | `mpstat -P ALL 1` |
| CPU 热点 | `perf top -g` |
| 内存概览 | `free -h` |
| IO 监控 | `iostat -xz 1` |
| 进程 IO | `iotop -o` |
| 打开文件 | `lsof -p <PID>` |
| 网络连接 | `ss -tunap` |
| 带宽监控 | `iftop -i eth0` |
| 系统调用 | `strace -p <PID>` |
| 负载历史 | `sar -u 1 10` |
| 全局概览 | `dstat -cdngy` |

记住：性能调优是**测量驱动**的，不要凭直觉优化，先找到真正的瓶颈。
',
    word_count = 1508
WHERE slug = 'linux-performance-tuning';

UPDATE posts
SET description = 'Python 不是纯函数式语言，但 functools、itertools、偏函数、闭包这些工具用好了能让代码简洁一个量级。',
    content = 'Python 不是纯函数式语言，但 `functools`、`itertools`、偏函数、闭包这些工具用好了能让代码简洁一个量级。

---

## 一等函数：函数是对象

```python
# 函数可以赋值给变量
def square(x):
    return x ** 2

fn = square
print(fn(5))   # 25

# 函数可以存进列表
operations = [abs, str, type]
for op in operations:
    print(op(-42))   # 42 / -42 / <class int>

# 函数可以作为参数传递
def apply(func, value):
    return func(value)

print(apply(square, 4))    # 16

# 函数可以作为返回值
def multiplier(n):
    def multiply(x):
        return x * n
    return multiply

double = multiplier(2)
triple = multiplier(3)
print(double(5))   # 10
print(triple(5))   # 15
```

---

## 高阶函数

### map / filter
```python
nums = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

# map：惰性，返回迭代器
squares = list(map(lambda x: x**2, nums))
# 等价于推导式（更 Pythonic）
squares = [x**2 for x in nums]

# filter：惰性
evens = list(filter(lambda x: x % 2 == 0, nums))
# 等价于
evens = [x for x in nums if x % 2 == 0]
```

### sorted / max / min 的 key 参数
```python
words = ["banana", "apple", "cherry", "date"]

# 按长度排序
sorted(words, key=len)              # [''date'', ''apple'', ''banana'', ''cherry'']

# 按最后一个字母排序
sorted(words, key=lambda w: w[-1])

# 多条件排序：先按长度，再按字母
sorted(words, key=lambda w: (len(w), w))

# 对象列表排序
people = [{"name": "Alice", "age": 30}, {"name": "Bob", "age": 25}]
sorted(people, key=lambda p: p["age"])

# 用 operator 模块替代 lambda（性能更好）
from operator import itemgetter, attrgetter
sorted(people, key=itemgetter("age"))

oldest = max(people, key=itemgetter("age"))
```

---

## reduce：折叠操作

```python
from functools import reduce

nums = [1, 2, 3, 4, 5]

# sum / product
total = reduce(lambda acc, x: acc + x, nums, 0)   # 15
product = reduce(lambda acc, x: acc * x, nums, 1)  # 120

# 用 reduce 展平嵌套列表
nested = [[1,2], [3,4], [5,6]]
flat = reduce(lambda acc, x: acc + x, nested, [])  # [1,2,3,4,5,6]

# 大多数 reduce 场景有更好替代
sum(nums)                            # 用内置 sum
import math; math.prod(nums)        # 用 math.prod（Python 3.8+）
[x for sub in nested for x in sub]  # 用推导式展平
```

**reduce 适合的场景**：自定义折叠逻辑，不能用简单内置函数表达时。

---

## lambda 的边界

```python
# 合理使用 lambda：简单的 key 函数
nums.sort(key=lambda x: -x)
pairs.sort(key=lambda p: p[1])

# 滥用 lambda：逻辑复杂时，给函数一个名字更清晰
def normalize(s: str) -> str:
    return s.strip().lower().replace("-", "_")

# lambda 无法包含语句，只能是表达式
# 用三元表达式替代 if-else：
fn = lambda x: x if x > 0 else -x
```

---

## 闭包

### 基础
```python
def make_counter(start=0):
    count = start  # 被内层函数"捕获"的自由变量

    def counter():
        nonlocal count   # 声明修改外层变量
        count += 1
        return count

    return counter

c1 = make_counter()
c2 = make_counter(10)

print(c1())  # 1
print(c1())  # 2
print(c2())  # 11（独立的闭包）
```

### Late Binding 陷阱
```python
# 经典 bug：循环中的闭包
fns = [lambda: i for i in range(5)]
print([f() for f in fns])   # [4, 4, 4, 4, 4]  全是 4！

# 原因：lambda 捕获的是变量 i 的引用，不是值
# 所有 lambda 共享同一个 i，循环结束时 i=4

# 修复方法1：默认参数（在定义时绑定值）
fns = [lambda i=i: i for i in range(5)]
print([f() for f in fns])   # [0, 1, 2, 3, 4]

# 修复方法2：工厂函数
def make_fn(i):
    return lambda: i

fns = [make_fn(i) for i in range(5)]
```

### 闭包作工厂函数
```python
def make_validator(min_val, max_val):
    def validate(x):
        if not (min_val <= x <= max_val):
            raise ValueError(f"{x} not in [{min_val}, {max_val}]")
        return x
    return validate

check_age = make_validator(0, 150)
check_score = make_validator(0, 100)
```

---

## 装饰器

### 基础装饰器
```python
import functools

def my_decorator(func):
    @functools.wraps(func)   # 保留原函数的 __name__、__doc__ 等元数据
    def wrapper(*args, **kwargs):
        print(f"Calling {func.__name__}")
        result = func(*args, **kwargs)
        print(f"{func.__name__} returned {result!r}")
        return result
    return wrapper

@my_decorator
def add(a, b):
    return a + b

add(1, 2)
# Calling add
# add returned 3
```

### 计时器装饰器
```python
import time, functools

def timer(func):
    @functools.wraps(func)
    def wrapper(*args, **kwargs):
        start = time.perf_counter()
        result = func(*args, **kwargs)
        elapsed = time.perf_counter() - start
        print(f"{func.__name__} took {elapsed:.4f}s")
        return result
    return wrapper

@timer
def slow_function():
    time.sleep(0.1)
```

### 重试装饰器（带参数）
```python
def retry(times=3, exceptions=(Exception,), delay=0.5):
    def decorator(func):
        @functools.wraps(func)
        def wrapper(*args, **kwargs):
            for attempt in range(1, times + 1):
                try:
                    return func(*args, **kwargs)
                except exceptions as e:
                    if attempt == times:
                        raise
                    print(f"Attempt {attempt} failed: {e}. Retrying...")
                    time.sleep(delay)
        return wrapper
    return decorator

@retry(times=3, exceptions=(ConnectionError,), delay=1)
def fetch_data(url):
    pass
```

### lru_cache：缓存装饰器
```python
from functools import lru_cache

@lru_cache(maxsize=128)
def fibonacci(n):
    if n < 2: return n
    return fibonacci(n-1) + fibonacci(n-2)

fibonacci(100)   # 瞬间完成
fibonacci.cache_info()  # CacheInfo(hits=..., misses=..., maxsize=128, currsize=...)
```

---

## functools 模块

```python
from functools import partial, lru_cache, cache, cached_property

# partial：偏函数（固定部分参数）
def power(base, exp):
    return base ** exp

square = partial(power, exp=2)
cube = partial(power, exp=3)
print(square(5))  # 25
print(cube(3))    # 27

# 实际场景：固定序列化参数
import json
dumps_compact = partial(json.dumps, separators=(",", ":"), ensure_ascii=False)
dumps_pretty = partial(json.dumps, indent=2, ensure_ascii=False)

# cache（Python 3.9+）：无界缓存，等同于 lru_cache(maxsize=None)
@cache
def fib(n):
    return n if n < 2 else fib(n-1) + fib(n-2)

# cached_property：类属性的惰性计算缓存
class DataSet:
    def __init__(self, data):
        self._data = data

    @cached_property
    def stats(self):
        print("Computing stats (expensive)...")
        return {"mean": sum(self._data)/len(self._data), "n": len(self._data)}

ds = DataSet(list(range(1000)))
print(ds.stats)  # 计算一次
print(ds.stats)  # 直接从缓存返回
```

---

## itertools：迭代器工具箱

```python
import itertools

# chain：连接多个迭代器
list(itertools.chain([1,2], [3,4], [5]))        # [1,2,3,4,5]
list(itertools.chain.from_iterable([[1,2],[3]])) # [1,2,3]

# islice：切片（适用于任意迭代器）
list(itertools.islice(range(100), 5, 10))  # [5, 6, 7, 8, 9]

# groupby：按 key 分组（需要先排序）
data = [("a", 1), ("b", 2), ("a", 3), ("b", 4)]
data.sort(key=lambda x: x[0])
for key, group in itertools.groupby(data, key=lambda x: x[0]):
    print(key, list(group))

# product：笛卡尔积
list(itertools.product([1,2], ["a","b"]))
# [(1,''a''), (1,''b''), (2,''a''), (2,''b'')]

# combinations 和 permutations
list(itertools.combinations([1,2,3], 2))   # [(1,2),(1,3),(2,3)]
list(itertools.permutations([1,2,3], 2))   # 6个结果

# accumulate：累积运算
import operator
list(itertools.accumulate([1,2,3,4,5]))               # [1,3,6,10,15]
list(itertools.accumulate([1,2,3,4,5], operator.mul)) # [1,2,6,24,120]
list(itertools.accumulate([3,1,4,1,5,9], max))        # [3,3,4,4,5,9]

# takewhile / dropwhile
list(itertools.takewhile(lambda x: x < 5, [1,2,3,5,6]))  # [1,2,3]
list(itertools.dropwhile(lambda x: x < 5, [1,2,3,5,6]))  # [5,6]
```

---

## operator 模块：替代简单 lambda

```python
from operator import itemgetter, attrgetter, methodcaller

# itemgetter：替代 lambda x: x[key]
data = [{"name": "Alice", "age": 30}, {"name": "Bob", "age": 25}]
sorted(data, key=itemgetter("age"))

# 多 key 排序
sorted(data, key=itemgetter("name", "age"))

# attrgetter：替代 lambda x: x.attr
from datetime import datetime
dates = [datetime(2024,1,3), datetime(2024,1,1), datetime(2024,1,2)]
sorted(dates, key=attrgetter("day"))

# methodcaller：替代 lambda x: x.method(args)
from operator import methodcaller
words = ["hello", "WORLD", "Python"]
list(map(methodcaller("lower"), words))   # [''hello'', ''world'', ''python'']
```

---

## 生成器与 yield from

```python
# 生成器函数：遇到 yield 暂停，保留状态
def fibonacci():
    a, b = 0, 1
    while True:
        yield a
        a, b = b, a + b

gen = fibonacci()
print([next(gen) for _ in range(10)])  # [0,1,1,2,3,5,8,13,21,34]

# yield from：委托给子生成器
def flatten(nested):
    for item in nested:
        if isinstance(item, list):
            yield from flatten(item)  # 递归委托
        else:
            yield item

list(flatten([1, [2, [3, 4]], [5, 6]]))  # [1, 2, 3, 4, 5, 6]

# 生成器 vs 列表：内存对比
import sys
lst = [x**2 for x in range(1000000)]
gen = (x**2 for x in range(1000000))
print(sys.getsizeof(lst))  # ~8 MB
print(sys.getsizeof(gen))  # ~104 bytes！

# 惰性管道
def read_lines(path):
    with open(path) as f:
        yield from f

def grep(pattern, lines):
    import re
    return (line for line in lines if re.search(pattern, line))

def trim(lines):
    return (line.strip() for line in lines)

# pipeline = trim(grep(r"ERROR", read_lines("/var/log/app.log")))
# 整个管道是惰性的，不会一次性读入内存
```

---

## 不可变数据原则

```python
# 避免副作用：不修改传入的参数

# 有副作用（bad）
def add_item_bad(lst, item):
    lst.append(item)     # 修改了外部传入的列表！
    return lst

# 无副作用（good）
def add_item_good(lst, item):
    return lst + [item]  # 返回新列表

# 对于复杂对象，用 copy
import copy
def process(data):
    data = copy.deepcopy(data)
    data["processed"] = True
    return data

# 函数式管道
from functools import reduce

def pipeline(*funcs):
    return reduce(lambda f, g: lambda x: g(f(x)), funcs)

normalize = pipeline(
    str.strip,
    str.lower,
    lambda s: s.replace("-", "_"),
    lambda s: s.replace(" ", "_"),
)

print(normalize("  Hello World  "))  # hello_world
```
',
    word_count = 1856
WHERE slug = 'python-functional-programming';

UPDATE posts
SET description = 'Python OOP 不只是 class + __init__，魔术方法、描述符、元类才是真正的武器。',
    content = 'Python OOP 不只是 `class + __init__`，魔术方法、描述符、元类才是真正的武器。这篇从基础到进阶，系统梳理 Python OOP 的全貌。

---

## 类的基础：五个必知魔术方法

```python
class Vector:
    def __init__(self, x: float, y: float):
        self.x = x
        self.y = y

    def __repr__(self) -> str:
        # 开发者用，调试时显示，eval() 可还原
        return f"Vector({self.x!r}, {self.y!r})"

    def __str__(self) -> str:
        # 用户友好，print() 时调用；未定义则退化到 __repr__
        return f"({self.x}, {self.y})"

    def __eq__(self, other) -> bool:
        # 定义 == 的行为
        if not isinstance(other, Vector):
            return NotImplemented
        return self.x == other.x and self.y == other.y

    def __hash__(self) -> int:
        # 定义 hash()，使对象可作 dict key/set 元素
        # 注意：定义了 __eq__ 后必须显式定义 __hash__，否则不可哈希
        return hash((self.x, self.y))

v1 = Vector(1, 2)
v2 = Vector(1, 2)
print(repr(v1))   # Vector(1, 2)
print(str(v1))    # (1, 2)
print(v1 == v2)   # True
d = {v1: "origin"}  # 可以，因为有 __hash__
```

---

## 继承与 MRO

### 单继承
```python
class Animal:
    def __init__(self, name: str):
        self.name = name

    def speak(self) -> str:
        raise NotImplementedError

class Dog(Animal):
    def speak(self) -> str:
        return f"{self.name} says Woof!"

class Cat(Animal):
    def speak(self) -> str:
        return f"{self.name} says Meow!"
```

### 多继承与 MRO（C3 线性化）
```python
class A:
    def greet(self): return "A"

class B(A):
    def greet(self): return "B -> " + super().greet()

class C(A):
    def greet(self): return "C -> " + super().greet()

class D(B, C):
    def greet(self): return "D -> " + super().greet()

print(D().greet())   # D -> B -> C -> A
print(D.__mro__)
# (<class D>, <class B>, <class C>, <class A>, <class object>)
```

**MRO 规则**：C3 算法保证：
1. 子类在父类前面
2. 多个父类按声明顺序排列
3. 单调性（父类的相对顺序保持不变）

`super()` 不是"调用父类"，是"按 MRO 顺序调用下一个类"，这在多继承中至关重要。

---

## 三种方法类型

```python
class Circle:
    PI = 3.14159

    def __init__(self, radius: float):
        self.radius = radius

    # 实例方法：第一个参数是 self（实例）
    def area(self) -> float:
        return self.PI * self.radius ** 2

    # 类方法：第一个参数是 cls（类本身），可通过类或实例调用
    @classmethod
    def from_diameter(cls, diameter: float) -> "Circle":
        return cls(diameter / 2)

    # 静态方法：没有 self 或 cls，只是逻辑上属于这个类的函数
    @staticmethod
    def is_valid_radius(r: float) -> bool:
        return r > 0

c1 = Circle(5)
c2 = Circle.from_diameter(10)  # 类方法
Circle.is_valid_radius(-1)      # False
```

---

## @property：受控属性访问

```python
class Temperature:
    def __init__(self, celsius: float = 0):
        self._celsius = celsius  # 约定：_ 前缀表示"内部使用"

    @property
    def celsius(self) -> float:
        return self._celsius

    @celsius.setter
    def celsius(self, value: float):
        if value < -273.15:
            raise ValueError(f"Temperature {value} below absolute zero!")
        self._celsius = value

    @celsius.deleter
    def celsius(self):
        print("Deleting temperature")
        del self._celsius

    @property
    def fahrenheit(self) -> float:
        # 只读属性（没有 setter）
        return self._celsius * 9/5 + 32

t = Temperature(25)
print(t.celsius)     # 25
print(t.fahrenheit)  # 77.0
t.celsius = 100      # 调用 setter
# t.celsius = -300   # ValueError!
del t.celsius        # 调用 deleter
```

---

## __slots__：内存优化

默认情况下，Python 对象把实例属性存在 `__dict__`（字典）中，灵活但占内存。

```python
import sys

class PointDict:
    def __init__(self, x, y):
        self.x = x
        self.y = y

class PointSlots:
    __slots__ = ("x", "y")   # 声明允许的属性

    def __init__(self, x, y):
        self.x = x
        self.y = y

pd = PointDict(1, 2)
ps = PointSlots(1, 2)

print(sys.getsizeof(pd.__dict__))   # ~232 bytes
print(sys.getsizeof(ps))            # ~56 bytes（小得多）

# __slots__ 的限制：
# ps.z = 3  # AttributeError：不能动态添加属性
```

适合场景：创建大量小对象（如游戏中的粒子、数据点）时，`__slots__` 可节省 30-50% 内存。

---

## 容器类魔术方法

```python
class FrozenList:
    # 一个不可修改的列表

    def __init__(self, data):
        self._data = list(data)

    def __len__(self) -> int:
        return len(self._data)

    def __getitem__(self, index):
        return self._data[index]  # 支持切片（因为 list 本身支持切片）

    def __iter__(self):
        return iter(self._data)   # 让对象可迭代

    def __contains__(self, item) -> bool:
        return item in self._data

    def __repr__(self) -> str:
        return f"FrozenList({self._data!r})"

fl = FrozenList([1, 2, 3, 4, 5])
print(len(fl))          # 5
print(fl[1:3])          # [2, 3]（切片）
print(3 in fl)          # True
for x in fl: print(x)  # 可迭代
```

---

## 运算符重载

```python
class Vector:
    def __init__(self, x, y):
        self.x, self.y = x, y

    def __add__(self, other):         # v1 + v2
        return Vector(self.x + other.x, self.y + other.y)

    def __sub__(self, other):         # v1 - v2
        return Vector(self.x - other.x, self.y - other.y)

    def __mul__(self, scalar):        # v * 3
        return Vector(self.x * scalar, self.y * scalar)

    def __rmul__(self, scalar):       # 3 * v（反向）
        return self.__mul__(scalar)

    def __neg__(self):                # -v
        return Vector(-self.x, -self.y)

    def __abs__(self):                # abs(v)
        return (self.x**2 + self.y**2) ** 0.5

    def __lt__(self, other):          # v1 < v2（按模长）
        return abs(self) < abs(other)

    def __bool__(self):               # bool(v)（零向量为 False）
        return self.x != 0 or self.y != 0

    def __repr__(self):
        return f"Vector({self.x}, {self.y})"

v1 = Vector(1, 2)
v2 = Vector(3, 4)
print(v1 + v2)   # Vector(4, 6)
print(2 * v1)    # Vector(2, 4)
print(abs(v2))   # 5.0
```

---

## 上下文管理器：__enter__ / __exit__

```python
class DatabaseConnection:
    def __init__(self, url: str):
        self.url = url
        self.conn = None

    def __enter__(self):
        print(f"Connecting to {self.url}")
        self.conn = {"connected": True}  # 模拟连接
        return self.conn

    def __exit__(self, exc_type, exc_val, exc_tb):
        print("Closing connection")
        self.conn = None
        # 返回 True 表示吞掉异常；返回 False/None 表示异常继续传播
        return False

with DatabaseConnection("postgresql://localhost/db") as conn:
    print(f"Got connection: {conn}")
```

---

## 描述符协议

描述符是 Python 属性访问机制的底层实现，`@property`、`@classmethod`、`@staticmethod` 都是描述符。

```python
class Validator:
    # 可复用的属性验证描述符

    def __set_name__(self, owner, name):
        self.name = name
        self.private_name = "_" + name

    def __get__(self, obj, objtype=None):
        if obj is None:
            return self    # 通过类访问时返回描述符本身
        return getattr(obj, self.private_name, None)

    def __set__(self, obj, value):
        self.validate(value)
        setattr(obj, self.private_name, value)

    def validate(self, value):
        pass  # 子类实现

class PositiveNumber(Validator):
    def validate(self, value):
        if not isinstance(value, (int, float)) or value <= 0:
            raise ValueError(f"{self.name} must be positive, got {value!r}")

class Circle:
    radius = PositiveNumber()

    def __init__(self, radius):
        self.radius = radius  # 触发 PositiveNumber.__set__

c = Circle(5)    # OK
# Circle(-1)    # ValueError!
```

---

## 抽象类（ABC）

```python
from abc import ABC, abstractmethod

class Shape(ABC):
    @abstractmethod
    def area(self) -> float:
        pass  # 子类必须实现

    @abstractmethod
    def perimeter(self) -> float:
        pass  # 子类必须实现

    def describe(self) -> str:
        return f"Shape with area={self.area():.2f}, perimeter={self.perimeter():.2f}"

class Rectangle(Shape):
    def __init__(self, w, h):
        self.w, self.h = w, h

    def area(self) -> float:
        return self.w * self.h

    def perimeter(self) -> float:
        return 2 * (self.w + self.h)

# Shape()  # TypeError：不能实例化抽象类
rect = Rectangle(3, 4)
print(rect.describe())  # Shape with area=12.00, perimeter=14.00
```

---

## dataclass：告别样板代码

```python
from dataclasses import dataclass, field
from typing import List

@dataclass
class Point:
    x: float
    y: float

    def distance_to_origin(self) -> float:
        return (self.x**2 + self.y**2) ** 0.5

@dataclass(frozen=True)   # 不可变（自动生成 __hash__）
class ImmutablePoint:
    x: float
    y: float

@dataclass
class Team:
    name: str
    members: List[str] = field(default_factory=list)   # 可变默认值必须用 field
    captain: str = ""

    def __post_init__(self):
        # 初始化后处理
        if self.captain and self.captain not in self.members:
            self.members.append(self.captain)

# dataclass 自动生成：__init__、__repr__、__eq__
p = Point(3, 4)
print(p)               # Point(x=3, y=4)
print(p.distance_to_origin())  # 5.0
```

---

## 综合示例：自定义链表容器

```python
from typing import Iterator, TypeVar, Generic, Optional

T = TypeVar("T")

class LinkedList(Generic[T]):
    # 链表：可迭代、支持 with 语句、支持 + 运算

    class Node:
        __slots__ = ("value", "next")
        def __init__(self, value):
            self.value = value
            self.next = None

    def __init__(self):
        self._head = None
        self._size = 0

    def append(self, value) -> None:
        node = self.Node(value)
        if not self._head:
            self._head = node
        else:
            cur = self._head
            while cur.next:
                cur = cur.next
            cur.next = node
        self._size += 1

    def __len__(self) -> int:
        return self._size

    def __iter__(self):
        cur = self._head
        while cur:
            yield cur.value
            cur = cur.next

    def __contains__(self, value) -> bool:
        return any(v == value for v in self)

    def __add__(self, other):
        result = LinkedList()
        for v in self: result.append(v)
        for v in other: result.append(v)
        return result

    def __repr__(self) -> str:
        return f"LinkedList([{'', ''.join(repr(v) for v in self)}])"

    def __enter__(self):
        return self

    def __exit__(self, *args) -> bool:
        self._head = None
        self._size = 0
        return False

# 使用
with LinkedList() as ll:
    ll.append(1)
    ll.append(2)
    ll.append(3)
    print(ll)        # LinkedList([1, 2, 3])
    print(2 in ll)   # True
# 退出 with：链表自动清空
```
',
    word_count = 1778
WHERE slug = 'python-oop-guide';

UPDATE posts
SET description = 'list、dict、set、tuple 不只是数据容器，搞懂它们的底层实现和时间复杂度，才能写出高性能 Python。',
    content = 'list、dict、set、tuple 不只是数据容器。搞懂它们的底层实现和时间复杂度，才能写出高性能 Python。

---

## list：动态数组

### 底层实现
Python 的 `list` 是一个动态数组（dynamic array），底层是一块连续的内存，存储的是对象引用（指针），而非对象本身。

**内存预分配策略**：为了避免每次 append 都重新分配内存，list 会预留额外空间：

```python
import sys

lst = []
sizes = []
for i in range(20):
    sizes.append(sys.getsizeof(lst))
    lst.append(i)

print(sizes)
# 增长模式约为：0, 4, 8, 16, 25, 35, 46, ...
```

### 时间复杂度
| 操作 | 复杂度 | 说明 |
|------|--------|------|
| `append(x)` | O(1) 均摊 | 偶尔触发扩容 O(n) |
| `pop()` | O(1) | 尾部删除 |
| `insert(0, x)` | O(n) | 要移动所有元素 |
| `pop(0)` | O(n) | 要移动所有元素 |
| `list[i]` | O(1) | 随机访问 |
| `x in list` | O(n) | 线性扫描 |
| `sort()` | O(n log n) | Timsort |

```python
# 错误示范：用 list 模拟队列（O(n) 出队）
queue = []
queue.append(1)
queue.append(2)
queue.pop(0)    # O(n)！

# 正确做法：用 deque
from collections import deque
q = deque()
q.append(1)
q.append(2)
q.popleft()     # O(1)
```

### bisect：有序插入
```python
import bisect

sorted_list = [1, 3, 5, 7, 9]
bisect.insort(sorted_list, 4)    # [1, 3, 4, 5, 7, 9]，O(log n) 查找位置

bisect.bisect_left(sorted_list, 5)   # 2（插入 5 的左边位置）
bisect.bisect_right(sorted_list, 5)  # 4（插入 5 的右边位置）
```

---

## dict：哈希表

### 底层实现
CPython 3.6+ 的 dict 使用了**紧凑哈希表**，3.7+ 开始正式保证**插入顺序**。

实现原理：
1. 维护一个索引数组（稀疏）和一个按插入顺序排列的条目数组（紧凑）
2. 通过 `hash(key)` 计算哈希值，映射到索引数组的槽位
3. 哈希冲突用开放地址法（linear probing + perturbation）解决

```python
# hash 冲突示例
print(hash("a"))       # 某个整数
print(hash(1))         # 1
print(hash(1.0))       # 1（1 == 1.0，所以 hash 相等）
```

### 时间复杂度
| 操作 | 平均 | 最坏（哈希冲突严重） |
|------|------|---------------------|
| `d[k]` | O(1) | O(n) |
| `d[k] = v` | O(1) | O(n) |
| `del d[k]` | O(1) | O(n) |
| `k in d` | O(1) | O(n) |
| `len(d)` | O(1) | - |

### dict 进阶用法

```python
from collections import defaultdict, Counter, OrderedDict, ChainMap

# defaultdict：访问不存在的 key 时自动初始化
word_count = defaultdict(int)
for word in "hello world hello".split():
    word_count[word] += 1
# {''hello'': 2, ''world'': 1}

# 构建邻接表
graph = defaultdict(list)
for u, v in edges:
    graph[u].append(v)

# Counter：计数器，dict 的子类
c = Counter("abracadabra")
# Counter({''a'': 5, ''b'': 2, ''r'': 2, ''c'': 1, ''d'': 1})
c.most_common(3)         # [(''a'', 5), (''b'', 2), (''r'', 2)]
c1 + c2                  # 合并计数
c1 - c2                  # 差集计数

# ChainMap：多个 dict 的逻辑合并（不拷贝）
defaults = {"color": "red", "size": 10}
overrides = {"color": "blue"}
config = ChainMap(overrides, defaults)
config["color"]    # "blue"（先查 overrides）
config["size"]     # 10（overrides 没有，查 defaults）
```

---

## set / frozenset：哈希集合

### 底层实现
`set` 本质是一个只有 key 没有 value 的哈希表，内存消耗比 dict 少。

```python
s1 = {1, 2, 3, 4}
s2 = {3, 4, 5, 6}

s1 & s2   # 交集：{3, 4}
s1 | s2   # 并集：{1,2,3,4,5,6}
s1 - s2   # 差集：{1, 2}
s1 ^ s2   # 对称差：{1,2,5,6}

# 成员检测对比
import time

big_list = list(range(1000000))
big_set = set(big_list)

# list: O(n)
start = time.time()
999999 in big_list
print(f"list: {time.time()-start:.6f}s")   # ~0.01s

# set: O(1)
start = time.time()
999999 in big_set
print(f"set: {time.time()-start:.6f}s")    # ~0.000001s
```

### frozenset
```python
# 不可变，可作 dict key 或 set 的元素
fs = frozenset([1, 2, 3])

# 应用：统计不重复的边（无向图）
edges = frozenset({frozenset({1,2}), frozenset({2,1})})
len(edges)   # 1，因为 {1,2} == {2,1}
```

---

## tuple：不可变序列

```python
# tuple 比 list 内存更小
import sys
lst = [1, 2, 3, 4, 5]
tpl = (1, 2, 3, 4, 5)
print(sys.getsizeof(lst))  # 104 bytes
print(sys.getsizeof(tpl))  # 80 bytes

# tuple 创建更快
import timeit
timeit.timeit("[1, 2, 3, 4, 5]", number=1000000)  # ~0.08s
timeit.timeit("(1, 2, 3, 4, 5)", number=1000000)  # ~0.02s

# tuple 可作 dict key
locations = {
    (0, 0): "origin",
    (1, 0): "right",
    (0, 1): "up",
}

# 解包
a, b, c = (1, 2, 3)
first, *rest = (1, 2, 3, 4, 5)
```

---

## collections 模块深度使用

### deque：双端队列
```python
from collections import deque

dq = deque([1, 2, 3], maxlen=5)  # maxlen 限制大小，满了自动丢弃最旧的

dq.append(4)        # 右端添加 O(1)
dq.appendleft(0)    # 左端添加 O(1)
dq.pop()            # 右端删除 O(1)
dq.popleft()        # 左端删除 O(1)
dq.rotate(1)        # 循环右移
dq.rotate(-1)       # 循环左移

# 滑动窗口最大值
def sliding_window_max(nums, k):
    dq = deque()    # 存下标，单调递减
    result = []
    for i, x in enumerate(nums):
        while dq and nums[dq[-1]] < x:
            dq.pop()
        dq.append(i)
        if dq[0] <= i - k:
            dq.popleft()
        if i >= k - 1:
            result.append(nums[dq[0]])
    return result
```

### heapq：堆（优先队列）
```python
import heapq

heap = [3, 1, 4, 1, 5, 9, 2, 6]
heapq.heapify(heap)           # O(n) 原地建堆

heapq.heappush(heap, 0)       # O(log n) 插入
smallest = heapq.heappop(heap)  # O(log n) 取最小值

# Top-K 问题
nums = [3, 1, 4, 1, 5, 9, 2, 6]
heapq.nlargest(3, nums)    # [9, 6, 5]
heapq.nsmallest(3, nums)   # [1, 1, 2]

# 最大堆：取反
heap = [-x for x in nums]
heapq.heapify(heap)
max_val = -heapq.heappop(heap)
```

---

## 时间复杂度汇总对比

| 操作 | list | dict | set | tuple |
|------|------|------|-----|-------|
| 访问元素 `[i]` | O(1) | O(1) | 不支持 | O(1) |
| 成员检测 `in` | O(n) | O(1) | O(1) | O(n) |
| 插入（尾部/任意） | O(1)/O(n) | O(1) | O(1) | 不可变 |
| 删除（尾部/任意） | O(1)/O(n) | O(1) | O(1) | 不可变 |
| 排序 | O(n log n) | 不支持 | 不支持 | 不支持 |
| 长度 `len` | O(1) | O(1) | O(1) | O(1) |

---

## 内存占用对比

```python
import sys
from collections import namedtuple

# list of tuples
data_tuples = [(i, i*2, f"item_{i}") for i in range(1000)]

# list of dicts
data_dicts = [{"x": i, "y": i*2, "name": f"item_{i}"} for i in range(1000)]

# list of namedtuples
Item = namedtuple("Item", ["x", "y", "name"])
data_named = [Item(i, i*2, f"item_{i}") for i in range(1000)]

print(f"tuples: {sys.getsizeof(data_tuples[0])} bytes each")  # ~72
print(f"dicts:  {sys.getsizeof(data_dicts[0])} bytes each")   # ~232
print(f"named:  {sys.getsizeof(data_named[0])} bytes each")   # ~72

# 结论：存大量结构化数据时，tuple/namedtuple 比 dict 节省约 3x 内存
```

---

## 实际场景选型建议

| 场景 | 推荐结构 | 原因 |
|------|---------|------|
| 有序序列，频繁尾部增删 | `list` | 均摊 O(1) |
| 有序序列，频繁两端增删 | `deque` | 两端 O(1) |
| 有序序列，需要二分查找 | 排序 `list` + `bisect` | O(log n) 查找 |
| 键值映射 | `dict` | O(1) 查找 |
| 计数 | `Counter` | 语义清晰 |
| 快速成员检测 | `set` | O(1) in |
| 不可变数据/dict key | `tuple/frozenset` | 可哈希 |
| 优先队列/最值 | `heapq` | O(log n) |
| 结构化数据（只读） | `namedtuple/dataclass` | 语义+内存 |
',
    word_count = 1506
WHERE slug = 'python-data-structures';

UPDATE posts
SET description = '写给已有 Java、C++、Go 或 JS 经验开发者的 Python 速成指南：聚焦核心语法差异、数据结构与地道写法，少走弯路。',
    content = '已经会 Java、Go、C++ 或者 JavaScript？这篇文章帮你用最短时间掌握 Python 的语法特性和思维方式，跳过基础概念，直接聚焦"和其他语言不一样的地方"。

---

## Python vs 其他语言的关键区别

### 缩进即结构
Python 用缩进代替 `{}`，不是风格问题，是语法要求：

```python
if x > 0:
    print("positive")  # 必须缩进
    x -= 1
print("done")           # 在 if 外面
```

### 动态类型
```python
x = 42        # int
x = "hello"   # 现在是 str，完全合法
x = [1, 2, 3] # 现在是 list
```

类型提示（type hints）是可选的，不影响运行时：
```python
def greet(name: str) -> str:
    return f"Hello, {name}"
```

### GIL（Global Interpreter Lock）
CPython 的多线程受 GIL 限制，CPU 密集型任务用 `multiprocessing` 或 `concurrent.futures.ProcessPoolExecutor`，IO 密集型用 `asyncio` 或线程。

---

## 变量与基础类型

```python
# 基础类型
x: int = 42
pi: float = 3.14
name: str = "Alice"
flag: bool = True
nothing: None = None
data: bytes = b"hello"

# 类型转换
int("42")        # 42
float("3.14")    # 3.14
str(42)          # "42"
bool(0)          # False（0, "", [], {}, None 都是假值）
list("abc")      # [''a'', ''b'', ''c'']
```

**Python 的真假值（Falsy values）**：`0`、`0.0`、`""`、`[]`、`{}`、`()`、`set()`、`None`、`False`。

---

## 字符串操作

### f-string（首选）
```python
name = "World"
age = 25
print(f"Hello, {name}! Age: {age}")
print(f"{3.14159:.2f}")     # 格式化：3.14
print(f"{1000000:,}")       # 千分位：1,000,000
print(f"{''left'':<10}|")     # 左对齐
print(f"{''right'':>10}|")    # 右对齐
```

### 切片
```python
s = "Hello, World!"
s[0]      # H
s[-1]     # !
s[7:]     # World!
s[:5]     # Hello
s[::2]    # Hlo ol!（每隔一个）
s[::-1]   # !dlroW ,olleH（反转）
```

### 常用方法
```python
"  hello  ".strip()          # hello
"hello world".split()        # [''hello'', ''world'']
", ".join(["a", "b", "c"])   # a, b, c
"Hello".lower()              # hello
"hello".upper()              # HELLO
"hello world".replace("o", "0")  # hell0 w0rld
"hello".startswith("he")    # True
"hello".find("ll")           # 2
```

---

## 列表

```python
nums = [1, 2, 3, 4, 5]

# 切片
nums[1:3]    # [2, 3]
nums[::-1]   # [5, 4, 3, 2, 1]

# 常用方法
nums.append(6)           # 尾部追加，O(1)
nums.extend([7, 8])      # 追加多个
nums.insert(0, 0)        # 头部插入，O(n) 慎用
nums.pop()               # 移除尾部，O(1)
nums.pop(0)              # 移除头部，O(n) 慎用
nums.remove(3)           # 移除第一个值为 3 的元素
nums.index(4)            # 找到元素的下标
nums.sort()              # 原地排序
sorted(nums)             # 返回新列表
nums.sort(reverse=True)  # 降序
nums.sort(key=lambda x: -x)  # 自定义排序
```

### 列表推导式
```python
# 基础
squares = [x**2 for x in range(10)]

# 带条件
evens = [x for x in range(20) if x % 2 == 0]

# 双重循环
pairs = [(x, y) for x in [1,2,3] for y in [4,5,6]]

# 对比 Java：
# List<Integer> squares = IntStream.range(0, 10)
#     .map(x -> x * x).boxed().collect(Collectors.toList());
```

---

## 字典

```python
d = {"name": "Alice", "age": 25}

# 访问
d["name"]           # Alice，不存在时 KeyError
d.get("email")      # None，不存在时返回 None
d.get("email", "")  # 指定默认值

# 修改
d["city"] = "Beijing"
d.update({"age": 26, "job": "dev"})

# 遍历
for k, v in d.items():
    print(f"{k}: {v}")

# 字典推导式
squared = {k: v**2 for k, v in {"a": 1, "b": 2}.items()}

# 合并（Python 3.9+）
merged = {"a": 1} | {"b": 2}   # {''a'': 1, ''b'': 2}
d1 = {"a": 1}
d1 |= {"b": 2}                  # 原地合并

# 旧方法（兼容 3.8）
merged = {**d1, **d2}
```

---

## 元组

```python
point = (3, 4)
x, y = point          # 解包
a, *rest = (1, 2, 3, 4)  # a=1, rest=[2, 3, 4]

# 元组可作 dict key（不可变）
cache = {}
cache[(0, 0)] = "origin"

# 单元素元组
single = (42,)   # 注意逗号！(42) 只是括号，不是元组

# namedtuple（结构化）
from collections import namedtuple
Point = namedtuple("Point", ["x", "y"])
p = Point(3, 4)
print(p.x, p.y)  # 3 4
```

---

## 集合

```python
s1 = {1, 2, 3, 4}
s2 = {3, 4, 5, 6}

s1 & s2    # 交集：{3, 4}
s1 | s2    # 并集：{1, 2, 3, 4, 5, 6}
s1 - s2    # 差集：{1, 2}
s1 ^ s2    # 对称差：{1, 2, 5, 6}

# 去重
unique = list(set([1, 2, 2, 3, 3, 3]))  # [1, 2, 3]

# 成员检测 O(1)
print(3 in s1)   # True

# frozenset（不可变，可作 dict key）
fs = frozenset([1, 2, 3])
```

---

## 条件与循环

```python
# 三元表达式（类比 Java/JS 的 ? :）
result = "yes" if condition else "no"

# for-else（Python 特有！其他语言没有）
for item in items:
    if item == target:
        break
else:
    # 只有循环正常结束（没有 break）才执行
    print("not found")

# enumerate（带下标的 for）
for i, v in enumerate(["a", "b", "c"]):
    print(i, v)  # 0 a / 1 b / 2 c

# zip（同步遍历多个序列）
for a, b in zip([1, 2, 3], ["x", "y", "z"]):
    print(a, b)
```

---

## 函数

```python
# 默认参数
def connect(host, port=5432, timeout=30):
    pass

# 关键字参数（顺序无关）
connect(host="localhost", timeout=10, port=3306)

# *args 和 **kwargs
def log(*args, **kwargs):
    print(args)    # tuple
    print(kwargs)  # dict

log(1, 2, 3, level="info", tag="debug")

# 仅关键字参数（* 之后的参数）
def func(a, b, *, key_only):
    pass
func(1, 2, key_only=3)   # OK

# lambda（适合简单的一次性函数）
square = lambda x: x**2
nums.sort(key=lambda x: x[1])   # 按第二个元素排序
```

---

## 解包技巧

```python
# 交换变量（Python 独有的优雅）
a, b = b, a

# 扩展解包
first, *middle, last = [1, 2, 3, 4, 5]
# first=1, middle=[2,3,4], last=5

# _ 作占位符
_, important, _ = (1, 2, 3)

# 函数参数解包
args = (1, 2, 3)
func(*args)          # 等同于 func(1, 2, 3)

kwargs = {"a": 1, "b": 2}
func(**kwargs)       # 等同于 func(a=1, b=2)
```

---

## with 语句与上下文管理器

```python
# 文件操作（自动关闭）
with open("file.txt", "r", encoding="utf-8") as f:
    content = f.read()
# 退出 with 块后文件自动关闭，即使发生异常

# 多个上下文管理器
with open("input.txt") as fin, open("output.txt", "w") as fout:
    fout.write(fin.read())

# 自定义上下文管理器
from contextlib import contextmanager

@contextmanager
def timer():
    import time
    start = time.time()
    yield
    print(f"Elapsed: {time.time() - start:.3f}s")

with timer():
    expensive_operation()
```

---

## 推导式全家桶

```python
data = range(10)

# list comprehension
squares = [x**2 for x in data]

# dict comprehension
square_map = {x: x**2 for x in data}

# set comprehension
unique_mods = {x % 3 for x in data}

# generator expression（惰性求值，省内存）
gen = (x**2 for x in data)
total = sum(x**2 for x in data)    # 直接传生成器表达式

# 嵌套推导式
matrix = [[1,2,3],[4,5,6],[7,8,9]]
flat = [x for row in matrix for x in row]
```

---

## 常用标准库速览

```python
# pathlib：现代文件路径操作（替代 os.path）
from pathlib import Path
p = Path("/home/user/docs")
p / "file.txt"           # 路径拼接
p.exists()               # 是否存在
p.glob("*.py")           # 通配符
p.read_text()            # 读取文件
p.write_text("hello")    # 写入文件

# json
import json
text = json.dumps({"key": "value"}, ensure_ascii=False, indent=2)
data = json.loads(text)

# re（正则）
import re
m = re.search(r"\d+", "abc123def")
m.group()   # 123
re.findall(r"\w+", "hello world")   # [''hello'', ''world'']

# datetime
from datetime import datetime, timedelta
now = datetime.now()
tomorrow = now + timedelta(days=1)
now.strftime("%Y-%m-%d %H:%M:%S")
datetime.strptime("2026-01-01", "%Y-%m-%d")

# collections
from collections import Counter, defaultdict, deque
Counter("abracadabra")    # {''a'': 5, ''b'': 2, ...}
dd = defaultdict(list)
dd["key"].append(1)       # 自动初始化
```

---

## 快速对比：Python vs 其他语言

| 特性 | Python | Java/C++ | JavaScript |
|------|--------|----------|------------|
| 变量声明 | `x = 1` | `int x = 1;` | `let x = 1` |
| 字符串插值 | `f"{x}"` | `String.format()` | `` `${x}` `` |
| 列表/数组 | `list` | `ArrayList` | `Array` |
| 字典/Map | `dict` | `HashMap` | `Object/Map` |
| 空值 | `None` | `null` | `null/undefined` |
| 注释 | `# ...` | `// ...` | `// ...` |

Python 的哲学：**显式优于隐式，可读性最重要**（The Zen of Python）。
',
    word_count = 1593
WHERE slug = 'python-basics-quick-start';

UPDATE posts
SET description = 'dataclass 是标准库的轻量选择，Pydantic v2 是带验证的重武器，什么时候用哪个，这篇说清楚。',
    content = '## 一句话总结

- **dataclass**：标准库，零依赖，适合内部数据结构
- **Pydantic v2**：带验证 + 序列化，适合处理外部数据（API/配置）

## dataclass 核心用法

```python
from dataclasses import dataclass, field
from typing import ClassVar

@dataclass
class User:
    name: str
    age: int
    email: str = ""
    tags: list[str] = field(default_factory=list)

    # ClassVar 不会成为实例字段
    table_name: ClassVar[str] = "users"

# 创建实例
u = User("Alice", 30, "alice@example.com", ["admin"])
print(u)  # User(name=''Alice'', age=30, email=''alice@example.com'', tags=[''admin''])

# 比较（自动实现 __eq__）
u2 = User("Alice", 30, "alice@example.com", ["admin"])
print(u == u2)  # True
```

### __post_init__：初始化后处理

```python
from dataclasses import dataclass
import re

@dataclass
class Email:
    address: str

    def __post_init__(self):
        if not re.match(r"[^@]+@[^@]+\.[^@]+", self.address):
            raise ValueError(f"Invalid email: {self.address}")
        self.address = self.address.lower()  # 统一小写

e = Email("Alice@Example.COM")
print(e.address)  # alice@example.com

try:
    Email("not-an-email")
except ValueError as err:
    print(err)  # Invalid email: not-an-email
```

### frozen=True：不可变数据类

```python
from dataclasses import dataclass

@dataclass(frozen=True)
class Point:
    x: float
    y: float

    def distance(self) -> float:
        return (self.x ** 2 + self.y ** 2) ** 0.5

p = Point(3.0, 4.0)
print(p.distance())  # 5.0
# p.x = 1.0  # FrozenInstanceError

# frozen=True 的 dataclass 可以作为 dict key 或放入 set
points = {p, Point(1.0, 0.0)}
```

## dataclass 的局限

```python
from dataclasses import dataclass

@dataclass
class Order:
    price: float
    quantity: int

# 1. 没有运行时验证
o = Order(price="not a float", quantity="abc")  # 不报错！
print(o)  # Order(price=''not a float'', quantity=''abc'')

# 2. JSON 序列化要自己写
import json
from dataclasses import asdict

o2 = Order(99.9, 2)
print(json.dumps(asdict(o2)))  # {"price": 99.9, "quantity": 2}
# 但嵌套复杂类型时 asdict 可能不够用

# 3. 从 dict 反序列化没有内置方法
data = {"price": 99.9, "quantity": 2}
o3 = Order(**data)  # 手动解包，无验证
```

## Pydantic v2 核心用法

```python
# pip install pydantic
from pydantic import BaseModel, Field, field_validator
from typing import Annotated

class User(BaseModel):
    name: str
    age: int = Field(ge=0, le=150)  # ge=大于等于, le=小于等于
    email: str = ""
    tags: list[str] = []

# 自动验证
u = User(name="Alice", age=30, email="alice@example.com")
print(u)
# name=''Alice'' age=30 email=''alice@example.com'' tags=[]

# 类型强制转换
u2 = User(name="Bob", age="25")  # "25" 自动转为 int
print(u2.age, type(u2.age))  # 25 <class ''int''>

# 验证失败
try:
    User(name="Eve", age=200)  # 超过 le=150
except Exception as e:
    print(e)
# 1 validation error for User
# age: Input should be less than or equal to 150
```

## Pydantic v2 性能

Pydantic v2 用 Rust 重写了核心逻辑（pydantic-core），比 v1 快 5-50 倍：

```bash
pip install pydantic  # 默认安装 v2

python -c "import pydantic; print(pydantic.__version__)"  # 2.x.x
```

## validators：字段验证

```python
from pydantic import BaseModel, field_validator, model_validator
import re

class SignupForm(BaseModel):
    username: str
    password: str
    confirm_password: str
    email: str

    @field_validator("username")
    @classmethod
    def username_valid(cls, v: str) -> str:
        if not re.match(r"^[a-zA-Z0-9_]{3,20}$", v):
            raise ValueError("用户名只能包含字母数字下划线，3-20字符")
        return v.lower()

    @field_validator("email")
    @classmethod
    def email_valid(cls, v: str) -> str:
        if "@" not in v:
            raise ValueError("邮箱格式错误")
        return v.lower()

    @model_validator(mode="after")
    def passwords_match(self) -> "SignupForm":
        if self.password != self.confirm_password:
            raise ValueError("两次密码不一致")
        return self

# 测试
try:
    SignupForm(
        username="alice",
        password="secret123",
        confirm_password="wrong",
        email="alice@example.com",
    )
except Exception as e:
    print(e)
# passwords_match: 两次密码不一致
```

## 嵌套模型和列表验证

```python
from pydantic import BaseModel

class Address(BaseModel):
    street: str
    city: str
    zip_code: str

class Order(BaseModel):
    id: int
    items: list[str]
    address: Address
    total: float

# 从嵌套 dict 创建
data = {
    "id": 1,
    "items": ["book", "pen"],
    "address": {"street": "123 Main St", "city": "Shanghai", "zip_code": "200000"},
    "total": 49.99,
}
order = Order(**data)
print(order.address.city)  # Shanghai

# 序列化
print(order.model_dump())
print(order.model_dump_json())
```

## model_config：行为配置

```python
from pydantic import BaseModel, ConfigDict

class StrictUser(BaseModel):
    model_config = ConfigDict(strict=True)  # 不允许类型强制转换

    age: int

# strict 模式下，"25" 不会自动转为 int
try:
    StrictUser(age="25")
except Exception as e:
    print(e)  # age: Input should be a valid integer, got a string

# from_attributes=True：支持从 ORM 对象创建（替代 v1 的 orm_mode）
class UserSchema(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    name: str
    age: int

# 假设有一个 SQLAlchemy ORM 对象
class FakeOrmUser:
    name = "Alice"
    age = 30

orm_user = FakeOrmUser()
schema = UserSchema.model_validate(orm_user)
print(schema)  # name=''Alice'' age=30
```

## 常用方法速查

```python
from pydantic import BaseModel

class Item(BaseModel):
    name: str
    price: float

item = Item(name="Book", price=29.9)

# 序列化
d = item.model_dump()                    # -> dict
j = item.model_dump_json()               # -> JSON string
j_indent = item.model_dump_json(indent=2)

# 反序列化
item2 = Item.model_validate({"name": "Pen", "price": 5.0})
item3 = Item.model_validate_json(''{"name": "Pen", "price": 5.0}'')

# JSON Schema
schema = Item.model_json_schema()
print(schema)
# {''properties'': {''name'': {''title'': ''Name'', ''type'': ''string''},
#   ''price'': {''title'': ''Price'', ''type'': ''number''}},
#  ''required'': [''name'', ''price''], ''title'': ''Item'', ''type'': ''object''}

# 部分更新（model_copy）
item4 = item.model_copy(update={"price": 19.9})
print(item4)  # name=''Book'' price=19.9
```

## 选型指南

### 用 dataclass 的场景

```python
# ✅ 内部数据结构，不需要验证
@dataclass
class Config:
    host: str = "localhost"
    port: int = 8080
    debug: bool = False

# ✅ 追求零依赖
# ✅ 性能敏感的热路径（dataclass 比 Pydantic 快）
# ✅ 需要可变/不可变控制（frozen=True）
```

### 用 Pydantic 的场景

```python
# ✅ API 请求/响应体
class CreateUserRequest(BaseModel):
    username: str
    password: str
    email: str

# ✅ 配置文件解析
from pydantic_settings import BaseSettings  # pip install pydantic-settings

class Settings(BaseSettings):
    database_url: str
    api_key: str
    debug: bool = False

    class Config:
        env_file = ".env"

settings = Settings()  # 自动从环境变量或 .env 读取

# ✅ 外部数据校验（用户输入、第三方 API 响应）
# ✅ 需要 JSON 序列化/反序列化
# ✅ FastAPI（内置 Pydantic）
```

## attrs：第三方替代选项

```python
# pip install attrs
import attr

@attr.s(auto_attribs=True)
class Point:
    x: float
    y: float = 0.0

    @x.validator
    def _check_x(self, attribute, value):
        if value < 0:
            raise ValueError("x must be non-negative")

p = Point(1.0, 2.0)
print(p)
```

attrs 比 dataclass 功能更丰富（validators、converters），但没有 Pydantic 的 JSON 序列化和生态支持。

## 总结对比表

| 特性 | dataclass | Pydantic v2 | attrs |
|------|-----------|-------------|-------|
| 标准库 | ✅ | ❌ | ❌ |
| 运行时验证 | ❌ | ✅ | ✅ |
| 类型强制转换 | ❌ | ✅ | 部分 |
| JSON 序列化 | 手动 | 内置 | 手动 |
| 性能 | ⚡⚡⚡ | ⚡⚡（v2 很快）| ⚡⚡⚡ |
| 学习曲线 | 低 | 中 | 中 |
| FastAPI 集成 | 差 | ⭐⭐⭐ | 差 |

**结论**：内部结构用 dataclass，处理外部数据用 Pydantic v2，这是 Python 社区的主流做法。
',
    word_count = 1312
WHERE slug = 'python-dataclass-pydantic';

UPDATE posts
SET description = 'asyncio 是 Python 异步编程的核心，搞懂 event loop、Task、gather 这些概念才能写出真正高效的异步代码。',
    content = '## 先搞清楚：该用哪种并发

| 场景 | 推荐方案 |
|------|---------|
| I/O 密集（网络请求、文件读写） | asyncio / 多线程 |
| CPU 密集（计算、图像处理） | 多进程（multiprocessing） |
| 简单并发、兼容老代码 | 多线程（threading） |
| 高性能异步 I/O | asyncio |

asyncio 的核心优势：**单线程处理大量并发 I/O，内存开销远小于多线程**。

## Event Loop 工作原理

```text
┌─────────────────────────────────────────────┐
│                Event Loop                    │
│                                              │
│  ┌──────────┐    ┌──────────┐    ┌────────┐ │
│  │ Coroutine│    │  Task    │    │ Future │ │
│  │(async def)│──▶│(Task包装 │──▶│(底层   │ │
│  │          │    │ coroutine│    │ 结果   │ │
│  └──────────┘    └──────────┘    └────────┘ │
│                                              │
│  等待 I/O 时挂起 → 切换到其他任务 → I/O 完成后恢复  │
└─────────────────────────────────────────────┘
```

- **Coroutine**：`async def` 定义的函数，调用后返回协程对象
- **Task**：对 coroutine 的封装，由 event loop 调度
- **Future**：代表一个异步操作的最终结果

## 基础语法

```python
import asyncio

# 定义协程
async def fetch_data(url: str) -> str:
    print(f"开始请求 {url}")
    await asyncio.sleep(1)  # 模拟 I/O 等待
    return f"data from {url}"

# 运行协程
async def main():
    result = await fetch_data("https://api.example.com")
    print(result)

asyncio.run(main())
```

## asyncio.gather()：并发执行

```python
import asyncio
import time

async def task(name: str, delay: float) -> str:
    await asyncio.sleep(delay)
    return f"{name} done"

async def main():
    start = time.time()

    # 顺序执行：约 3 秒
    # r1 = await task("A", 1)
    # r2 = await task("B", 1)
    # r3 = await task("C", 1)

    # 并发执行：约 1 秒
    results = await asyncio.gather(
        task("A", 1),
        task("B", 1),
        task("C", 1),
    )

    print(results)  # [''A done'', ''B done'', ''C done'']
    print(f"耗时: {time.time() - start:.2f}s")  # 约 1.00s

asyncio.run(main())
```

### gather() 异常处理

```python
async def risky(name: str) -> str:
    if name == "B":
        raise ValueError("B failed!")
    return f"{name} ok"

async def main():
    # return_exceptions=True：异常作为结果返回，不中断其他任务
    results = await asyncio.gather(
        risky("A"),
        risky("B"),
        risky("C"),
        return_exceptions=True,
    )
    for r in results:
        if isinstance(r, Exception):
            print(f"Error: {r}")
        else:
            print(f"OK: {r}")

asyncio.run(main())
```

## create_task()：后台任务

```python
import asyncio

async def background_job(n: int) -> None:
    await asyncio.sleep(0.5)
    print(f"Job {n} complete")

async def main():
    # 创建任务后立即返回，任务在后台运行
    t1 = asyncio.create_task(background_job(1))
    t2 = asyncio.create_task(background_job(2))

    print("做其他事情...")
    await asyncio.sleep(0.1)
    print("继续做其他事情...")

    # 等待任务完成
    await t1
    await t2

asyncio.run(main())
```

## asyncio.Queue：生产者消费者

```python
import asyncio

async def producer(queue: asyncio.Queue, items: list[str]) -> None:
    for item in items:
        await queue.put(item)
        print(f"生产: {item}")
        await asyncio.sleep(0.1)
    await queue.put(None)  # 终止信号

async def consumer(queue: asyncio.Queue, name: str) -> None:
    while True:
        item = await queue.get()
        if item is None:
            await queue.put(None)  # 传递终止信号给其他 consumer
            break
        print(f"{name} 消费: {item}")
        await asyncio.sleep(0.3)
        queue.task_done()

async def main():
    queue: asyncio.Queue[str | None] = asyncio.Queue(maxsize=5)
    items = [f"task_{i}" for i in range(6)]

    await asyncio.gather(
        producer(queue, items),
        consumer(queue, "Consumer-1"),
        consumer(queue, "Consumer-2"),
    )

asyncio.run(main())
```

## aiohttp：异步 HTTP 请求

```python
import asyncio
import aiohttp  # pip install aiohttp

async def fetch(session: aiohttp.ClientSession, url: str) -> tuple[str, int]:
    async with session.get(url) as resp:
        return url, resp.status

async def fetch_all(urls: list[str]) -> list[tuple[str, int]]:
    async with aiohttp.ClientSession() as session:
        tasks = [fetch(session, url) for url in urls]
        return await asyncio.gather(*tasks)

async def main():
    urls = [
        "https://httpbin.org/get",
        "https://httpbin.org/status/200",
        "https://httpbin.org/status/404",
    ]
    results = await fetch_all(urls)
    for url, status in results:
        print(f"{status} - {url}")

asyncio.run(main())
```

## asyncio.Semaphore：限制并发数

```python
import asyncio
import aiohttp

async def fetch_with_limit(
    session: aiohttp.ClientSession,
    url: str,
    sem: asyncio.Semaphore,
) -> str:
    async with sem:  # 同时最多 10 个请求
        async with session.get(url) as resp:
            return await resp.text()

async def main():
    urls = [f"https://httpbin.org/get?n={i}" for i in range(50)]
    sem = asyncio.Semaphore(10)  # 并发上限 10

    async with aiohttp.ClientSession() as session:
        tasks = [fetch_with_limit(session, url, sem) for url in urls]
        results = await asyncio.gather(*tasks)
    print(f"获取了 {len(results)} 个响应")

asyncio.run(main())
```

## 超时控制：asyncio.wait_for()

```python
import asyncio

async def slow_operation() -> str:
    await asyncio.sleep(5)
    return "done"

async def main():
    try:
        result = await asyncio.wait_for(slow_operation(), timeout=2.0)
        print(result)
    except asyncio.TimeoutError:
        print("操作超时！")

asyncio.run(main())
```

## 常见坑：在 async 里调用阻塞函数

```python
import asyncio
import time
from concurrent.futures import ThreadPoolExecutor

# ❌ 错误：阻塞整个 event loop
async def bad():
    time.sleep(2)  # 阻塞！其他协程无法运行
    return "done"

# ✅ 正确：放到线程池里跑
async def good():
    loop = asyncio.get_running_loop()
    # 在线程池中运行阻塞函数
    result = await loop.run_in_executor(None, time.sleep, 2)
    return "done"

# 或者用 asyncio.to_thread（Python 3.9+）
async def better():
    await asyncio.to_thread(time.sleep, 2)
    return "done"
```

## 实际案例：并发抓取 100 个 URL

```python
import asyncio
import time
import aiohttp
import requests  # pip install requests

URLS = [f"https://httpbin.org/get?n={i}" for i in range(20)]

# 同步版本
def sync_fetch_all() -> None:
    for url in URLS:
        requests.get(url)

# 异步版本
async def async_fetch_all() -> None:
    sem = asyncio.Semaphore(10)

    async def fetch(session: aiohttp.ClientSession, url: str) -> None:
        async with sem:
            async with session.get(url) as r:
                await r.read()

    async with aiohttp.ClientSession() as session:
        await asyncio.gather(*[fetch(session, url) for url in URLS])

def main():
    # 同步
    t0 = time.time()
    sync_fetch_all()
    sync_time = time.time() - t0
    print(f"同步: {sync_time:.2f}s")

    # 异步
    t0 = time.time()
    asyncio.run(async_fetch_all())
    async_time = time.time() - t0
    print(f"异步: {async_time:.2f}s")
    print(f"加速比: {sync_time / async_time:.1f}x")

if __name__ == "__main__":
    main()
# 典型输出：
# 同步: 12.34s
# 异步: 1.23s
# 加速比: 10.0x
```

## 总结

| API | 用途 |
|-----|------|
| `async def / await` | 定义和等待协程 |
| `asyncio.run()` | 程序入口，运行主协程 |
| `asyncio.gather()` | 并发运行多个协程 |
| `asyncio.create_task()` | 创建后台任务 |
| `asyncio.Queue` | 生产者消费者 |
| `asyncio.Semaphore` | 限制并发数 |
| `asyncio.wait_for()` | 超时控制 |
| `loop.run_in_executor()` | 阻塞函数异步化 |

asyncio 适合 I/O 密集型场景。CPU 密集型任务请用 `multiprocessing`，两者可以配合使用。
',
    word_count = 1245
WHERE slug = 'python-asyncio-practical';

UPDATE posts
SET description = 'Python 3.5+ 引入类型注解，配合 mypy/pyright 让 Python 也能享受静态类型检查的好处。',
    content = 'Python 是动态类型语言，但从 3.5 开始引入了类型注解（Type Hints），配合 mypy 或 pyright，可以在不牺牲动态特性的前提下获得静态类型检查的好处。

## 为什么要用类型注解

1. **IDE 补全更智能**：VS Code / PyCharm 能精准推断方法和属性
2. **重构更安全**：改函数签名时工具帮你找到所有调用点
3. **文档即代码**：类型注解就是最好的参数说明
4. **提前发现 Bug**：mypy strict 模式能在运行前抓住大量错误

```bash
# 安装 mypy
pip install mypy

# 检查文件
mypy main.py

# strict 模式（推荐）
mypy --strict main.py
```

## 基础类型

```python
# 变量注解
name: str = "Alice"
age: int = 30
pi: float = 3.14
active: bool = True
nothing: None = None

# 函数注解
def greet(name: str) -> str:
    return f"Hello, {name}"

def add(a: int, b: int) -> int:
    return a + b

# 无返回值
def log(msg: str) -> None:
    print(msg)
```

## 容器类型

Python 3.9+ 可以直接用内置类型，旧版本需要从 `typing` 导入。

```python
from typing import List, Dict, Tuple, Set  # Python 3.8 及以下

# Python 3.9+ 写法（推荐）
def process(items: list[int]) -> dict[str, int]:
    return {"count": len(items), "sum": sum(items)}

# Tuple：固定长度
def get_point() -> tuple[int, int]:
    return (1, 2)

# Tuple：可变长度（同类型）
def get_scores() -> tuple[int, ...]:
    return (90, 85, 92)

# Set
def unique_tags(tags: list[str]) -> set[str]:
    return set(tags)
```

## Python 3.10+ 新写法

```python
# Union 用 | 代替
def parse(value: str | int) -> str:
    return str(value)

# Optional[T] 等价于 T | None
def find_user(uid: int) -> str | None:
    if uid == 1:
        return "Alice"
    return None

# 旧写法（仍然有效）
from typing import Optional, Union
def old_style(x: Optional[int]) -> Union[str, int]:
    return x or 0
```

## TypedDict：给字典加类型

```python
from typing import TypedDict

class UserInfo(TypedDict):
    name: str
    age: int
    email: str

class PartialUser(TypedDict, total=False):
    name: str
    age: int  # 可选字段

def create_user(info: UserInfo) -> str:
    return f"{info[''name'']} ({info[''age'']})"

# 使用
user: UserInfo = {"name": "Bob", "age": 25, "email": "bob@example.com"}
print(create_user(user))
```

## Protocol：结构化子类型

Protocol 比 ABC 更灵活，不需要显式继承，只要"鸭子类型"匹配就行。

```python
from typing import Protocol

class Drawable(Protocol):
    def draw(self) -> None: ...
    def get_area(self) -> float: ...

class Circle:
    def __init__(self, r: float):
        self.r = r

    def draw(self) -> None:
        print(f"Circle r={self.r}")

    def get_area(self) -> float:
        return 3.14 * self.r ** 2

class Square:
    def __init__(self, side: float):
        self.side = side

    def draw(self) -> None:
        print(f"Square side={self.side}")

    def get_area(self) -> float:
        return self.side ** 2

# Circle 和 Square 都没有继承 Drawable，但都满足 Protocol
def render(shape: Drawable) -> None:
    shape.draw()
    print(f"Area: {shape.get_area():.2f}")

render(Circle(5))   # OK
render(Square(4))   # OK
```

## TypeVar：泛型函数

```python
from typing import TypeVar

T = TypeVar("T")

def first(items: list[T]) -> T | None:
    return items[0] if items else None

# 带约束的 TypeVar
Number = TypeVar("Number", int, float)

def double(x: Number) -> Number:
    return x * 2

print(first([1, 2, 3]))       # 1，类型推断为 int
print(first(["a", "b"]))      # "a"，类型推断为 str
print(double(3))               # 6
print(double(2.5))             # 5.0
```

## dataclass + 类型注解

```python
from dataclasses import dataclass, field
from typing import ClassVar

@dataclass
class Product:
    name: str
    price: float
    tags: list[str] = field(default_factory=list)
    _id: int = field(default=0, repr=False)

    # 类变量（不是实例字段）
    category: ClassVar[str] = "general"

    def discounted_price(self, pct: float) -> float:
        return self.price * (1 - pct)

p = Product("Laptop", 999.99, ["tech", "computer"])
print(p)
print(p.discounted_price(0.1))  # 899.991

# frozen=True 让 dataclass 不可变
@dataclass(frozen=True)
class Point:
    x: float
    y: float

pt = Point(1.0, 2.0)
# pt.x = 3.0  # FrozenInstanceError
```

## mypy 配置

在项目根目录创建 `mypy.ini` 或 `pyproject.toml`：

```ini
# mypy.ini
[mypy]
python_version = 3.12
strict = true
warn_return_any = true
warn_unused_configs = true
```

```toml
# pyproject.toml
[tool.mypy]
python_version = "3.12"
strict = true
```

```bash
# 运行 strict 检查
mypy --strict src/

# 常见输出
# error: Function is missing a return type annotation
# error: Argument 1 to "foo" has incompatible type "str"; expected "int"
```

## 实际项目中的细节

### py.typed 标记

如果你发布了一个库，需要在包根目录放一个空的 `py.typed` 文件，告诉类型检查器这个包支持类型注解：

```bash
touch mypackage/py.typed
```

```toml
# pyproject.toml
[tool.setuptools.package-data]
mypackage = ["py.typed"]
```

### type: ignore 注释

遇到无法修复的类型错误（比如第三方库没有 stub），可以用 `# type: ignore` 抑制：

```python
import untyped_lib  # type: ignore[import]

result = untyped_lib.do_something()  # type: ignore[no-any-return]
```

### cast：强制类型转换

```python
from typing import cast

value: object = get_some_value()
# 你确定它是 str，但类型推断不知道
s = cast(str, value)
print(s.upper())
```

## 总结

| 特性 | 场景 |
|------|------|
| 基础注解 | 所有函数参数/返回值 |
| TypedDict | 字典结构固定时 |
| Protocol | 需要鸭子类型约束 |
| TypeVar | 泛型函数/类 |
| dataclass | 数据容器类 |
| mypy strict | 项目级别质量把控 |

类型注解不是强制的，渐进式引入即可。从最重要的公共 API 开始加注解，逐步扩展到整个项目。
',
    word_count = 1087
WHERE slug = 'python-type-hints-guide';

UPDATE posts
SET description = '从 beforeinstallprompt 到 Service Worker waiting，把 PWA 的安装与更新提示真正做对',
    content = '作为一名前端开发者，你可能曾经满怀期待地在自己的 PWA 应用里写下这段代码：

```javascript
window.addEventListener(''beforeinstallprompt'', (e) => {
  e.preventDefault();
  deferredPrompt = e;
  showInstallButton();
});
```

然后打开浏览器，等待安装按钮出现……然后等了很久，什么都没发生。

这篇文章记录了我在实现 PWA 安装按钮过程中踩过的所有坑，以及最终让它稳定运行的方案。

---

## 背景：PWA 安装的基本原理

Progressive Web App（PWA）允许用户将网页"安装"到设备上，像原生 App 一样使用。安装的触发机制依赖浏览器的 **`beforeinstallprompt`** 事件。

整体流程如下：

1. 用户访问网站
2. 浏览器检查该网站是否满足"可安装条件"
3. 满足条件后，浏览器触发 `beforeinstallprompt` 事件
4. 开发者捕获该事件，保存并在合适时机调用 `prompt()` 展示安装对话框

听起来很简单，但实际上坑非常多。

---

## 可安装条件（Installability Criteria）

Chrome 对 PWA 的可安装条件非常严格，**全部满足**才会触发 `beforeinstallprompt`：

### 1. HTTPS（或 localhost）

PWA 必须运行在安全上下文中。HTTP 站点直接不触发，没有任何商量余地。

```text
✅ https://yoursite.com
✅ http://localhost:3000
❌ http://yoursite.com
```

### 2. 有效的 Web App Manifest

`manifest.json` 必须满足：

```json
{
  "name": "My App",           // 必须，非空
  "short_name": "App",        // 推荐
  "start_url": "/",           // 必须
  "display": "standalone",    // 必须是 standalone / fullscreen / minimal-ui
  "icons": [
    {
      "src": "/icons/icon-192.png",
      "sizes": "192x192",
      "type": "image/png"
    },
    {
      "src": "/icons/icon-512.png",
      "sizes": "512x512",
      "type": "image/png"
    }
  ]
}
```

关键要求：
- `display` 不能是 `browser`，否则不触发
- 必须包含 **192×192** 和 **512×512** 两个图标
- 图标必须能正常加载（404 会导致失败）
- `start_url` 必须在 manifest 的 scope 范围内

### 3. Service Worker

必须注册一个有效的 Service Worker，且该 SW 必须控制当前页面。

```javascript
// 最简 Service Worker，能用就行
self.addEventListener(''fetch'', (event) => {
  event.respondWith(fetch(event.request));
});
```

注意：SW 必须成功**激活**（状态为 `activated`），仅仅注册还不够。

### 4. 用户参与度（Engagement）

这是最隐蔽的条件。Chrome 要求用户与网站有一定的交互历史，具体算法不公开，但大致包括：
- 访问过多次
- 在页面上停留足够长时间
- 有点击等交互行为

这意味着**第一次访问几乎不会触发**安装提示。

---

## 常见坑点逐一排查

### 坑 1：事件监听器注册太晚

`beforeinstallprompt` 可能在页面加载很早期就触发，如果你在某个按钮点击后才注册监听，事件早就错过了。

```javascript
// ❌ 错误：太晚了
document.getElementById(''someButton'').addEventListener(''click'', () => {
  window.addEventListener(''beforeinstallprompt'', handler); // 已经错过
});

// ✅ 正确：尽早注册
window.addEventListener(''beforeinstallprompt'', (e) => {
  e.preventDefault();
  deferredPrompt = e;
});
```

**最佳实践**：在 `<head>` 的内联 script 中或 HTML 解析的第一个 JS 文件中注册，不要依赖 DOMContentLoaded。

### 坑 2：manifest 没有正确链接

```html
<!-- ❌ 漏了 crossorigin -->
<link rel="manifest" href="/manifest.json">

<!-- ✅ 对于跨域资源或需要认证的场景 -->
<link rel="manifest" href="/manifest.json" crossorigin="use-credentials">
```

用 Chrome DevTools → Application → Manifest 面板检查是否正确加载，有没有错误信息。

### 坑 3：图标路径 404

这是最容易忽略的问题。Manifest 里写了图标路径，但实际文件不存在。

```bash
# 检查图标是否可访问
curl -I https://yoursite.com/icons/icon-192.png
curl -I https://yoursite.com/icons/icon-512.png
```

### 坑 4：Service Worker 作用域问题

```javascript
// manifest 的 start_url 是 /app/
// 但 SW 注册在根路径，scope 默认是 /sw.js 所在目录

navigator.serviceWorker.register(''/app/sw.js'')
// scope 自动变为 /app/，覆盖 start_url ✅

navigator.serviceWorker.register(''/sw.js'')
// scope 是 /，同样覆盖 /app/ ✅

navigator.serviceWorker.register(''/assets/sw.js'')
// scope 是 /assets/，不覆盖 /app/ ❌
```

### 坑 5：已经安装过了

如果用户已经安装过该 PWA，浏览器不会再次触发 `beforeinstallprompt`。

```javascript
// 检测是否已在独立模式运行（即已安装）
if (window.matchMedia(''(display-mode: standalone)'').matches) {
  console.log(''已安装为 PWA'');
}

// 或者
if (window.navigator.standalone === true) {
  console.log(''iOS 上已安装'');
}
```

### 坑 6：iOS 根本不支持

**iOS Safari 不支持 `beforeinstallprompt` 事件**，这不是 bug，是苹果的设计决策。

iOS 上的安装只能通过"分享 → 添加到主屏幕"手动操作。你需要专门为 iOS 显示引导提示：

```javascript
const isIOS = /iPad|iPhone|iPod/.test(navigator.userAgent);
const isInStandaloneMode = window.navigator.standalone === true;

if (isIOS && !isInStandaloneMode) {
  showIOSInstallGuide(); // 显示"请点击分享按钮..."的提示
}
```

---

## 完整可用的安装按钮实现

```javascript
// pwa-install.js

let deferredPrompt = null;

// 尽早注册，不等 DOMContentLoaded
window.addEventListener(''beforeinstallprompt'', (e) => {
  console.log(''beforeinstallprompt fired'');
  e.preventDefault();
  deferredPrompt = e;
  updateInstallUI();
});

window.addEventListener(''appinstalled'', () => {
  console.log(''PWA installed'');
  deferredPrompt = null;
  updateInstallUI();
});

function updateInstallUI() {
  const btn = document.getElementById(''install-btn'');
  if (!btn) return;

  const isInstalled = window.matchMedia(''(display-mode: standalone)'').matches;
  const isIOS = /iPad|iPhone|iPod/.test(navigator.userAgent);

  if (isInstalled) {
    btn.style.display = ''none'';
  } else if (isIOS) {
    btn.textContent = ''添加到主屏幕'';
    btn.style.display = ''block'';
    btn.onclick = showIOSGuide;
  } else if (deferredPrompt) {
    btn.textContent = ''安装应用'';
    btn.style.display = ''block'';
    btn.onclick = triggerInstall;
  } else {
    btn.style.display = ''none''; // 条件未满足，隐藏
  }
}

async function triggerInstall() {
  if (!deferredPrompt) return;
  
  deferredPrompt.prompt();
  const { outcome } = await deferredPrompt.userChoice;
  console.log(''User choice:'', outcome);
  deferredPrompt = null;
  updateInstallUI();
}

function showIOSGuide() {
  alert(''请点击底部的"分享"按钮，然后选择"添加到主屏幕"'');
}

// DOM 加载完成后初始化 UI
document.addEventListener(''DOMContentLoaded'', updateInstallUI);
```

---

## 调试技巧

### 使用 Chrome DevTools

1. 打开 DevTools → **Application** 标签
2. **Manifest** 面板：检查 manifest 解析状态，有红色警告就要修复
3. **Service Workers** 面板：确认 SW 已激活（状态显示 `activated and is running`）
4. **Storage** → Clear site data：清除状态重新测试

### 强制触发（仅测试用）

Chrome 地址栏输入：
```text
chrome://flags/#bypass-app-banner-engagement-checks
```
启用后，绕过用户参与度检查，方便本地调试。

### 使用 Lighthouse

```bash
npx lighthouse https://yoursite.com --categories=pwa --view
```

Lighthouse 会检查所有 PWA 可安装条件并给出具体的修复建议。

---

## 注意事项

1. **不要强迫用户安装**：Google 规定不能在用户没有主动交互的情况下调用 `prompt()`，否则会被忽略或降低站点评分
2. **处理 `userChoice` 后清空**：用户拒绝后 `deferredPrompt` 不能再次使用，必须清空
3. **测试环境差异**：本地 `localhost` 和生产 HTTPS 行为基本一致，但某些浏览器版本可能有差异
4. **浏览器兼容性**：`beforeinstallprompt` 目前只有 Chrome/Edge/部分安卓浏览器支持，Firefox 和 Safari 不支持

---

## 总结

PWA 安装按钮不出现，通常是以下原因之一：

| 原因 | 排查方法 |
|------|---------|
| 非 HTTPS | 检查 URL |
| Manifest 无效 | DevTools → Application → Manifest |
| 图标 404 | curl 验证图标路径 |
| Service Worker 未激活 | DevTools → Service Workers |
| 事件监听太晚 | 移到最早的 JS |
| 用户参与度不足 | 启用 bypass flag 测试 |
| 已经安装过 | 检查 standalone 模式 |
| iOS 设备 | 专门处理，引导手动安装 |

按照这个清单逐一排查，基本上能解决 99% 的问题。PWA 的安装机制设计有些繁琐，但一旦理解了背后的逻辑，实现起来并不困难。
',
    word_count = 1670
WHERE slug = 'pwa-install-update-button';

UPDATE posts
SET description = 'OpenClaw（Novita AI）和 Hermes Agent（Nous Research）都是本地运行的个人 AI Agent，但在记忆系统、技能学习、运行环境和模型生态上走了不同的路。深入对比两种架构的核心差异。',
    content = 'import Chart from ''../../components/Chart.vue''

export const compareRadarData = {
  labels: [''多模型支持'', ''技能自学习'', ''运行环境灵活性'', ''插件生态'', ''持久记忆'', ''开源程度''],
  datasets: [
    {
      label: ''OpenClaw'',
      data: [3, 2, 2, 5, 4, 2],
      backgroundColor: ''rgba(0,212,255,0.2)'',
      borderColor: ''rgba(0,212,255,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(0,212,255,1)'',
      pointRadius: 4,
    },
    {
      label: ''Hermes Agent'',
      data: [5, 5, 5, 3, 5, 5],
      backgroundColor: ''rgba(255,0,170,0.2)'',
      borderColor: ''rgba(255,0,170,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(255,0,170,1)'',
      pointRadius: 4,
    },
  ]
}

export const compareRadarOptions = {
  scales: {
    r: {
      min: 0, max: 5,
      ticks: { display: false, stepSize: 1 },
      grid: { color: ''rgba(136,136,170,0.25)'' },
      angleLines: { color: ''rgba(136,136,170,0.25)'' },
      pointLabels: { color: ''#c8c8d8'', font: { family: ''JetBrains Mono'', size: 11 } },
    }
  }
}

> **注**：本文对比的 OpenClaw 为 Novita AI 的 OpenClaw Gateway 版本，Hermes Agent 为 Nous Research 的开源版本（MIT，v0.11.0）。两者均在持续迭代，以各自官方文档为准。

OpenClaw 和 Hermes Agent 是目前最接近的两个个人 AI Agent 框架——两者都跑在你自己的机器上，都支持 Telegram/Discord 等 IM 接入，都有持久记忆和定时任务。

但从更深的设计哲学来看，它们走了截然不同的路。一个是**配置驱动的 Gateway 生态**，另一个是**自我学习的闭环系统**。

---

## 先说清楚：两者都是本地优先

这一点经常被误解。**Hermes Agent 不是云服务**，它和 OpenClaw 一样，是一个你部署在自己服务器或本机上的进程。

```bash
# Hermes Agent 安装方式（Linux/macOS/WSL2）
curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh | bash
hermes setup
hermes gateway start  # 启动消息网关（Telegram/Discord/Slack...）
```

```bash
# OpenClaw 安装方式
npm install -g openclaw
openclaw gateway start
```

两者都是：安装 → 配置 → 跑一个本地 gateway 进程 → 通过 IM 或 CLI 与 Agent 交互。

---

## 背景

- **OpenClaw**：Novita AI 开发，Node.js 实现，插件/Skills 生态驱动，核心 Gateway 非开源
- **Hermes Agent**：Nous Research（知名开源 LLM 研究机构）开发，Python 实现，MIT 全开源，v0.11.0

两者都有相当的社区活跃度。Hermes 官方提供了 `hermes claw migrate` 命令，可以从 OpenClaw 迁移，说明两者确实面向同一类用户。

---

## 核心特性对比

| 维度 | OpenClaw | Hermes Agent |
|------|----------|--------------|
| 开发语言 | Node.js | Python |
| 开源协议 | 部分开源（Gateway 核心闭源） | MIT 全开源 |
| IM 渠道 | Discord/Telegram/Signal/微信等 | Telegram/Discord/Slack/WhatsApp/Signal/Email |
| 模型支持 | Anthropic/OpenAI/Gemini + GitHub Copilot | 200+ 模型（OpenRouter/Nous Portal/NVIDIA NIM/OpenAI 等） |
| 运行环境 | 本地进程 | 6 种终端后端（Local/Docker/SSH/Daytona/Singularity/Modal） |
| 技能系统 | SKILL.md 手写，配置驱动 | 任务完成后**自动生成技能**，运行中**自我改进** |
| 记忆系统 | 本地向量数据库（语义检索） | FTS5 全文检索 + LLM 摘要 + Honcho 用户建模 |
| 定时任务 | 内置 Cron 引擎 | 内置 Cron（自然语言配置） |
| 子 Agent | `sessions_spawn` 隔离运行 | 隔离子 Agent + Python RPC 脚本并行 |
| 研究功能 | 无 | 批量轨迹生成、Atropos RL 环境 |
| 迁移工具 | 无 | `hermes claw migrate`（从 OpenClaw 迁移） |

---

## 最大的差异：技能是手写的还是自学的

这是两者最根本的设计哲学分歧。

**OpenClaw 的 Skills** 是你手写的 SKILL.md 文件——描述某类任务的执行规范，Agent 根据用户意图选择。这个系统非常灵活，可以精确控制 Agent 的行为，但需要你主动维护。

**Hermes Agent 的 Skills** 是 Agent 在完成复杂任务后**自动创建**的，并且在后续使用中**自我改进**：

```text
典型流程：
1. 你让 Agent 做了一件复杂的事
2. 任务完成后，Agent 自动提炼经验 → 生成一个 Skill
3. 下次遇到类似任务，直接调用这个 Skill（零上下文成本）
4. 每次调用后，Skill 会根据结果持续优化
```

官方把这称为"**闭合学习循环**"（closed learning loop）——Agent 随着使用时间越长，处理同类任务越高效。Hermes 还兼容 [agentskills.io](https://agentskills.io) 开放标准，可以导入社区分享的 Skills。

---

## 运行环境：本地进程 vs 六种后端

OpenClaw 的 Agent 直接跑在启动进程的机器上。

Hermes Agent 支持**六种终端后端**：

| 后端 | 特点 |
|------|------|
| Local | 直接在本机运行 |
| Docker | 容器隔离，更安全 |
| SSH | 在远程服务器上运行 |
| Daytona | 无服务器持久化，空闲时休眠（按需计费） |
| Singularity | HPC 环境，适合科研集群 |
| Modal | 无服务器，近乎零成本空闲 |

这意味着你可以在笔记本上通过 Telegram 发消息，而 Agent 实际的代码执行发生在云端 VM 上——手机断网不影响任务继续跑。

---

## 记忆系统的实现差异

两者都有持久记忆，但实现路径不同。

**OpenClaw**：本地向量数据库，支持语义搜索。MEMORY.md 作为主记忆文件，每日日志追加写入，可配置自动蒸馏。

**Hermes Agent**：三层结构：
1. **FTS5 全文检索**：精确关键词搜索历史对话
2. **LLM 摘要**：跨 Session 的语义召回
3. **Honcho 用户建模**：通过 [plastic-labs/honcho](https://github.com/plastic-labs/honcho) 构建用户模型，Agent 对你的了解随时间深化

---

## 模型生态

**OpenClaw** 通过 provider 插件接入模型，官方支持 Anthropic/OpenAI/Gemini，以及 GitHub Copilot 作为代理。

**Hermes Agent** 开箱支持 200+ 模型：

```bash
hermes model  # 交互式选择 provider 和模型
# 支持：Nous Portal / OpenRouter(200+) / NVIDIA NIM(Nemotron)
#       Xiaomi MiMo / z.ai/GLM / Kimi/Moonshot / MiniMax
#       HuggingFace / OpenAI / 自定义 OpenAI 兼容端点
```

切换模型不需要改代码：`hermes model set openrouter:deepseek/deepseek-r1`。

---

## 综合对比雷达图

> 分数代表各维度的相对侧重（1-5），数据来源于各自官方文档和 GitHub README，主观评分维度已标注。

<Chart client:only="vue" type="radar" data={compareRadarData} options={compareRadarOptions} height={280} />

---

## 怎么选

**选 OpenClaw，如果你：**
- 在 Node.js 生态更熟悉，或已有 OpenClaw 的使用经验
- 需要精确控制 Agent 行为（Skills 手写，可审计）
- 使用 Anthropic/OpenAI/Gemini 等主流 provider 已经足够
- 想要稳定的商业支持（Novita AI 背书）

**选 Hermes Agent，如果你：**
- 希望 Agent **自己学习**，减少手动维护 Skills 的成本
- 需要在**远程服务器/云环境**上运行 Agent 的执行环境
- 想要接入更多样的模型（OpenRouter 生态）
- 重视完全开源（MIT），可以审计和修改所有代码
- 对 NLP 研究感兴趣（Atropos RL 环境、轨迹生成）

**如果你现在用 OpenClaw，想试试 Hermes：**
```bash
hermes claw migrate  # 官方提供的迁移工具
```

---

## 小结

OpenClaw 和 Hermes Agent 是同一赛道的两个竞争者，不是"本地 Agent vs 云 API"的关系。

核心差异在于：OpenClaw 是**配置驱动**的 Gateway 生态，Skills 由用户定义；Hermes Agent 是**学习驱动**的闭环系统，Skills 由 Agent 自己积累。

前者更可控，后者更自主。哪个更适合你，取决于你希望在 Agent 的成长过程中扮演什么角色。
',
    word_count = 1680
WHERE slug = 'openclaw-vs-hermes-agent';

UPDATE posts
SET description = '用现代 C++（C++17/20）实现三种高频设计模式：RAII 资源管理、观察者模式事件系统、工厂模式插件架构。每种模式给出问题场景、实现代码和真实工程案例。',
    content = '设计模式不是装饰——是经过验证的**问题解决方案**。

这篇文章聚焦三种在 C++ 工程中最常见、最容易被误用的模式：RAII、观察者、工厂。每种模式都从一个具体的工程痛点出发，给出现代 C++ 的实现，并结合真实场景说明为什么这么做。

---

## RAII：资源获取即初始化

### 问题场景

你在写 HID 设备管理，需要打开设备句柄，做一些操作，最后关闭。最初的写法大概是这样：

```cpp
// ❌ 危险写法：多个出口，每个都要记得 CloseHandle
HANDLE hDevice = CreateFile(devicePath, GENERIC_READ | GENERIC_WRITE, ...);
if (hDevice == INVALID_HANDLE_VALUE) return false;

if (!HidD_GetAttributes(hDevice, &attributes)) {
    CloseHandle(hDevice);  // 记得关
    return false;
}

// 如果这里抛异常呢？句柄泄漏！
processDevice(hDevice);

CloseHandle(hDevice);  // 正常路径才会执行到
return true;
```

函数有 3 个出口，每个都要手写 `CloseHandle`。一旦中间抛了异常，或者新同事加了一个 early return，句柄就泄漏了。

### RAII 包装器实现

解决方案是把资源的生命周期绑定到对象的生命周期——对象析构时资源自动释放：

```cpp
#include <windows.h>
#include <functional>
#include <stdexcept>

// 通用 RAII 包装器：接受任意清理函数
class ScopeGuard {
public:
    explicit ScopeGuard(std::function<void()> cleanup)
        : cleanup_(std::move(cleanup)), active_(true) {}

    ~ScopeGuard() {
        if (active_) cleanup_();
    }

    // 提前解除（不再清理，所有权转移时使用）
    void dismiss() { active_ = false; }

    // 禁止拷贝
    ScopeGuard(const ScopeGuard&) = delete;
    ScopeGuard& operator=(const ScopeGuard&) = delete;

private:
    std::function<void()> cleanup_;
    bool active_;
};

// 专用 HID 设备句柄包装器
class HidDeviceHandle {
public:
    explicit HidDeviceHandle(const wchar_t* devicePath) {
        handle_ = CreateFileW(
            devicePath,
            GENERIC_READ | GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            nullptr,
            OPEN_EXISTING,
            FILE_FLAG_OVERLAPPED,
            nullptr
        );
        if (handle_ == INVALID_HANDLE_VALUE) {
            throw std::runtime_error("Failed to open HID device");
        }
    }

    ~HidDeviceHandle() {
        if (handle_ != INVALID_HANDLE_VALUE) {
            CloseHandle(handle_);
        }
    }

    // 移动语义：所有权转移
    HidDeviceHandle(HidDeviceHandle&& other) noexcept
        : handle_(other.handle_) {
        other.handle_ = INVALID_HANDLE_VALUE;
    }

    HidDeviceHandle& operator=(HidDeviceHandle&& other) noexcept {
        if (this != &other) {
            if (handle_ != INVALID_HANDLE_VALUE) CloseHandle(handle_);
            handle_ = other.handle_;
            other.handle_ = INVALID_HANDLE_VALUE;
        }
        return *this;
    }

    // 禁止拷贝（句柄不能共享所有权）
    HidDeviceHandle(const HidDeviceHandle&) = delete;
    HidDeviceHandle& operator=(const HidDeviceHandle&) = delete;

    HANDLE get() const { return handle_; }
    bool valid() const { return handle_ != INVALID_HANDLE_VALUE; }

private:
    HANDLE handle_ = INVALID_HANDLE_VALUE;
};
```

### 裸指针 vs unique_ptr vs 自定义 RAII

```cpp
// ❌ 裸指针：手动管理，容易泄漏
HANDLE h = OpenDevice();
// ... 中间任何异常或 return 都会泄漏
CloseHandle(h);

// ✅ unique_ptr + 自定义 deleter：适合有 delete-like 清理函数的资源
auto deleter = [](HANDLE* p) { if (*p != INVALID_HANDLE_VALUE) CloseHandle(*p); };
std::unique_ptr<HANDLE, decltype(deleter)> hGuard(&h, deleter);

// ✅ 自定义 RAII 类：推荐方案，语义最清晰
{
    HidDeviceHandle device(L"\\\\.\\HID#...#...#{...}");
    // 任意操作，任意路径退出，句柄都会被 ~HidDeviceHandle() 关闭
    HIDD_ATTRIBUTES attrs;
    HidD_GetAttributes(device.get(), &attrs);
}  // 这里自动 CloseHandle
```

### 工程案例：多资源同时管理

```cpp
bool initializeDevice(const wchar_t* path) {
    try {
        HidDeviceHandle device(path);

        // 互斥锁也可以 RAII：std::lock_guard
        std::mutex mtx;
        std::lock_guard<std::mutex> lock(mtx);

        // 临时缓冲区
        auto buffer = std::make_unique<uint8_t[]>(1024);

        // 所有资源在 try 块结束时自动释放
        // 无需任何手动清理代码
        return HidD_SetFeature(device.get(), buffer.get(), 1024);

    } catch (const std::exception& e) {
        // device 析构已经关闭句柄，这里只需处理错误逻辑
        logError(e.what());
        return false;
    }
}
```

**RAII 的本质**：用 C++ 对象的确定性析构（deterministic destruction）替代手动资源管理。任何需要"成对操作"（open/close、lock/unlock、malloc/free）的资源，都适合用 RAII 包装。

---

## 观察者模式：类型安全事件系统

### 问题场景

设备管理器需要在设备插拔时通知多个组件：UI 要刷新列表，日志模块要记录，业务层要更新状态。最简单（也最糟糕）的做法是在设备管理器里直接调用这些组件：

```cpp
// ❌ 紧耦合：设备管理器知道太多东西
class DeviceManager {
    void onDeviceArrival() {
        ui_.refreshList();      // 依赖 UI
        logger_.logEvent(...);  // 依赖 Logger
        bizLayer_.update(...);  // 依赖业务层
    }
};
```

添加新订阅者需要修改 `DeviceManager`，违反开闭原则，而且单元测试极其困难。

### 基于 std::function 的类型安全事件系统

```cpp
#include <functional>
#include <unordered_map>
#include <vector>
#include <string>
#include <typeindex>
#include <any>

// 事件基类（用于类型擦除）
struct EventBase {
    virtual ~EventBase() = default;
};

// 具体事件类型
struct DeviceArrivalEvent : EventBase {
    std::string devicePath;
    uint16_t vendorId;
    uint16_t productId;
};

struct DeviceRemovalEvent : EventBase {
    std::string devicePath;
};

struct DeviceDataEvent : EventBase {
    std::string devicePath;
    std::vector<uint8_t> data;
};

// 类型安全事件总线
class EventBus {
public:
    // 订阅：返回 token，用于取消订阅
    template<typename EventT>
    int subscribe(std::function<void(const EventT&)> handler) {
        auto key = std::type_index(typeid(EventT));
        int token = nextToken_++;
        handlers_[key].push_back({
            token,
            [handler](const EventBase& e) {
                handler(static_cast<const EventT&>(e));
            }
        });
        return token;
    }

    // 取消订阅
    template<typename EventT>
    void unsubscribe(int token) {
        auto key = std::type_index(typeid(EventT));
        auto it = handlers_.find(key);
        if (it == handlers_.end()) return;
        auto& vec = it->second;
        vec.erase(
            std::remove_if(vec.begin(), vec.end(),
                [token](const auto& h) { return h.token == token; }),
            vec.end()
        );
    }

    // 发布事件
    template<typename EventT>
    void publish(const EventT& event) {
        auto key = std::type_index(typeid(EventT));
        auto it = handlers_.find(key);
        if (it == handlers_.end()) return;
        // 拷贝一份，防止回调中修改 handlers_
        auto handlers = it->second;
        for (const auto& h : handlers) {
            h.fn(event);
        }
    }

private:
    struct HandlerEntry {
        int token;
        std::function<void(const EventBase&)> fn;
    };
    std::unordered_map<std::type_index, std::vector<HandlerEntry>> handlers_;
    int nextToken_ = 0;
};

// 全局事件总线（实际项目中可用依赖注入）
inline EventBus& getEventBus() {
    static EventBus bus;
    return bus;
}
```

### 使用：设备插拔事件广播

```cpp
// 设备管理器：只负责发布事件，不知道谁在监听
class DeviceManager {
public:
    void onHotplugArrival(const std::string& path, uint16_t vid, uint16_t pid) {
        // 发布事件，其他组件自行处理
        getEventBus().publish(DeviceArrivalEvent{path, vid, pid});
    }

    void onHotplugRemoval(const std::string& path) {
        getEventBus().publish(DeviceRemovalEvent{path});
    }
};

// UI 组件：订阅感兴趣的事件
class DeviceListView {
public:
    DeviceListView() {
        arrivalToken_ = getEventBus().subscribe<DeviceArrivalEvent>(
            [this](const DeviceArrivalEvent& e) {
                addDeviceItem(e.devicePath, e.vendorId, e.productId);
            }
        );
        removalToken_ = getEventBus().subscribe<DeviceRemovalEvent>(
            [this](const DeviceRemovalEvent& e) {
                removeDeviceItem(e.devicePath);
            }
        );
    }

    ~DeviceListView() {
        // 析构时取消订阅，防止悬空回调
        getEventBus().unsubscribe<DeviceArrivalEvent>(arrivalToken_);
        getEventBus().unsubscribe<DeviceRemovalEvent>(removalToken_);
    }

private:
    int arrivalToken_;
    int removalToken_;
    void addDeviceItem(const std::string&, uint16_t, uint16_t) { /* ... */ }
    void removeDeviceItem(const std::string&) { /* ... */ }
};

// 日志模块：独立订阅，DeviceManager 完全不知道它的存在
class DeviceLogger {
public:
    DeviceLogger() {
        token_ = getEventBus().subscribe<DeviceArrivalEvent>(
            [](const DeviceArrivalEvent& e) {
                printf("[LOG] Device arrived: %s (VID=%04X PID=%04X)\n",
                    e.devicePath.c_str(), e.vendorId, e.productId);
            }
        );
    }
    ~DeviceLogger() {
        getEventBus().unsubscribe<DeviceArrivalEvent>(token_);
    }
private:
    int token_;
};
```

### 与 Qt Signal/Slot 对比

| 特性 | Qt Signal/Slot | 本文事件总线 |
|------|---------------|-------------|
| 类型安全 | ✅（编译期） | ✅（模板） |
| 跨线程 | ✅（内置队列连接） | ❌（需额外处理） |
| 依赖 | Qt MOC 预处理器 | 纯标准库 |
| 运行时开销 | 中等（元对象系统） | 低（std::function） |
| 动态订阅/取消 | ✅ | ✅ |
| 适用场景 | Qt 应用 | 无 Qt 依赖的 C++ 项目 |

**观察者模式的核心价值**：发布者和订阅者互不依赖，可以独立演化、独立测试。增加新的监听者无需修改任何现有代码。

---

## 工厂模式：注册表式插件架构

### 问题场景

你的应用需要处理多种协议（HID、USB Bulk、Serial、BLE），每种协议对应不同的处理器类。最直观的写法是 if-else：

```cpp
// ❌ 每次新增协议都要修改这里
std::unique_ptr<ProtocolHandler> createHandler(const std::string& type) {
    if (type == "hid")    return std::make_unique<HidHandler>();
    if (type == "serial") return std::make_unique<SerialHandler>();
    if (type == "ble")    return std::make_unique<BleHandler>();
    return nullptr;
}
```

随着协议类型增多，这个函数会无限膨胀，而且每次改动都要触碰核心代码。

### 注册表式工厂（自注册）

让每个处理器类**自己注册**到工厂，工厂完全不知道具体类型：

```cpp
#include <memory>
#include <string>
#include <unordered_map>
#include <functional>
#include <stdexcept>

// 抽象基类
class ProtocolHandler {
public:
    virtual ~ProtocolHandler() = default;
    virtual bool open(const std::string& path) = 0;
    virtual void close() = 0;
    virtual std::vector<uint8_t> read() = 0;
    virtual bool write(const std::vector<uint8_t>& data) = 0;
    virtual std::string type() const = 0;
};

// 工厂注册表
class HandlerFactory {
public:
    using Creator = std::function<std::unique_ptr<ProtocolHandler>()>;

    static HandlerFactory& instance() {
        static HandlerFactory factory;
        return factory;
    }

    // 注册创建函数
    void registerHandler(const std::string& type, Creator creator) {
        registry_[type] = std::move(creator);
    }

    // 创建实例
    std::unique_ptr<ProtocolHandler> create(const std::string& type) const {
        auto it = registry_.find(type);
        if (it == registry_.end()) {
            throw std::runtime_error("Unknown handler type: " + type);
        }
        return it->second();
    }

    // 查询已注册类型
    std::vector<std::string> registeredTypes() const {
        std::vector<std::string> types;
        for (const auto& [key, _] : registry_) types.push_back(key);
        return types;
    }

private:
    std::unordered_map<std::string, Creator> registry_;
};

// 自注册辅助类模板
template<typename T>
class AutoRegister {
public:
    explicit AutoRegister(const std::string& type) {
        HandlerFactory::instance().registerHandler(
            type,
            []() -> std::unique_ptr<ProtocolHandler> {
                return std::make_unique<T>();
            }
        );
    }
};

// 自注册宏（简化样板代码）
#define REGISTER_HANDLER(ClassName, TypeName) \
    static AutoRegister<ClassName> _autoReg_##ClassName{TypeName}
```

### 具体处理器实现（自注册）

```cpp
// hid_handler.cpp
class HidHandler : public ProtocolHandler {
public:
    bool open(const std::string& path) override {
        handle_ = CreateFileA(path.c_str(), GENERIC_READ | GENERIC_WRITE,
                              FILE_SHARE_READ | FILE_SHARE_WRITE,
                              nullptr, OPEN_EXISTING, 0, nullptr);
        return handle_ != INVALID_HANDLE_VALUE;
    }

    void close() override {
        if (handle_ != INVALID_HANDLE_VALUE) {
            CloseHandle(handle_);
            handle_ = INVALID_HANDLE_VALUE;
        }
    }

    std::vector<uint8_t> read() override {
        std::vector<uint8_t> buf(65);
        DWORD bytesRead = 0;
        ReadFile(handle_, buf.data(), 65, &bytesRead, nullptr);
        buf.resize(bytesRead);
        return buf;
    }

    bool write(const std::vector<uint8_t>& data) override {
        DWORD written = 0;
        return WriteFile(handle_, data.data(), data.size(), &written, nullptr);
    }

    std::string type() const override { return "hid"; }

private:
    HANDLE handle_ = INVALID_HANDLE_VALUE;
};

// 在 .cpp 文件全局作用域自动注册（程序启动时执行）
REGISTER_HANDLER(HidHandler, "hid");

// serial_handler.cpp（同理，自包含，不修改工厂）
class SerialHandler : public ProtocolHandler {
    // ... 实现
    std::string type() const override { return "serial"; }
};
REGISTER_HANDLER(SerialHandler, "serial");
```

### 使用工厂

```cpp
// 调用方完全不依赖具体类型
void connectToDevice(const std::string& type, const std::string& path) {
    auto handler = HandlerFactory::instance().create(type);
    if (!handler->open(path)) {
        throw std::runtime_error("Failed to open device");
    }
    // handler 是 unique_ptr，RAII 保证 close
}

// 动态加载配置（从 JSON/命令行读取类型字符串）
void loadDevicesFromConfig(const std::vector<DeviceConfig>& configs) {
    for (const auto& cfg : configs) {
        try {
            auto handler = HandlerFactory::instance().create(cfg.type);
            handler->open(cfg.path);
            // ...
        } catch (const std::exception& e) {
            fprintf(stderr, "Failed to create handler for %s: %s\n",
                    cfg.type.c_str(), e.what());
        }
    }
}
```

### C++17 if constexpr 与 std::variant 在工厂中的应用

工厂模式结合 `std::variant` 可以在**编译期**消除运行时分支，适合类型集合固定的场景：

```cpp
#include <variant>

// 已知类型集合（编译期固定）
using HandlerVariant = std::variant<HidHandler, SerialHandler, BleHandler>;

// 根据枚举创建变体（编译期分派）
enum class HandlerType { Hid, Serial, Ble };

HandlerVariant createHandlerVariant(HandlerType type) {
    switch (type) {
        case HandlerType::Hid:    return HidHandler{};
        case HandlerType::Serial: return SerialHandler{};
        case HandlerType::Ble:    return BleHandler{};
    }
    std::unreachable();  // C++23，C++17 用 __builtin_unreachable()
}

// std::visit + if constexpr：针对不同类型执行不同逻辑
void processHandler(HandlerVariant& handler) {
    std::visit([](auto& h) {
        using T = std::decay_t<decltype(h)>;

        if constexpr (std::is_same_v<T, HidHandler>) {
            // HID 特有操作：设置报告描述符
            h.setReportDescriptor();
        } else if constexpr (std::is_same_v<T, BleHandler>) {
            // BLE 特有操作：配对
            h.startPairing();
        } else {
            // 通用操作
            h.open("/dev/ttyUSB0");
        }
    }, handler);
}
```

**variant 工厂 vs 注册表工厂的选择**：

| 场景 | 推荐方案 |
|------|---------|
| 类型集合固定，编译期已知 | `std::variant` + `if constexpr` |
| 类型集合动态扩展（插件系统） | 注册表工厂 |
| 需要运行时字符串映射（配置文件） | 注册表工厂 |
| 性能极敏感，无虚函数开销 | `std::variant` |

---

## 三种模式的协同

这三种模式在实际项目中往往配合使用：

```text
工厂模式
  └─ 创建具体的 ProtocolHandler（RAII 包装底层句柄）
       └─ 发布事件到 EventBus（观察者）
            ├─ UI 订阅 → 刷新设备列表
            ├─ Logger 订阅 → 记录日志
            └─ Monitor 订阅 → 更新状态机
```

- **RAII** 确保资源不泄漏，不论执行路径如何
- **观察者** 解耦生产者和消费者，两侧可独立变化
- **工厂** 隔离创建逻辑，调用方不依赖具体类型

这不是理论，是在 HID 设备管理、协议层抽象、UI 事件系统中被反复验证过的工程实践。
',
    word_count = 2614
WHERE slug = 'cpp-random-design-patterns';

UPDATE posts
SET description = '深入解析 Clash/Mihomo 的核心配置结构，包括代理节点、策略组类型、规则优先级、DNS fake-ip 模式，以及一份实用的完整配置模板。',
    content = '## Clash / Mihomo 是什么

**Clash** 是一个规则驱动的代理客户端内核，**Mihomo**（原 Clash.Meta）是它目前最活跃的分支，支持更多协议和特性。大多数 GUI 客户端（Clash Verge Rev、OpenClash 等）底层跑的都是 Mihomo 内核。

:::warning 注意
原版 Clash 仓库已于 2023 年 11 月删库，目前使用 Mihomo 内核。
:::

---

## 配置文件结构

一份 Clash 配置由以下几个部分组成：

```yaml
# 基础设置
port: 7890          # HTTP 代理端口
socks-port: 7891    # SOCKS5 代理端口
mixed-port: 7892    # HTTP + SOCKS5 混合端口（推荐用这个）
allow-lan: false    # 是否允许局域网连接
mode: rule          # 代理模式：rule / global / direct
log-level: info

# DNS 配置
dns: ...

# 代理节点
proxies: ...

# 策略组
proxy-groups: ...

# 规则
rules: ...
```

---

## 代理模式

| 模式 | 行为 |
|------|------|
| `rule` | 按规则分流，国内直连，国外走代理（**日常使用**）|
| `global` | 全部走代理 |
| `direct` | 全部直连，相当于关闭代理 |

---

## 策略组类型

```yaml
proxy-groups:
  # 手动选择节点
  - name: "手动选择"
    type: select
    proxies:
      - "香港 01"
      - "日本 01"
      - DIRECT

  # 自动测速，选延迟最低的
  - name: "自动选择"
    type: url-test
    proxies:
      - "香港 01"
      - "日本 01"
    url: "https://www.gstatic.com/generate_204"
    interval: 300     # 每 5 分钟测速一次
    tolerance: 50     # 延迟差在 50ms 内不切换

  # 故障转移：第一个挂了自动换下一个
  - name: "故障转移"
    type: fallback
    proxies:
      - "香港 01"
      - "日本 01"
    url: "https://www.gstatic.com/generate_204"
    interval: 60

  # 负载均衡：多节点轮流用
  - name: "负载均衡"
    type: load-balance
    proxies:
      - "香港 01"
      - "香港 02"
    strategy: round-robin   # 或 consistent-hashing
```

---

## 规则类型

规则从上到下匹配，第一条命中则停止：

```yaml
rules:
  # 域名完整匹配
  - DOMAIN,example.com,DIRECT

  # 域名后缀匹配（最常用）
  - DOMAIN-SUFFIX,google.com,手动选择
  - DOMAIN-SUFFIX,github.com,手动选择

  # 域名关键词（慎用，容易误匹配）
  - DOMAIN-KEYWORD,youtube,手动选择

  # IP 段
  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve

  # GeoIP 国家码（需要 geoip.dat 数据库）
  - GEOIP,CN,DIRECT
  - GEOIP,PRIVATE,DIRECT

  # 规则集（从 URL 加载，减少配置体积）
  - RULE-SET,reject,REJECT        # 广告拦截
  - RULE-SET,direct,DIRECT        # 国内直连
  - RULE-SET,proxy,手动选择       # 需要代理

  # 兜底规则，必须放最后
  - MATCH,手动选择
```

---

## DNS 配置

DNS 是 Clash 里最容易踩坑的部分。

### fake-ip 模式（推荐）

```yaml
dns:
  enable: true
  listen: 0.0.0.0:53
  ipv6: false
  enhanced-mode: fake-ip         # 关键配置
  fake-ip-range: 198.18.0.1/16  # 分配给域名的假 IP 段
  fake-ip-filter:                # 这些域名不用 fake-ip（NTP、局域网等）
    - "*.lan"
    - "*.local"
    - "time.*.com"
    - "+.ntp.org"
  nameserver:
    - 223.5.5.5      # 阿里 DNS（国内）
    - 119.29.29.29   # 腾讯 DNS（国内）
  fallback:
    - "https://1.1.1.1/dns-over-https"   # Cloudflare DoH（国外）
    - "https://8.8.8.8/dns-over-https"   # Google DoH（国外）
  fallback-filter:
    geoip: true
    geoip-code: CN
    ipcidr:
      - 240.0.0.0/4
```

**fake-ip 原理**：Clash 拦截 DNS 请求，立即返回一个假 IP（如 `198.18.0.1`），同时记录"假 IP → 域名"的映射。当实际连接请求到来时，Clash 查表得到真实域名，再按规则决定走代理还是直连，代理节点负责解析真实域名。

好处：
- 消除 DNS 污染（国内 DNS 不会污染走代理的域名）
- 延迟更低（无需等待 DNS 解析）

### redir-host 模式

```yaml
enhanced-mode: redir-host
```

Clash 真正解析域名，得到 IP 后再匹配 `IP-CIDR` 规则。缺点：国内 DNS 可能污染域名，且多一次 DNS 往返。

---

## 完整配置示例

```yaml
mixed-port: 7890
allow-lan: false
mode: rule
log-level: warning
ipv6: false

dns:
  enable: true
  listen: 0.0.0.0:53
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  fake-ip-filter:
    - "*.lan"
    - "*.local"
    - "+.ntp.org"
  nameserver:
    - 223.5.5.5
    - 119.29.29.29
  fallback:
    - "https://1.1.1.1/dns-over-https"
  fallback-filter:
    geoip: true
    geoip-code: CN

proxies:
  - name: "香港 01"
    type: vless
    server: hk01.example.com
    port: 443
    uuid: "your-uuid-here"
    network: ws
    tls: true
    ws-opts:
      path: /ws
      headers:
        Host: hk01.example.com

proxy-groups:
  - name: "节点选择"
    type: select
    proxies: ["自动选择", "香港 01", DIRECT]

  - name: "自动选择"
    type: url-test
    proxies: ["香港 01"]
    url: "https://www.gstatic.com/generate_204"
    interval: 300

  - name: "广告拦截"
    type: select
    proxies: [REJECT, DIRECT]

rule-providers:
  reject:
    type: http
    behavior: domain
    url: "https://cdn.jsdelivr.net/gh/Loyalsoldier/clash-rules@release/reject.txt"
    path: ./ruleset/reject.yaml
    interval: 86400
  cn:
    type: http
    behavior: domain
    url: "https://cdn.jsdelivr.net/gh/Loyalsoldier/clash-rules@release/direct.txt"
    path: ./ruleset/cn.yaml
    interval: 86400
  proxy:
    type: http
    behavior: domain
    url: "https://cdn.jsdelivr.net/gh/Loyalsoldier/clash-rules@release/proxy.txt"
    path: ./ruleset/proxy.yaml
    interval: 86400

rules:
  - RULE-SET,reject,广告拦截
  - RULE-SET,cn,DIRECT
  - RULE-SET,proxy,节点选择
  - GEOIP,CN,DIRECT
  - GEOIP,PRIVATE,DIRECT,no-resolve
  - MATCH,节点选择
```

---

## 常见问题

### DNS 泄露

症状：用代理访问 Google，但 DNS 请求走了国内服务器，暴露了访问意图。

解法：开启 fake-ip 模式 + 确保 `fallback` 里的 DNS 走代理（在 Clash Verge 里开启"系统代理"或 TUN 模式）。

### 某些 App 绕过 Clash

原因：App 直接使用 IP 硬编码或 DNS-over-HTTPS，不走系统代理。

解法：开启 **TUN 模式**（虚拟网卡，接管全局流量）：

```yaml
tun:
  enable: true
  stack: mixed      # gvisor / lwip / mixed（推荐）
  dns-hijack:
    - "any:53"
  auto-route: true
  auto-detect-interface: true
```

### 规则集更新失败

Clash Verge Rev 里手动点"更新规则集"，或检查 `rule-providers` 的 URL 是否可达。

---

## 规则集推荐

- [Loyalsoldier/clash-rules](https://github.com/Loyalsoldier/clash-rules)：国内最广泛使用的分流规则
- [blackmatrix7/ios_rule_script](https://github.com/blackmatrix7/ios_rule_script)：更细粒度的 App 级规则

## 机场推荐

> 以下链接包含推荐码。请按实际需求选择服务，并在购买前自行评估线路质量、隐私政策与退款规则。

- [樱花猫机场](https://sakura-cat-cdn3.com/register?code=mrPMr23u)
- [赔钱机场](https://dash.pqjc.site/register?code=D8VAuFFw&cover=sfw)
',
    word_count = 1364
WHERE slug = 'network-clash-config';

UPDATE posts
SET description = 'LLM 本身是无状态问答机，Agent 是什么让它’动’起来的？本文深入解析 Agent 的四个核心能力、ReAct 框架、工具调用原理，以及主流框架横向对比。',
    content = 'import Mermaid from ''../../components/Mermaid.astro''
import Chart from ''../../components/Chart.vue''

export const paradigmRadarData = {
  labels: [''适应性'', ''可靠性'', ''工具能力'', ''控制灵活性''],
  datasets: [
    {
      label: ''Chatbot'',
      data: [1, 5, 2, 1],
      backgroundColor: ''rgba(0,212,255,0.2)'',
      borderColor: ''rgba(0,212,255,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(0,212,255,0.9)'',
    },
    {
      label: ''Workflow'',
      data: [2, 5, 3, 2],
      backgroundColor: ''rgba(57,255,20,0.2)'',
      borderColor: ''rgba(57,255,20,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(57,255,20,0.9)'',
    },
    {
      label: ''Agent'',
      data: [5, 2, 5, 5],
      backgroundColor: ''rgba(255,0,170,0.2)'',
      borderColor: ''rgba(255,0,170,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(255,0,170,0.9)'',
    },
  ],
}

export const paradigmRadarOptions = {
  scales: {
    r: {
      min: 0,
      max: 5,
      ticks: { display: false, stepSize: 1 },
      grid: { color: ''rgba(136,136,170,0.25)'' },
      angleLines: { color: ''rgba(136,136,170,0.25)'' },
      pointLabels: { color: ''#c8c8d8'', font: { family: ''JetBrains Mono'', size: 11 } },
    },
  },
}

export const frameworkBarData = {
  labels: [''LangChain'', ''LlamaIndex'', ''AutoGen'', ''OpenClaw'', ''Dify''],
  datasets: [
    {
      label: ''上手难度'',
      data: [3, 3, 2, 4, 5],
      backgroundColor: ''rgba(0,212,255,0.2)'',
      borderColor: ''rgba(0,212,255,0.9)'',
      borderWidth: 2,
    },
    {
      label: ''工具生态'',
      data: [5, 4, 3, 3, 4],
      backgroundColor: ''rgba(57,255,20,0.2)'',
      borderColor: ''rgba(57,255,20,0.9)'',
      borderWidth: 2,
    },
    {
      label: ''社区活跃度'',
      data: [5, 4, 4, 3, 3],
      backgroundColor: ''rgba(255,0,170,0.2)'',
      borderColor: ''rgba(255,0,170,0.9)'',
      borderWidth: 2,
    },
  ],
}

export const frameworkBarOptions = {
  indexAxis: ''y'',
  scales: {
    x: {
      ticks: { color: ''#8888aa'', font: { family: ''JetBrains Mono'', size: 10 } },
      grid: { color: ''rgba(30,30,48,0.8)'' },
      border: { display: false },
    },
    y: {
      ticks: { color: ''#c8c8d8'', font: { family: ''JetBrains Mono'', size: 10 } },
      grid: { display: false },
      border: { display: false },
    },
  },
}

第一次接触 AI 的人，大概都会感叹：这玩意儿真聪明。但用久了你会发现一个根本限制——它只会**说**，不会**做**。

你问它"帮我发封邮件"，它会给你写好草稿，然后说"你可以把这段文字复制到邮件客户端发送"。

这就是 LLM 和 Agent 的核心区别。

---

## LLM 是什么：一台无状态的预测机器

大语言模型的本质是一个条件概率函数：给定一段文本，预测下一个 token 最可能是什么。它没有记忆（每次对话都是从零开始），没有持久状态，更没有办法主动触发任何副作用。

```text
输入 tokens → Transformer 前向传播 → 输出 tokens
```

这个过程是纯函数式的——相同输入（温度为 0 时）得到相同输出，不会对外部世界产生任何影响。

那么，Agent 是什么让 LLM "动"起来的？

---

## Agent 的四个核心能力

一个完整的 AI Agent 围绕 LLM 构建了四层能力：

### 1. 感知（Perception）

Agent 能接收多种形式的输入：文字、图片、文件内容、网页、API 返回值、代码执行结果……

这不是 LLM 原生支持的——需要一层**输入处理管道**，把外部世界的信号转换成 token 序列送给模型。

### 2. 记忆（Memory）

LLM 的上下文窗口是它唯一的"工作记忆"。一旦超出窗口大小，早期信息就被截断了。

Agent 通过外部存储（向量数据库、文件、KV store）实现长期记忆，并在需要时检索相关内容注入上下文。

### 3. 规划（Planning）

面对一个复杂任务，LLM 需要把它分解成可执行的步骤。这包括：

- **任务分解**：把"帮我整理这份报告"拆成若干子任务
- **自我反思**：执行结果不符合预期时，重新规划
- **依赖管理**：哪些步骤可以并行，哪些必须串行

### 4. 行动（Action / Tool Use）

这是最关键的一环。Agent 通过**工具调用**与外部世界交互：

- 读写文件
- 执行代码
- 调用 API
- 浏览网页
- 发送消息

工具调用把 LLM 从"只会说"变成了"能做"。

---

## ReAct：驱动 Agent 运转的核心框架

ReAct（Reasoning + Acting）是目前最主流的 Agent 执行框架，2022 年由 Google 提出。

其核心思路是让 LLM 在**推理**和**行动**之间交替循环：

```text
Thought: 我需要知道今天的天气，让我调用天气 API
Action: get_weather(city="上海")
Observation: {"temp": 22, "condition": "晴"}
Thought: 天气不错，现在我可以回答用户了
Answer: 上海今天晴天，22°C，适合出行
```

每一轮：
1. **Thought**：模型输出推理过程（Chain-of-Thought）
2. **Action**：模型决定调用哪个工具，参数是什么
3. **Observation**：工具执行结果反馈给模型
4. 循环直到任务完成或达到最大步数

这个循环的关键洞察是：**让模型先想清楚再行动，行动结果再反哺思考**。

<Mermaid code={`
flowchart TD
    U([用户输入]) --> T[Thought\n推理意图]
    T --> D{需要工具?}
    D -- 是 --> A[Action\n调用工具]
    A --> O[Observation\n获得结果]
    O --> T
    D -- 否 --> R([输出答案])
    style U fill:#1e1e30,stroke:#00ff88,color:#e8e8f0
    style R fill:#1e1e30,stroke:#00ff88,color:#e8e8f0
    style T fill:#13131f,stroke:#00d4ff,color:#e8e8f0
    style A fill:#13131f,stroke:#b44cff,color:#e8e8f0
    style O fill:#13131f,stroke:#b44cff,color:#e8e8f0
    style D fill:#0f0f1a,stroke:#00d4ff,color:#e8e8f0
`} />

---

## Tool Use 原理：Function Calling

工具调用在技术上是怎么实现的？以 OpenAI 的 Function Calling 为例：

```json
// 工具描述（JSON Schema）
{
  "name": "read_file",
  "description": "读取本地文件内容",
  "parameters": {
    "type": "object",
    "properties": {
      "path": {
        "type": "string",
        "description": "文件路径，绝对路径或相对路径"
      }
    },
    "required": ["path"]
  }
}
```

你把工具描述（一组 JSON Schema）和用户消息一起发给模型，模型如果判断需要用工具，会返回一个结构化的调用指令：

```json
{
  "tool_calls": [{
    "function": {
      "name": "read_file",
      "arguments": "{\"path\": \"/tmp/report.txt\"}"
    }
  }]
}
```

你的代码负责实际执行这个调用，把结果作为 `tool` 角色消息返回给模型，模型继续推理。

**模型本身并不执行任何代码**——它只是输出结构化的"意图"，宿主程序负责执行。

---

## Agent vs Chatbot vs Workflow

这三个词经常被混用，但有本质区别：

| 维度 | Chatbot | Workflow | Agent |
|------|---------|----------|-------|
| 控制流 | 单轮问答 | 预定义流程 | 动态规划 |
| 工具调用 | 无或有限 | 固定步骤 | 自主决策 |
| 适应性 | 低 | 低 | 高 |
| 可靠性 | 高 | 高 | 较低 |
| 适用场景 | 问答/创作 | ETL/自动化 | 复杂开放任务 |

Workflow 适合**已知流程**的自动化——你知道第一步做什么、第二步做什么。  
Agent 适合**未知路径**的任务——你只知道目标，具体怎么达到由模型决定。

<Chart client:only="vue" type="radar" data={paradigmRadarData} options={paradigmRadarOptions} height={260} />

---

## 一个完整执行例子：文件操作 Agent

任务：「找出 `/tmp/logs/` 下所有包含 ERROR 的日志文件，统计每个文件的错误数量，写成报告」

```text
用户: 找出 /tmp/logs/ 下所有包含 ERROR 的日志文件，统计每个文件的错误数量，写成报告

[Thought] 我需要先列出 /tmp/logs/ 目录下的所有文件
[Action] list_directory(path="/tmp/logs/")
[Observation] ["app.log", "access.log", "error.log", "worker.log"]

[Thought] 现在逐个检查哪些文件包含 ERROR
[Action] search_in_file(path="/tmp/logs/app.log", pattern="ERROR")
[Observation] 找到 23 处匹配

[Action] search_in_file(path="/tmp/logs/access.log", pattern="ERROR")
[Observation] 找到 0 处匹配

[Action] search_in_file(path="/tmp/logs/error.log", pattern="ERROR")
[Observation] 找到 157 处匹配

[Action] search_in_file(path="/tmp/logs/worker.log", pattern="ERROR")
[Observation] 找到 8 处匹配

[Thought] access.log 没有 ERROR，其他三个有。现在生成报告。
[Action] write_file(path="/tmp/error_report.md", content="# 错误统计报告\n...")
[Observation] 文件写入成功

[Answer] 报告已生成至 /tmp/error_report.md，共 3 个文件包含错误：
- error.log: 157 处
- app.log: 23 处  
- worker.log: 8 处
```

整个过程中，**模型决定了执行路径**，而不是程序员预先写好的固定流程。

---

## 主流框架横向对比

| 框架 | 语言 | 定位 | 工具生态 | 上手难度 |
|------|------|------|----------|----------|
| **LangChain** | Python/JS | 全栈 Agent 框架 | 极丰富（600+ 集成） | 中，文档庞杂 |
| **LlamaIndex** | Python | 以 RAG/数据为核心 | 丰富（侧重数据连接） | 中 |
| **AutoGen** | Python | 多 Agent 对话框架 | 中等 | 较高，概念多 |
| **OpenClaw** | Node.js | 本地 Agent 运行时 | 中（插件/技能体系） | 低，配置驱动 |
| **Dify** | Python | 可视化低代码平台 | 丰富（含工作流） | 低，GUI 操作 |

**选型建议**：
- 快速原型 / 非技术团队 → **Dify**
- Python 重度用户，RAG 场景 → **LlamaIndex**
- 复杂多 Agent 协作 → **AutoGen**
- 本地私有化、系统集成 → **OpenClaw**
- 最广泛生态 → **LangChain**（但注意 API 频繁变动）

<Chart client:only="vue" type="bar" data={frameworkBarData} options={frameworkBarOptions} height={280} />

> **注**：上图为作者主观评分（1=最低，5=最高），仅供参考。上手难度、工具生态、社区活跃度随版本迭代持续变化，以各框架官方文档为准。

---

## 总结

LLM 是 Agent 的大脑，但光有大脑还不够。Agent 是在 LLM 外面包了一层**执行环境**：

```text
外部世界 ←→ [工具层] ←→ [记忆层] ←→ [规划层] ←→ LLM
```

ReAct 循环驱动这个系统持续运转，直到任务完成。

理解 Agent 的关键认知转变是：**从「问答」到「委托」**。你不再是在和一个聊天机器人对话，而是在给一个能动的执行者下达目标。
',
    word_count = 2120
WHERE slug = 'ai-agent-what-is';

UPDATE posts
SET description = '深入拆解 AI Agent 的四种记忆类型、上下文窗口压缩策略、RAG 向量检索原理，以及三种典型失败模式和工程选型建议。',
    content = 'import Chart from ''../../components/Chart.vue''

export const embeddingRadarData = {
  labels: [''延迟'', ''成本效益'', ''隐私'', ''质量'', ''维护简便''],
  datasets: [
    {
      label: ''本地'',
      data: [5, 5, 5, 3, 2],
      backgroundColor: ''rgba(0,212,255,0.2)'',
      borderColor: ''rgba(0,212,255,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(0,212,255,0.9)'',
    },
    {
      label: ''云端'',
      data: [2, 2, 1, 5, 5],
      backgroundColor: ''rgba(255,0,170,0.2)'',
      borderColor: ''rgba(255,0,170,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(255,0,170,0.9)'',
    },
  ],
}

export const embeddingRadarOptions = {
  scales: {
    r: {
      min: 0,
      max: 5,
      ticks: { display: false, stepSize: 1 },
      grid: { color: ''rgba(136,136,170,0.25)'' },
      angleLines: { color: ''rgba(136,136,170,0.25)'' },
      pointLabels: { color: ''#c8c8d8'', font: { family: ''JetBrains Mono'', size: 11 } },
    },
  },
}

你有没有遇到过这种情况：和 AI 聊了很长的上下文之后，它突然"忘记"了前面说过的事情——不是因为它不聪明，而是因为它的记忆系统到达了物理上限。

记忆是 Agent 区别于普通 LLM 调用的核心能力之一。但"记忆"在工程上远比听起来复杂。

---

## 四种记忆类型

认知科学把人类记忆分为工作记忆、情节记忆、语义记忆等类型。AI Agent 的记忆系统有类似的分层：

### 1. In-context Memory（短期/工作记忆）

最基础的记忆形式——就是模型的**上下文窗口（Context Window）**。

- 容量：GPT-4 128K tokens，Claude 3.5 200K tokens，Gemini 1.5 Pro 1M tokens
- 速度：最快，直接参与推理
- 持久性：**零**，会话结束即消失
- 本质：把需要"记住"的内容全部塞进 prompt

这是 Agent 的默认记忆模式，也是最大的瓶颈所在。

### 2. External DB Memory（长期记忆）

把信息持久化到外部存储，需要时检索回来。

- **向量数据库**（Pinecone、Weaviate、Chroma、Qdrant）：语义检索
- **传统数据库**（PostgreSQL、Redis）：精确查询
- **文件系统**：结构化文档存储

这是 RAG（Retrieval-Augmented Generation）的基础。

### 3. Episodic Memory（情节记忆）

记录"发生过什么"——具体的交互历史、任务执行轨迹。

类比人类：你不记得所有知识是怎么学到的，但你记得"上周我做了一个项目，遇到了这个问题，用这个方法解决了"。

Agent 的情节记忆通常存储：
- 过去的对话摘要
- 任务执行日志
- 错误和修复记录

### 4. Semantic Memory（语义记忆）

长期积累的**知识和事实**，不依附于具体情节。

类比人类：你知道"Python 的 GIL 是什么"，但你不记得是什么时候学的。

Agent 的语义记忆通常是：
- 微调进模型权重（最彻底，但昂贵）
- 知识库文档（通过 RAG 访问）
- 系统提示中的固定知识

---

## 上下文窗口：本质限制与压缩策略

即使是 1M tokens 的超长上下文，也有用完的一天。更实际的问题是：长上下文不仅有容量限制，还有**推理质量下降**的问题。

研究表明，当关键信息被埋在超长上下文的中间时，模型表现会显著变差（"Lost in the Middle"现象）。

### 常见压缩策略

**滑动窗口（Sliding Window）**

```text
[系统提示] [最近 N 轮对话] → 超出部分直接丢弃
```

最简单粗暴。缺点：丢失的信息无法恢复。适合对话连贯性要求不高的场景。

**摘要压缩（Summary Compression）**

```text
当上下文超过阈值时：
旧对话 → LLM 生成摘要 → 摘要替换原始对话
```

保留了语义信息，损失了细节。适合长对话的渐进式压缩。

**重要性排序（Importance Ranking）**

```text
对上下文中的每段信息打分 → 保留高分内容 → 丢弃低分内容
```

可以基于规则（包含关键词）或模型评分。更精细，但计算开销大。

**层级记忆（Hierarchical Memory）**

```text
工作记忆（最近 N 轮）
    ↓ 定期 consolidate
情节记忆（摘要 + 关键事件）
    ↓ 提炼
语义记忆（核心知识/偏好）
```

模拟人类记忆的自然层级。MemGPT 是这一思路的代表实现。

---

## RAG：用向量数据库实现外部记忆

RAG（Retrieval-Augmented Generation）是当前最主流的 Agent 长期记忆方案。

### 工作原理

**写入阶段（Indexing）**：

```text
原始文档（PDF/网页/代码）
    ↓ 切片（Chunking）
文本块（512 tokens 左右）
    ↓ Embedding 模型
向量（1536 维浮点数组）
    ↓ 写入
向量数据库（存储向量 + 原始文本）
```

**检索阶段（Retrieval）**：

```text
用户查询："Python 如何处理并发？"
    ↓ 同一 Embedding 模型
查询向量
    ↓ cosine similarity 计算
向量数据库返回 top-k 最相似文本块
    ↓ 注入上下文
[系统提示 + 检索到的文档 + 用户问题] → LLM
```

### Embedding 的本质

Embedding 把文本映射到高维向量空间，**语义相近的文本在向量空间中距离更近**。

```python
from sentence_transformers import SentenceTransformer

model = SentenceTransformer(''BAAI/bge-m3'')  # 支持中文的模型

texts = [
    "Python 处理并发的方式",
    "如何用 asyncio 写异步代码",
    "今天天气真好"
]

embeddings = model.encode(texts)
# embeddings[0] 和 embeddings[1] 的余弦相似度会远高于和 embeddings[2]
```

Cosine similarity 公式：

$$
\text{similarity}(A, B) = \frac{A \cdot B}{\|A\| \times \|B\|}
$$

值域 [-1, 1]，1 表示完全相同，0 表示无关，-1 表示相反。

---

## 记忆写入时机：何时 Consolidate

不是所有信息都值得存入长期记忆。关键决策点：

| 触发条件 | 写入内容 | 存储类型 |
|----------|----------|----------|
| 用户明确说"记住这个" | 原始信息 | 情节/语义记忆 |
| 任务成功完成 | 执行摘要 + 关键决策 | 情节记忆 |
| 发现用户偏好/习惯 | 偏好描述 | 语义记忆 |
| 上下文窗口达到 70% | 旧对话摘要 | 情节记忆 |
| 遇到错误并修复 | 错误模式 + 修复方法 | 语义记忆 |

**不应该写入**：中间推理步骤、临时变量、冗余信息。

---

## 三种典型失败模式

### 失败模式 1：记忆爆炸（Memory Explosion）

症状：把所有东西都写进长期记忆，没有淘汰机制，检索结果越来越噪。

根本原因：缺少**重要性评估**和**过期清理**机制。

解决：设置 TTL（Time To Live），低相关度内容定期清理；写入时评估重要性得分。

### 失败模式 2：记忆遗忘（Memory Amnesia）

症状：明明存了信息，需要时却检索不到。

常见原因：
- Chunking 策略不当（上下文被切断在块边界）
- 查询和文档的 embedding 语义漂移（问法和存法不一致）
- top-k 值太小，相关内容排在 k 之后被截断

解决：调整 chunk 大小和重叠度；使用 HyDE（Hypothetical Document Embedding）增强查询；增大 top-k 后用 reranker 精选。

### 失败模式 3：记忆污染（Memory Poisoning）

症状：错误信息被存入记忆，后续推理被持续误导。

场景：Agent 执行失败但误判为成功，把错误结论写入记忆；用户故意输入误导信息。

解决：写入长期记忆前增加验证步骤；高风险信息标记置信度；支持记忆修正机制。

---

## 工程选型：本地 Embedding vs 云端 API

| 维度 | 本地（sentence-transformers） | 云端（OpenAI / 智谱 / 硅基流动） |
|------|-------------------------------|----------------------------------|
| 延迟 | 低（GPU 上 \<10ms/chunk） | 高（网络 RTT + 排队，50–200ms） |
| 成本 | 一次性硬件投入 | 按 token 计费 |
| 隐私 | 完全本地，数据不出境 | 数据上传第三方 |
| 质量 | 中文：BGE-M3 ≈ OpenAI ada-002 | OpenAI text-embedding-3-large 最强 |
| 维护 | 需要自己管理模型更新 | 零维护 |

<Chart client:only="vue" type="radar" data={embeddingRadarData} options={embeddingRadarOptions} height={260} />

**推荐组合**：

- 隐私敏感 / 本地部署：`BAAI/bge-m3` + Qdrant（本地 Docker）
- 快速原型 / 质量优先：OpenAI `text-embedding-3-small` + Pinecone
- 中文场景 + 性价比：智谱 embedding-3 + Chroma

```python
# 本地方案示例
from sentence_transformers import SentenceTransformer
import chromadb

model = SentenceTransformer(''BAAI/bge-m3'')
client = chromadb.Client()
collection = client.create_collection("agent_memory")

def remember(text: str, metadata: dict):
    embedding = model.encode(text).tolist()
    collection.add(
        documents=[text],
        embeddings=[embedding],
        metadatas=[metadata],
        ids=[f"mem_{hash(text)}"]
    )

def recall(query: str, top_k: int = 5) -> list[str]:
    query_embedding = model.encode(query).tolist()
    results = collection.query(
        query_embeddings=[query_embedding],
        n_results=top_k
    )
    return results[''documents''][0]
```

---

## 总结

Agent 的记忆系统是一个工程问题，不只是 API 调用问题。设计时需要回答：

1. 哪些信息需要长期保存？（重要性评估）
2. 如何在需要时找到它？（检索策略）
3. 如何防止记忆腐烂和污染？（生命周期管理）

没有完美的记忆系统，只有适合当前任务的记忆系统。从最简单的滑动窗口开始，按需增加复杂度——这是最务实的工程路径。
',
    word_count = 2062
WHERE slug = 'ai-agent-memory';

UPDATE posts
SET description = '深入解析代理与 VPN 的本质区别，梳理从 SOCKS5 到 Shadowsocks、V2Ray/Xray、Hysteria2 的协议演进，以及机场订阅的技术本质。',
    content = '网络代理是互联网世界中绕不开的基础技术。无论是企业内网的访问控制、开发者的调试工具，还是突破地理限制访问资源，代理技术都在背后发挥着关键作用。本文从基础原理出发，系统介绍各类代理协议的工作方式、优缺点及实际应用场景。

---

## 一、网络代理的基本概念

### 什么是代理

代理服务器（Proxy Server）是位于客户端和目标服务器之间的中间节点。所有流量先经过代理，再转发到目的地。

```text
没有代理：
客户端 ──────────────────────→ 目标服务器

有代理：
客户端 ──→ 代理服务器 ──→ 目标服务器
```

### 代理的核心功能

1. **访问控制**：企业防火墙通过代理过滤不允许访问的网站
2. **隐藏真实 IP**：目标服务器看到的是代理 IP，而非客户端 IP
3. **缓存加速**：代理可以缓存静态资源
4. **绕过地理限制**：使用境外代理访问被限制的内容
5. **流量监控**：中间人分析加密前的流量

---

## 二、HTTP/HTTPS 代理

### HTTP 代理（明文）

最基础的代理类型，只能代理 HTTP 流量。

**请求格式**：

```http
GET http://example.com/path HTTP/1.1
Host: example.com
Proxy-Authorization: Basic dXNlcjpwYXNz
```

注意：普通 HTTP 请求发给代理时，URL 必须包含完整的 `http://` 前缀，代理用这个判断目标地址。

### HTTPS 代理（CONNECT 隧道）

HTTPS 流量不能被代理直接查看内容（加密的），但可以通过 CONNECT 方法建立隧道：

```http
CONNECT example.com:443 HTTP/1.1
Host: example.com:443
Proxy-Authorization: Basic dXNlcjpwYXNz
```

代理收到后，在客户端和目标服务器之间建立 TCP 隧道，此后的 TLS 握手和 HTTPS 通信直接穿越，代理只做转发，不解密内容。

### 代码示例

```python
import requests

proxies = {
    ''http'': ''http://proxy.example.com:8080'',
    ''https'': ''http://proxy.example.com:8080'',
}

response = requests.get(''https://httpbin.org/ip'', proxies=proxies)
print(response.json())
```

```bash
# curl 使用代理
curl -x http://proxy.example.com:8080 https://httpbin.org/ip

# 环境变量方式（很多程序自动识别）
export http_proxy=http://proxy.example.com:8080
export https_proxy=http://proxy.example.com:8080
curl https://httpbin.org/ip
```

---

## 三、SOCKS 代理

### SOCKS4 vs SOCKS5

SOCKS 代理工作在更底层（会话层），可以代理任何 TCP 连接，不限于 HTTP。

| 特性 | SOCKS4 | SOCKS5 |
|------|--------|--------|
| 认证 | 不支持 | 用户名/密码 |
| IPv6 | 不支持 | 支持 |
| UDP | 不支持 | 支持 |
| DNS 解析 | 本地 | 可在代理端解析 |

### SOCKS5 的 DNS 解析优势

这是个关键区别。SOCKS5 可以让代理服务器做 DNS 解析：

```text
SOCKS4（DNS 泄漏）：
客户端 → DNS 查询 example.com → 本地 DNS 服务器（暴露了你在访问什么）
客户端 → 连接 93.184.216.34:443 → SOCKS4 代理 → 目标

SOCKS5（无 DNS 泄漏）：
客户端 → SOCKS5 代理（请求连接 "example.com:443"）
代理 → DNS 查询 example.com → 代理侧 DNS
代理 → 连接 93.184.216.34:443 → 目标
```

### SOCKS5 代码示例

```python
import socks
import socket

# 设置 SOCKS5 代理
socks.set_default_proxy(socks.SOCKS5, "127.0.0.1", 1080)
socket.socket = socks.socksocket

# 之后所有 socket 连接都走代理
import urllib.request
response = urllib.request.urlopen(''https://httpbin.org/ip'')
print(response.read())
```

---

## 四、Shadowsocks：第一代现代化代理协议

### 设计背景

传统代理（HTTP/SOCKS）有明显的协议特征，很容易被防火墙识别和阻断。Shadowsocks（SS）由 clowwindy 于 2012 年创建，核心目标是：**让流量看起来像随机字节，无法被识别为代理流量**。

### 工作原理

```text
客户端本地运行 ss-local（SOCKS5 代理）
    ↓
将流量加密（AES-256-CFB 等）
    ↓
发送给 ss-server（流量看起来像随机数据）
    ↓
ss-server 解密，转发到目标
```

### 加密方式

```text
原始数据：[目标地址][端口][数据内容]
加密后：  [随机字节流，无任何明文特征]
```

不同于 VPN 有固定的握手特征，Shadowsocks 的流量从统计学上很难与普通 HTTPS 流量区分（取决于加密方式）。

### 配置示例

```json
// 服务端 config.json
{
    "server": "0.0.0.0",
    "server_port": 8388,
    "password": "your-password",
    "method": "aes-256-gcm",
    "timeout": 300
}
```

```bash
# 启动服务端
ss-server -c config.json

# 客户端连接
ss-local -s server_ip -p 8388 -l 1080 -k your-password -m aes-256-gcm
```

---

## 五、V2Ray/Xray：更强的流量混淆

### 为什么需要 V2Ray

随着墙的检测能力增强，Shadowsocks 的随机字节流也被识别（通过流量统计特征）。V2Ray 在此基础上增加了更多伪装手段。

### VMess 协议

V2Ray 的主要协议，核心特性：

1. **动态端口**：可以定期切换端口
2. **时间戳认证**：服务端验证请求时间（防止重放攻击）
3. **WebSocket 传输**：将流量伪装成普通 WebSocket 请求
4. **TLS 包装**：在标准 TLS 层之上，流量特征与 HTTPS 完全一致

### WebSocket + TLS + CDN 方案

这是目前最稳定的方案：

```text
客户端 → TLS → CDN（如 Cloudflare）→ 你的服务器
```

从防火墙看，只是访问了 Cloudflare 的 IP，无法区分是代理流量还是正常 HTTPS 请求。即使服务器 IP 被封，CDN IP 无法被封（会影响大量正常网站）。

### 配置示例（简化）

```json
// 入站（服务端）
{
  "inbounds": [{
    "port": 443,
    "protocol": "vmess",
    "settings": {
      "clients": [{"id": "uuid-here", "level": 1}]
    },
    "streamSettings": {
      "network": "ws",
      "security": "tls",
      "wsSettings": {"path": "/ws"},
      "tlsSettings": {"certificates": [{"...": "..."}]}
    }
  }]
}
```

---

## 六、Trojan：伪装成 HTTPS 流量

### 原理

Trojan 的思路更激进：直接运行一个真实的 HTTPS 服务器，代理协议藏在 TLS 层之后。

```text
正常 HTTPS 请求 → 转发给真实网站（通过验证）
代理请求（含密码） → 提供代理服务
```

从外部看，服务器就是一个普通的 HTTPS 网站，只有知道密码的用户才能使用代理功能。即使防火墙主动探测，也会收到正常的 HTTPS 响应。

---

## 七、分流与规则

代理不是所有流量都需要走，合理分流可以提升速度并降低代理服务器负担。

### 三种分流策略

1. **全局代理**：所有流量走代理（简单，浪费带宽）
2. **PAC 文件**：浏览器根据规则列表决定哪些域名走代理
3. **规则代理（TUN/TAP 模式）**：系统级接管，更细粒度控制

### 常见规则格式（Clash）

```yaml
rules:
  - DOMAIN-SUFFIX,google.com,Proxy
  - DOMAIN-SUFFIX,github.com,Proxy
  - DOMAIN-SUFFIX,baidu.com,Direct
  - GEOIP,CN,Direct          # 国内 IP 直连
  - MATCH,Proxy              # 默认走代理
```

### 域名分流工具

- **GeoIP 数据库**（MaxMind GeoLite2）：判断 IP 归属地
- **geosite 列表**（Project V / Loyalsoldier）：分类的域名列表
- **自定义规则**：针对特定需求手动配置

---

## 八、DNS 防泄漏

### 什么是 DNS 泄漏

即使使用了代理，DNS 查询可能仍然走本地 DNS，导致你访问的域名被 ISP 记录。

```bash
# 检测 DNS 泄漏
curl https://dnsleaktest.com/test
```

### 解决方案

1. **使用 SOCKS5 的远端 DNS 解析**（前文已提）
2. **DNS over HTTPS (DoH)**：

```bash
# 使用 Cloudflare DoH
curl -H ''accept: application/dns-json''   ''https://1.1.1.1/dns-query?name=example.com&type=A''
```

3. **代理软件的 Fake IP 模式**：本地返回假 IP，实际 DNS 解析在代理服务器完成

---

## 九、各协议特征对比

| 协议 | 抗检测 | 速度 | 配置复杂度 | 适用场景 |
|------|--------|------|-----------|---------|
| HTTP 代理 | ❌ 极低 | 快 | 简单 | 企业内网 |
| SOCKS5 | ❌ 低 | 快 | 简单 | 本地工具链 |
| Shadowsocks | ⚠️ 中 | 中 | 中 | 日常使用 |
| V2Ray VMess | ✅ 高 | 中 | 复杂 | 高对抗场景 |
| Trojan | ✅ 极高 | 快 | 中 | 高对抗场景 |
| VLESS+XTLS | ✅ 极高 | 最快 | 复杂 | 高性能需求 |

---

## 十、实际部署注意事项

### 服务器选择

- **延迟**：香港、新加坡、日本延迟低（< 50ms）
- **带宽**：至少 100Mbps，防止多人使用时拥堵
- **IP 质量**：避免使用被滥用过的 IP 段（检查 IP 声誉）

### 安全配置

```bash
# 修改 SSH 默认端口
sed -i ''s/#Port 22/Port 22222/'' /etc/ssh/sshd_config

# 禁用密码登录，只用密钥
sed -i ''s/PasswordAuthentication yes/PasswordAuthentication no/'' /etc/ssh/sshd_config

# 配置 fail2ban 防暴力破解
apt install fail2ban -y
```

### 流量混淆最佳实践

1. 使用非标准端口（但 443 最安全，因为封了会影响所有 HTTPS）
2. 开启 TLS，证书用 Let''s Encrypt 免费证书
3. 配置真实的 Web 服务（Nginx 反向代理）作为掩护

---

## 总结

代理技术从简单的 HTTP 代理演进到今天的 Trojan/VLESS，本质上是攻防双方的技术博弈：

- **防火墙**：基于特征识别 → 流量统计分析 → 主动探测
- **代理协议**：明文 → 加密 → 随机化 → 完美伪装成 HTTPS

理解这些底层原理，不仅有助于选择合适的工具，也能在出现问题时快速定位和解决。

对于日常开发者：
- 本地调试 → HTTP/SOCKS5 代理
- 访问 GitHub/Google → Shadowsocks 或 V2Ray
- 高对抗场景 → Trojan + CDN
',
    word_count = 2136
WHERE slug = 'network-proxy-vpn-guide';

UPDATE posts
SET description = '彻底搞清楚二分查找的边界问题：闭区间和左闭右开两套模板、三道经典 LeetCode 题目完整 C++ 实现，以及二分答案的进阶思路。',
    content = '二分查找是每个程序员都"会"但总写错的算法。

不是概念不懂——找中点、比大小、缩范围，谁都明白。问题在于：`left <= right` 还是 `left < right`？`mid + 1` 还是 `mid`？退出循环后要不要再检查一次？

死记硬背不可靠。真正的解法是**理解每套模板背后的不变式**，然后推导出所有边界条件。

---

## 为什么总写错

根本原因是**区间语义不统一**。

二分查找维护一个搜索区间，每次把目标缩小到区间的一半。但"区间"有两种表示方法：
- **闭区间** `[left, right]`：两端都可能是答案
- **左闭右开** `[left, right)`：`right` 是开边界，不在搜索范围内

这两种表示导致循环条件、`mid` 更新方式、终止后的处理全都不一样。混用就出 bug。

**选一套，理解它，用到底。**

---

## 模板一：闭区间 `[left, right]`

```cpp
int binarySearch(vector<int>& nums, int target) {
    int left = 0, right = nums.size() - 1;  // 闭区间 [left, right]

    while (left <= right) {  // 注意：<=，因为 left==right 时区间 [left,left] 仍有一个元素
        int mid = left + (right - left) / 2;  // 防止 (left+right) 溢出

        if (nums[mid] == target) {
            return mid;
        } else if (nums[mid] < target) {
            left = mid + 1;   // target 在右半部分，[mid+1, right]
        } else {
            right = mid - 1;  // target 在左半部分，[left, mid-1]
        }
    }

    return -1;  // 未找到
}
```

**关键推导**：
- `while (left <= right)`：当 `left > right` 时区间为空，退出
- `left = mid + 1`：已经确认 `nums[mid] < target`，`mid` 不可能是答案，所以直接排除
- `right = mid - 1`：同理，`mid` 不可能是答案

适合：**确定性查找**（找到就返回，找不到返回 -1）

---

## 模板二：左闭右开 `[left, right)`

```cpp
int binarySearch(vector<int>& nums, int target) {
    int left = 0, right = nums.size();  // 左闭右开 [left, right)

    while (left < right) {  // 注意：<，因为 left==right 时区间为空
        int mid = left + (right - left) / 2;

        if (nums[mid] == target) {
            return mid;
        } else if (nums[mid] < target) {
            left = mid + 1;  // target 在 [mid+1, right)
        } else {
            right = mid;     // target 在 [left, mid)，注意不是 mid-1
        }
    }

    return -1;
}
```

**关键推导**：
- `right = nums.size()`（而不是 `size - 1`），因为右端是开区间
- `while (left < right)`：`left == right` 时区间为空
- `right = mid`（不是 `mid - 1`）：因为右端是开区间，`mid` 本来就不在搜索范围内

这个模板在**寻找边界**时更自然，退出循环后 `left` 就是插入位置。

---

## 例题 1：标准二分（LeetCode 704）

> 给定升序整数数组 nums 和目标值 target，返回 target 的下标，不存在返回 -1。

直接套闭区间模板：

```cpp
class Solution {
public:
    int search(vector<int>& nums, int target) {
        int left = 0, right = (int)nums.size() - 1;

        while (left <= right) {
            int mid = left + (right - left) / 2;
            if (nums[mid] == target) return mid;
            else if (nums[mid] < target) left = mid + 1;
            else right = mid - 1;
        }

        return -1;
    }
};
```

---

## 例题 2：搜索插入位置（LeetCode 35）

> 给定排序数组和目标值，在数组中找到目标值并返回下标。如果不存在，返回它将被按顺序插入的位置。

这道题要找的是**第一个 ≥ target 的位置**，用左闭右开模板最顺手：

```cpp
class Solution {
public:
    int searchInsert(vector<int>& nums, int target) {
        int left = 0, right = (int)nums.size();  // 插入位置可以是末尾，所以 right 取 size

        while (left < right) {
            int mid = left + (right - left) / 2;
            if (nums[mid] < target) {
                left = mid + 1;   // target 在右边
            } else {
                right = mid;      // nums[mid] >= target，mid 可能就是答案，不排除
            }
        }

        // 循环结束时 left == right，就是插入位置
        return left;
    }
};
```

**走一遍**：`nums = [1,3,5,6], target = 5`

```text
left=0, right=4
mid=2, nums[2]=5 >= 5, right=2
left=0, right=2
mid=1, nums[1]=3 < 5, left=2
left=2, right=2, 退出
返回 2 ✓
```

---

## 例题 3：查找第一个和最后一个位置（LeetCode 34）

> 在排序数组中找到目标值的第一个和最后一个位置，不存在返回 `[-1, -1]`。

这是二分的经典进阶：找**左边界**和**右边界**。

```cpp
class Solution {
public:
    // 找第一个 >= target 的位置（左边界）
    int lowerBound(vector<int>& nums, int target) {
        int left = 0, right = (int)nums.size();
        while (left < right) {
            int mid = left + (right - left) / 2;
            if (nums[mid] < target) left = mid + 1;
            else right = mid;  // nums[mid] >= target，保留
        }
        return left;  // 第一个 >= target 的位置
    }

    vector<int> searchRange(vector<int>& nums, int target) {
        int first = lowerBound(nums, target);

        // 检查 first 是否有效
        if (first == (int)nums.size() || nums[first] != target) {
            return {-1, -1};
        }

        // 最后一个 target 的位置 = 第一个 > target 的位置 - 1
        int last = lowerBound(nums, target + 1) - 1;

        return {first, last};
    }
};
```

**核心技巧**：把找右边界转化为「找 `target+1` 的左边界然后 -1」，这样只需要一个 `lowerBound` 函数。

---

## 二分答案：不只是找元素

二分查找不只能用在数组上——**任何具有单调性的答案空间**都可以二分。

思路：不是在数组中找某个值，而是把「答案」本身作为搜索对象。

**例：木材切割问题**

> 给定 n 根木材的长度，需要切出 k 根长度为 L 的木材。找最大可行的 L。

暴力：枚举所有可能的 L（1 到 max），检查能否切出 k 根 → O(max × n)

二分答案：L 越大，能切出的根数越少（单调性）→ 对 L 进行二分

```cpp
// 判断给定长度 L，能切出多少根
long long countPieces(vector<int>& logs, long long L) {
    long long count = 0;
    for (int log : logs) count += log / L;
    return count;
}

int maxLength(vector<int>& logs, int k) {
    long long left = 1, right = *max_element(logs.begin(), logs.end());
    long long ans = 0;

    while (left <= right) {
        long long mid = left + (right - left) / 2;
        if (countPieces(logs, mid) >= k) {
            ans = mid;       // mid 可行，尝试更大
            left = mid + 1;
        } else {
            right = mid - 1;  // mid 不可行，缩小
        }
    }

    return (int)ans;
}
```

**二分答案的适用判断**：
1. 答案在某个范围内
2. 存在单调性：答案越大（或越小），某个条件越难（或越容易）满足
3. 有一个 O(n) 或更快的 `check(x)` 函数

经典题型：最小化最大值、最大化最小值、K 个分组的最优切分。

---

## 两套模板对比

| | 闭区间 `[l, r]` | 左闭右开 `[l, r)` |
|--|--|--|
| 初始化 | `right = n - 1` | `right = n` |
| 循环条件 | `left <= right` | `left < right` |
| 缩小右边界 | `right = mid - 1` | `right = mid` |
| 退出后 | 未找到返回 -1 | `left` 即插入/边界位置 |
| 适合 | 精确查找 | 边界查找、插入位置 |

**记忆口诀**：左闭右开时，右端永远是「未来的 right」，所以 `right = mid`（不减 1）；退出后 left 就是答案位置，不需要额外检查。

---

## 总结

二分查找的边界问题有且只有一个解法：**选定区间语义，严格遵守不变式**。

- 闭区间：`[left, right]` 都可能是答案，循环条件 `<=`，更新时两端都要 ±1
- 左闭右开：`right` 是边界外，循环条件 `<`，更新 right 时直接赋 `mid`

选一套，理解为什么，剩下的推导就会水到渠成。
',
    word_count = 1608
WHERE slug = 'algorithm-binary-search';

UPDATE posts
SET description = '系统讲解滑动窗口算法的核心模板、适用题型，配合三道经典 LeetCode 题目的完整 C++ 实现，彻底理解双指针收缩思路。',
    content = 'import Chart from ''../../components/Chart.vue''

export const complexityData = {
  labels: [''n=10'', ''n=100'', ''n=500'', ''n=1000'', ''n=5000''],
  datasets: [
    {
      label: ''O(n) 滑动窗口'',
      data: [10, 100, 500, 1000, 5000],
      borderColor: ''rgba(0,212,255,1)'',
      backgroundColor: ''rgba(0,212,255,0.15)'',
      tension: 0.4,
      fill: true,
      pointBackgroundColor: ''rgba(0,212,255,1)'',
      pointRadius: 4,
    },
    {
      label: ''O(n²) 暴力枚举'',
      data: [100, 10000, 250000, 1000000, 25000000],
      borderColor: ''rgba(255,0,170,1)'',
      backgroundColor: ''rgba(255,0,170,0.12)'',
      tension: 0.4,
      fill: true,
      pointBackgroundColor: ''rgba(255,0,170,1)'',
      pointRadius: 4,
    }
  ]
}

export const complexityOptions = {
  scales: {
    x: {
      ticks: { color: ''#8888aa'', font: { family: ''JetBrains Mono'', size: 10 } },
      grid: { color: ''rgba(30,30,48,0.8)'' },
      border: { display: false },
    },
    y: {
      type: ''logarithmic'',
      ticks: { color: ''#8888aa'', font: { family: ''JetBrains Mono'', size: 10 } },
      grid: { color: ''rgba(30,30,48,0.8)'' },
      border: { display: false },
    }
  }
}

有一类题，暴力解法显而易见，O(n²) 甚至 O(n³)，但总觉得有更好的办法——答案往往是滑动窗口。

滑动窗口的本质是一种**避免重复计算**的思维：通过维护一个可伸缩的区间 `[left, right]`，用 O(1) 的代价在每次移动时更新状态，把嵌套循环压缩成单次遍历。

**直觉上的差距有多大？** 下图展示随输入规模增长，两种算法的操作次数对比（对数坐标）：

<Chart client:only="vue" type="line" data={complexityData} options={complexityOptions} height={260} />

当 n=5000 时，暴力枚举需要 2500 万次操作，而滑动窗口只需要 5000 次——差距达 **5000 倍**。

---

## 什么题型适合滑动窗口

记住这几个关键词：

- **连续子数组或子串**（不能跳跃，必须连续）
- **求最长 / 最短 / 恰好满足某条件**
- **条件可以随窗口扩缩而增量更新**（加一个元素、减一个元素，状态好维护）

典型不适用场景：需要选不连续元素（用 DP）、全局排序后处理（用排序+双指针）。

---

## 双指针收缩模板

所有滑动窗口题都能套进这个框架：

```cpp
int left = 0;
// window 是窗口的状态，可以是哈希表、计数器等
// 具体类型根据题目定

for (int right = 0; right < n; right++) {
    // 1. 把 s[right] 加入窗口
    window.add(s[right]);

    // 2. 判断是否需要收缩左边界
    while (window 不满足条件) {
        // 把 s[left] 移出窗口
        window.remove(s[left]);
        left++;
    }

    // 3. 此时窗口 [left, right] 满足条件，更新答案
    ans = max(ans, right - left + 1);  // 或其他逻辑
}
```

关键逻辑：
- `right` 只向右移动，负责**扩张**窗口
- `left` 在需要时向右移动，负责**收缩**窗口
- 每个元素最多进出窗口一次，总时间复杂度 O(n)

---

## 例题 1：最长无重复子串（LeetCode 3）

> 给定字符串 s，找出其中不含重复字符的最长子串的长度。

**分析**：窗口内不能有重复字符。当 `right` 指向的字符已经在窗口中时，收缩左边界直到重复消除。

```cpp
#include <string>
#include <unordered_map>
using namespace std;

class Solution {
public:
    int lengthOfLongestSubstring(string s) {
        unordered_map<char, int> window;  // 字符 → 出现次数
        int left = 0, ans = 0;

        for (int right = 0; right < (int)s.size(); right++) {
            char c = s[right];
            window[c]++;  // 扩张：加入右边界字符

            // 窗口内出现重复，收缩左边界
            while (window[c] > 1) {
                window[s[left]]--;
                left++;
            }

            // 此时 [left, right] 无重复字符
            ans = max(ans, right - left + 1);
        }

        return ans;
    }
};
```

**走一遍示例**：`s = "abcabcbb"`

```text
right=0, c=''a'': window={a:1}, 无重复, ans=1
right=1, c=''b'': window={a:1,b:1}, 无重复, ans=2
right=2, c=''c'': window={a:1,b:1,c:1}, 无重复, ans=3
right=3, c=''a'': window={a:2,...}, 收缩: 移除s[0]=''a'', left=1, ans=3
right=4, c=''b'': window={b:2,...}, 收缩: 移除s[1]=''b'', left=2, ans=3
...
最终 ans=3（"abc"）
```

时间复杂度 O(n)，空间 O(字符集大小)。

---

## 例题 2：长度最小的子数组（LeetCode 209）

> 给定正整数数组 nums 和正整数 target，找出满足其和 ≥ target 的最小长度连续子数组。若不存在，返回 0。

**分析**：求最短满足条件的窗口。当窗口和 ≥ target 时，尝试收缩左边界（看能不能更短）。

```cpp
#include <vector>
#include <climits>
using namespace std;

class Solution {
public:
    int minSubArrayLen(int target, vector<int>& nums) {
        int n = nums.size();
        int left = 0, sum = 0;
        int ans = INT_MAX;

        for (int right = 0; right < n; right++) {
            sum += nums[right];  // 扩张：加入右边界元素

            // 窗口和 >= target，尝试收缩
            while (sum >= target) {
                ans = min(ans, right - left + 1);  // 更新最小长度
                sum -= nums[left];  // 收缩：移除左边界元素
                left++;
            }
        }

        return (ans == INT_MAX) ? 0 : ans;
    }
};
```

**注意与例题 1 的差异**：
- 例题 1 是「窗口不满足条件时收缩」
- 例题 2 是「窗口满足条件时收缩」（因为要找最小窗口）

这是两种不同的收缩策略，根据题目要求选择：

| 目标 | 收缩时机 | 更新答案时机 |
|------|----------|--------------|
| 最长满足条件 | 不满足时收缩 | 收缩后（满足时）更新 |
| 最短满足条件 | 满足时收缩 | 收缩前（满足时）更新 |

---

## 例题 3：找所有字母异位词（LeetCode 438）

> 给定字符串 s 和 p，找出 s 中所有 p 的异位词的起始索引。

**分析**：固定窗口大小为 `p.size()`，窗口内字符频率与 p 完全一致时记录答案。

```cpp
#include <string>
#include <vector>
using namespace std;

class Solution {
public:
    vector<int> findAnagrams(string s, string p) {
        vector<int> ans;
        if (s.size() < p.size()) return ans;

        // need: p 中每个字符需要的数量
        // window: 当前窗口中每个字符的数量
        vector<int> need(26, 0), window(26, 0);
        for (char c : p) need[c - ''a'']++;

        int left = 0;
        int valid = 0;  // 窗口中满足 need 的字符种数

        for (int right = 0; right < (int)s.size(); right++) {
            int c = s[right] - ''a'';
            window[c]++;
            // 如果这个字符恰好达到需要的数量，valid++
            if (window[c] == need[c]) valid++;

            // 窗口大小超过 p，收缩左边界
            if (right - left + 1 > (int)p.size()) {
                int l = s[left] - ''a'';
                // 收缩前检查 valid 是否会减少
                if (window[l] == need[l]) valid--;
                window[l]--;
                left++;
            }

            // 所有字符种数都满足
            if (valid == 26) {
                // 实际上只需要 need 中非零的字符都满足
                // 这里用更简洁的向量比较
            }
        }

        // 更简洁的实现：直接比较向量
        return findAnagramsClean(s, p);
    }

    vector<int> findAnagramsClean(string s, string p) {
        vector<int> ans;
        int sn = s.size(), pn = p.size();
        if (sn < pn) return ans;

        vector<int> pCount(26, 0), sCount(26, 0);
        for (char c : p) pCount[c - ''a'']++;

        // 初始化第一个窗口
        for (int i = 0; i < pn; i++) sCount[s[i] - ''a'']++;
        if (sCount == pCount) ans.push_back(0);

        // 滑动窗口
        for (int i = pn; i < sn; i++) {
            sCount[s[i] - ''a'']++;           // 加入右端新字符
            sCount[s[i - pn] - ''a'']--;      // 移出左端旧字符
            if (sCount == pCount) ans.push_back(i - pn + 1);
        }

        return ans;
    }
};
```

固定大小窗口更简单：每次右移一格，同时左端也移除一个元素，窗口大小始终为 `pn`。

---

## 滑动窗口 vs 前缀和 vs 双指针

这三种技术经常让人困惑，核心区分：

| 技术 | 适用场景 | 关键特征 |
|------|----------|----------|
| **滑动窗口** | 连续子数组，条件可增量维护 | 窗口大小可变，O(n) |
| **前缀和** | 任意区间和的快速查询 | 预处理 O(n)，查询 O(1) |
| **双指针（对撞）** | 有序数组，找两个数之和 | 一头一尾向中间逼近 |

**判断用哪个**：

- 需要查询任意区间 `[l, r]` 的和 → **前缀和**
- 有序数组，找满足条件的两个元素 → **对撞双指针**
- 连续区间，且状态能随窗口扩缩增量更新 → **滑动窗口**

滑动窗口本质上也是双指针，只是两个指针都从左向右移动（而非对撞）。

---

## 小结

滑动窗口的思维跃迁在于：

**暴力**：枚举所有 `[i, j]` 区间，每次从头计算 → O(n²) 或更差  
**优化**：维护一个窗口，扩张和收缩时增量更新状态 → O(n)

关键是找到窗口状态的**增量维护方式**——能加一个元素、减一个元素，且每次 O(1)。一旦满足这个条件，滑动窗口就能用。

遇到连续子数组/子串类问题，先问自己：「如果我维护一个 `[left, right]` 的窗口，状态如何随右端扩张和左端收缩而更新？」答得出来，就能用滑动窗口。
',
    word_count = 1944
WHERE slug = 'algorithm-sliding-window';

UPDATE posts
SET description = '在 Linux 上用 node-hid + usb 库实现可靠的 USB HID 设备热插拔检测，踩坑记录',
    content = 'import Chart from ''../../components/Chart.vue''

export const solutionCompareData = {
  labels: [''实现复杂度'', ''CPU 占用'', ''可靠性'', ''跨平台'', ''无需 root''],
  datasets: [
    {
      label: ''udev + inotify'',
      data: [4, 1, 5, 1, 1],
      backgroundColor: ''rgba(255,0,170,0.25)'',
      borderColor: ''rgba(255,0,170,0.8)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(255,0,170,1)'',
      pointRadius: 4,
    },
    {
      label: ''node-hid polling'',
      data: [1, 5, 3, 5, 5],
      backgroundColor: ''rgba(255,165,0,0.2)'',
      borderColor: ''rgba(255,165,0,0.8)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(255,165,0,1)'',
      pointRadius: 4,
    },
    {
      label: ''usb 库事件'',
      data: [3, 1, 4, 3, 5],
      backgroundColor: ''rgba(57,255,20,0.2)'',
      borderColor: ''rgba(57,255,20,0.8)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(57,255,20,1)'',
      pointRadius: 4,
    },
    {
      label: ''usb + node-hid 组合 ✅'',
      data: [4, 1, 5, 4, 5],
      backgroundColor: ''rgba(0,212,255,0.2)'',
      borderColor: ''rgba(0,212,255,0.9)'',
      borderWidth: 2,
      pointBackgroundColor: ''rgba(0,212,255,1)'',
      pointRadius: 4,
    },
  ]
}

export const solutionCompareOptions = {
  scales: {
    r: {
      min: 0,
      max: 5,
      ticks: {
        display: false,
        stepSize: 1,
      },
      grid: { color: ''rgba(136,136,170,0.25)'' },
      angleLines: { color: ''rgba(136,136,170,0.25)'' },
      pointLabels: {
        color: ''#c8c8d8'',
        font: { family: ''JetBrains Mono'', size: 11 },
      },
    }
  }
}

## 背景

做键盘配置工具时，需要实时检测 HID 设备插拔。
看起来很简单，实际上坑不少。

## 方案对比

| 方案 | 优点 | 缺点 |
|------|------|------|
| `udev` rules + inotify | 内核级，可靠 | 需要 root 权限规则 |
| `node-hid` polling | 简单 | CPU 占用高 |
| `usb` 库事件 | 无需 root，跨平台 | 依赖 libusb |
| `usb` + `node-hid` 组合 | 最佳实践 ✅ | 需要两个依赖 |

**四种方案综合评分对比：**

<Chart client:only="vue" type="radar" data={solutionCompareData} options={solutionCompareOptions} height={280} />

> 分数 1-5，越高越好。CPU 占用邠分评为高分（占用越低 → 得分越高）。

## 基础实现

```typescript
import usb from ''usb''
import HID from ''node-hid''

const TARGET_VID = 0x1234
const TARGET_PID = 0x5678

function findDevice() {
  return HID.devices().find(
    d => d.vendorId === TARGET_VID && d.productId === TARGET_PID
  )
}

// usb 库监听插拔事件，比 polling 高效得多
usb.on(''attach'', (device) => {
  const desc = device.deviceDescriptor
  if (desc.idVendor === TARGET_VID && desc.idProduct === TARGET_PID) {
    // 插入后等 100ms 让系统枚举完毕，再尝试打开
    setTimeout(() => {
      const info = findDevice()
      if (info) openDevice(info)
    }, 100)
  }
})

usb.on(''detach'', (device) => {
  const desc = device.deviceDescriptor
  if (desc.idVendor === TARGET_VID && desc.idProduct === TARGET_PID) {
    closeDevice()
  }
})
```

## 完整的 DeviceManager 类

裸监听够用，但生产环境需要处理：设备偶尔断连、重连失败、多次重试……把这些逻辑封装进 `DeviceManager`，对外只暴露状态事件。

```typescript
// src/main/device-manager.ts
import { EventEmitter } from ''events''
import usb from ''usb''
import HID from ''node-hid''

interface DeviceManagerEvents {
  connected: (devicePath: string) => void
  disconnected: () => void
  data: (report: Buffer) => void
  error: (err: Error) => void
}

export class DeviceManager extends EventEmitter {
  private vid: number
  private pid: number
  private device: HID.HID | null = null
  private reconnectTimer: NodeJS.Timeout | null = null
  private reconnectAttempt = 0
  private readonly MAX_RETRY = 8
  private destroyed = false

  constructor(vid: number, pid: number) {
    super()
    this.vid = vid
    this.pid = pid

    usb.on(''attach'', this.onAttach)
    usb.on(''detach'', this.onDetach)
  }

  // 指数退避：100ms → 200ms → 400ms → ... 最大 ~12.8s
  private get retryDelay(): number {
    return Math.min(100 * 2 ** this.reconnectAttempt, 12800)
  }

  private onAttach = (usbDevice: usb.Device) => {
    const { idVendor, idProduct } = usbDevice.deviceDescriptor
    if (idVendor !== this.vid || idProduct !== this.pid) return

    // 清掉之前的重连 timer（插拔快时可能有残留）
    this.clearReconnectTimer()
    this.reconnectAttempt = 0

    // 等内核枚举完毕
    this.scheduleOpen(100)
  }

  private onDetach = (usbDevice: usb.Device) => {
    const { idVendor, idProduct } = usbDevice.deviceDescriptor
    if (idVendor !== this.vid || idProduct !== this.pid) return

    this.close()
    this.emit(''disconnected'')
  }

  private scheduleOpen(delayMs: number) {
    this.reconnectTimer = setTimeout(() => this.tryOpen(), delayMs)
  }

  private clearReconnectTimer() {
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer)
      this.reconnectTimer = null
    }
  }

  private tryOpen() {
    if (this.destroyed) return

    const info = HID.devices().find(
      d => d.vendorId === this.vid && d.productId === this.pid
    )

    if (!info || !info.path) {
      // 还没枚举好，按指数退避继续重试
      this.reconnectAttempt++
      if (this.reconnectAttempt <= this.MAX_RETRY) {
        console.warn(
          `[DeviceManager] Device not found, retry ${this.reconnectAttempt}/${this.MAX_RETRY} in ${this.retryDelay}ms`
        )
        this.scheduleOpen(this.retryDelay)
      } else {
        this.emit(''error'', new Error(''Device not found after max retries''))
      }
      return
    }

    try {
      this.device = new HID.HID(info.path)
      this.reconnectAttempt = 0
      this.startReadLoop()
      this.emit(''connected'', info.path)
    } catch (err) {
      // 打开失败也退避重试（比如权限问题短暂未就绪）
      this.reconnectAttempt++
      if (this.reconnectAttempt <= this.MAX_RETRY) {
        this.scheduleOpen(this.retryDelay)
      } else {
        this.emit(''error'', err instanceof Error ? err : new Error(String(err)))
      }
    }
  }

  private startReadLoop() {
    if (!this.device) return

    // node-hid 异步读取：注册 data/error 回调，不阻塞主线程
    this.device.on(''data'', (data: Buffer) => {
      this.emit(''data'', data)
    })

    this.device.on(''error'', (err: Error) => {
      // 设备被拔出时会触发 error，这是正常流程
      this.close()
      this.emit(''disconnected'')
    })
  }

  open() {
    // 主动打开（应用启动时调用一次）
    this.tryOpen()
  }

  close() {
    this.clearReconnectTimer()
    if (this.device) {
      try { this.device.close() } catch {}
      this.device = null
    }
  }

  destroy() {
    this.destroyed = true
    this.close()
    usb.off(''attach'', this.onAttach)
    usb.off(''detach'', this.onDetach)
    this.removeAllListeners()
  }
}
```

使用：

```typescript
// src/main/index.ts
const manager = new DeviceManager(0x1234, 0x5678)

manager.on(''connected'', (path) => console.log(''已连接:'', path))
manager.on(''disconnected'', () => console.log(''已断开''))
manager.on(''data'', (buf) => handleReport(buf))
manager.on(''error'', (err) => console.error(''HID 错误:'', err))

manager.open() // 启动时尝试首次打开

// 应用退出时
app.on(''before-quit'', () => manager.destroy())
```

## 数据接收循环：64 字节 HID 报告

HID 设备通讯的基本单位是**报告（Report）**，通常是 64 字节（含 1 字节 report ID）。

上面的 `startReadLoop` 用了 node-hid 的**异步事件模式**（推荐）。但也有同步阻塞读的用法——要小心：

```typescript
// ❌ 同步阻塞读：会卡住 Node.js 主线程
function blockingReadLoop(device: HID.HID) {
  while (true) {
    const data = device.readSync() // 阻塞直到有数据
    processReport(data)
  }
}

// ✅ 异步非阻塞：用 on(''data'') 回调
function asyncReadLoop(device: HID.HID) {
  device.on(''data'', (data: Buffer) => {
    // data.length 通常是 64（含 report ID 填充）
    const reportId = data[0]
    const payload = data.slice(1) // 实际数据从第 2 字节开始
    processReport(reportId, payload)
  })
}

function processReport(reportId: number, payload: Buffer) {
  switch (reportId) {
    case 0x01: // 按键事件
      handleKeyEvent(payload)
      break
    case 0x02: // 状态响应
      handleStatusResponse(payload)
      break
    default:
      console.warn(`Unknown report ID: 0x${reportId.toString(16)}`)
  }
}
```

如果需要**发送数据**（Feature Report 或 Output Report）：

```typescript
// 发送 64 字节报告（第一字节是 report ID，通常是 0x00）
function sendReport(device: HID.HID, reportId: number, data: number[]) {
  const report = [reportId, ...data]
  // 不足 64 字节的补零
  while (report.length < 65) report.push(0) // node-hid 要求总长度包括 report ID
  device.write(report)
}
```

## Windows 上的差异

Windows 的 USB 事件机制与 Linux/macOS 有本质不同：

| | Linux | macOS | Windows |
|--|-------|-------|---------|
| 底层机制 | udev netlink | IOKit | `WM_DEVICECHANGE` 消息 |
| `usb` 库支持 | ✅ libusb | ✅ libusb | ⚠️ 部分支持 |
| HID 独占 | 否（hidraw） | 否 | 是（内核驱动独占） |

**Windows 主要坑：**

1. **`usb` 库事件不可靠**：libusb 在 Windows 上依赖 WinUSB/libusbK 驱动，但 HID 设备默认用 `hid.sys`，两者冲突，`usb.on(''attach'')` 可能根本不触发。

2. **HID 独占问题**：Windows 的 HID 驱动独占设备，有时候 `new HID.HID(path)` 会因为系统或其他应用已持有句柄而失败。

3. **推荐 Windows 方案**：不依赖 `usb` 库事件，改用轮询 + 短间隔：

```typescript
// Windows 专用：轮询方案（每 500ms 扫一次设备列表）
class WindowsDeviceWatcher {
  private timer: NodeJS.Timeout | null = null
  private knownPaths = new Set<string>()

  start(vid: number, pid: number, onAttach: (path: string) => void, onDetach: (path: string) => void) {
    this.timer = setInterval(() => {
      const current = new Set(
        HID.devices()
          .filter(d => d.vendorId === vid && d.productId === pid && d.path)
          .map(d => d.path!)
      )

      // 新增
      for (const p of current) {
        if (!this.knownPaths.has(p)) onAttach(p)
      }
      // 移除
      for (const p of this.knownPaths) {
        if (!current.has(p)) onDetach(p)
      }

      this.knownPaths = current
    }, 500)
  }

  stop() {
    if (this.timer) clearInterval(this.timer)
  }
}
```

跨平台判断：

```typescript
const watcher = process.platform === ''win32''
  ? new WindowsDeviceWatcher()
  : new UsbEventWatcher() // 用 usb 库
```

## 多设备管理

同 VID/PID 的多个设备怎么区分？靠 `path` 或 `serialNumber`。

```typescript
// 用 Map<path, HID.HID> 管理多个设备
class MultiDeviceManager {
  private devices = new Map<string, HID.HID>()

  openAll(vid: number, pid: number) {
    const infos = HID.devices().filter(
      d => d.vendorId === vid && d.productId === pid && d.path
    )

    for (const info of infos) {
      if (!info.path || this.devices.has(info.path)) continue

      try {
        const device = new HID.HID(info.path)
        this.devices.set(info.path, device)

        console.log(
          `已打开设备: path=${info.path} serial=${info.serialNumber ?? ''(无序列号)''}`
        )

        device.on(''data'', (data) => this.onData(info.path!, data))
        device.on(''error'', () => this.onError(info.path!))
      } catch (err) {
        console.error(`打开设备失败: ${info.path}`, err)
      }
    }
  }

  private onData(path: string, data: Buffer) {
    // 用 path 区分是哪个设备来的数据
    console.log(`[${path}] 收到报告:`, data.toString(''hex''))
  }

  private onError(path: string) {
    const device = this.devices.get(path)
    try { device?.close() } catch {}
    this.devices.delete(path)
    console.warn(`设备断开: ${path}`)
  }

  closeAll() {
    for (const [path, device] of this.devices) {
      try { device.close() } catch {}
    }
    this.devices.clear()
  }
}
```

:::warning 注意
`serialNumber` 不是所有设备都有，廉价设备可能是空字符串。优先用 `path`，它在单次系统会话内是唯一的；重启后 `path` 可能变，这时候才需要靠 `serialNumber`。
:::

## 踩坑

### 1. 枚举竞争

`attach` 事件触发时，`HID.devices()` 可能还找不到设备（内核还在枚举）。
解决：加 100~200ms 延迟，必要时用指数退避重试（见 `DeviceManager`）。

### 2. Linux udev 权限

默认普通用户无法访问 `/dev/hidraw*`。
需要添加 udev rule：

```bash
# /etc/udev/rules.d/99-hid.rules
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="1234", ATTRS{idProduct}=="5678", MODE="0666"
```

重载规则：`sudo udevadm control --reload-rules && sudo udevadm trigger`

### 3. Electron 沙箱冲突

`node-hid` 需要 Node.js native module 权限，Electron 的 `sandbox: true` 会拦截。
方案：在 **main process** 里跑 HID 逻辑，通过 IPC 传给 renderer。永远不要在 renderer 里直接调 native module。

## 结论

`usb` 事件 + `node-hid` 操作 + `DeviceManager` 封装（含指数退避重连），加上 IPC 隔离，这套组合在生产环境用了半年，没出问题。Windows 上要额外做轮询回退。
',
    word_count = 2040
WHERE slug = 'hid-hotplug';

UPDATE posts
SET description = '通过 ref + Reflect.get 调用 hide() 方法手动关闭 Element Plus Popover，解释 Vue3 Proxy 导致无法直接调用实例方法的原因。',
    content = '## 问题背景

列表里每一行都有一个 `el-popover`，点击行内按钮弹出，点击确认/取消后关闭。

最直觉的做法是用 `v-model:visible` 绑定一个布尔值数组：

```vue
<el-popover
  v-for="(item, index) in list"
  :key="item.id"
  v-model:visible="popoverVisible[index]"
  trigger="click"
/>
```

这样每一行都需要一个独立的响应式变量，而且打开一个 popover 时还要手动关闭其他的，逻辑变复杂。

更麻烦的是，有时候 popover 是在子组件里渲染的，`visible` 的状态要通过 props/emit 传来传去，不值得。

**想要的效果**：直接拿到组件实例，调用它的 `hide()` 方法，不维护任何 visible 状态。

---

## 方案一：单个 popover，ref + hide()

先看最简单的情况——只有一个 popover。

```vue
<template>
  <el-popover
    ref="popoverRef"
    :width="260"
    trigger="click"
    popper-class="modify-popover"
  >
    <template #default>
      <p>确认要修改吗？</p>
      <el-button size="small" @click="handleConfirm">确认</el-button>
      <el-button size="small" @click="closePopover">取消</el-button>
    </template>
    <template #reference>
      <el-button>修改</el-button>
    </template>
  </el-popover>
</template>

<script setup lang="ts">
import { ref } from ''vue''
import { ElPopover } from ''element-plus''

const popoverRef = ref<InstanceType<typeof ElPopover>>()

function closePopover() {
  // ❌ 直接调用报错：popoverRef.value.hide is not a function
  // popoverRef.value?.hide()

  // ✅ 正确写法：通过 Reflect.get 取出方法再调用
  const instance = popoverRef.value
  if (instance) {
    Reflect.get(instance, ''hide'').call(instance)
  }
}

function handleConfirm() {
  // 做业务逻辑...
  closePopover()
}
</script>
```

---

## 为什么不能直接调 .hide()？

这是 Vue3 响应式系统的副作用。

Vue3 用 `Proxy` 实现响应式，当你把组件实例存进 `ref()` 时，它被套了一层 Proxy：

```text
ref.value → Proxy → 真实组件实例
```

Proxy 会拦截属性访问。Element Plus 的 `hide` 方法定义在组件暴露的接口上，而通过 Proxy 访问时，这个方法并不在 Proxy 的拦截白名单里（或者方法内部的 `this` 指向出现了问题）。

直接 `popoverRef.value.hide()` 有时候确实能访问到函数，但调用时 `this` 已经不是原始实例了，导致内部访问 `this.xxx` 失败。

`Reflect.get(target, key)` 的作用是**绕开 Proxy 的拦截，直接从目标对象上取属性**，然后用 `.call(instance)` 把 `this` 绑定回真实实例。

```ts
// 等价于：在原始对象上取 hide，再以 instance 为 this 调用它
const hideFn = Reflect.get(instance, ''hide'')
hideFn.call(instance)
```

---

## 方案二：多个 popover，ref 数组

列表场景下，需要存多个 popover 实例。

```vue
<template>
  <div v-for="(item, index) in list" :key="item.id" class="list-item">
    <span>{{ item.name }}</span>

    <el-popover
      :ref="(el) => setPopoverRef(el, index)"
      :width="260"
      trigger="click"
    >
      <template #default>
        <p>确认修改「{{ item.name }}」？</p>
        <div class="popover-actions">
          <el-button size="small" type="primary" @click="handleConfirm(index)">
            确认
          </el-button>
          <el-button size="small" @click="closePopover(index)">取消</el-button>
        </div>
      </template>
      <template #reference>
        <el-button size="small">修改</el-button>
      </template>
    </el-popover>
  </div>
</template>

<script setup lang="ts">
import { ref } from ''vue''
import { ElPopover } from ''element-plus''

interface ListItem {
  id: number
  name: string
}

const list = ref<ListItem[]>([
  { id: 1, name: ''项目 A'' },
  { id: 2, name: ''项目 B'' },
  { id: 3, name: ''项目 C'' },
])

// 用对象（而不是数组）存 ref，避免列表增删时索引错位
const popoverRefs = ref<Record<number, InstanceType<typeof ElPopover>>>({})

function setPopoverRef(el: unknown, index: number) {
  if (el) {
    popoverRefs.value[index] = el as InstanceType<typeof ElPopover>
  } else {
    // el 为 null 时说明组件已卸载，清理引用
    delete popoverRefs.value[index]
  }
}

function closePopover(index: number) {
  const instance = popoverRefs.value[index]
  if (!instance) return
  Reflect.get(instance, ''hide'').call(instance)
}

function handleConfirm(index: number) {
  const item = list.value[index]
  console.log(''确认修改：'', item.name)
  // 业务逻辑...
  closePopover(index)
}
</script>

<style scoped>
.list-item {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 8px 0;
}

.popover-actions {
  display: flex;
  gap: 8px;
  justify-content: flex-end;
  margin-top: 8px;
}
</style>
```

### 为什么用对象而不是数组

```ts
// ❌ 用数组的问题：列表删除第 1 项后，索引全部错位
const popoverRefs = ref<InstanceType<typeof ElPopover>[]>([])

// ✅ 用对象存，key 是稳定的 index（或更好：item.id）
const popoverRefs = ref<Record<number, InstanceType<typeof ElPopover>>>({})
```

如果列表项有稳定的 `id`，把 key 换成 `item.id` 更可靠：

```ts
function setPopoverRef(el: unknown, id: number) {
  if (el) {
    popoverRefs.value[id] = el as InstanceType<typeof ElPopover>
  } else {
    delete popoverRefs.value[id]
  }
}
```

---

## 完整示例：带关闭其他 popover 的版本

点击某一行时，先关闭所有已打开的 popover，再让当前的弹出（避免多个同时展示）：

```vue
<template>
  <el-table :data="tableData">
    <el-table-column prop="name" label="名称" />
    <el-table-column label="操作" width="120">
      <template #default="{ row, $index }">
        <el-popover
          :ref="(el) => setPopoverRef(el, row.id)"
          placement="left"
          :width="200"
          trigger="click"
          @show="closeOthers(row.id)"
        >
          <template #default>
            <el-button
              type="danger"
              size="small"
              @click="handleDelete(row, $index)"
            >
              确认删除
            </el-button>
          </template>
          <template #reference>
            <el-button type="text" size="small">删除</el-button>
          </template>
        </el-popover>
      </template>
    </el-table-column>
  </el-table>
</template>

<script setup lang="ts">
import { ref } from ''vue''
import { ElPopover, ElMessage } from ''element-plus''

const tableData = ref([
  { id: 1, name: ''记录 A'' },
  { id: 2, name: ''记录 B'' },
  { id: 3, name: ''记录 C'' },
])

const popoverRefs = ref<Record<number, InstanceType<typeof ElPopover>>>({})

function setPopoverRef(el: unknown, id: number) {
  if (el) {
    popoverRefs.value[id] = el as InstanceType<typeof ElPopover>
  } else {
    delete popoverRefs.value[id]
  }
}

// 关闭除 excludeId 之外的所有 popover
function closeOthers(excludeId: number) {
  for (const [id, instance] of Object.entries(popoverRefs.value)) {
    if (Number(id) !== excludeId && instance) {
      Reflect.get(instance, ''hide'').call(instance)
    }
  }
}

function handleDelete(row: { id: number; name: string }, index: number) {
  // 关闭当前 popover
  Reflect.get(popoverRefs.value[row.id], ''hide'').call(popoverRefs.value[row.id])
  tableData.value.splice(index, 1)
  ElMessage.success(`已删除：${row.name}`)
}
</script>
```

`@show` 事件在 popover 打开时触发，此时关闭其他的，体验上比较自然。

---

## 小结

| 场景 | 方案 |
|------|------|
| 单个 popover，手动关闭 | `ref` + `Reflect.get(instance, ''hide'').call(instance)` |
| 多个 popover，关闭指定一个 | `ref` 对象（key 用 id）+ 同上 |
| 打开一个时关闭其他 | `@show` 事件里遍历关闭其他实例 |

核心是两点：
1. 不要维护 `visible` 数组，复杂度不值得。
2. 直接 `.hide()` 因为 Vue3 Proxy 可能失效，用 `Reflect.get` 绕过去。
',
    word_count = 1322
WHERE slug = 'element-plus-popover-hide';

UPDATE posts
SET description = '使用 Vite+ 统一工具链（vp）一条命令搭建 Vue3 全家桶，涵盖按需导入、Pinia store、路由配置，以及常见坑的解决方案。',
    content = '## 什么是 Vite+（vp）

[Vite+](https://viteplus.dev) 是 VoidZero 推出的统一 Web 工具链，把 Vite、Vitest、Oxlint、Rolldown、tsdown 集成到一个 `vp` 命令里。Node.js 版本管理、包管理器检测、dev/build/test 全部通过 `vp` 统一入口，不需要分别装多个工具。

```bash
# 安装（Linux / macOS）
curl -fsSL https://vite.plus | bash

# 验证
vp --version
```

---

## 1. 创建项目

`vp create vue` 底层调用 `create-vue`，支持交互式选项，一次性把 TypeScript、Pinia、Vue Router 全勾上：

```bash
# 交互式（推荐，会问你要不要 TS/Router/Pinia 等）
vp create vue

# 非交互式（全部选 yes，直接得到完整骨架）
vp create vue -- --ts --router --pinia --eslint
```

进入项目目录，安装依赖：

```bash
cd my-app
npm install    # 或 pnpm install / yarn
```

---

## 2. 安装 Element Plus

```bash
npm install element-plus
```

### 完整引入（简单但体积大）

在 `main.ts` 中：

```ts
import { createApp } from ''vue''
import ElementPlus from ''element-plus''
import ''element-plus/dist/index.css''
import App from ''./App.vue''

const app = createApp(App)
app.use(ElementPlus)
app.mount(''#app'')
```

### 按需引入（推荐：自动导入，零配置）

安装 `unplugin-vue-components` 和 `unplugin-auto-import`：

```bash
npm install -D unplugin-vue-components unplugin-auto-import
```

修改 `vite.config.ts`：

```ts
import { defineConfig } from ''vite''
import vue from ''@vitejs/plugin-vue''
import AutoImport from ''unplugin-auto-import/vite''
import Components from ''unplugin-vue-components/vite''
import { ElementPlusResolver } from ''unplugin-vue-components/resolvers''

export default defineConfig({
  plugins: [
    vue(),
    AutoImport({
      resolvers: [ElementPlusResolver()],
      // 自动导入 Vue 相关函数：ref, reactive, computed 等
      imports: [''vue'', ''vue-router'', ''pinia''],
      dts: ''src/auto-imports.d.ts'',
    }),
    Components({
      resolvers: [ElementPlusResolver()],
      dts: ''src/components.d.ts'',
    }),
  ],
})
```

配置后，在模板中直接使用 Element Plus 组件，无需 import：

```vue
<template>
  <el-button type="primary" @click="handleClick">点击</el-button>
  <el-input v-model="inputVal" placeholder="请输入" />
</template>

<script setup lang="ts">
// ref、reactive 等也自动导入，无需手写 import
const inputVal = ref('''')
const handleClick = () => {
  ElMessage.success(''操作成功'')
}
</script>
```

---

## 3. 完整的 vite.config.ts

```ts
import { defineConfig } from ''vite''
import vue from ''@vitejs/plugin-vue''
import AutoImport from ''unplugin-auto-import/vite''
import Components from ''unplugin-vue-components/vite''
import { ElementPlusResolver } from ''unplugin-vue-components/resolvers''
import { fileURLToPath, URL } from ''node:url''

export default defineConfig({
  plugins: [
    vue(),
    AutoImport({
      resolvers: [ElementPlusResolver()],
      imports: [''vue'', ''vue-router'', ''pinia''],
      dts: ''src/auto-imports.d.ts'',
      eslintrc: {
        enabled: true,     // 生成 ESLint 配置，避免 no-undef 警告
        filepath: ''.eslintrc-auto-import.json'',
      },
    }),
    Components({
      resolvers: [ElementPlusResolver()],
      dts: ''src/components.d.ts'',
    }),
  ],
  resolve: {
    alias: {
      ''@'': fileURLToPath(new URL(''./src'', import.meta.url)),
    },
  },
  server: {
    port: 3000,
    open: true,
    proxy: {
      ''/api'': {
        target: ''http://localhost:8080'',
        changeOrigin: true,
        rewrite: (path) => path.replace(/^\/api/, ''''),
      },
    },
  },
  build: {
    outDir: ''dist'',
    sourcemap: false,
    rollupOptions: {
      output: {
        // 代码分割：第三方库单独打包
        manualChunks: {
          ''vue-vendor'': [''vue'', ''vue-router'', ''pinia''],
          ''element-plus'': [''element-plus''],
        },
      },
    },
  },
})
```

---

## 4. Pinia Store 完整示例

### 定义 Store

```ts
// src/stores/user.ts
import { defineStore } from ''pinia''

interface UserInfo {
  id: number
  name: string
  email: string
  avatar: string
  roles: string[]
}

interface UserState {
  userInfo: UserInfo | null
  token: string
  isLoading: boolean
}

export const useUserStore = defineStore(''user'', {
  state: (): UserState => ({
    userInfo: null,
    token: localStorage.getItem(''token'') || '''',
    isLoading: false,
  }),

  getters: {
    isLoggedIn: (state) => !!state.token,
    userName: (state) => state.userInfo?.name ?? ''未登录'',
    hasRole: (state) => (role: string) => state.userInfo?.roles.includes(role) ?? false,
  },

  actions: {
    async login(username: string, password: string) {
      this.isLoading = true
      try {
        // 调用登录 API
        const response = await fetch(''/api/auth/login'', {
          method: ''POST'',
          headers: { ''Content-Type'': ''application/json'' },
          body: JSON.stringify({ username, password }),
        })
        const data = await response.json()
        this.token = data.token
        this.userInfo = data.userInfo
        localStorage.setItem(''token'', data.token)
      } finally {
        this.isLoading = false
      }
    },

    logout() {
      this.token = ''''
      this.userInfo = null
      localStorage.removeItem(''token'')
    },

    async fetchUserInfo() {
      if (!this.token) return
      const response = await fetch(''/api/user/info'', {
        headers: { Authorization: `Bearer ${this.token}` },
      })
      this.userInfo = await response.json()
    },
  },
})
```

### 在组件中使用（storeToRefs）

```vue
<template>
  <div>
    <p v-if="isLoggedIn">欢迎，{{ userName }}</p>
    <el-button v-else @click="handleLogin" :loading="isLoading">
      登录
    </el-button>
    <el-button v-if="isLoggedIn" @click="handleLogout">退出</el-button>
  </div>
</template>

<script setup lang="ts">
import { useUserStore } from ''@/stores/user''
import { storeToRefs } from ''pinia''

const userStore = useUserStore()

// storeToRefs：将 state 和 getter 解构为响应式 ref
// 注意：actions 不能用 storeToRefs，直接从 store 解构
const { isLoggedIn, userName, isLoading } = storeToRefs(userStore)
const { login, logout } = userStore

const handleLogin = async () => {
  await login(''admin'', ''password123'')
  ElMessage.success(''登录成功'')
}

const handleLogout = () => {
  logout()
  ElMessage.info(''已退出登录'')
}
</script>
```

### Composition API 风格的 Store（推荐）

```ts
// src/stores/counter.ts
import { defineStore } from ''pinia''
import { ref, computed } from ''vue''

export const useCounterStore = defineStore(''counter'', () => {
  // state
  const count = ref(0)
  const name = ref(''Counter'')

  // getters（computed）
  const doubleCount = computed(() => count.value * 2)

  // actions
  function increment() {
    count.value++
  }

  function decrement() {
    count.value--
  }

  async function incrementAsync() {
    await new Promise((resolve) => setTimeout(resolve, 500))
    count.value++
  }

  return { count, name, doubleCount, increment, decrement, incrementAsync }
})
```

---

## 5. Vue Router 4 配置

### 路由文件

```ts
// src/router/index.ts
import { createRouter, createWebHistory, type RouteRecordRaw } from ''vue-router''
import { useUserStore } from ''@/stores/user''

// 懒加载路由（推荐：只在访问时才加载对应 chunk）
const routes: RouteRecordRaw[] = [
  {
    path: ''/'',
    name: ''Layout'',
    component: () => import(''@/layouts/DefaultLayout.vue''),
    children: [
      {
        path: '''',
        name: ''Home'',
        component: () => import(''@/views/HomeView.vue''),
        meta: { title: ''首页'', requiresAuth: false },
      },
      {
        path: ''dashboard'',
        name: ''Dashboard'',
        component: () => import(''@/views/DashboardView.vue''),
        meta: { title: ''仪表盘'', requiresAuth: true },
      },
      {
        path: ''users'',
        name: ''Users'',
        component: () => import(''@/views/UsersView.vue''),
        meta: { title: ''用户管理'', requiresAuth: true, roles: [''admin''] },
      },
    ],
  },
  {
    path: ''/login'',
    name: ''Login'',
    component: () => import(''@/views/LoginView.vue''),
    meta: { title: ''登录'', requiresAuth: false },
  },
  {
    path: ''/:pathMatch(.*)*'',
    name: ''NotFound'',
    component: () => import(''@/views/NotFound.vue''),
  },
]

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes,
  scrollBehavior(to, from, savedPosition) {
    if (savedPosition) {
      return savedPosition
    }
    return { top: 0 }
  },
})

// 全局路由守卫
router.beforeEach(async (to, from, next) => {
  // 设置页面标题
  document.title = to.meta.title ? `${to.meta.title} - My App` : ''My App''

  const userStore = useUserStore()

  // 需要登录的页面
  if (to.meta.requiresAuth && !userStore.isLoggedIn) {
    next({ name: ''Login'', query: { redirect: to.fullPath } })
    return
  }

  // 已登录不能访问登录页
  if (to.name === ''Login'' && userStore.isLoggedIn) {
    next({ name: ''Dashboard'' })
    return
  }

  next()
})

export default router
```

---

## 6. TypeScript 类型扩充

### 扩充路由 meta 类型

```ts
// src/types/router.d.ts
import ''vue-router''

declare module ''vue-router'' {
  interface RouteMeta {
    title?: string
    requiresAuth?: boolean
    roles?: string[]
    keepAlive?: boolean
    icon?: string
  }
}
```

### 扩充全局属性

```ts
// src/types/global.d.ts

// 扩充 window 对象
declare global {
  interface Window {
    __APP_CONFIG__: {
      apiBaseUrl: string
      version: string
    }
  }
}

// 给 Vue 组件实例添加全局属性
declare module ''vue'' {
  interface ComponentCustomProperties {
    $filters: {
      formatDate: (date: Date) => string
      formatMoney: (amount: number) => string
    }
  }
}

export {}
```

### 环境变量类型

```ts
// src/types/env.d.ts
/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_APP_TITLE: string
  readonly VITE_API_BASE_URL: string
  readonly VITE_APP_ENV: ''development'' | ''staging'' | ''production''
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}
```

---

## 7. 项目目录结构最佳实践

```text
my-app/
├── public/                   # 静态资源（不经过 Vite 处理）
│   └── favicon.ico
├── src/
│   ├── api/                  # API 请求层
│   │   ├── http.ts           # axios 实例配置
│   │   ├── user.ts           # 用户相关 API
│   │   └── index.ts          # 统一导出
│   ├── assets/               # 静态资源（经 Vite 处理）
│   │   ├── images/
│   │   └── styles/
│   │       ├── variables.scss
│   │       └── global.scss
│   ├── components/           # 通用组件
│   │   ├── common/           # 公共基础组件
│   │   └── business/         # 业务组件
│   ├── composables/          # 组合式函数（hooks）
│   │   ├── useRequest.ts
│   │   └── useTheme.ts
│   ├── layouts/              # 布局组件
│   │   ├── DefaultLayout.vue
│   │   └── AuthLayout.vue
│   ├── router/
│   │   └── index.ts
│   ├── stores/               # Pinia stores
│   │   ├── user.ts
│   │   ├── app.ts
│   │   └── index.ts
│   ├── types/                # TypeScript 类型定义
│   │   ├── api.d.ts
│   │   ├── router.d.ts
│   │   ├── env.d.ts
│   │   └── global.d.ts
│   ├── utils/                # 工具函数
│   │   ├── format.ts
│   │   └── storage.ts
│   ├── views/                # 页面组件
│   │   ├── HomeView.vue
│   │   ├── DashboardView.vue
│   │   └── LoginView.vue
│   ├── App.vue
│   ├── main.ts
│   ├── auto-imports.d.ts     # 自动生成（unplugin-auto-import）
│   └── components.d.ts       # 自动生成（unplugin-vue-components）
├── .env                      # 环境变量
├── .env.development
├── .env.production
├── vite.config.ts
├── tsconfig.json
└── package.json
```

---

## 8. 常见报错和解决方案

### 报错 1：找不到模块 ''element-plus''

```text
Cannot find module ''element-plus'' or its corresponding type declarations.
```

**解决**：确保安装了 element-plus 和类型声明：

```bash
npm install element-plus
```

Element Plus 自带 TypeScript 类型，不需要单独安装 @types。

### 报错 2：ElMessage 未定义

使用 `unplugin-auto-import` 后，`ElMessage`、`ElMessageBox` 等应该自动导入，但有时需要重启 TS 服务：

```bash
# 在 VSCode 中：Ctrl+Shift+P → TypeScript: Restart TS Server
```

或者手动在需要的文件中引入：

```ts
import { ElMessage } from ''element-plus''
```

### 报错 3：Pinia 报错 "getActivePinia was called with no active Pinia"

在 router.beforeEach 中使用 store 时，需要确保 Pinia 已经在 createApp 时挂载：

```ts
// main.ts - 顺序很重要
const app = createApp(App)
app.use(createPinia())   // 必须在 router 之前
app.use(router)
app.mount(''#app'')
```

### 报错 4：路由懒加载在开发模式下很慢

这是正常现象，Vite 在开发模式下按需编译。生产构建后每个路由会生成独立 chunk，加载速度正常。

### 报错 5：storeToRefs 导致响应式丢失

直接解构 store（不使用 storeToRefs）会导致响应式丢失：

```ts
// ❌ 错误：这样 count 不是响应式的
const { count } = useCounterStore()

// ✅ 正确：使用 storeToRefs
const { count } = storeToRefs(useCounterStore())
```

注意：actions 不能用 storeToRefs，直接解构即可：

```ts
const store = useCounterStore()
const { count } = storeToRefs(store)    // state/getter 用 storeToRefs
const { increment } = store              // action 直接解构
```

### 报错 6：TypeScript 报错 "模块 ''@/xxx'' 无法找到"

检查 `tsconfig.json` 是否配置了路径别名：

```json
{
  "compilerOptions": {
    "baseUrl": ".",
    "paths": {
      "@/*": ["src/*"]
    }
  }
}
```

`vite.config.ts` 中的 `resolve.alias` 和 `tsconfig.json` 中的 `paths` 需要同步配置。

---

## 总结

这套组合（Vite + Vue3 + TypeScript + Element Plus + Pinia + Vue Router）是 2024 年 Vue 生态最主流的选型：

- **开发体验**：Vite 的 HMR 极快，TypeScript 提供类型安全
- **UI**：Element Plus 组件丰富，按需引入零配置
- **状态管理**：Pinia 比 Vuex 更简洁，完整的 TypeScript 支持
- **路由**：Vue Router 4 的懒加载和路由守卫满足企业级需求

按照本文的配置搭建，可以得到一个生产可用的前端项目骨架。
',
    word_count = 1962
WHERE slug = 'vite-vue3-ts-elementplus-pinia';

UPDATE posts
SET description = '分析 CEF（Chromium Embedded Framework）集成时出现的 LNK2038 _ITERATOR_DEBUG_LEVEL 链接错误，从根本原因到解决方案的完整指南。',
    content = '在使用 Chromium Embedded Framework（CEF）开发桌面应用时，你可能会遇到一个令人头疼的链接错误：

```text
error LNK2038: mismatch detected for ''_ITERATOR_DEBUG_LEVEL'': value ''0'' doesn''t match value ''2'' in xxx.obj
```

这个错误在混合 Debug/Release 构建时尤其常见。本文深入分析其根因，并给出完整的解决方案。

## CEF 编译背景

CEF（Chromium Embedded Framework）是 Google Chromium 浏览器的嵌入式版本，允许开发者将 Chromium 渲染引擎集成到 C++ 应用中。CEF 提供预编译的二进制包，包含：

- `libcef.dll` / `libcef.lib` — 核心动态链接库
- `libcef_dll_wrapper.lib` — C++ 封装静态库（需要你自己编译）
- 各种资源文件、locale 文件等

其中 `libcef_dll_wrapper` 是关键：你需要用与你的项目**相同的编译配置**来编译它，否则就会出现 `_ITERATOR_DEBUG_LEVEL` 不匹配等错误。

## _ITERATOR_DEBUG_LEVEL 是什么？

`_ITERATOR_DEBUG_LEVEL`（简称 IDL）是 MSVC（Visual C++）运行时库中的一个预处理器宏，用于控制 STL 迭代器的调试检查级别：

| 值 | 含义 | 适用场景 |
|----|------|----------|
| `0` | 禁用所有迭代器调试 | Release 构建 |
| `1` | 启用部分检查（仅 SCL=0 时有效） | 特殊优化场景 |
| `2` | 启用完整迭代器调试 | Debug 构建（默认） |

在 Debug 模式下，MSVC 默认将 `_ITERATOR_DEBUG_LEVEL` 设为 `2`，会对每次迭代器操作进行边界检查、失效检查等，能帮助发现 bug，但性能开销较大。

在 Release 模式下，默认为 `0`，禁用所有检查以获得最大性能。

这个宏被编译进了**每个翻译单元（.obj 文件）的元数据**中。链接器在合并 .obj 时会检查所有模块的 IDL 值是否一致，不一致就报 LNK2038。

## Debug vs Release 库混用问题

### 为什么会发生混用？

最常见的场景：

1. **你的项目是 Debug 模式**（`_ITERATOR_DEBUG_LEVEL=2`）
2. **你下载的 CEF 预编译包是 Release 版**（IDL=0）
3. 链接时两者冲突 → LNK2038

或者反过来：

1. 你的项目是 Release 模式
2. 但你误用了 CEF 的 Debug 版 `libcef_dll_wrapper.lib`

还有一种情况：同一个解决方案里，不同项目的运行时库设置不一致（`/MD` vs `/MDd` vs `/MT` vs `/MTd`）。

### 具体报错信息解读

```text
error LNK2038: mismatch detected for ''_ITERATOR_DEBUG_LEVEL'': 
  value ''0'' doesn''t match value ''2'' in MainApp.obj
```

- `value ''0''`：某个 .lib 里的 IDL 值（通常是 CEF 的 Release 库）
- `value ''2''`：你的 .obj 文件里的 IDL 值（Debug 构建）
- `MainApp.obj`：冲突发生的翻译单元

类似的 LNK2038 错误还可能涉及：
- `_STATIC_CPPLIB`
- `RuntimeLibrary`（`/MD` vs `/MT`）
- `_CRT_SECURE_NO_WARNINGS`

这些都是链接器检查的"命名对象"（named objects），任何不匹配都会报错。

## 解决方案

### 方案一：统一使用同一类型的 CEF 包（推荐）

**Debug 项目 → 使用 CEF Debug 包**
**Release 项目 → 使用 CEF Release 包**

CEF 官方下载页（https://cef-builds.spotifycdn.com/index.html）提供了每个平台的 Debug 和 Release 两种包。确保你下载并使用正确的版本。

在 CMake 中按构建类型选择：

```cmake
if(CMAKE_BUILD_TYPE STREQUAL "Debug")
    set(CEF_ROOT "${CMAKE_SOURCE_DIR}/third_party/cef_debug")
else()
    set(CEF_ROOT "${CMAKE_SOURCE_DIR}/third_party/cef_release")
endif()
```

### 方案二：重新编译 libcef_dll_wrapper

CEF 包里附带了 `libcef_dll_wrapper` 的源码，你需要用**与你的主项目完全相同的配置**来编译它。

```cmake
# 确保 wrapper 库与主项目使用相同的运行时库
add_subdirectory("${CEF_ROOT}/libcef_dll" libcef_dll_wrapper)

# 在 Windows 上强制统一运行时库
if(MSVC)
    # 对 wrapper 库应用相同的运行时配置
    set_property(TARGET libcef_dll_wrapper PROPERTY
        MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
endif()
```

### 方案三：条件编译——在 Release 模式禁用迭代器调试

如果你确实需要在 Release 版 CEF 上链接，但你的项目本身是 Debug 模式（比如你只是想调试自己的代码），可以手动将 IDL 降为 0：

```cmake
if(MSVC)
    # 警告：这会禁用 STL 迭代器安全检查，仅用于解决链接问题
    add_compile_definitions(_ITERATOR_DEBUG_LEVEL=0)
endif()
```

或者在代码中：

```cpp
// stdafx.h 或 pch.h 的最顶部
#define _ITERATOR_DEBUG_LEVEL 0
#include <vector>
#include <string>
// ...
```

**注意**：这个方案会使整个项目失去迭代器安全检查，不推荐长期使用。

### 方案四：per-target 配置（精细控制）

```cmake
# 只对特定 target 调整
target_compile_definitions(MyApp PRIVATE
    $<$<CONFIG:Debug>:_ITERATOR_DEBUG_LEVEL=0>
)
```

## 完整 CMakeLists.txt 示例

以下是一个处理 CEF 集成的完整 CMake 配置示例：

```cmake
cmake_minimum_required(VERSION 3.20)
project(MyCEFApp)

set(CMAKE_CXX_STANDARD 17)

# ========== CEF 配置 ==========
# 根据构建类型选择 CEF 包
if(CMAKE_BUILD_TYPE STREQUAL "Debug" OR 
   (CMAKE_CONFIGURATION_TYPES AND "Debug" IN_LIST CMAKE_CONFIGURATION_TYPES))
    set(CEF_PACKAGE_DIR "${CMAKE_SOURCE_DIR}/cef/debug")
else()
    set(CEF_PACKAGE_DIR "${CMAKE_SOURCE_DIR}/cef/release")
endif()

set(CEF_ROOT "${CEF_PACKAGE_DIR}")
set(CMAKE_MODULE_PATH ${CMAKE_MODULE_PATH} "${CEF_ROOT}/cmake")

find_package(CEF REQUIRED)

# ========== 运行时库统一 ==========
if(MSVC)
    # 使用动态运行时库（/MD 或 /MDd）
    cmake_policy(SET CMP0091 NEW)
    set(CMAKE_MSVC_RUNTIME_LIBRARY 
        "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
endif()

# ========== libcef_dll_wrapper ==========
add_subdirectory(${CEF_LIBCEF_DLL_WRAPPER_PATH} libcef_dll_wrapper)

# 确保 wrapper 使用相同的运行时库
if(MSVC)
    set_target_properties(libcef_dll_wrapper PROPERTIES
        MSVC_RUNTIME_LIBRARY 
        "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL"
    )
endif()

# ========== 主程序 ==========
add_executable(MyCEFApp WIN32
    src/main.cpp
    src/app.cpp
    src/browser_handler.cpp
)

target_include_directories(MyCEFApp PRIVATE
    ${CEF_ROOT}
    ${CEF_ROOT}/include
)

target_link_libraries(MyCEFApp PRIVATE
    libcef_dll_wrapper
    ${CEF_LIB_DEBUG}   # 自动根据 config 选择
)

# ========== 调试：打印配置信息 ==========
message(STATUS "Build type: ${CMAKE_BUILD_TYPE}")
message(STATUS "CEF root: ${CEF_ROOT}")
message(STATUS "MSVC runtime: ${CMAKE_MSVC_RUNTIME_LIBRARY}")
```

## 验证配置是否正确

编译前可以用以下方式验证：

```powershell
# 查看 .obj 文件的命名对象
dumpbin /DIRECTIVES your_file.obj | findstr ITERATOR
dumpbin /DIRECTIVES cef_wrapper.lib | findstr ITERATOR
```

两者输出应该一致，例如都是：
```text
/FAILIFMISMATCH:"_ITERATOR_DEBUG_LEVEL=2"
```

## 踩坑总结

1. **不要混用 Debug/Release 的 CEF 包**：这是 LNK2038 最常见的根因，也是最容易忽视的。

2. **libcef_dll_wrapper 必须重新编译**：不能直接用 CEF 包里预编译的 wrapper，除非你的项目配置与 CEF 官方构建完全一致。

3. **运行时库要统一**：所有 target 的 `/MD`、`/MDd`、`/MT`、`/MTd` 必须一致，否则会有类似的 LNK2038（RuntimeLibrary mismatch）。

4. **多配置项目要小心**：Visual Studio 的 Debug/Release 配置在同一个 .sln 里，如果某个项目忘记配置，很容易出现混用。

5. **第三方库也要检查**：不只是 CEF，任何第三方 .lib 都要确认其编译配置与你的项目一致。

6. **CMake 的 `CMAKE_MSVC_RUNTIME_LIBRARY`**（CMake 3.15+）是统一运行时库最优雅的方式，强烈推荐使用。

遵循这些原则，LNK2038 问题就能彻底解决，让你的 CEF 集成之路顺畅许多。
',
    word_count = 1502
WHERE slug = 'cef-lnk2038-iterator-debug-level';

UPDATE posts
SET description = '分析 npm install electron 失败的根本原因（下载二进制超时/被墙），通过国内镜像（npmmirror）彻底解决，并介绍多种备选方案和常见错误排查。',
    content = 'Electron 的安装是前端工程师最常碰壁的环节之一，尤其是在国内网络环境下。本文系统梳理根因，并提供 2024-2025 年最新有效的解决方案，覆盖 npm、pnpm、Yarn、Bun 以及 CI/CD 场景。

## Electron 安装为何特殊

### 两阶段安装机制

安装 Electron 不像普通 npm 包那样只下载 JavaScript 代码。它分两个阶段：

**阶段一**：npm 下载 `electron` 包本身（只有几 KB 的 JS 代码和配置）

**阶段二**：`postinstall` 脚本运行 `electron/install.js`，从 GitHub Releases 下载预编译的二进制文件（`electron-vX.X.X-platform-arch.zip`），大小约 100~300 MB。

```text
node_modules/electron/
  install.js         ← postinstall 运行这个
  path.txt           ← 记录已下载的二进制路径
  dist/
    electron         ← 这才是真正的 Electron 可执行文件
    resources/
    ...
```

### 国内网络根因

预编译二进制文件托管在 `https://github.com/electron/electron/releases`。由于众所周知的原因，GitHub Releases 的下载在国内极不稳定：

- 下载速度极慢（可能 10KB/s 甚至更低）
- 频繁超时（默认超时 30s）
- 随机中断

这导致 `npm install` 在 `node_modules/.cache` 阶段挂起，最终以如下错误结束：

```text
RequestError: connect ETIMEDOUT 140.82.114.4:443
  at ClientRequest.<anonymous> (node_modules/got/source/request-as-event-emitter.js:178:14)
  ...

或

× [Electron] Downloading Electron... failed
  Error: read ECONNRESET
```

## 三种解决方案

### 方案一：.npmrc 镜像（最推荐）

在项目根目录（或用户主目录）创建/修改 `.npmrc`：

```ini
# 设置 Electron 镜像
ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/

# 也可以设置 npm registry 镜像
registry=https://registry.npmmirror.com
```

`npmmirror.com`（原淘宝镜像，现官方维护）是目前最稳定的国内镜像，同步 GitHub Releases 通常在几分钟内。

**全局设置（推荐放在 `~/.npmrc`）**：

```bash
npm config set ELECTRON_MIRROR https://npmmirror.com/mirrors/electron/
npm config set registry https://registry.npmmirror.com
```

验证设置：

```bash
npm config get ELECTRON_MIRROR
# 输出：https://npmmirror.com/mirrors/electron/
```

### 方案二：环境变量

不想改 `.npmrc`？可以通过环境变量临时设置：

```bash
# Linux/macOS
export ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/
npm install electron

# Windows PowerShell
$env:ELECTRON_MIRROR = "https://npmmirror.com/mirrors/electron/"
npm install electron

# Windows CMD
set ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/
npm install electron
```

也可以在单次命令中指定（跨平台推荐用 `cross-env`）：

```bash
npx cross-env ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/ npm install
```

### 方案三：手动缓存

如果网络实在无法访问，可以手动下载二进制文件并放到缓存目录。

**1. 确定需要的版本和文件名**：

```bash
# 查看 package.json 中的 electron 版本
cat node_modules/electron/package.json | grep ''"version"''
# 例如："version": "32.0.0"

# 文件名格式
# electron-v{version}-{platform}-{arch}.zip
# 例如：electron-v32.0.0-win32-x64.zip
#       electron-v32.0.0-linux-x64.zip
#       electron-v32.0.0-darwin-arm64.zip
```

**2. 手动下载**（可通过有代理的机器或手机热点下载）：

从 `https://npmmirror.com/mirrors/electron/v32.0.0/` 下载对应平台的 zip 文件。

**3. 放到缓存目录**：

```bash
# Windows
%LOCALAPPDATA%\electron\Cache
# macOS
~/Library/Caches/electron/

# Linux
~/.cache/electron/

# 具体路径可以通过 electron-download 查看：
node -e "const p = require(''path''); console.log(p.join(require(''os'').homedir(), ''.cache'', ''electron''))"
```

将下载的 zip 文件直接放入以上目录，重新运行 `npm install`，install.js 会检测到本地缓存并跳过下载。

## pnpm 的对应方案

pnpm 使用相同的环境变量：

```bash
# .npmrc（pnpm 也读取）
ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/

# 或环境变量
ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/ pnpm install
```

pnpm 特有的配置（`~/.pnpmfile.cjs` 或 `.pnpmrc`）：

```ini
# .pnpmrc
electron_mirror=https://npmmirror.com/mirrors/electron/
```

## Yarn 的对应方案

Yarn Classic (v1)：

```bash
# 全局设置
yarn config set ELECTRON_MIRROR https://npmmirror.com/mirrors/electron/

# .yarnrc（项目级）
ELECTRON_MIRROR "https://npmmirror.com/mirrors/electron/"
```

Yarn Berry (v2+)：

```yaml
# .yarnrc.yml
npmRegistryServer: "https://registry.npmmirror.com"

# Electron 镜像通过环境变量设置，Yarn Berry 不支持 .npmrc 中的 ELECTRON_MIRROR
# 在 .env 文件中设置（需要 dotenv 支持），或在 shell 中 export
```

## Bun 的对应方案

Bun 也遵循 `ELECTRON_MIRROR` 环境变量：

```bash
ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/ bun install
```

Bun 的 `bunfig.toml` 配置：

```toml
[install]
registry = "https://registry.npmmirror.com"
# 注意：截至 2024 年底，Bun 不直接在 bunfig.toml 支持 ELECTRON_MIRROR
# 需要通过环境变量设置
```

## CI/CD 配置

### GitHub Actions

```yaml
# .github/workflows/build.yml
name: Build

on: [push]

jobs:
  build:
    runs-on: ubuntu-latest
    
    env:
      # GitHub Actions 网络畅通，不需要镜像
      # 但可以通过 electron/cache 缓存加速
      ELECTRON_CACHE: ${{ github.workspace }}/.cache/electron
      
    steps:
      - uses: actions/checkout@v4
      
      # 缓存 Electron 二进制（大幅减少安装时间）
      - name: Cache Electron
        uses: actions/cache@v4
        with:
          path: ${{ env.ELECTRON_CACHE }}
          key: ${{ runner.os }}-electron-${{ hashFiles(''**/package-lock.json'') }}
          restore-keys: |
            ${{ runner.os }}-electron-
      
      - name: Install dependencies
        run: npm install
        env:
          ELECTRON_CACHE: ${{ env.ELECTRON_CACHE }}
```

### 自建 CI（国内服务器）

```yaml
# 在国内 CI 环境中使用镜像
steps:
  - name: Setup npm mirror
    run: |
      npm config set registry https://registry.npmmirror.com
      npm config set ELECTRON_MIRROR https://npmmirror.com/mirrors/electron/
  
  - name: Install
    run: npm install
```

### Jenkins / GitLab CI

```groovy
// Jenkinsfile
stage(''Install'') {
    environment {
        ELECTRON_MIRROR = ''https://npmmirror.com/mirrors/electron/''
        NPM_CONFIG_REGISTRY = ''https://registry.npmmirror.com''
    }
    steps {
        sh ''npm install''
    }
}
```

```yaml
# .gitlab-ci.yml
variables:
  ELECTRON_MIRROR: "https://npmmirror.com/mirrors/electron/"
  NPM_CONFIG_REGISTRY: "https://registry.npmmirror.com"

install:
  script:
    - npm install
```

## 验证方法

安装成功后验证 Electron 是否可用：

```bash
# 查看安装的 Electron 版本
npx electron --version
# 或
./node_modules/.bin/electron --version

# 验证二进制文件存在
ls node_modules/electron/dist/
# Linux: electron  (可执行文件)
# Windows: electron.exe
# macOS: Electron.app/

# 检查 path.txt（记录实际路径）
cat node_modules/electron/path.txt
```

如果 `path.txt` 存在且内容指向有效的可执行文件，说明安装成功。

## 2024-2025 最新可用镜像

经过实测，以下镜像在 2025 年仍可用（按稳定性排序）：

| 镜像 | URL | 备注 |
|------|-----|------|
| npmmirror（推荐） | `https://npmmirror.com/mirrors/electron/` | 官方维护，同步快 |
| 华为云 | `https://mirrors.huaweicloud.com/electron/` | 速度快 |
| 腾讯云 | `https://mirrors.cloud.tencent.com/electron/` | 稳定 |
| 阿里云 | `https://cdn.npmmirror.com/binaries/electron/` | 同 npmmirror CDN |

**注意**：各镜像的可用性随时间变化，如果某个镜像失效，请先尝试 npmmirror。

## 常见问题排查

```bash
# 查看 install.js 的详细日志
DEBUG=electron-download npm install electron

# 清除缓存重新安装
npm cache clean --force
rm -rf node_modules/electron
npm install electron

# 指定版本安装（有时最新版镜像同步有延迟）
npm install electron@31.0.0

# 网络诊断
curl -I https://npmmirror.com/mirrors/electron/
curl -I https://github.com/electron/electron/releases
```

掌握这些方法，Electron 的安装问题就再也不会困扰你了。
',
    word_count = 1483
WHERE slug = 'npm-electron-install-fix';

UPDATE posts
SET description = '分析 git 大仓库操作时出现 Out of memory malloc failed 的根本原因，通过调整 pack.windowMemory、http.postBuffer 和 git repack 彻底解决。',
    content = '在处理大型 Git 仓库或执行某些 Git 操作时，可能会遇到这个令人抓狂的错误：

```text
fatal: Out of memory, malloc failed (tried to allocate 2359296000 bytes)
```

或者类似的变体：

```text
error: object file .git/objects/xx/xxxxxxxxx is empty
fatal: loose object xx is corrupt
```

本文深入分析这个问题的根本原因，并提供系统化的解决方案。

---

## 错误场景分析

`malloc failed` 错误表示 Git 在尝试分配内存时失败了。这类错误通常发生在：

### 1. 克隆大型仓库

```bash
# 克隆 Linux 内核（约 4GB）
git clone https://github.com/torvalds/linux.git
# → fatal: Out of memory, malloc failed (tried to allocate xxxxx bytes)

# 克隆 Chromium（超大仓库）
git clone https://chromium.googlesource.com/chromium/src.git
```

克隆时 Git 需要下载所有 pack 文件，然后在内存中解析对象图，内存不足时就会崩溃。

### 2. git gc（垃圾回收）

```bash
git gc
# Counting objects: 2000000, done.
# Compressing objects: ...
# fatal: Out of memory, malloc failed
```

`git gc` 会将所有松散对象重新打包，对于有大量历史的仓库，这个过程非常消耗内存。

### 3. git repack

```bash
git repack -a -d -f --depth=250 --window=250
# fatal: Out of memory, malloc failed (tried to allocate 4294967296 bytes)
```

`repack` 时的 `--window` 参数直接影响内存用量——窗口越大，压缩率越高，但内存消耗也越大。

### 4. git log 遍历大量历史

```bash
git log --all --oneline | wc -l
# fatal: Out of memory, malloc failed
```

### 5. 在内存受限环境中运行

- Docker 容器（默认内存限制）
- CI/CD runner（共享资源，内存配额小）
- 低配置 VPS（512MB / 1GB RAM）
- WSL1（共享 Windows 内存，有上限）

---

## 系统内存限制排查

在调整 Git 配置之前，先确认是否是系统层面的限制。

### 检查可用内存

```bash
# 查看当前内存使用
free -h

# 示例输出
#               total        used        free      shared  buff/cache   available
# Mem:           15Gi        8.2Gi       2.1Gi       512Mi       5.2Gi       6.8Gi
# Swap:         2.0Gi        256Mi       1.7Gi
```

`available` 列才是实际可用内存（包含可回收的缓存）。

### 检查 ulimit 限制

```bash
# 查看当前进程的内存限制
ulimit -v    # 虚拟内存上限（KB）
ulimit -m    # 物理内存上限（KB）

# 如果输出 "unlimited"，说明没有 ulimit 限制
# 如果输出一个具体数值（如 2097152 = 2GB），则存在限制

# 临时提高限制（需要 root 或 ulimit 权限）
ulimit -v unlimited
ulimit -m unlimited
```

### 检查 cgroups 限制（容器/CI 环境）

在 Docker 容器或 Kubernetes pod 中：

```bash
# 查看 cgroup v1 内存限制
cat /sys/fs/cgroup/memory/memory.limit_in_bytes

# 查看 cgroup v2 内存限制
cat /sys/fs/cgroup/memory.max

# 查看当前内存使用
cat /sys/fs/cgroup/memory/memory.usage_in_bytes
```

如果输出是一个较小的数字（如 `1073741824` = 1GB），说明容器有内存限制。

### 检查交换空间

```bash
# 查看 swap 状态
swapon --show

# 如果没有 swap，考虑创建一个临时 swap 文件
sudo dd if=/dev/zero of=/swapfile bs=1G count=4
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile

# 临时用完后删除
sudo swapoff /swapfile
sudo rm /swapfile
```

---

## Git 内存相关配置详解

Git 有多个配置项可以控制内存使用，了解它们的含义是解决问题的关键。

### pack.windowMemory

控制 `git repack` / `git gc` 时每个打包线程使用的内存上限。

```bash
# 查看当前值（0 表示不限制）
git config --global pack.windowMemory

# 设置为 256MB
git config --global pack.windowMemory 256m

# 设置为 512MB
git config --global pack.windowMemory 512m
```

**工作原理**：Git 使用滑动窗口算法比较对象之间的相似性（delta 压缩）。窗口越大，找到更好 delta 的概率越高，但内存消耗也线性增加。

### pack.packSizeLimit

控制单个 pack 文件的最大大小。

```bash
# 将 pack 文件限制在 256MB 以内
git config --global pack.packSizeLimit 256m
```

Git 会将大仓库分割成多个小 pack 文件，每个处理更小，内存消耗更低。

### core.packedGitLimit

控制 Git 用于映射（mmap）pack 文件的内存上限。

```bash
# 查看当前值
git config --global core.packedGitLimit

# 设置为 256MB（32位系统推荐）
git config --global core.packedGitLimit 256m

# 设置为 512MB（低内存 64位系统）
git config --global core.packedGitLimit 512m
```

当 pack 文件总大小超过这个限制时，Git 会分批处理，而不是一次性加载。

### core.packedGitWindowSize

控制每次 mmap 操作的窗口大小（影响 pack 文件读取的粒度）。

```bash
# 32位系统推荐
git config --global core.packedGitWindowSize 8m

# 64位系统可以适当增大
git config --global core.packedGitWindowSize 32m
```

### pack.threads

控制打包时使用的线程数。每个线程都会消耗 `pack.windowMemory` 大小的内存。

```bash
# 限制为单线程（内存消耗最小）
git config --global pack.threads 1

# 或者只使用 2 个线程
git config --global pack.threads 2
```

---

## 按内存大小分档的推荐配置

### 极低内存环境（≤ 512MB）

适用于：低配 VPS、受限容器、树莓派

```bash
git config --global pack.windowMemory 64m
git config --global pack.packSizeLimit 64m
git config --global pack.threads 1
git config --global core.packedGitLimit 128m
git config --global core.packedGitWindowSize 4m
```

### 低内存环境（512MB ~ 1GB）

适用于：1GB VPS、内存受限的 CI runner

```bash
git config --global pack.windowMemory 128m
git config --global pack.packSizeLimit 128m
git config --global pack.threads 1
git config --global core.packedGitLimit 256m
git config --global core.packedGitWindowSize 8m
```

### 中等内存环境（1GB ~ 4GB）

适用于：普通开发机、标准 CI runner

```bash
git config --global pack.windowMemory 256m
git config --global pack.packSizeLimit 256m
git config --global pack.threads 2
git config --global core.packedGitLimit 512m
git config --global core.packedGitWindowSize 16m
```

### 充足内存环境（4GB+）

通常不需要特别限制，但如果仍然遇到 OOM：

```bash
git config --global pack.windowMemory 512m
git config --global pack.packSizeLimit 1g
git config --global pack.threads 4
git config --global core.packedGitLimit 2g
git config --global core.packedGitWindowSize 32m
```

---

## .git/config 完整示例

对于特定仓库（不影响全局配置），编辑仓库的 `.git/config`：

```ini
[core]
    repositoryformatversion = 0
    filemode = true
    bare = false
    logallrefupdates = true
    # 内存映射控制
    packedGitLimit = 256m
    packedGitWindowSize = 8m

[pack]
    # 每个线程的内存上限
    windowMemory = 128m
    # 单个 pack 文件大小上限
    packSizeLimit = 256m
    # 线程数（低内存时设为 1）
    threads = 1

[gc]
    # 自动 gc 的触发阈值（降低可避免大量对象积累）
    auto = 256
    # 自动打包的松散对象数量阈值
    autoPackLimit = 50
```

---

## 大仓库 Clone 技巧

对于超大仓库，不一定需要完整克隆所有历史。

### 浅克隆（--depth=1）

```bash
# 只克隆最新一次提交（最省内存和磁盘）
git clone --depth=1 https://github.com/torvalds/linux.git

# 克隆最近 10 次提交
git clone --depth=10 https://github.com/torvalds/linux.git
```

浅克隆后如果需要完整历史：

```bash
# 逐步加深
git fetch --deepen=100

# 完全展开（变成完整仓库）
git fetch --unshallow
```

### 部分克隆（--filter）

Git 2.19+ 支持的 partial clone，只下载需要的对象：

```bash
# 不下载大文件（blob），只保留 tree/commit 对象
git clone --filter=blob:none https://github.com/torvalds/linux.git

# 不下载任何 blob 和 tree，只保留 commit 历史
git clone --filter=tree:0 https://github.com/torvalds/linux.git
```

`--filter=blob:none` 是最实用的选项：克隆时跳过所有文件内容，只有在你 checkout 或访问某个文件时才按需下载。

### 稀疏检出（sparse-checkout）

如果只需要仓库的某个子目录：

```bash
git clone --depth=1 --no-checkout https://github.com/torvalds/linux.git
cd linux

# 启用稀疏检出
git sparse-checkout init --cone

# 只检出 drivers/net 目录
git sparse-checkout set drivers/net

git checkout main
```

### 组合使用（最省内存）

```bash
git clone   --depth=1   --filter=blob:none   --no-tags   https://github.com/torvalds/linux.git
```

---

## CI/CD 环境的特殊处理

### GitHub Actions

```yaml
- name: Checkout
  uses: actions/checkout@v4
  with:
    # 浅克隆
    fetch-depth: 1
    # 或者完整历史（但会占用大量内存）
    # fetch-depth: 0

- name: Configure Git memory
  run: |
    git config --global pack.windowMemory 128m
    git config --global pack.packSizeLimit 128m
    git config --global pack.threads 1
```

### GitLab CI

```yaml
variables:
  GIT_DEPTH: "1"
  GIT_STRATEGY: fetch    # 或 clone

before_script:
  - git config --global pack.windowMemory 128m
  - git config --global pack.threads 1
```

### Jenkins

```groovy
checkout([
  $class: ''GitSCM'',
  extensions: [[$class: ''CloneOption'', depth: 1, shallow: true]],
  // ...
])
```

### Docker 容器中的 Git

如果 CI 跑在内存受限的容器里（如 2GB 限制），还可以：

```bash
# 在容器启动时增加 swap（需要宿主机权限）
# 或者在 docker-compose.yml 中设置 shm_size

# 更简单：直接配置 git 内存限制
git config --global pack.windowMemory 256m
git config --global pack.threads 1
```

---

## 其他排查思路

### 检查磁盘空间

有时候 "Out of memory" 是因为临时文件写满了磁盘（导致 mmap 失败）：

```bash
df -h
df -i    # 检查 inode 使用情况
```

### 检查 .git 目录大小

```bash
du -sh .git/
du -sh .git/objects/
du -sh .git/objects/pack/
```

如果 `.git/objects/` 中有大量松散对象，可以手动触发 gc：

```bash
# 先用保守参数做一次 gc
git gc --aggressive --prune=now
```

### 修复损坏的对象

如果报错是关于损坏的对象：

```bash
# 检查对象完整性
git fsck --full

# 对于 pack 文件中的错误
git verify-pack -v .git/objects/pack/*.idx
```

---

## 总结

遇到 `malloc failed` 错误的处理步骤：

1. **确认是否有系统级限制**：`free -h`、`ulimit -v`、cgroup 限制
2. **快速临时修复**：`git clone --depth=1` 或配置 `pack.windowMemory`
3. **持久化配置**（推荐对所有低内存环境）：
   ```bash
   git config --global pack.windowMemory 128m
   git config --global pack.threads 1
   git config --global core.packedGitLimit 256m
   ```
4. **大仓库优先用浅克隆**：`--depth=1 --filter=blob:none`
5. **CI/CD 环境**：通过 `GIT_DEPTH: 1` 减少克隆深度

通过合理配置，即使在内存有限的环境中，也能顺畅操作大型 Git 仓库。
',
    word_count = 2235
WHERE slug = 'git-out-of-memory';

UPDATE posts
SET description = '详解 VMware Tools 的作用、open-vm-tools 与官方 VMware Tools 的区别，以及在 Ubuntu 虚拟机中安装并生效的完整步骤和常见问题排查。',
    content = 'VMware Tools 是 VMware 虚拟机的增强工具包，安装后可以获得更好的显示分辨率、剪贴板共享、文件拖拽、时间同步等功能。本文介绍在 Linux 虚拟机中安装 `open-vm-tools` 的完整流程，以及常见问题的排查方法。

---

## 背景：VMware Tools 与 open-vm-tools

VMware Tools 有两个版本：

| 版本 | 来源 | 推荐场景 |
|------|------|---------| 
| VMware Tools（官方） | 随 VMware Workstation 附带的 ISO | 旧版 VMware，需要手动安装 |
| open-vm-tools | 开源版本，各发行版官方仓库收录 | **现代 Linux 发行版，推荐使用** |

### 为什么推荐 open-vm-tools 而不是官方 VMware Tools？

1. **无需手动安装**：各大 Linux 发行版的官方仓库都收录了 `open-vm-tools`，一条命令即可安装，不需要挂载 ISO、解压、运行安装脚本。

2. **内核升级不会失效**：官方 VMware Tools 包含内核模块，每次升级内核后都需要重新编译。`open-vm-tools` 使用发行版统一维护的内核模块，随内核自动更新，不需要额外操作。

3. **更好的系统集成**：作为发行版的一部分，`open-vm-tools` 与 systemd、udev 等系统组件集成更好，启动更可靠。

4. **VMware 官方推荐**：VMware 自 2015 年起官方建议在现代 Linux 发行版中使用 `open-vm-tools`，官方 VMware Tools 主要是为无法使用 `open-vm-tools` 的旧系统提供的备选方案。

5. **社区维护活跃**：`open-vm-tools` 在 GitHub 开源，有活跃的社区，安全漏洞修复更及时。

---

## 安装前提条件

1. **VMware Workstation / Fusion / ESXi**：任意版本均可
2. **Linux 虚拟机**：Ubuntu、Debian、CentOS、Fedora 等主流发行版
3. **网络连接**：虚拟机需要能访问软件仓库

---

## Ubuntu / Debian 系安装

### 基础安装

```bash
sudo apt update
sudo apt install open-vm-tools -y
```

### 带图形界面的安装（Desktop 版）

如果虚拟机有桌面环境（GNOME、KDE 等），需要额外安装桌面集成包：

```bash
sudo apt install open-vm-tools-desktop -y
```

这个包提供：
- 窗口自动调整大小
- 拖拽文件支持
- 剪贴板双向同步

### 验证安装

```bash
# 检查服务状态
systemctl status open-vm-tools

# 或者用旧命令
service open-vm-tools status

# 检查工具版本
vmware-toolsd --version
```

正常输出类似：
```text
● open-vm-tools.service - Service for virtual machines hosted on VMware
   Loaded: loaded (/lib/systemd/system/open-vm-tools.service; enabled)
   Active: active (running) since ...
```

---

## CentOS / RHEL / Fedora 系安装

### CentOS 7 / RHEL 7

```bash
sudo yum install open-vm-tools -y

# 带桌面
sudo yum install open-vm-tools-desktop -y

# 启动并设置开机自启
sudo systemctl enable open-vm-tools
sudo systemctl start open-vm-tools
```

### CentOS 8 / RHEL 8 / Fedora

```bash
sudo dnf install open-vm-tools -y

# 带桌面
sudo dnf install open-vm-tools-desktop -y

sudo systemctl enable --now open-vm-tools
```

---

## Arch Linux / Manjaro 安装

```bash
# 安装基础包
sudo pacman -S open-vm-tools

# 带桌面功能
sudo pacman -S open-vm-tools gtkmm3

# 启用服务
sudo systemctl enable --now vmtoolsd
sudo systemctl enable --now vmware-vmblock-fuse
```

Arch 还需要加载内核模块：

```bash
# 立即加载
sudo modprobe -a vmw_balloon vmw_pvscsi vmxnet3 vmw_vmci vmwgfx

# 设置开机加载（编辑 /etc/modules-load.d/vmware.conf）
cat <<EOF | sudo tee /etc/modules-load.d/vmware.conf
vmw_balloon
vmw_pvscsi
vmxnet3
vmw_vmci
vmwgfx
EOF
```

---

## 手动安装方式（无网络环境）

如果虚拟机没有网络连接，可以通过 VMware 提供的 ISO 手动安装。

### 步骤一：挂载 VMware Tools ISO

在 VMware Workstation 菜单中：
**虚拟机 → 安装 VMware Tools**

这会将 VMware Tools 的 ISO 挂载到虚拟机的光驱。

### 步骤二：挂载并解压

```bash
# 创建挂载点
sudo mkdir /mnt/cdrom

# 挂载光驱（通常是 /dev/cdrom 或 /dev/sr0）
sudo mount /dev/cdrom /mnt/cdrom

# 复制安装包
cp /mnt/cdrom/VMwareTools-*.tar.gz /tmp/
cd /tmp

# 解压
tar -xzf VMwareTools-*.tar.gz
```

### 步骤三：运行安装脚本

```bash
cd /tmp/vmware-tools-distrib
sudo ./vmware-install.pl
```

安装脚本会提示一系列问题，通常一路回车使用默认值即可。

### 步骤四：处理内核头文件依赖

如果提示找不到内核头文件：

```bash
# Ubuntu/Debian
sudo apt install linux-headers-$(uname -r) build-essential -y

# CentOS/RHEL
sudo yum install kernel-devel-$(uname -r) gcc make -y
```

然后重新运行安装脚本。

---

## 安装后验证

### 基础验证

```bash
# 检查 open-vm-tools 是否在运行
systemctl is-active open-vm-tools

# 查看详细状态
systemctl status open-vm-tools -l

# 检查进程
ps aux | grep vmtoolsd
```

### 检查内核模块

```bash
# vmhgfs：共享文件夹支持
lsmod | grep vmhgfs

# vmmemctl：内存气球驱动（VMware 动态内存管理）
lsmod | grep vmmemctl

# vmw_balloon：较新内核的内存气球驱动
lsmod | grep vmw_balloon

# vmxnet3：VMware 高性能网络驱动
lsmod | grep vmxnet3
```

### 验证版本信息

```bash
# 查看 open-vm-tools 版本
vmware-toolsd --version

# 或通过包管理器查看
dpkg -l open-vm-tools    # Debian/Ubuntu
rpm -qi open-vm-tools    # CentOS/RHEL
```

---

## 共享文件夹配置（vmhgfs-fuse）

共享文件夹是 VMware 中最实用的功能之一，可以在宿主机和虚拟机之间直接共享目录。

### 在 VMware 中设置共享文件夹

1. 关闭虚拟机（或在运行中添加，但建议关机操作）
2. **虚拟机 → 设置 → 选项 → 共享文件夹**
3. 选择"始终启用"
4. 点击"添加"，选择宿主机上要共享的目录
5. 给共享目录起一个名字（如 `shared`）

### 在虚拟机中挂载共享文件夹

```bash
# 查看可用的共享文件夹列表
vmware-hgfsclient

# 创建挂载点
sudo mkdir -p /mnt/hgfs

# 手动挂载（一次性）
sudo vmhgfs-fuse .host:/ /mnt/hgfs -o allow_other -o uid=$(id -u) -o gid=$(id -g)

# 挂载特定共享目录
sudo vmhgfs-fuse .host:/shared /mnt/shared -o allow_other
```

### 设置开机自动挂载

编辑 `/etc/fstab`，添加：

```text
.host:/   /mnt/hgfs   fuse.vmhgfs-fuse   defaults,allow_other,uid=1000,gid=1000   0   0
```

将 `uid=1000,gid=1000` 替换为你的实际用户 ID（用 `id` 命令查看）。

验证 fstab 配置：

```bash
# 测试挂载（不重启）
sudo mount -a

# 检查是否挂载成功
ls /mnt/hgfs/
```

---

## 剪贴板共享与分辨率自动调整

### 剪贴板双向同步

剪贴板共享需要 `open-vm-tools-desktop` 包和 `vmware-user-suid-wrapper` 进程。

```bash
# 检查 vmware-user 是否在运行
ps aux | grep vmware-user

# 如果没有运行，手动启动
/usr/bin/vmware-user-suid-wrapper &

# 或者
vmware-user &
```

对于 GNOME 桌面，可能还需要：

```bash
# 重启 open-vm-tools 桌面服务
systemctl --user restart vmware-user
```

### 自动调整分辨率

当你调整 VMware 窗口大小时，虚拟机的分辨率应该自动跟随。如果没有自动调整：

```bash
# 检查 vmware-resolutionSet 工具
which vmware-resolutionSet

# 手动触发分辨率更新（通常不需要）
vmware-resolutionSet 1920 1080
```

确认 `vmware-vmblock-fuse` 服务也在运行（负责文件拖拽功能）：

```bash
systemctl status vmware-vmblock-fuse
```

---

## 常见问题排查

### 问题 1：安装后分辨率仍然很低（如 800x600）

**原因**：`open-vm-tools-desktop` 没有安装，或者 `vmware-user` 进程没有运行。

```bash
# 安装桌面包
sudo apt install open-vm-tools-desktop -y

# 重启虚拟机
sudo reboot
```

如果重启后仍然不对：

```bash
# 检查 Xrandr 输出
xrandr

# 强制添加分辨率
xrandr --newmode "1920x1080_60.00" 173.00 1920 2048 2248 2576 1080 1083 1088 1120 -hsync +vsync
xrandr --addmode Virtual1 "1920x1080_60.00"
xrandr --output Virtual1 --mode "1920x1080_60.00"
```

### 问题 2：拖拽文件和剪贴板不工作

这个问题通常在升级 VMware Workstation 后出现。

```bash
# 重启 open-vm-tools 服务
sudo systemctl restart open-vm-tools

# 如果是桌面版，还需要
pkill vmware-user
vmware-user &
```

### 问题 3：共享目录不显示（/mnt/hgfs 为空）

```bash
# 检查 vmhgfs-fuse 是否可用
which vmhgfs-fuse

# 检查共享文件夹是否在 VMware 中启用
vmware-hgfsclient

# 手动重新挂载
sudo umount /mnt/hgfs
sudo vmhgfs-fuse .host:/ /mnt/hgfs -o allow_other
```

如果 `vmhgfs-fuse` 命令不存在：

```bash
# Ubuntu/Debian
sudo apt install open-vm-tools fuse -y

# 确保 fuse 内核模块已加载
sudo modprobe fuse
```

### 问题 4：黑屏或启动后无图形界面

这通常是显卡驱动冲突。在 GRUB 启动参数中添加：

```text
nomodeset
```

然后安装 VMware SVGA 驱动：

```bash
sudo apt install xserver-xorg-video-vmware -y
```

### 问题 5：Ubuntu 22.04+ 服务名变了

在较新的 Ubuntu 版本中，服务名可能是 `open-vm-tools` 或 `vmtoolsd`：

```bash
systemctl status vmtoolsd
# 或
systemctl status open-vm-tools
```

---

## VMware Workstation vs Fusion vs ESXi 的差异

### VMware Workstation（Windows/Linux 宿主机）

- 个人桌面虚拟化产品
- `open-vm-tools` 安装后自动启用共享文件夹、剪贴板、拖拽等功能
- 支持 3D 加速（需要安装 `open-vm-tools-desktop`）

### VMware Fusion（macOS 宿主机）

- Mac 上的 VMware 产品，功能与 Workstation 相近
- 同样推荐使用 `open-vm-tools`
- 共享文件夹挂载方式相同（`vmhgfs-fuse`）
- 有些版本的 Fusion 上剪贴板共享需要额外配置

### VMware ESXi（企业级虚拟化）

在 ESXi 上，`open-vm-tools` 不仅提供桌面功能，还承担重要的企业级职责：

```bash
# ESXi 环境下的额外功能：

# 1. 向 vCenter 汇报 VM 状态（IP、操作系统信息）
vmware-toolsd --cmd "info-get guestinfo.ip"

# 2. 文件系统 quiescing（执行快照时暂停写入，保证一致性）
#    这对数据库类 VM 尤其重要

# 3. 优雅关机/重启（vCenter 发出关机命令时，VM 能正确响应）

# 4. 内存气球（vmmemctl），帮助 ESXi 回收 VM 内存
lsmod | grep vmmemctl
```

**ESXi 生产环境强烈建议安装 open-vm-tools**，否则快照可能不一致，vCenter 也无法获取 VM 的 IP 地址等信息。

---

## 不同场景推荐方案

| 场景 | 推荐方案 |
|------|---------| 
| Ubuntu 20.04+ Desktop | `apt install open-vm-tools-desktop` |
| Ubuntu Server | `apt install open-vm-tools` |
| CentOS 7 | `yum install open-vm-tools` |
| CentOS 8+ / Fedora | `dnf install open-vm-tools` |
| Arch Linux | `pacman -S open-vm-tools` |
| 无网络环境 | 手动挂载 ISO 安装 |
| ESXi 生产环境 | `open-vm-tools`（各发行版仓库版本） |

---

## 卸载 VMware Tools

如果需要从手动安装的 VMware Tools 切换到 open-vm-tools：

```bash
# 卸载手动安装的版本
sudo vmware-uninstall-tools.pl

# 然后安装 open-vm-tools
sudo apt install open-vm-tools open-vm-tools-desktop -y
```

---

## 总结

`open-vm-tools` 是现代 Linux 虚拟机的首选方案，一条命令即可安装：

```bash
# 服务器
sudo apt install open-vm-tools -y

# 桌面
sudo apt install open-vm-tools open-vm-tools-desktop -y
```

安装后重启虚拟机，即可享受自动分辨率调整、双向剪贴板、文件拖拽等功能。如果遇到问题，优先检查服务是否在运行，以及是否安装了对应桌面包。
',
    word_count = 2511
WHERE slug = 'vmware-tools-install';

UPDATE posts
SET description = '系统梳理静态与动态负载均衡算法，涵盖轮询、随机、权重、IP Hash、一致性 Hash、最少连接、最快响应等，并对比 Nginx、Dubbo、Spring Cloud LoadBalancer 的实现差异。',
    content = 'import Chart from ''../../components/Chart.vue''

export const weightedDistData = {
  labels: [''节点 A (weight=3)'', ''节点 B (weight=1)'', ''节点 C (weight=2)''],
  datasets: [{
    label: ''请求占比 %'',
    data: [50, 16.7, 33.3],
    backgroundColor: [
      ''rgba(0,212,255,0.75)'',
      ''rgba(255,0,170,0.75)'',
      ''rgba(57,255,20,0.75)'',
    ],
    borderColor: [
      ''rgba(0,212,255,1)'',
      ''rgba(255,0,170,1)'',
      ''rgba(57,255,20,1)'',
    ],
    borderWidth: 1,
  }]
}

export const weightedDistOptions = {
  plugins: {
    legend: { display: false },
    tooltip: {
      callbacks: {
        label: (ctx) => ` ${ctx.raw}%`
      }
    }
  },
  scales: {
    x: {
      ticks: { color: ''#8888aa'', font: { family: ''JetBrains Mono'', size: 10 } },
      grid: { color: ''rgba(30,30,48,0.8)'' },
      border: { display: false },
    },
    y: {
      min: 0,
      max: 60,
      ticks: {
        color: ''#8888aa'',
        font: { family: ''JetBrains Mono'', size: 10 },
        callback: (v) => v + ''%''
      },
      grid: { color: ''rgba(30,30,48,0.8)'' },
      border: { display: false },
    }
  }
}

export const algoSupportData = {
  labels: [''轮询'', ''加权轮询'', ''随机'', ''IP Hash'', ''URL Hash'', ''一致性Hash'', ''最少连接'', ''故障重试''],
  datasets: [
    {
      label: ''Nginx'',
      data: [5, 5, 5, 5, 5, 5, 5, 5],
      backgroundColor: ''rgba(0,212,255,0.7)'',
      borderColor: ''rgba(0,212,255,1)'',
      borderWidth: 1,
      borderRadius: 3,
    },
    {
      label: ''Dubbo'',
      data: [5, 5, 5, 0, 0, 5, 5, 5],
      backgroundColor: ''rgba(57,255,20,0.7)'',
      borderColor: ''rgba(57,255,20,1)'',
      borderWidth: 1,
      borderRadius: 3,
    },
    {
      label: ''Spring Cloud LB'',
      data: [5, 2, 5, 0, 0, 0, 0, 5],
      backgroundColor: ''rgba(180,0,255,0.7)'',
      borderColor: ''rgba(180,0,255,1)'',
      borderWidth: 1,
      borderRadius: 3,
    },
  ]
}

export const algoSupportOptions = {
  plugins: {
    legend: {
      labels: { color: ''#c8c8d8'', font: { family: ''JetBrains Mono'', size: 11 } }
    },
    tooltip: {
      callbacks: {
        label: (ctx) => {
          const labels = [''✖️ 不支持'', '''', '''', '''', ''⚠️ 需自定义'', ''✅ 支持'']
          return ` ${ctx.dataset.label}: ${ctx.raw === 5 ? ''✅ 支持'' : ctx.raw === 2 ? ''⚠️ 需自定义'' : ''❌ 不支持''}`
        }
      }
    }
  },
  scales: {
    x: {
      ticks: { color: ''#c8c8d8'', font: { family: ''JetBrains Mono'', size: 9 }, maxRotation: 30 },
      grid: { display: false },
      border: { display: false },
    },
    y: {
      display: false,
      min: 0,
      max: 6,
    }
  }
}

## 什么是负载均衡

负载均衡（Load Balancing）是指将客户端请求按照某种策略分发到多个后端服务节点，目标是：

- **避免单点过载**：防止某一节点 CPU/内存耗尽
- **提升整体吞吐**：充分利用集群资源
- **容灾与高可用**：节点故障时自动剔除，流量转移

负载均衡分为两大类：**静态算法**（不考虑节点实时状态）和**动态算法**（根据节点当前负载调度）。

---

## 静态负载均衡算法

### 1. 轮询（Round Robin）

最简单的算法：请求依次分发给每个节点，循环往复。

```text
请求序列: 1  2  3  4  5  6
节点:     A  B  C  A  B  C
```

**优点**：实现简单，分布均匀（假设节点同质）  
**缺点**：不考虑节点性能差异和请求处理时长

**Nginx 配置**：

```nginx
upstream backend {
    server 192.168.1.10;
    server 192.168.1.11;
    server 192.168.1.12;
    # 默认就是轮询
}
```

---

### 2. 随机（Random）

每次请求随机选择一个节点。大量请求下，统计上接近均匀分布。

**优点**：无状态，实现最简  
**缺点**：小请求量时分布不均

---

### 3. 加权轮询（Weighted Round Robin）

根据节点处理能力分配权重，权重越高分得请求越多。

```text
节点 A: weight=3, 节点 B: weight=1, 节点 C: weight=2
请求分配: A A A B C C A A A B C C ...
```

**适用场景**：集群中机器配置不均等（高配机器分更多流量）

```nginx
upstream backend {
    server 192.168.1.10 weight=3;
    server 192.168.1.11 weight=1;
    server 192.168.1.12 weight=2;
}
```

**weight=3:1:2 的实际请求分配比例：**

<Chart client:only="vue" type="bar" data={weightedDistData} options={weightedDistOptions} height={200} />

---

### 4. IP Hash

对客户端 IP 取哈希，映射到固定节点。同一 IP 的请求始终路由到同一后端。

```text
hash(client_ip) % server_count = 目标节点索引
```

**优点**：天然实现会话保持（Session Sticky），无需额外 Session 共享  
**缺点**：节点增减时映射变化，大量 Session 失效；NAT 场景下多用户共享 IP 导致负载不均

```nginx
upstream backend {
    ip_hash;
    server 192.168.1.10;
    server 192.168.1.11;
}
```

---

### 5. URL Hash

对请求 URL 取哈希，相同 URL 路由到同一节点。

**适用场景**：缓存服务器集群——同一资源固定落在同一节点，提升缓存命中率  
**缺点**：热点 URL 可能导致某节点过载

```nginx
upstream backend {
    hash $request_uri consistent;
    server 192.168.1.10;
    server 192.168.1.11;
}
```

---

### 6. 一致性哈希（Consistent Hashing）

普通哈希的问题：增减节点时，`hash(key) % N` 的 N 变化，几乎所有 key 都需要重新映射。

一致性哈希将所有节点和 key 映射到同一个圆环（0 ~ 2³²），key 顺时针找到的第一个节点即为目标节点。

```text
          0
    ┌─────┼─────┐
  A(90°)  │   C(270°)
          │
        B(180°)

key_hash=120° → 顺时针 → C(270°)
key_hash=200° → 顺时针 → C(270°)
key_hash=300° → 顺时针 → A(90° + 360°)
```

**优点**：增减节点时只影响相邻区间，平均只有 `1/N` 的 key 需要迁移  
**缺点**：节点少时容易分布不均；引入**虚拟节点**（每个物理节点映射多个点）可解决

---

## 动态负载均衡算法

### 7. 最少连接（Least Connections）

将新请求发送给当前**活跃连接数最少**的节点。

```text
节点 A: 活跃连接 100  → 不选
节点 B: 活跃连接 20   → 选择
节点 C: 活跃连接 55   → 不选
```

**优点**：自适应节点处理能力，长连接场景效果好（如 WebSocket）  
**缺点**：需要维护连接计数，有一定开销

```nginx
upstream backend {
    least_conn;
    server 192.168.1.10;
    server 192.168.1.11;
}
```

---

### 8. 加权最少连接（Weighted Least Connections）

综合权重和当前连接数：`score = connections / weight`，选 score 最小的节点。

---

### 9. 最快响应时间（Fastest Response）

选择**近期平均响应时间最短**的节点。需要负载均衡器持续采集各节点的响应时间。

**适用场景**：节点间网络延迟差异大（如多机房混合部署）

---

### 10. 预测（Predictive）

基于历史响应时间和当前趋势**预测**节点下一时刻的负载，选择预测负载最低的节点。

F5 BIG-IP 等商用产品支持此算法。

---

### 11. QoS 感知调度

根据请求的服务等级（优先级）调度，高优先级请求优先发送到性能最好的节点。多用于混合业务场景（在线请求 vs 批处理任务）。

---

## 高级策略

### 灰度发布（Canary Release）

通过权重或请求头将少量流量（1%~10%）路由到新版本节点，验证无误后逐步扩大。

```nginx
upstream backend {
    server prod.example.com  weight=9;
    server canary.example.com weight=1;
}
```

### 版本隔离

按请求头（如 `X-Version`）或 Cookie 将特定用户路由到指定版本，实现 AB 测试或内测。

### 故障隔离（Circuit Breaker）

节点连续失败超过阈值后，临时从轮询中摘除，避免雪崩。常与健康检查配合使用。

---

## 主流框架支持对比

:::warning 注意
Netflix Ribbon 已于 2021 年进入维护模式，Spring Cloud 2020+ 默认切换为 **Spring Cloud LoadBalancer**。新项目不建议继续使用 Ribbon。
:::

| 算法 | Nginx | Dubbo | Spring Cloud LoadBalancer |
|------|-------|-------|---------------------------|
| 轮询 | ✅ 默认 | ✅ | ✅ `RoundRobinLoadBalancer` |
| 加权轮询 | ✅ `weight` | ✅ | ⚠️ 需自定义 |
| 随机 | ✅ | ✅ | ✅ `RandomLoadBalancer` |
| IP Hash | ✅ `ip_hash` | ❌ | ❌ |
| URL Hash | ✅ `hash $uri` | ❌ | ❌ |
| 一致性 Hash | ✅ `consistent` | ✅ | ❌ |
| 最少连接 | ✅ `least_conn` | ✅ `LeastActiveLoadBalance` | ❌ |
| 故障重试 | ✅ `proxy_next_upstream` | ✅ | ✅ `RetryLoadBalancer` |

**三大框架算法支持对比：**

<Chart client:only="vue" type="bar" data={algoSupportData} options={algoSupportOptions} height={220} />

> 注：条形高度表示支持程度：满格=支持，半格=需自定义，空=不支持。

## 选型建议

| 场景 | 推荐算法 |
|------|---------|
| 无状态、同质节点 | 轮询 / 随机 |
| 节点配置差异大 | 加权轮询 |
| 需要 Session 保持 | IP Hash 或 一致性 Hash |
| 缓存集群 | URL Hash + 一致性 Hash |
| 长连接、异步任务 | 最少连接 |
| 多机房、跨地域 | 最快响应时间 |
',
    word_count = 1772
WHERE slug = 'load-balancing-algorithms';

UPDATE posts
SET description = '详解 ATL 宏 CW2A/CA2W 在 Unicode 与 ANSI 之间的字符串转换用法、头文件依赖、USES_CONVERSION 宏的作用与常见陷阱。',
    content = '在 Windows C++ 开发中，字符编码转换是绕不开的话题。ATL（Active Template Library）提供了一套简洁易用的字符串转换宏，其中 `CW2A` 和 `CA2W` 最为常用。本文从 Windows 字符编码历史讲起，深入解析这套转换机制。

## Windows 字符编码历史

### ANSI 时代（Win9x）

早期 Windows 使用 ANSI 字符集（实际是各地区的代码页，如 GBK、Shift-JIS 等）。API 函数有 `A` 后缀版本，如 `CreateWindowA`，接受 `char*` 参数。

### Unicode 时代（WinNT/2000+）

Windows NT 内核原生使用 UTF-16LE（Windows 称之为"Unicode"）。API 函数有 `W` 后缀版本，如 `CreateWindowW`，接受 `wchar_t*` 参数。

现代 Windows 推荐使用 Unicode（W 系列）API。当你包含 `<windows.h>` 并定义 `UNICODE` 宏时，`CreateWindow` 会自动映射到 `CreateWindowW`。

### 字符类型对照

| 类型 | 宽度 | 编码 | 典型用途 |
|------|------|------|----------|
| `char` | 1 字节 | ANSI/UTF-8/GBK | 窄字符，`A` 系列 API |
| `wchar_t` | 2 字节（Windows） | UTF-16LE | 宽字符，`W` 系列 API |
| `TCHAR` | 依编译选项 | ANSI 或 Unicode | 兼容两者（已过时） |
| `CHAR` | 1 字节 | ANSI | Win32 类型别名 |
| `WCHAR` | 2 字节 | UTF-16LE | Win32 类型别名 |

## ATL 转换宏原理

ATL 转换宏（定义在 `<atlconv.h>` 或 `<atlbase.h>`）利用 C++ 栈上的临时对象实现字符串转换。其核心原理：

1. 构造时分配转换缓冲区（小字符串用栈，大字符串用堆）
2. 调用 `MultiByteToWideChar` 或 `WideCharToMultiByte` 进行实际转换
3. 析构时自动释放堆内存（如果用了堆）
4. 提供隐式转换运算符，可直接当作指针使用

宏名称的命名规则：`C{源编码}2{目标编码}[EX]`

- **W** = Wide（宽字符，`wchar_t*`，UTF-16LE）
- **A** = ANSI（窄字符，`char*`，当前 ANSI 代码页）
- **T** = TCHAR（依 `UNICODE` 宏决定）
- **U** = UTF-8（`char*`，UTF-8 编码）
- **OLE** = OLESTR（`OLECHAR*`，通常等同于 `WCHAR*`）
- **EX** 后缀 = 扩展版本，支持显式指定代码页

## 主要宏详解

### CW2A — Wide 转 ANSI

```cpp
#include <atlconv.h>

void Example_CW2A() {
    const wchar_t* wstr = L"Hello, 世界";
    
    // 基本用法：转为系统默认 ANSI 代码页（如 GBK）
    CW2A narrow(wstr);
    printf("ANSI: %s
", (LPCSTR)narrow);  // 或直接 printf("%s", narrow);
    
    // 指定 UTF-8 代码页
    CW2A utf8(wstr, CP_UTF8);
    printf("UTF-8: %s
", (LPCSTR)utf8);
    
    // 用于需要 LPCSTR 的函数
    SomeFunctionNeedingAnsi((LPCSTR)CW2A(wstr));
}
```

### CA2W — ANSI 转 Wide

```cpp
void Example_CA2W() {
    const char* astr = "Hello World";
    
    // 基本用法：从系统默认代码页转 UTF-16
    CA2W wide(astr);
    wprintf(L"Wide: %s
", (LPCWSTR)wide);
    
    // 从 UTF-8 转 UTF-16（现代推荐方式）
    const char* utf8str = u8"Hello, 世界";
    CA2W wideFromUtf8(utf8str, CP_UTF8);
    wprintf(L"From UTF-8: %s
", (LPCWSTR)wideFromUtf8);
    
    // 赋值给 CString
    CStringW cstr = CA2W(astr);
}
```

### CT2A 和 CT2W — TCHAR 转换

```cpp
// CT2A: TCHAR -> ANSI
// CT2W: TCHAR -> Wide
// CA2T: ANSI -> TCHAR
// CW2T: Wide -> TCHAR

void Example_TCHAR() {
    LPCTSTR tstr = _T("Hello");
    
    CT2A ansi(tstr);           // 转为 ANSI
    CT2W wide(tstr);           // 转为 Wide（若已是 Wide 则无操作）
    
    CA2T fromAnsi("Hello");    // ANSI 转 TCHAR
}
```

### CW2CA / CA2CW — Const 版本

加 `C` 表示返回 `const` 指针版本，语义更安全：

```cpp
CW2CA  // const LPSTR
CA2CW  // const LPWSTR
```

通常优先使用带 `C` 的版本，除非你确实需要修改转换结果。

### 完整宏列表

| 宏 | 源类型 | 目标类型 |
|----|--------|----------|
| `CA2W` / `CA2CW` | `char*` (ANSI) | `wchar_t*` |
| `CW2A` / `CW2CA` | `wchar_t*` | `char*` (ANSI) |
| `CA2T` / `CA2CT` | `char*` (ANSI) | `TCHAR*` |
| `CT2A` / `CT2CA` | `TCHAR*` | `char*` (ANSI) |
| `CW2T` / `CW2CT` | `wchar_t*` | `TCHAR*` |
| `CT2W` / `CT2CW` | `TCHAR*` | `wchar_t*` |
| `CA2OLE` | `char*` (ANSI) | `OLECHAR*` |
| `COLE2A` | `OLECHAR*` | `char*` (ANSI) |

## 代码页参数

`EX` 版本或第二参数允许指定代码页：

```cpp
// 常用代码页
CA2W(str, CP_ACP);    // 系统默认 ANSI（通常 GBK in China）
CA2W(str, CP_UTF8);   // UTF-8（强烈推荐）
CA2W(str, CP_OEMCP);  // OEM 代码页（控制台）
CA2W(str, 936);       // 明确指定 GBK
CA2W(str, 65001);     // UTF-8（数字形式）
CA2W(str, 1252);      // Windows-1252（西欧）
```

在现代 Windows 开发中，强烈建议：
- 所有 `char*` 字符串使用 UTF-8 编码
- 转换时明确指定 `CP_UTF8`
- 避免依赖系统默认代码页（`CP_ACP`），因为不同机器可能不同

## 与 WideCharToMultiByte 对比

ATL 宏本质上是对 `MultiByteToWideChar` / `WideCharToMultiByte` 的封装：

```cpp
// 手动方式（WideCharToMultiByte）
std::string WideToUtf8(const std::wstring& wide) {
    if (wide.empty()) return "";
    
    int size = WideCharToMultiByte(
        CP_UTF8, 0,
        wide.c_str(), (int)wide.size(),
        nullptr, 0,
        nullptr, nullptr
    );
    
    std::string result(size, 0);
    WideCharToMultiByte(
        CP_UTF8, 0,
        wide.c_str(), (int)wide.size(),
        &result[0], size,
        nullptr, nullptr
    );
    return result;
}

// ATL 方式（等价，但简洁得多）
std::string WideToUtf8_ATL(const std::wstring& wide) {
    CW2A utf8(wide.c_str(), CP_UTF8);
    return std::string((LPCSTR)utf8);
}
```

| 对比项 | ATL 宏 | WideCharToMultiByte |
|--------|--------|---------------------|
| 代码量 | 极少 | 较多（需两次调用） |
| 安全性 | 高（RAII） | 需手动管理缓冲 |
| 灵活性 | 中 | 高（更多控制标志） |
| 依赖 | 需要 ATL | 仅 Win32 |
| 错误处理 | 有限 | 可通过 GetLastError |
| 性能 | 略有封装开销 | 略高 |

## 常见坑点

### 坑 1：临时对象生命周期

```cpp
// ❌ 危险！CW2A 是临时对象，函数返回后 LPCSTR 悬空
LPCSTR GetNarrow(const wchar_t* wide) {
    return CW2A(wide);  // 返回指向已销毁临时对象的指针！
}

// ✅ 正确：保存对象，再返回指针
void UseNarrow(const wchar_t* wide) {
    CW2A narrow(wide);
    UseString((LPCSTR)narrow);  // 在 narrow 的生命周期内使用
}
```

### 坑 2：nullptr 输入

```cpp
// ❌ 可能崩溃
const wchar_t* wstr = nullptr;
CW2A narrow(wstr);  // ATL 宏通常不处理 nullptr

// ✅ 先检查
if (wstr) {
    CW2A narrow(wstr);
    // ...
}
```

### 坑 3：大字符串的隐式堆分配

ATL 转换宏默认使用固定大小的栈缓冲区（通常 128 字节），超出后切换到堆。这是自动的，但要注意：如果在循环中频繁转换大字符串，性能可能不如直接使用 `WideCharToMultiByte`。

```cpp
// 对于大量数据，直接用 Win32 API 或标准库更好
for (auto& item : largeList) {
    // ⚠️ 可能频繁堆分配
    CW2A narrow(item.c_str());
    // ...
}
```

### 坑 4：不要修改转换后的内容

```cpp
CW2CA narrow(wstr);  // const 版本
// LPSTR p = narrow;  // 编译错误（好事！）
LPCSTR p = narrow;   // OK

CW2A narrow2(wstr);  // 非 const 版本
LPSTR p2 = narrow2;  // 可以修改，但通常不推荐
```

### 坑 5：代码页不一致

```cpp
// 文件以 GBK 保存，但用 UTF-8 解析 → 乱码
CA2W w1(gbkStr, CP_UTF8);  // ❌ 错误的代码页

// 明确指定正确的代码页
CA2W w2(gbkStr, 936);       // ✅ GBK
CA2W w3(utf8Str, CP_UTF8);  // ✅ UTF-8
```

## 最佳实践

### 1. 优先使用 Unicode（W 系列）API

```cpp
// 现代 Windows 开发推荐
#define UNICODE
#define _UNICODE
#include <windows.h>

// 这样 CreateWindow 就是 CreateWindowW
CreateWindow(L"MyClass", L"Title", ...);
```

### 2. 内部统一使用 std::wstring 或 UTF-8 std::string

```cpp
// 方案A：全程 wstring（Windows 优先）
std::wstring title = L"应用标题";
SetWindowTextW(hwnd, title.c_str());

// 方案B：全程 UTF-8 string（跨平台友好）
std::string title_utf8 = u8"应用标题";
CA2W title_wide(title_utf8.c_str(), CP_UTF8);
SetWindowTextW(hwnd, title_wide);
```

### 3. 边界处理函数封装

```cpp
// 推荐的转换工具函数
std::wstring Utf8ToWide(const std::string& utf8) {
    if (utf8.empty()) return L"";
    CA2W wide(utf8.c_str(), CP_UTF8);
    return std::wstring((LPCWSTR)wide);
}

std::string WideToUtf8(const std::wstring& wide) {
    if (wide.empty()) return "";
    CW2A utf8(wide.c_str(), CP_UTF8);
    return std::string((LPCSTR)utf8);
}
```

### 4. C++17 以上考虑使用标准库

C++17 引入了 `<filesystem>`，C++20 引入了 `<format>`。对于跨平台项目，可以使用第三方库如 `utfcpp` 或 `icu`，减少对 ATL 的依赖。

ATL 的字符串转换宏虽然简单，但理解其原理和陷阱，才能在 Windows 开发中正确无误地处理字符编码。
',
    word_count = 1652
WHERE slug = 'win-cw2a-ca2w';

UPDATE posts
SET description = '使用 P/Invoke 调用 user32.dll 的 SendMessage，从 C# 发送自定义 WM_USER 消息及字符串指针给 C++ 原生窗口，并在 C++ 侧正确接收和转换。',
    content = '在实际项目中，经常需要让 C# 程序与已有的 C++ 程序进行通信。基于 Windows 消息机制的进程间通信（IPC）是一种轻量、无需额外框架的方案。本文详细介绍如何用 C# 向 C++ 窗口发送消息和字符串数据。

## 跨语言 IPC 背景

Windows 进程间通信有多种方式：

| 方式 | 优点 | 缺点 |
|------|------|------|
| Windows 消息（WM_COPYDATA） | 简单，无额外依赖 | 仅限桌面应用，需要窗口 |
| 命名管道 | 双向，高吞吐 | 较复杂 |
| 共享内存 | 最快 | 需要同步机制 |
| COM/DCOM | 标准化，功能强 | 注册复杂，重量级 |
| 套接字（localhost） | 跨语言通用 | 有网络开销 |
| 文件/注册表 | 简单 | 慢，需要轮询 |

对于简单的"C# 控制 C++ 程序"场景，`FindWindow` + `WM_COPYDATA`（或自定义消息）是最快的实现路径。

## FindWindow/FindWindowEx 定位目标窗口

在发送消息前，需要获取目标窗口句柄：

```csharp
using System;
using System.Runtime.InteropServices;

public class Win32Helper
{
    // P/Invoke 声明
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
    
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindowEx(
        IntPtr hwndParent, 
        IntPtr hwndChildAfter, 
        string lpszClass, 
        string lpszWindow);
    
    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr hWnd);
}

// 使用
public class MessageSender
{
    public IntPtr FindTargetWindow()
    {
        // 按窗口标题查找
        IntPtr hwnd = Win32Helper.FindWindow(null, "My C++ App");
        
        if (hwnd == IntPtr.Zero)
        {
            int error = Marshal.GetLastWin32Error();
            Console.WriteLine($"FindWindow failed, error: {error}");
            return IntPtr.Zero;
        }
        
        // 验证窗口有效
        if (!Win32Helper.IsWindow(hwnd))
        {
            Console.WriteLine("Handle is no longer valid");
            return IntPtr.Zero;
        }
        
        return hwnd;
    }
    
    public IntPtr FindChildWindow(IntPtr hwndParent, string childClass)
    {
        // 查找子窗口（如特定控件）
        return Win32Helper.FindWindowEx(hwndParent, IntPtr.Zero, childClass, null);
    }
}
```

## WM_COPYDATA 传递字符串

`WM_COPYDATA` 是 Windows 专门为跨进程传递数据设计的消息，系统会自动处理内存映射。

### C# 发送端

```csharp
using System;
using System.Runtime.InteropServices;
using System.Text;

[StructLayout(LayoutKind.Sequential)]
public struct COPYDATASTRUCT
{
    public IntPtr dwData;    // 用户自定义的数据标识
    public int cbData;       // lpData 指向的数据大小（字节）
    public IntPtr lpData;    // 指向数据的指针
}

public class CopyDataSender
{
    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SendMessage(
        IntPtr hWnd, 
        uint Msg, 
        IntPtr wParam, 
        ref COPYDATASTRUCT lParam);
    
    private const uint WM_COPYDATA = 0x004A;
    private const int DATA_TYPE_STRING = 1;  // 自定义的数据类型标识
    
    public bool SendString(IntPtr hwndTarget, IntPtr hwndSelf, string message)
    {
        if (hwndTarget == IntPtr.Zero || string.IsNullOrEmpty(message))
            return false;
        
        // 将 C# string 转为 UTF-16 字节（与 C++ wchar_t* 兼容）
        byte[] bytes = Encoding.Unicode.GetBytes(message + "\0");  // 包含 null 终止符
        
        // 在非托管内存中分配，避免 GC 移动
        IntPtr pData = Marshal.AllocHGlobal(bytes.Length);
        try
        {
            Marshal.Copy(bytes, 0, pData, bytes.Length);
            
            COPYDATASTRUCT cds = new COPYDATASTRUCT
            {
                dwData = new IntPtr(DATA_TYPE_STRING),
                cbData = bytes.Length,
                lpData = pData
            };
            
            IntPtr result = SendMessage(hwndTarget, WM_COPYDATA, hwndSelf, ref cds);
            return result != IntPtr.Zero;
        }
        finally
        {
            Marshal.FreeHGlobal(pData);  // 必须释放
        }
    }
}
```

### C++ 接收端

```cpp
#define WM_COPYDATA 0x004A

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
    switch (msg)
    {
    case WM_COPYDATA:
    {
        COPYDATASTRUCT* pCds = reinterpret_cast<COPYDATASTRUCT*>(lParam);
        
        if (pCds->dwData == 1)  // DATA_TYPE_STRING
        {
            // lpData 是 UTF-16 字符串（C# 的 Unicode 编码）
            const wchar_t* wstr = reinterpret_cast<const wchar_t*>(pCds->lpData);
            int charCount = pCds->cbData / sizeof(wchar_t) - 1;  // 减去 null 终止符
            
            std::wstring received(wstr, charCount);
            
            // 使用接收到的字符串
            MessageBoxW(hwnd, received.c_str(), L"Received", MB_OK);
        }
        
        return TRUE;  // 告诉发送方消息已处理
    }
    // ...
    }
    return DefWindowProc(hwnd, msg, wParam, lParam);
}
```

## 自定义 WM_APP 消息传递简单数值

对于简单的控制命令（不需要传字符串），使用 `WM_APP` 范围的自定义消息更简单：

```csharp
// C# 发送端
[DllImport("user32.dll", SetLastError = true)]
private static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

[DllImport("user32.dll", SetLastError = true)]
private static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

// 自定义消息定义（需与 C++ 端一致）
private const uint WM_APP_CMD_PLAY  = 0x8000 + 1;  // WM_APP = 0x8000
private const uint WM_APP_CMD_PAUSE = 0x8000 + 2;
private const uint WM_APP_CMD_SEEK  = 0x8000 + 3;

public void SendCommand(IntPtr hwndTarget, int command, int param = 0)
{
    PostMessage(hwndTarget, WM_APP_CMD_PLAY + (uint)command, 
                new IntPtr(param), IntPtr.Zero);
}

// 求返回值时用 SendMessage
public int QueryStatus(IntPtr hwndTarget)
{
    IntPtr result = SendMessage(hwndTarget, WM_APP_CMD_SEEK, IntPtr.Zero, IntPtr.Zero);
    return result.ToInt32();
}
```

```cpp
// C++ 接收端
#define WM_APP_CMD_PLAY  (WM_APP + 1)
#define WM_APP_CMD_PAUSE (WM_APP + 2)
#define WM_APP_CMD_SEEK  (WM_APP + 3)

case WM_APP_CMD_PLAY:
    StartPlayback();
    return 1;

case WM_APP_CMD_PAUSE:
    PausePlayback();
    return 1;

case WM_APP_CMD_SEEK:
    return GetCurrentPosition();  // 返回给 SendMessage 调用方
```

## P/Invoke 声明完整参考

```csharp
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class User32
{
    // 基本消息发送
    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, 
                                             IntPtr wParam, IntPtr lParam);
    
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, 
                                          IntPtr wParam, IntPtr lParam);
    
    // WM_COPYDATA 专用重载
    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, 
                                             IntPtr wParam, ref COPYDATASTRUCT lParam);
    
    // 字符串版本（用于 WM_GETTEXT 等）
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern int SendMessage(IntPtr hWnd, uint Msg, 
                                          int wParam, StringBuilder lParam);
    
    // 窗口查找
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
    
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindowEx(IntPtr hwndParent, IntPtr hwndChildAfter,
                                              string lpszClass, string lpszWindow);
    
    // 消息常量
    public const uint WM_COPYDATA  = 0x004A;
    public const uint WM_SETTEXT   = 0x000C;
    public const uint WM_GETTEXT   = 0x000D;
    public const uint WM_APP       = 0x8000;
}
```

## 字符编码对齐（UTF-16）

C# 的 `string` 和 C++ 的 `std::wstring`/`wchar_t*` 都使用 UTF-16LE，天然兼容。

```csharp
// C# 端：string → UTF-16 字节
string msg = "Hello, 世界";
byte[] utf16Bytes = Encoding.Unicode.GetBytes(msg);  // Encoding.Unicode = UTF-16LE

// 验证：
// ''H'' = 0x48, 0x00
// ''e'' = 0x65, 0x00
// ''世'' = 0x16, 0x4E
```

```cpp
// C++ 端：wchar_t* 就是 UTF-16LE
const wchar_t* wstr = reinterpret_cast<const wchar_t*>(pCds->lpData);
// 直接可用，无需转换
```

如果 C++ 端需要 `std::string`（UTF-8 或 ANSI），使用 `WideCharToMultiByte` 转换：

```cpp
std::string WideToUtf8(const wchar_t* wstr) {
    int size = WideCharToMultiByte(CP_UTF8, 0, wstr, -1, nullptr, 0, nullptr, nullptr);
    std::string result(size - 1, 0);
    WideCharToMultiByte(CP_UTF8, 0, wstr, -1, &result[0], size, nullptr, nullptr);
    return result;
}
```

## 错误处理

```csharp
public bool SendStringSafe(IntPtr hwndTarget, IntPtr hwndSelf, string message)
{
    // 1. 验证目标窗口
    if (!Win32Helper.IsWindow(hwndTarget))
    {
        Console.Error.WriteLine("Target window is invalid");
        return false;
    }
    
    // 2. 验证输入
    if (string.IsNullOrEmpty(message))
        return false;
    
    try
    {
        byte[] bytes = Encoding.Unicode.GetBytes(message + "\0");
        IntPtr pData = Marshal.AllocHGlobal(bytes.Length);
        
        try
        {
            Marshal.Copy(bytes, 0, pData, bytes.Length);
            
            COPYDATASTRUCT cds = new COPYDATASTRUCT
            {
                dwData = new IntPtr(1),
                cbData = bytes.Length,
                lpData = pData
            };
            
            // SendMessage 会等待 C++ 处理完
            IntPtr result = SendMessageCopyData(hwndTarget, WM_COPYDATA, hwndSelf, ref cds);
            
            if (result == IntPtr.Zero)
            {
                int error = Marshal.GetLastWin32Error();
                Console.Error.WriteLine($"SendMessage failed, Win32 error: {error}");
                return false;
            }
            
            return true;
        }
        finally
        {
            Marshal.FreeHGlobal(pData);
        }
    }
    catch (Exception ex)
    {
        Console.Error.WriteLine($"Exception: {ex.Message}");
        return false;
    }
}
```

## 完整示例：C# 控制 C++ 播放器

```csharp
// C# 控制端
public class PlayerController : IDisposable
{
    private IntPtr _hwndPlayer = IntPtr.Zero;
    private IntPtr _hwndSelf;
    
    public const uint WM_APP_OPEN_FILE = 0x8001;
    public const uint WM_APP_PLAY     = 0x8002;
    public const uint WM_APP_PAUSE    = 0x8003;
    public const uint WM_APP_STOP     = 0x8004;
    
    public bool Connect(string windowTitle)
    {
        _hwndPlayer = FindWindow(null, windowTitle);
        return _hwndPlayer != IntPtr.Zero;
    }
    
    public bool OpenFile(string filePath)
    {
        if (_hwndPlayer == IntPtr.Zero) return false;
        return SendFilePath(_hwndPlayer, _hwndSelf, filePath);
    }
    
    public void Play()  => PostMessage(_hwndPlayer, WM_APP_PLAY, IntPtr.Zero, IntPtr.Zero);
    public void Pause() => PostMessage(_hwndPlayer, WM_APP_PAUSE, IntPtr.Zero, IntPtr.Zero);
    public void Stop()  => PostMessage(_hwndPlayer, WM_APP_STOP, IntPtr.Zero, IntPtr.Zero);
    
    // ... SendFilePath 实现使用 WM_COPYDATA
    
    public void Dispose()
    {
        _hwndPlayer = IntPtr.Zero;
    }
}
```

通过以上方案，C# 程序可以安全、可靠地与 C++ 程序进行消息通信，无需复杂的中间件或协议。
',
    word_count = 1538
WHERE slug = 'csharp-sendmessage-cpp';

UPDATE posts
SET description = '通过 PostMessage 在 Windows 消息队列中传递 std::vector 指针，使用 reinterpret_cast 将指针装入 LPARAM，并在接收方正确释放内存。',
    content = '在 Windows 多线程编程中，线程间通信是一个常见需求。`PostMessage` 是 Win32 API 中异步发送消息的利器，但当你需要通过它传递复杂数据（如 `std::vector`）时，就需要格外小心。

## Windows 消息机制回顾

Windows 消息系统是事件驱动编程的基础。每个创建了窗口的线程都有一个消息队列，`PostMessage` 将消息异步放入目标窗口所在线程的队列，由该线程的消息循环取出处理。

```text
发送线程:  PostMessage(hwnd, WM_USER+1, wParam, lParam)
              ↓ 异步，立即返回
目标线程:  GetMessage() → DispatchMessage() → WndProc()
```

与 `SendMessage` 的区别：

| 特性 | PostMessage | SendMessage |
|------|-------------|-------------|
| 同步/异步 | 异步（立即返回） | 同步（等待处理完成） |
| 返回值 | 是否成功入队 | 消息处理的返回值 |
| 跨线程安全 | 安全，但数据生命周期需自管理 | 安全（有锁），但可能死锁 |
| 跨进程 | 支持（有限制） | 支持 |

## WPARAM/LPARAM 的本质限制

`PostMessage` 的签名：

```cpp
BOOL PostMessage(
    HWND   hWnd,     // 目标窗口句柄
    UINT   Msg,      // 消息 ID
    WPARAM wParam,   // 附加参数1
    LPARAM lParam    // 附加参数2
);
```

`WPARAM` 和 `LPARAM` 本质上都是 `UINT_PTR`，即与指针同宽的无符号整数：
- 32 位系统：4 字节
- 64 位系统：8 字节

这意味着你**可以把任意指针塞进 lParam/wParam**，只要指针宽度不超过 `UINT_PTR`。

但这只是技术上可行，实际操作中有严重的生命周期风险。

## 指针传递的生命周期风险

### 栈上对象：绝对不行

```cpp
// ❌ 极度危险：栈上的 vector 在函数返回后就销毁了
void SomeFunction() {
    std::vector<int> data = {1, 2, 3};
    PostMessage(hwnd, WM_USER_DATA, 0, (LPARAM)&data);
    // 函数返回后 data 被销毁，接收方拿到的是悬空指针！
}
```

### 局部动态对象：也很危险

```cpp
// ❌ 危险：智能指针管理的对象可能在接收前就释放
void SomeFunction() {
    auto data = std::make_unique<std::vector<int>>(std::initializer_list<int>{1,2,3});
    PostMessage(hwnd, WM_USER_DATA, 0, (LPARAM)data.get());
    // data 在这里析构，裸指针悬空
}
```

### 全局/静态对象：有竞争

```cpp
// ⚠️ 有竞争：如果多次调用，接收方可能读到更新后的数据
static std::vector<int> g_data;

void SomeFunction() {
    g_data = {1, 2, 3};
    PostMessage(hwnd, WM_USER_DATA, 0, (LPARAM)&g_data);
    // 如果再次调用，g_data 被修改，接收方还没处理完
}
```

## std::vector 动态分配传递方案

### 方案一：new/delete 手动管理（基础方案）

发送方 `new` 分配，接收方处理完后 `delete`：

```cpp
// ===== 发送方 =====
void SendVectorData(HWND hwnd, const std::vector<int>& src) {
    // 在堆上创建副本，接收方负责 delete
    auto* pData = new std::vector<int>(src);
    
    if (!PostMessage(hwnd, WM_USER_VECTOR_DATA, 0, (LPARAM)pData)) {
        // PostMessage 失败，必须自己释放，否则内存泄漏
        delete pData;
        // 处理错误...
    }
    // PostMessage 成功，所有权转移给接收方
}

// ===== 接收方（窗口过程）=====
LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    switch (msg) {
    case WM_USER_VECTOR_DATA: {
        // 取回指针，接管所有权
        auto* pData = reinterpret_cast<std::vector<int>*>(lParam);
        
        // 使用数据
        for (int val : *pData) {
            // 处理...
        }
        
        // 必须 delete，否则内存泄漏
        delete pData;
        return 0;
    }
    // ...
    }
    return DefWindowProc(hwnd, msg, wParam, lParam);
}
```

### 方案二：shared_ptr 引用计数（推荐）

用 `shared_ptr` 管理生命周期，不需要手动 delete：

```cpp
#include <memory>
#include <vector>

// 定义消息
constexpr UINT WM_SHARED_VECTOR = WM_USER + 100;

// ===== 发送方 =====
void SendVectorData(HWND hwnd, std::vector<int> data) {
    // 将 data move 进 shared_ptr
    auto spData = std::make_shared<std::vector<int>>(std::move(data));
    
    // 增加引用计数，把裸指针传过去
    // 接收方负责通过 spData.get() 重建 shared_ptr
    auto* raw = new std::shared_ptr<std::vector<int>>(spData);
    
    if (!PostMessage(hwnd, WM_SHARED_VECTOR, 0, (LPARAM)raw)) {
        delete raw;  // 入队失败，释放包装的 shared_ptr
    }
}

// ===== 接收方 =====
case WM_SHARED_VECTOR: {
    auto* pWrapper = reinterpret_cast<std::shared_ptr<std::vector<int>>*>(lParam);
    auto spData = *pWrapper;  // 拷贝 shared_ptr，增加引用计数
    delete pWrapper;          // 释放包装，但 vector 还活着
    
    // 安全使用 spData
    for (int val : *spData) {
        ProcessValue(val);
    }
    // spData 出作用域，引用计数归零，vector 自动销毁
    return 0;
}
```

### 方案三：消息结构体（复杂数据推荐）

对于需要传递多个字段的情况，定义专用结构体：

```cpp
struct VectorMessage {
    std::vector<int> data;
    int requestId;
    DWORD senderThreadId;
    
    // 如果需要回调通知
    std::function<void(bool)> onComplete;
};

// 发送
auto* msg = new VectorMessage{
    .data = {1, 2, 3, 4, 5},
    .requestId = 42,
    .senderThreadId = GetCurrentThreadId()
};
PostMessage(hwnd, WM_USER_VECTOR_MSG, 0, (LPARAM)msg);

// 接收
case WM_USER_VECTOR_MSG: {
    auto* msg = reinterpret_cast<VectorMessage*>(lParam);
    ProcessData(msg->data);
    if (msg->onComplete) msg->onComplete(true);
    delete msg;
    return 0;
}
```

## 线程同步注意事项

### 避免发送方等待接收方

`PostMessage` 是异步的，如果发送方需要知道接收方何时处理完，有几种方式：

**1. 反向 PostMessage 通知**
```cpp
// 接收方处理完后，回发消息给发送方
case WM_USER_VECTOR_DATA: {
    auto* pData = reinterpret_cast<std::vector<int>*>(lParam);
    ProcessData(*pData);
    delete pData;
    
    // 通知发送方
    PostMessage(senderHwnd, WM_USER_DATA_DONE, requestId, 0);
    return 0;
}
```

**2. 事件对象**
```cpp
// 发送方创建事件
HANDLE hEvent = CreateEvent(nullptr, FALSE, FALSE, nullptr);

struct Task {
    std::vector<int> data;
    HANDLE hDoneEvent;
};

auto* task = new Task{{1,2,3}, hEvent};
PostMessage(hwnd, WM_TASK, 0, (LPARAM)task);

// 等待完成（如果真的需要同步）
WaitForSingleObject(hEvent, INFINITE);
CloseHandle(hEvent);
```

### 队列溢出问题

Windows 消息队列有大小限制（默认约 10000 条）。如果发送速率远超处理速率，`PostMessage` 会返回 `FALSE`（`GetLastError()` 返回 `ERROR_NOT_ENOUGH_QUOTA`）。

```cpp
void SafePost(HWND hwnd, std::vector<int> data) {
    auto* pData = new std::vector<int>(std::move(data));
    
    if (!PostMessage(hwnd, WM_USER_DATA, 0, (LPARAM)pData)) {
        DWORD err = GetLastError();
        if (err == ERROR_NOT_ENOUGH_QUOTA) {
            // 队列满了，可以：
            // 1. 等一下重试
            // 2. 丢弃数据
            // 3. 使用其他 IPC 机制
        }
        delete pData;  // 记得释放！
    }
}
```

## 内存管理最佳实践

### 所有权转移原则

通过 `PostMessage` 传递指针时，遵循**所有权转移**原则：

1. `PostMessage` 成功 → 所有权转移给接收方，发送方不再访问
2. `PostMessage` 失败 → 发送方保留所有权，负责释放
3. 接收方处理完毕 → 接收方负责 `delete`

### 用 RAII 包装简化管理

```cpp
// 自定义 deleter，用于 unique_ptr 接管从消息传来的裸指针
template<typename T>
struct MessagePtrDeleter {
    void operator()(T* p) const { delete p; }
};

// 接收方安全包装
case WM_USER_VECTOR_DATA: {
    // 立即用 unique_ptr 接管，确保不会泄漏
    std::unique_ptr<std::vector<int>> pData(
        reinterpret_cast<std::vector<int>*>(lParam)
    );
    
    // 即使 ProcessData 抛异常，pData 也会正确析构
    ProcessData(*pData);
    return 0;  // pData 在此析构，自动 delete
}
```

### 防止双重释放

如果担心消息可能被处理多次（逻辑 bug），可以用 exchange 模式：

```cpp
// 使用 atomic 防止双重处理
case WM_USER_VECTOR_DATA: {
    auto rawPtr = lParam;
    // 用完立即清空，防止意外重入
    auto* pData = reinterpret_cast<std::vector<int>*>(rawPtr);
    if (!pData) return 0;
    
    ProcessData(*pData);
    delete pData;
    return 0;
}
```

## 安全注意事项总结

1. **永远不要传递栈上对象的指针**——函数返回后指针悬空。

2. **PostMessage 失败时必须释放内存**——否则内存泄漏。不要假设 PostMessage 总会成功。

3. **接收方必须释放内存**——发送方转移所有权后不再负责，接收方是最后的"主人"。

4. **注意窗口销毁时的消息残留**——如果目标窗口在处理消息前被销毁，队列里的消息（和里面的指针）会丢失，造成内存泄漏。可以在 `WM_DESTROY` 中清空残留消息。

5. **跨进程传递要用 WM_COPYDATA**——`PostMessage` 跨进程传递指针无意义（指针在另一个进程地址空间无效），应使用 `WM_COPYDATA` 或共享内存。

6. **考虑使用现代替代方案**——对于复杂的跨线程通信，考虑使用 `std::queue` + 互斥锁、无锁队列、或者 Windows 的 IO Completion Ports。

`PostMessage` + 指针传递是一种简单有效的跨线程通信方式，但需要严格遵守所有权协议，才能避免内存泄漏和悬空指针问题。
',
    word_count = 1813
WHERE slug = 'win-postmessage-vector';

UPDATE posts
SET description = '介绍两种将 exe 和依赖 dll 打包成单文件的方案：Enigma Virtual Box 和 WinRAR 自解压，适合发布 Windows 桌面程序时简化分发流程。',
    content = '在 Windows 开发中，经常遇到这样的需求：把一个依赖多个 DLL 的程序打包成一个独立的 EXE，方便分发和部署，不需要用户安装额外的依赖。本文介绍几种主流的打包方案及其优缺点。

---

## 背景

Windows 程序的 DLL 依赖问题由来已久。一个典型的 C++ 程序可能依赖：
- Visual C++ 运行时（`msvcp140.dll`、`vcruntime140.dll`）
- 第三方库（`Qt5Core.dll`、`openssl.dll` 等）
- 自己开发的辅助 DLL

部署时如果漏了某个 DLL，用户会看到令人困惑的"找不到 xxx.dll"错误。

**单文件打包**的目标是：将所有依赖嵌入 EXE，用户只需要一个文件。

---

## 方案一：静态链接（最根本的解决方案）

如果你有源码控制权，最干净的方案是直接静态链接。

### C/C++ 项目静态链接

```cmake
# CMakeLists.txt

# 静态链接 MSVC 运行时
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# 或者设置编译选项
# Release: /MT
# Debug:   /MTd
target_compile_options(myapp PRIVATE
    $<$<CONFIG:Release>:/MT>
    $<$<CONFIG:Debug>:/MTd>
)
```

Visual Studio 项目设置：
- 项目属性 → C/C++ → 代码生成 → 运行库
- 选择 **多线程 (/MT)** 而不是 **多线程 DLL (/MD)**

### 优缺点

| 优点 | 缺点 |
|------|------|
| 无需额外工具 | 文件体积增大 |
| 运行性能最好 | 第三方 DLL 可能不提供静态库 |
| 无运行时解压开销 | 某些库（如 OpenSSL）不推荐静态链接 |

---

## 方案二：Enigma Virtual Box（免费工具）

[Enigma Virtual Box](https://enigmaprotector.com/en/aboutvb.html) 是一款免费的打包工具，可以将 DLL 嵌入 EXE。

### 使用步骤

1. 下载并安装 Enigma Virtual Box
2. 打开主程序，点击 **Browse** 选择目标 EXE
3. 点击 **Add** 添加所有 DLL 文件
4. （可选）勾选 **Compress Files** 压缩嵌入文件
5. 点击 **Process** 生成打包后的 EXE

### 工作原理

Enigma Virtual Box 在 EXE 中嵌入一个虚拟文件系统。程序运行时，它拦截 Windows 的文件 API 调用，将对 DLL 文件的访问重定向到内存中的虚拟文件系统。

```text
原始 EXE + DLL1 + DLL2 → 打包后 EXE
                              ├── 原始程序逻辑
                              ├── 虚拟文件系统层
                              ├── 嵌入的 DLL1
                              └── 嵌入的 DLL2
```

### 注意事项

- 某些加壳/加密保护与 Enigma Virtual Box 冲突
- 杀毒软件可能对打包后的 EXE 有误报（因为修改了 PE 结构）
- 不支持 64 位 DLL 内嵌到 32 位 EXE（类型必须匹配）

---

## 方案三：IExpress（Windows 内置）

Windows 自带的 IExpress 工具可以创建自解压安装包。

```bat
iexpress
```

这不是严格意义的单文件运行，而是运行前解压到临时目录。适合简单的分发场景。

---

## 方案四：Resource Hacker 手动嵌入

对于有特殊需求的场景，可以手动将 DLL 作为资源嵌入 EXE，然后在程序启动时释放。

### 嵌入 DLL 到资源

使用 Resource Hacker 或在代码中通过 `rc` 文件定义：

```cpp
// resources.rc
IDR_DLL_FOO   RCDATA   "foo.dll"
IDR_DLL_BAR   RCDATA   "bar.dll"
```

### 运行时释放并加载

```cpp
#include <windows.h>
#include <string>

bool ExtractAndLoadDll(HMODULE hModule, int resourceId, const wchar_t* dllName) {
    HRSRC hRes = FindResource(hModule, MAKEINTRESOURCE(resourceId), RT_RCDATA);
    if (!hRes) return false;
    
    HGLOBAL hData = LoadResource(hModule, hRes);
    if (!hData) return false;
    
    DWORD size = SizeofResource(hModule, hRes);
    void* pData = LockResource(hData);
    
    // 获取临时目录
    wchar_t tempPath[MAX_PATH];
    GetTempPathW(MAX_PATH, tempPath);
    
    std::wstring dllPath = std::wstring(tempPath) + dllName;
    
    // 写入临时文件
    HANDLE hFile = CreateFileW(dllPath.c_str(), GENERIC_WRITE, 0, NULL,
                                CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (hFile == INVALID_HANDLE_VALUE) return false;
    
    DWORD written;
    WriteFile(hFile, pData, size, &written, NULL);
    CloseHandle(hFile);
    
    // 加载 DLL
    return LoadLibraryW(dllPath.c_str()) != NULL;
}

int WINAPI WinMain(HINSTANCE hInstance, ...) {
    // 在程序启动时释放并加载 DLL
    ExtractAndLoadDll(hInstance, IDR_DLL_FOO, L"foo.dll");
    ExtractAndLoadDll(hInstance, IDR_DLL_BAR, L"bar.dll");
    
    // 正常程序逻辑
    // ...
}
```

### 清理临时文件

```cpp
// 程序退出时清理
void Cleanup() {
    wchar_t tempPath[MAX_PATH];
    GetTempPathW(MAX_PATH, tempPath);
    
    DeleteFileW((std::wstring(tempPath) + L"foo.dll").c_str());
    DeleteFileW((std::wstring(tempPath) + L"bar.dll").c_str());
}
```

---

## 方案五：.NET 应用使用 ILMerge / Costura.Fody

对于 .NET 应用，有专门的工具：

### ILMerge（微软官方）

```bash
# 安装
dotnet tool install -g ilmerge

# 合并
ILMerge /out:merged.exe app.exe dep1.dll dep2.dll
```

### Costura.Fody（推荐，自动化）

```xml
<!-- NuGet 安装 -->
<PackageReference Include="Costura.Fody" Version="5.7.0" />
<PackageReference Include="Fody" Version="6.6.0" />
```

安装后无需额外配置，编译时自动将引用的 DLL 嵌入 EXE。

```xml
<!-- FodyWeavers.xml -->
<Weavers xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:noNamespaceSchemaLocation="FodyWeavers.xsd">
  <Costura />
</Weavers>
```

---

## 方案六：Python/其他脚本语言打包

### PyInstaller（Python）

```bash
pip install pyinstaller

# 打包为单文件
pyinstaller --onefile --windowed myapp.py

# 添加数据文件
pyinstaller --onefile --add-data "config.ini;." myapp.py
```

### Nuitka（Python 编译器，效果更好）

```bash
pip install nuitka

python -m nuitka --onefile --windows-disable-console myapp.py
```

---

## 踩坑与注意事项

### 坑 1：DLL 运行时还是找不到

某些 DLL 通过系统 API `LoadLibrary` 在运行时动态加载，不是在程序启动时加载的。Enigma Virtual Box 的虚拟文件系统可以拦截这类调用，但手动嵌入方式需要提前加载所有 DLL。

```cpp
// 确保在任何代码执行前加载所有 DLL
int main() {
    LoadLibraryW(L"foo.dll");  // 必须在其他初始化之前
    // ...
}
```

### 坑 2：64 位与 32 位混用

- 64 位 EXE 只能加载 64 位 DLL
- 32 位 EXE 只能加载 32 位 DLL
- 打包工具必须与目标程序位数一致

### 坑 3：杀毒误报

自解压/嵌入 DLL 的 EXE 经常被杀毒软件误报为病毒。

解决方案：
- 对 EXE 进行代码签名（Code Signing Certificate）
- 向主流杀毒厂商提交误报申诉

### 坑 4：临时文件目录权限

在受限环境（企业域机器）下，用户可能对某些临时目录没有写权限。

```cpp
// 尝试多个临时目录
std::vector<std::wstring> tempDirs = {
    GetTempPath(),
    GetAppDataPath(),
    GetCurrentDirectory()
};
```

### 坑 5：Enigma Virtual Box 与 .NET 不兼容

Enigma Virtual Box 主要针对 native（C/C++）程序，对 .NET 应用支持有限。.NET 应用请使用 Costura.Fody 或 ILMerge。

---

## 方案选择指南

```text
你的程序是？
├── C/C++ 原生程序
│   ├── 有源码 → 静态链接（/MT 编译选项）
│   └── 无源码 / 第三方 DLL → Enigma Virtual Box
├── .NET 程序
│   ├── .NET Framework → ILMerge 或 Costura.Fody
│   └── .NET 5/6/7 → dotnet publish --self-contained
└── Python 程序
    ├── 简单场景 → PyInstaller --onefile
    └── 性能要求高 → Nuitka --onefile
```

---

## 总结

将 EXE 和 DLL 合并为单文件有多种方案：

1. **静态链接**：最干净，推荐首选，但需要源码控制权
2. **Enigma Virtual Box**：免费，操作简单，适合 native 程序
3. **资源嵌入**：灵活，但需要手动编写释放逻辑
4. **Costura.Fody**：.NET 应用的最佳选择，自动化程度高
5. **PyInstaller/Nuitka**：Python 应用的标准方案

根据你的技术栈和具体需求选择合适的方案，大多数情况下静态链接或 Enigma Virtual Box 足以解决问题。
',
    word_count = 1607
WHERE slug = 'exe-dll-single-package';

UPDATE posts
SET description = '通过操作 Windows 注册表 Run 键实现程序开机自启动，包括 HKCU 与 HKLM 区别、完整封装代码、工作目录问题和 UAC 权限处理。',
    content = 'Windows 程序实现开机自启动有多种方式：任务计划程序、服务、启动文件夹，以及最常见的**注册表 Run 键**。注册表方式简单可靠，不需要管理员权限（HKCU 路径），是桌面程序自启动的首选方案。

---

## 注册表路径说明

Windows 有两个常用的自启动注册表路径：

### HKEY_CURRENT_USER（HKCU）

```text
HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Run
```

- 仅对**当前用户**生效
- **不需要管理员权限**（普通用户可读写）
- 推荐用于普通桌面程序

### HKEY_LOCAL_MACHINE（HKLM）

```text
HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run
```

- 对**所有用户**生效
- **需要管理员权限**（UAC 提权）
- 适用于系统级服务或需要全局自启的程序

一般来说，优先选 HKCU，除非明确需要所有用户都自启动。

---

## 完整封装代码

```cpp
#include <windows.h>
#include <tchar.h>
#include <string>

/**
 * 设置或取消程序开机自启动
 *
 * @param enable   true 表示启用自启，false 表示取消
 * @param appName  注册表键值名称（建议用程序名，唯一标识）
 * @param exePath  程序完整路径（留空时自动获取当前 exe 路径）
 * @return         操作是否成功
 */
bool SetAutoStart(bool enable, const TCHAR* appName, const TCHAR* exePath = nullptr) {
    const TCHAR* regPath = 
        _T("SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run");
    
    HKEY hKey = nullptr;
    LONG result = RegOpenKeyEx(
        HKEY_CURRENT_USER,  // 改为 HKEY_LOCAL_MACHINE 则全局生效（需管理员）
        regPath,
        0,
        KEY_SET_VALUE,
        &hKey
    );
    
    if (result != ERROR_SUCCESS) {
        return false;
    }
    
    if (enable) {
        // 获取当前 exe 路径（如果未指定）
        TCHAR selfPath[MAX_PATH] = {0};
        if (exePath == nullptr) {
            GetModuleFileName(NULL, selfPath, MAX_PATH);
            exePath = selfPath;
        }
        
        // 写入注册表：值名称 = 程序路径
        result = RegSetValueEx(
            hKey,
            appName,
            0,
            REG_SZ,
            reinterpret_cast<const BYTE*>(exePath),
            static_cast<DWORD>((_tcslen(exePath) + 1) * sizeof(TCHAR))
        );
    } else {
        // 删除注册表值（取消自启）
        result = RegDeleteValue(hKey, appName);
        // ERROR_FILE_NOT_FOUND 表示本来就没有，也算成功
        if (result == ERROR_FILE_NOT_FOUND) {
            result = ERROR_SUCCESS;
        }
    }
    
    RegCloseKey(hKey);
    return result == ERROR_SUCCESS;
}

/**
 * 查询程序是否已设置自启动
 */
bool IsAutoStartEnabled(const TCHAR* appName) {
    const TCHAR* regPath = 
        _T("SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run");
    
    HKEY hKey = nullptr;
    LONG result = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        regPath,
        0,
        KEY_QUERY_VALUE,
        &hKey
    );
    
    if (result != ERROR_SUCCESS) return false;
    
    result = RegQueryValueEx(hKey, appName, nullptr, nullptr, nullptr, nullptr);
    RegCloseKey(hKey);
    
    return result == ERROR_SUCCESS;
}
```

### 使用示例

```cpp
int main() {
    const TCHAR* APP_NAME = _T("MyApp");
    
    // 启用自启动
    if (SetAutoStart(true, APP_NAME)) {
        MessageBox(NULL, _T("已设置开机自启动"), _T("提示"), MB_OK);
    }
    
    // 检查状态
    if (IsAutoStartEnabled(APP_NAME)) {
        // UI 上勾选"开机启动"复选框
    }
    
    // 取消自启动
    SetAutoStart(false, APP_NAME);
    
    return 0;
}
```

---

## 工作目录问题：必读！

自启动的程序由系统（`explorer.exe`）启动，**工作目录（CWD）不是 exe 所在目录**，通常是 `C:\Windows\System32`。

这会导致程序用相对路径读取配置文件、日志、资源时失败：

```cpp
// 这行代码在自启场景下会失败！
FILE* f = fopen("config.ini", "r"); // 实际查找 C:\Windows\System32\config.ini
```

### 解决方案：启动时主动设置工作目录

在程序入口（`WinMain` 或 `main`）的**第一行**加上：

```cpp
#include <windows.h>
#include <string>

void FixWorkingDirectory() {
    // 获取 exe 完整路径
    TCHAR exePath[MAX_PATH] = {0};
    GetModuleFileName(NULL, exePath, MAX_PATH);
    
    // 提取目录部分（去掉文件名）
    std::wstring dir(exePath);
    size_t pos = dir.find_last_of(L"\\/");
    if (pos != std::wstring::npos) {
        dir = dir.substr(0, pos);
    }
    
    // 设置工作目录
    SetCurrentDirectory(dir.c_str());
}

int WINAPI WinMain(HINSTANCE hInstance, HINSTANCE, LPSTR, int nCmdShow) {
    FixWorkingDirectory(); // 第一件事！
    
    // 现在相对路径就以 exe 目录为基准了
    // ...
}
```

这个问题**非常容易被忽略**，在开发机上调试时一切正常（因为 IDE 默认把工作目录设为项目目录），但自启后立刻出现各种文件找不到的 bug。

---

## UAC 权限问题

### HKCU 路径（无需提权）

操作 `HKEY_CURRENT_USER` 不需要管理员权限，直接调用即可。绝大多数桌面程序应该用这个路径。

### HKLM 路径（需要管理员权限）

如果你的程序必须使用 `HKEY_LOCAL_MACHINE`，需要确保以管理员身份运行：

**方法一**：在 manifest 中声明需要提权

```xml
<!-- app.manifest -->
<requestedExecutionLevel level="requireAdministrator" uiAccess="false" />
```

这样启动程序时 Windows 会自动弹出 UAC 确认框。

**方法二**：运行时检测并提权重启

```cpp
bool IsRunAsAdmin() {
    BOOL isAdmin = FALSE;
    PSID adminGroup = nullptr;
    SID_IDENTIFIER_AUTHORITY ntAuthority = SECURITY_NT_AUTHORITY;
    
    if (AllocateAndInitializeSid(&ntAuthority, 2,
        SECURITY_BUILTIN_DOMAIN_RID, DOMAIN_ALIAS_RID_ADMINS,
        0, 0, 0, 0, 0, 0, &adminGroup)) {
        CheckTokenMembership(NULL, adminGroup, &isAdmin);
        FreeSid(adminGroup);
    }
    return isAdmin == TRUE;
}

void RelaunchAsAdmin() {
    TCHAR exePath[MAX_PATH];
    GetModuleFileName(NULL, exePath, MAX_PATH);
    
    ShellExecute(NULL, _T("runas"), exePath, NULL, NULL, SW_SHOWNORMAL);
    ExitProcess(0); // 退出当前进程
}
```

---

## 验证效果

设置完成后，可以通过以下方式验证：

1. **注册表编辑器**：`Win+R` → `regedit` → 导航到 `HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Run`，确认键值存在。

2. **任务管理器**：`Ctrl+Shift+Esc` → 启动 → 确认程序出现在列表中（Windows 8+）。

3. **Autoruns 工具**（推荐）：Sysinternals 出品，能清晰显示所有自启项及其状态。

---

## 小结

| 路径 | 作用范围 | 是否需要管理员 |
|------|---------|-------------|
| HKCU\...\Run | 当前用户 | 否 |
| HKLM\...\Run | 所有用户 | 是 |

核心要点：
1. 优先用 HKCU，避免不必要的权限要求
2. **一定要在启动时调用 `SetCurrentDirectory`**，这是最常见的自启 bug 来源
3. 注册表键值名称要唯一，建议用程序名
4. 提供 UI 让用户可以主动开关自启，不要强制静默启用
',
    word_count = 1203
WHERE slug = 'win-startup-registry';

UPDATE posts
SET description = '详解 MFC 消息传递中 CString 无法直接强转为 WPARAM 的原因，以及两种正确的转换方案，并介绍结构体指针传递的正确姿势。',
    content = '在 MFC 编程中，经常需要通过 Windows 消息（`SendMessage`/`PostMessage`）传递字符串数据。`CString` 是 MFC 的核心字符串类，而 `WPARAM`（`LPARAM`）本质上是整数类型，两者之间的转换有很多细节需要注意。

## MFC CString 内存布局

`CString`（`CStringT` 模板的特化）的内存布局经过精心设计，支持引用计数和写时复制（COW，Copy-On-Write）。

在内存中，`CString` 对象本身只是一个指针，指向一个带有头部信息的字符缓冲区：

```text
CString 对象（4/8 字节指针）
    │
    ▼
[StringData 头部]
  nRefs:      引用计数（负数表示锁定）
  nDataLength: 实际字符串长度
  nAllocLength: 分配的缓冲区长度
  nCrtAllocBytes: CRT 分配大小
[字符数据区]
  字符 0, 1, 2, ...  <── m_pszData 指向这里
  NUL（终止符）
```

关键点：`CString::GetString()`（或强制转换 `(LPCTSTR)str`）返回的是**字符数据区的起始地址**，而不是 `CString` 对象本身的地址。

```cpp
CString str = _T("Hello");
LPCTSTR p1 = str.GetString();   // 指向字符数据
LPCTSTR p2 = (LPCTSTR)str;      // 等价
// p1 == p2 == 字符数据的起始地址
```

## WPARAM 的本质（UINT_PTR）

`WPARAM` 定义为：

```cpp
typedef UINT_PTR WPARAM;
typedef LONG_PTR LPARAM;
```

其中 `UINT_PTR` 在 32 位系统上是 `unsigned int`（4 字节），在 64 位系统上是 `unsigned __int64`（8 字节）。

它足够宽以容纳一个指针，这是 Windows API 兼容性设计的一部分。

## 直接转换的危险

### 危险 1：传递临时对象的指针

```cpp
// ❌ 极度危险！
void BadSend(HWND hwnd) {
    CString str = _T("Hello");
    // str 在函数栈上，返回后销毁
    // 但 SendMessage 是同步的，这里可能侥幸可以
    SendMessage(hwnd, WM_USER_STR, 0, (LPARAM)(LPCTSTR)str);
}

// ❌ 更危险：PostMessage（异步）
void VeryBadSend(HWND hwnd) {
    CString str = _T("Hello");
    PostMessage(hwnd, WM_USER_STR, 0, (LPARAM)(LPCTSTR)str);
    // 函数返回，str 销毁，接收方处理时是悬空指针！
}
```

### 危险 2：直接传 CString 对象指针

```cpp
// ❌ 绕过 CString 接口直接传对象指针，接收方用法不统一
CString* pStr = new CString(_T("Hello"));
PostMessage(hwnd, WM_USER_STR, 0, (LPARAM)pStr);
// 接收方需要知道这是 CString*，而非 LPCTSTR
// 且必须 delete，否则内存泄漏
```

虽然传 `CString*` 技术上可行，但混用裸指针和智能指针会增加维护负担。

### 危险 3：COW 引发的意外

```cpp
// ❌ COW 潜在问题
CString original = _T("Hello");
CString copy = original;  // 浅拷贝，共享缓冲区

// 传递 copy 的 LPCTSTR
SendMessage(hwnd, WM_USER_STR, 0, (LPARAM)(LPCTSTR)copy);

// 如果接收方在另一个线程修改了 copy（通过某种方式），
// COW 的写时拷贝可能在错误时机发生
```

## 正确的临时缓冲方案

### 方案一：SendMessage + 接收方提供缓冲区

这是最传统的 Win32 风格，接收方分配缓冲区，发送方填充：

```cpp
#define WM_GET_TITLE (WM_USER + 1)

// 发送方：提供缓冲区，SendMessage 等待填充
TCHAR buffer[256] = {0};
SendMessage(hwnd, WM_GET_TITLE, (WPARAM)256, (LPARAM)buffer);
CString title = buffer;

// 接收方：填充缓冲区
case WM_GET_TITLE: {
    UINT bufSize = (UINT)wParam;
    LPTSTR pBuf = (LPTSTR)lParam;
    CString myTitle = _T("My Application");
    _tcsncpy_s(pBuf, bufSize, myTitle, _TRUNCATE);
    return 0;
}
```

### 方案二：动态分配 + 所有权转移（PostMessage）

```cpp
#define WM_PUSH_STRING (WM_USER + 2)

// 发送方：在堆上分配 CString，转移所有权
void SendStringAsync(HWND hwnd, const CString& str) {
    CString* pStr = new CString(str);  // 堆上副本
    
    if (!PostMessage(hwnd, WM_PUSH_STRING, 0, (LPARAM)pStr)) {
        delete pStr;  // 入队失败，自己释放
        // 处理错误
    }
    // 所有权已转移，不再访问 pStr
}

// 接收方：接管所有权，处理完 delete
case WM_PUSH_STRING: {
    CString* pStr = reinterpret_cast<CString*>(lParam);
    if (!pStr) return 0;
    
    // 使用字符串
    SetWindowText(*pStr);
    
    delete pStr;  // 释放内存
    return 0;
}
```

### 方案三：WM_COPYDATA（最安全，适合跨进程）

```cpp
#define MY_WM_COPYDATA_STRING 1

// 发送方
void SendStringViaCopyData(HWND hwndTarget, HWND hwndSelf, const CString& str) {
    // 准备 COPYDATASTRUCT
    COPYDATASTRUCT cds;
    cds.dwData = MY_WM_COPYDATA_STRING;
    cds.cbData = (str.GetLength() + 1) * sizeof(TCHAR);
    cds.lpData = (PVOID)(LPCTSTR)str;
    
    // SendMessage 是同步的，lpData 在函数返回前安全
    SendMessage(hwndTarget, WM_COPYDATA, (WPARAM)hwndSelf, (LPARAM)&cds);
    // 注意：WM_COPYDATA 只能用 SendMessage，不能用 PostMessage
}

// 接收方
case WM_COPYDATA: {
    COPYDATASTRUCT* pCds = reinterpret_cast<COPYDATASTRUCT*>(lParam);
    if (pCds->dwData == MY_WM_COPYDATA_STRING) {
        CString received((LPCTSTR)pCds->lpData, 
                          pCds->cbData / sizeof(TCHAR) - 1);
        // 使用 received...
    }
    return TRUE;
}
```

`WM_COPYDATA` 的优点：系统自动处理数据复制，不需要手动 `new`/`delete`，跨进程也安全。

## SendMessage vs PostMessage 差异

| 特性 | SendMessage | PostMessage |
|------|-------------|-------------|
| 执行方式 | 同步（等待消息处理完成） | 异步（立即返回） |
| 返回值 | 消息处理函数的返回值 | 是否成功入队（BOOL） |
| 数据生命周期 | 由调用方控制（在函数返回前安全） | 必须确保接收方处理时数据有效 |
| 局部变量 | 可以传局部变量地址（同步保证安全） | 不能传局部变量地址！ |
| 死锁风险 | 有（跨线程相互等待） | 无（异步） |
| 跨进程 | 支持（注意指针在对方进程无意义） | 支持有限 |

**SendMessage 传局部变量的正确用法：**

```cpp
void SendLocalString(HWND hwnd) {
    CString localStr = _T("This is local");
    
    // ✅ OK：SendMessage 是同步的
    // 函数在 SendMessage 返回之前不会结束，
    // localStr 在接收方处理时依然有效
    SendMessage(hwnd, WM_USER_STR, 0, (LPARAM)(LPCTSTR)localStr);
    
    // 此时 SendMessage 已返回，localStr 销毁
}
```

## 示例代码：完整的线程间通信

```cpp
// 消息定义
#define WM_UI_UPDATE_TEXT (WM_USER + 10)

// ========== 工作线程 ==========
UINT WorkerThread(LPVOID pParam) {
    HWND hwndMain = (HWND)pParam;
    
    for (int i = 0; i < 10; i++) {
        // 模拟耗时操作
        Sleep(1000);
        
        // 生成结果字符串
        CString result;
        result.Format(_T("Step %d completed"), i + 1);
        
        // 堆上副本，PostMessage 异步发送
        CString* pResult = new CString(result);
        if (!PostMessage(hwndMain, WM_UI_UPDATE_TEXT, i, (LPARAM)pResult)) {
            delete pResult;
        }
    }
    
    // 发送完成通知（无额外数据）
    PostMessage(hwndMain, WM_UI_UPDATE_TEXT, -1, 0);
    return 0;
}

// ========== 主线程消息处理 ==========
LRESULT CMainDlg::OnUpdateText(WPARAM wParam, LPARAM lParam) {
    int step = (int)wParam;
    
    if (step == -1) {
        // 完成
        SetDlgItemText(IDC_STATUS, _T("All done!"));
        return 0;
    }
    
    // 接管 CString 所有权
    CString* pText = reinterpret_cast<CString*>(lParam);
    if (pText) {
        SetDlgItemText(IDC_STATUS, *pText);
        delete pText;
    }
    
    return 0;
}
```

消息映射：
```cpp
BEGIN_MESSAGE_MAP(CMainDlg, CDialog)
    ON_MESSAGE(WM_UI_UPDATE_TEXT, &CMainDlg::OnUpdateText)
END_MESSAGE_MAP()
```

## 内存安全总结

1. **PostMessage 异步，不能传局部变量或栈上数据**——使用 `new` 在堆上分配，接收方负责 `delete`。

2. **SendMessage 同步，可以传局部变量**——但仅限同线程或跨线程 SendMessage 不会死锁的场景。

3. **所有权协议**：`new` 出来的数据，如果通过 `PostMessage` 发出，所有权就转移了，发送方不再访问也不再释放。

4. **PostMessage 失败时必须自己 delete**——检查返回值！

5. **跨进程用 WM_COPYDATA**——进程边界两侧指针指向不同地址空间，唯一安全的传字符串方式是 `WM_COPYDATA`。

6. **优先考虑 `WM_COPYDATA`**——它由系统管理数据复制，无需手动 `new`/`delete`，是最健壮的方式（但只能用 `SendMessage`）。
',
    word_count = 1537
WHERE slug = 'mfc-cstring-wparam';

UPDATE posts
SET description = '详解如何用 DuiLib_Static.vcxproj 编译 Duilib 静态库，解决 VARIANT 未定义、Unicode 配置不匹配和 ATL 依赖等常见问题。',
    content = 'Duilib 是一个流行的 Windows 界面库，被用于开发具有自定义皮肤的桌面应用（QQ、微信等早期版本均基于此类技术）。但在实际集成中，编译 Duilib 静态库时会遇到各种棘手的 ATL 依赖和链接错误。本文提供完整的解决方案。

## Duilib 简介

Duilib（DirectUI Library）是一个开源的 Windows DirectUI 界面库，基于 DirectX/GDI+ 渲染。主要特点：

- **XML 驱动布局**：界面用 XML 描述，与代码分离
- **皮肤/主题支持**：通过 XML 和图片资源实现完全自定义外观
- **轻量**：相比 WPF/Qt，运行时依赖少
- **Windows 原生**：直接调用 Win32 API，性能好

## 各 Fork 对比：选哪个版本？

GitHub 上有多个 Duilib 的 fork，主要分三个流派：

### 1. 原版 duilib（duilib/duilib）

最早的版本，由金山软件工程师 viksoe 维护。代码简洁，适合学习，但功能较少，长期未更新。

**特点：**

- 代码量小，易于理解
- 无 ATL 依赖（早期版本）
- 缺少现代控件（树形控件、富文本等不完善）
- 不支持 High-DPI

### 2. DuiLib_Ultimate（qdtroy/DuiLib_Ultimate）

在原版基础上增加了大量控件和特性，是目前维护最活跃的分支之一。

**特点：**

- 更完整的控件集（WebBrowser 控件、Flash 控件等）
- 支持 Alpha 混合、动画效果
- 部分模块引入了 ATL 依赖（CString、CComPtr 等）
- 项目配置默认使用 /MD，需要修改才能静态编译

### 3. NIM_Duilib_Framework（netease-kit）

网易云信开源的企业级版本，功能最完整但也最复杂。

**特点：**

- 完整的 DLL 导出支持（UILIB_API 宏）
- 支持多语言、多主题
- 依赖较多（ATL、GDI+、D2D）
- 有完整的示例项目
- 使用 CMake 构建，跨 VS 版本兼容性好

### 选择建议

| 需求 | 推荐 Fork |
|------|----------|
| 学习/小项目 | 原版 duilib |
| 中型项目，需要丰富控件 | DuiLib_Ultimate |
| 企业级应用，需要完整功能 | NIM_Duilib_Framework |

---

## Visual Studio 2019/2022 工程迁移

老版本 Duilib 通常附带 VS2010/VS2013 工程文件（.sln/.vcxproj），在 VS2019/2022 中打开时需要处理一些问题。

### 步骤一：升级工程文件

用 Visual Studio 打开旧版 .sln，会弹出"项目升级向导"。直接点"确定"，VS 会自动将平台工具集从 `v100`/`v110` 升级到最新。

如果升级后报错，手动修改 .vcxproj 文件：

```xml
<!-- 找到这行 -->
<PlatformToolset>v100</PlatformToolset>

<!-- 改成（VS2019）-->
<PlatformToolset>v142</PlatformToolset>

<!-- 或（VS2022）-->
<PlatformToolset>v143</PlatformToolset>
```

### 步骤二：处理废弃的 Windows SDK 版本

老工程可能指定了 `8.1` 或 `10.0.14393.0` 等旧版 SDK。

```xml
<!-- 修改为使用最新安装的 SDK -->
<WindowsTargetPlatformVersion>10.0</WindowsTargetPlatformVersion>
```

在 VS2019/2022 中，`10.0` 表示"使用最新安装的 SDK 版本"。

### 步骤三：处理废弃的 API

VS2019/2022 对一些老式 C 函数报错（`strcpy`、`sprintf` 等）。两种处理方式：

**方式 A**：添加预处理器定义（快速，不推荐生产环境）
```text
_CRT_SECURE_NO_WARNINGS
_CRT_NONSTDC_NO_DEPRECATE
```

**方式 B**：修改代码使用安全版本（推荐）
```cpp
// 旧版
strcpy(buf, src);

// 新版
strcpy_s(buf, sizeof(buf), src);
```

### 步骤四：处理 ATL 依赖报错

VS2019/2022 Community Edition **默认不安装 ATL**，需要在 Visual Studio Installer 中额外勾选：

```text
Visual Studio Installer
→ 修改（你的 VS 版本）
→ 单个组件
→ 搜索 "ATL"
→ 勾选：适用于 v142/v143 生成工具的 C++ ATL（x86 和 x64）
→ 修改
```

---

## /MT vs /MD 运行时库详解

这是 Duilib 静态库集成中**最容易出错**的地方。

### 四个选项

| 选项 | 全称 | 运行时 | 适用配置 |
|------|------|--------|----------|
| `/MT` | MultiThreaded | 静态链接 CRT | Release |
| `/MTd` | MultiThreaded Debug | 静态链接 Debug CRT | Debug |
| `/MD` | MultiThreaded DLL | 动态链接 VC 运行时 | Release |
| `/MDd` | MultiThreaded Debug DLL | 动态链接 Debug 运行时 | Debug |

### 为什么混用会报错？

CRT（C 运行时库）包含了 `malloc`/`free`、`new`/`delete`、标准容器等基础设施。当两个模块使用不同版本的 CRT 时：

1. 它们各自维护独立的堆（heap）
2. 在模块 A 中 `new` 的对象，在模块 B 中 `delete` 会崩溃
3. 链接器检测到符号冲突时直接报错：

```text
error LNK2038: mismatch detected for ''RuntimeLibrary'': 
  value ''MT_StaticRelease'' doesn''t match value ''MD_DynamicRelease'' in duilib.lib(xxx.obj)
```

### 如何统一配置

**方案一：全部使用 /MT（推荐用于独立分发）**

优点：可执行文件不依赖 VC 运行时，用户无需安装额外组件。
缺点：可执行文件体积增大（通常增加 ~500KB）。

**方案二：全部使用 /MD（推荐用于内部工具）**

优点：编译速度快，链接快，可执行文件小。
缺点：需要用户安装对应版本的 Visual C++ Redistributable。

**最重要原则：所有参与链接的 .lib 和 .obj 必须使用相同选项。**

---

## ATL 依赖的根因分析

### ATL 是什么

ATL（Active Template Library）是微软提供的 C++ 模板库，主要用于 COM 编程。但 ATL 中的一些工具类（`CString`、`CRect`、`CPoint`、`CComPtr` 等）非常好用，所以很多非 COM 代码也引用了它们。

Duilib 中常见的 ATL 引用：

```cpp
#include <atlbase.h>   // CComPtr, CComBSTR, CComVariant
#include <atlstr.h>    // CString (ATL 版本)
#include <atlapp.h>    // CMessageLoop, CAppModule
#include <atlwin.h>    // CWindow, CWindowImpl
#include <atltypes.h>  // CRect, CPoint, CSize
```

### ATL 的两种链接方式

**静态 ATL**（`atls.lib`）：
- 定义宏 `_ATL_STATIC_REGISTRY`
- 不需要单独分发 ATL DLL
- 但需要与 CRT 保持一致（`/MT` 对应静态 ATL）

**动态 ATL**（`atl.dll`）：
- 系统自带或随 VC 运行时分发
- 较新版本的 Windows 已内置

### 去掉 ATL 依赖的方法

如果你的项目不需要 COM 功能，可以用等价的 WTL 类或 STL 类替换 ATL：

| ATL 类 | 替代方案 |
|--------|---------|
| `CString` | `std::wstring` / `std::string` |
| `CRect` | 自定义 `RECT` 包装 / 直接用 `RECT` |
| `CPoint` | `POINT` 结构体 |
| `CSize` | `SIZE` 结构体 |
| `CComPtr<T>` | `std::shared_ptr<T>` / 手动 Release |

在 Duilib 代码中找到所有 ATL 头文件引用，逐一替换。大多数 Duilib fork 在纯界面场景下不需要真正的 ATL COM 功能。

---

## 完整的 Visual Studio 项目属性配置

### Duilib 静态库项目配置

以下是 VS2019/2022 中 Duilib.vcxproj 应有的关键配置（Release|x64 为例）：

```xml
<PropertyGroup Condition="''$(Configuration)|$(Platform)''==''Release|x64''">
  <ConfigurationType>StaticLibrary</ConfigurationType>
  <UseDebugLibraries>false</UseDebugLibraries>
  <PlatformToolset>v143</PlatformToolset>
  <WholeProgramOptimization>true</WholeProgramOptimization>
  <CharacterSet>Unicode</CharacterSet>
</PropertyGroup>

<ItemDefinitionGroup Condition="''$(Configuration)|$(Platform)''==''Release|x64''">
  <ClCompile>
    <!-- 运行时库：静态多线程 -->
    <RuntimeLibrary>MultiThreaded</RuntimeLibrary>
    <!-- 预处理器定义 -->
    <PreprocessorDefinitions>
      NDEBUG;
      _LIB;
      UNICODE;
      _UNICODE;
      UILIB_STATIC;
      WIN32_LEAN_AND_MEAN;
      %(PreprocessorDefinitions)
    </PreprocessorDefinitions>
    <!-- 优化级别 -->
    <Optimization>MaxSpeed</Optimization>
    <!-- 警告级别 -->
    <WarningLevel>Level3</WarningLevel>
    <!-- 安全检查（Release 下关闭加快速度）-->
    <BasicRuntimeChecks>Default</BasicRuntimeChecks>
  </ClCompile>
</ItemDefinitionGroup>
```

### 主项目配置

```xml
<ItemDefinitionGroup Condition="''$(Configuration)|$(Platform)''==''Release|x64''">
  <ClCompile>
    <RuntimeLibrary>MultiThreaded</RuntimeLibrary>
    <PreprocessorDefinitions>
      NDEBUG;UNICODE;_UNICODE;UILIB_STATIC;%(PreprocessorDefinitions)
    </PreprocessorDefinitions>
  </ClCompile>
  <Link>
    <AdditionalDependencies>
      duilib.lib;
      gdiplus.lib;
      msimg32.lib;
      imm32.lib;
      %(AdditionalDependencies)
    </AdditionalDependencies>
    <AdditionalLibraryDirectories>
      $(SolutionDir)lib\$(Platform)\$(Configuration);
      %(AdditionalLibraryDirectories)
    </AdditionalLibraryDirectories>
    <!-- 子系统：Windows（不显示控制台窗口）-->
    <SubSystem>Windows</SubSystem>
  </Link>
</ItemDefinitionGroup>
```

---

## 静态库 vs 动态库选择

| 对比项 | 静态库（.lib） | 动态库（.dll） |
|--------|---------------|---------------|
| 部署 | 无需额外文件 | 需要附带 .dll |
| 体积 | 可执行文件较大 | 多程序可共享 |
| 版本管理 | 简单（一体化） | 可独立升级 |
| 调试 | 方便（源码集成） | 稍复杂 |
| ATL 冲突风险 | 较高（需统一配置） | 较低（独立命名空间） |

对于单独分发的桌面应用，**静态库**通常是更好的选择：部署简单，不用担心 DLL Hell。

---

## ATL 依赖问题根因

Duilib 的某些模块使用了 ATL 类（如 `CString`、`CRect`、ATL 智能指针等）。ATL 有两个版本：

1. **ATL 动态链接版**：需要 `atl<N>.dll`（随 Visual C++ 运行时分发）
2. **ATL 静态链接版**：通过预处理器宏 `_ATL_STATIC_REGISTRY`/`_ATL_DLL` 控制

当你编译 Duilib 静态库并链接到你的项目时，如果运行时库设置（`/MD` vs `/MT`）或 ATL 配置不一致，就会出现以下错误：

```text
error LNK2038: mismatch detected for ''RuntimeLibrary'': 
  value ''MT_StaticRelease'' doesn''t match value ''MD_DynamicRelease''

error LNK2019: unresolved external symbol __imp_AtlWinModuleRegisterWndClassInfoW

error LNK2019: unresolved external symbol _AtlBaseModule

fatal error LNK1120: 3 unresolved externals
```

---

## 预处理器宏配置

不同 Duilib fork 可能需要不同的宏。通常需要：

```cpp
// 告诉 Duilib 以静态库方式编译（不导出 DLL 符号）
#define UILIB_STATIC

// 如果 Duilib 有 DLL 导出宏定义（常见于 NIM Duilib）
// 在编译 .lib 时需要定义此宏来关闭 __declspec(dllexport)
```

查看 Duilib 的 `UIlib.h` 或 `StdAfx.h`，找到类似以下代码：

```cpp
#ifdef UILIB_EXPORTS
#  define UILIB_API __declspec(dllexport)
#elif defined(UILIB_STATIC)
#  define UILIB_API
#else
#  define UILIB_API __declspec(dllimport)
#endif
```

编译静态库时，必须定义 `UILIB_STATIC`（或类似宏），否则所有接口都会是 `__declspec(dllimport)`，链接时会出错。

---

## 常见链接错误及解决

### 错误 1：RuntimeLibrary mismatch

```text
error LNK2038: mismatch detected for ''RuntimeLibrary'': 
  value ''MT_StaticRelease'' doesn''t match value ''MD_DynamicRelease'' in main.obj
```

**解决**：统一所有项目（Duilib + 主项目 + 所有第三方库）的运行时库设置。

### 错误 2：ATL 符号未解析

```text
error LNK2019: unresolved external symbol _AtlBaseModule
error LNK2019: unresolved external symbol __AtlBaseModuleClass::Init
```

**解决**：

```cpp
// 在主项目的 stdafx.cpp（预编译头源文件）中添加：
#include <atlbase.h>
#include <atlapp.h>

// 或者确保主项目链接了正确的 ATL 库
// 项目属性 → 链接器 → 输入 → 附加依赖项
// 添加：atls.lib（静态 ATL）或 atl.lib
```

### 错误 3：_ITERATOR_DEBUG_LEVEL mismatch

```text
error LNK2038: mismatch detected for ''_ITERATOR_DEBUG_LEVEL'': 
  value ''0'' doesn''t match value ''2''
```

**解决**：Duilib 和主项目必须用相同的配置（都 Debug 或都 Release）编译。

### 错误 4：重复定义

```text
error LNK2005: _DllMain@12 already defined in MSVCRT.lib
error LNK2005: __setargv already defined
```

**解决**：

```text
项目属性 → 链接器 → 命令行 → 其他选项：
添加：/NODEFAULTLIB:MSVCRT
```

或者检查是否混用了 `/MT` 和 `/MD`。

### 错误 5：GDI+ 未链接

```text
error LNK2019: unresolved external symbol __imp__GdiplusStartup@12
```

**解决**：主项目添加依赖项 `gdiplus.lib`：
```text
项目属性 → 链接器 → 输入 → 附加依赖项：
gdiplus.lib
```

### 错误 6：找不到 atlbase.h

```text
fatal error C1083: Cannot open include file: ''atlbase.h'': No such file or directory
```

**解决**：在 Visual Studio Installer 中安装 ATL 组件：

```text
VS Installer → 修改 → 单个组件
→ 搜索 "ATL"
→ 勾选 C++ ATL for latest v14x build tools (x86 & x64)
```

### 错误 7：x86/x64 架构不匹配

```text
error LNK2019: unresolved external symbol xxx referenced in function yyy
fatal error LNK1120: N unresolved externals
```

当 Duilib.lib 编译为 x86 但主项目是 x64 时发生（或反之）。

**解决**：确保 Duilib 和主项目使用相同的目标平台，分别编译 x86 和 x64 版本的 Duilib.lib。

---

## 最终配置清单

使用以下清单逐项检查：

**Duilib 项目配置**：
- [ ] 配置类型：静态库（.lib）
- [ ] 运行时库：`/MT`（Release）或 `/MTd`（Debug）
- [ ] 预处理器：`UILIB_STATIC`、`_LIB`、`UNICODE`、`_UNICODE`
- [ ] 字符集：Unicode
- [ ] ATL 组件已在 VS Installer 中安装

**主项目配置**：
- [ ] 运行时库与 Duilib 一致（`/MT` 或 `/MD`）
- [ ] 附加依赖项：`duilib.lib`、`gdiplus.lib`、`msimg32.lib`
- [ ] 附加库目录：Duilib.lib 所在路径
- [ ] 预处理器：`UILIB_STATIC`、`UNICODE`
- [ ] 目标平台（x86/x64）与 Duilib 一致

**编译顺序**：
1. 先编译 Duilib 静态库
2. 再编译主项目

**验证**：
- Debug 和 Release 都能正常编译链接
- 运行时不崩溃、字体/资源正常加载

遵循这份清单，你的 Duilib 静态库集成就能顺利完成，避免绝大多数链接错误。
',
    word_count = 2635
WHERE slug = 'duilib-static-build';

UPDATE posts
SET description = 'MFC 对话框程序实现控件和字体随分辨率自动缩放的完整方案，附 DPI Awareness 配置说明',
    content = '随着高分辨率显示器（HiDPI）的普及，Windows 桌面应用的 DPI 适配成为必须解决的问题。本文从历史背景讲起，详细介绍在 MFC 中实现 DPI 自适应的完整方案。

## DPI 缩放历史

### 早期（Vista 之前）

Windows 使用固定的 96 DPI 设计基准。所有 UI 元素按像素硬编码，分辨率高了但物理尺寸小的屏幕上界面会变得很小。

### Vista/7 的系统 DPI 缩放

Windows 引入了系统级 DPI 设置，系统会对整个程序进行位图拉伸（DPI 虚拟化），让老程序在高 DPI 下仍可用，但图像会模糊。

### Windows 8.1：Per-Monitor DPI

引入 `Per-Monitor DPI Awareness`，允许应用程序在不同 DPI 的显示器上以不同比例渲染，但 API 支持有限。

### Windows 10 1607：Per-Monitor V2

最完善的 DPI 支持：
- 窗口移到不同 DPI 显示器时自动通知
- 非客户区（标题栏、边框）自动缩放
- 对话框支持 DPI 变更

### 现状（Windows 11）

系统默认推荐使用 `PerMonitorV2`，老程序通过兼容性层处理。

## DPI 感知模式

Windows 定义了以下 DPI 感知模式：

| 模式 | 说明 | 清晰度 |
|------|------|--------|
| 不感知（默认） | 系统拉伸，模糊 | 差 |
| System Aware | 以主显示器 DPI 渲染 | 中 |
| Per-Monitor | 监听 DPI 变化，手动处理 | 好 |
| Per-Monitor V2 | Windows 处理更多，手动干预更少 | 最好 |

## Manifest 配置

在 `app.manifest`（Visual Studio 项目属性 → 清单工具）中配置：

```xml
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity
      version="1.0.0.0"
      processorArchitecture="*"
      name="MyMFCApp"
      type="win32"/>

  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <!-- Windows 10 1607+ 推荐 -->
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">
        PerMonitorV2, PerMonitor
      </dpiAwareness>
      <!-- 兼容旧版 Windows 8.1 的设置 -->
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">
        True/PM
      </dpiAware>
    </windowsSettings>
  </application>
</assembly>
```

注意：`PerMonitorV2, PerMonitor` 中间的逗号表示回退，Windows 10 1607+ 使用 V2，旧版回退到 V1。

## GetDpiForWindow API

核心 API（Windows 10 1607+）：

```cpp
// 获取当前窗口的 DPI
UINT dpi = GetDpiForWindow(m_hWnd);

// 基准 DPI（96 = 100% 缩放）
const UINT BASE_DPI = 96;

// 计算缩放比例
float scale = (float)dpi / BASE_DPI;
// scale = 1.0  → 100%（96 DPI）
// scale = 1.25 → 125%（120 DPI）
// scale = 1.5  → 150%（144 DPI）
// scale = 2.0  → 200%（192 DPI，常见 HiDPI）
```

旧版 Windows 的兼容方案：

```cpp
UINT GetWindowDPI(HWND hwnd) {
    // 尝试 Windows 10 1607+ API
    typedef UINT(WINAPI* PFN_GetDpiForWindow)(HWND);
    static PFN_GetDpiForWindow s_pfnGetDpiForWindow = nullptr;
    static bool s_checked = false;
    
    if (!s_checked) {
        HMODULE hUser32 = GetModuleHandle(L"user32.dll");
        if (hUser32) {
            s_pfnGetDpiForWindow = (PFN_GetDpiForWindow)
                GetProcAddress(hUser32, "GetDpiForWindow");
        }
        s_checked = true;
    }
    
    if (s_pfnGetDpiForWindow) {
        return s_pfnGetDpiForWindow(hwnd);
    }
    
    // 回退：获取系统 DPI
    HDC hdc = GetDC(hwnd);
    UINT dpi = GetDeviceCaps(hdc, LOGPIXELSX);
    ReleaseDC(hwnd, hdc);
    return dpi;
}
```

## 字体缩放

字体大小需要根据 DPI 动态计算：

```cpp
// 辅助函数：将逻辑尺寸转换为当前 DPI 下的像素
int ScaleForDpi(int value, UINT dpi) {
    return MulDiv(value, dpi, 96);
}

// 创建 DPI 感知的字体
CFont* CreateDpiAwareFont(HWND hwnd, int ptSize = 9, 
                           const wchar_t* faceName = L"Microsoft YaHei UI") {
    UINT dpi = GetDpiForWindow(hwnd);
    
    LOGFONT lf = {};
    lf.lfHeight = -MulDiv(ptSize, dpi, 72);  // pt 转逻辑单位
    lf.lfWeight = FW_NORMAL;
    lf.lfCharSet = DEFAULT_CHARSET;
    wcscpy_s(lf.lfFaceName, faceName);
    
    CFont* pFont = new CFont();
    pFont->CreateFontIndirect(&lf);
    return pFont;
}

// 在 WM_DPICHANGED 时更新字体
void CMyDialog::OnDpiChanged(UINT nDpiX, UINT nDpiY, LPRECT pNewRect) {
    // 重新创建字体
    if (m_pFont) {
        m_pFont->DeleteObject();
        delete m_pFont;
    }
    m_pFont = CreateDpiAwareFont(m_hWnd);
    
    // 应用到所有控件
    EnumChildWindows(m_hWnd, [](HWND hwndChild, LPARAM lParam) -> BOOL {
        CFont* pFont = (CFont*)lParam;
        ::SendMessage(hwndChild, WM_SETFONT, (WPARAM)pFont->m_hObject, TRUE);
        return TRUE;
    }, (LPARAM)m_pFont);
    
    // 移动窗口到建议位置
    if (pNewRect) {
        SetWindowPos(nullptr,
            pNewRect->left, pNewRect->top,
            pNewRect->right - pNewRect->left,
            pNewRect->bottom - pNewRect->top,
            SWP_NOZORDER | SWP_NOACTIVATE
        );
    }
}
```

## 控件和布局缩放

MFC 对话框的控件位置使用对话框单位（DLU），通常会随系统字体自动缩放。但如果用像素硬编码，就需要手动换算：

```cpp
// 按 DPI 缩放控件位置和大小
void CMyDialog::ScaleControl(CWnd* pCtrl, UINT dpiOld, UINT dpiNew) {
    CRect rect;
    pCtrl->GetWindowRect(&rect);
    ScreenToClient(&rect);
    
    // 缩放
    rect.left   = MulDiv(rect.left,   dpiNew, dpiOld);
    rect.top    = MulDiv(rect.top,    dpiNew, dpiOld);
    rect.right  = MulDiv(rect.right,  dpiNew, dpiOld);
    rect.bottom = MulDiv(rect.bottom, dpiNew, dpiOld);
    
    pCtrl->SetWindowPos(nullptr,
        rect.left, rect.top,
        rect.Width(), rect.Height(),
        SWP_NOZORDER | SWP_NOACTIVATE
    );
}

// 在 WM_DPICHANGED 中缩放所有控件
void CMyDialog::ScaleAllControls(UINT dpiOld, UINT dpiNew) {
    CWnd* pChild = GetWindow(GW_CHILD);
    while (pChild) {
        ScaleControl(pChild, dpiOld, dpiNew);
        pChild = pChild->GetNextWindow();
    }
    
    // 也需要调整对话框自身大小（由 pNewRect 给出）
}
```

## 位图缩放

图标和位图需要提供多个分辨率版本，或者动态缩放：

```cpp
// 方法一：提供多分辨率图标（推荐）
// 在 .ico 文件中包含 16x16, 32x32, 48x48, 256x256 等多个尺寸
// Windows 会自动选择最合适的

// 方法二：动态缩放位图
CBitmap* CreateScaledBitmap(HBITMAP hBitmapSrc, int srcW, int srcH, 
                             int dstW, int dstH) {
    CBitmap* pBmp = new CBitmap();
    
    CDC dcMem, dcSrc;
    dcMem.CreateCompatibleDC(nullptr);
    dcSrc.CreateCompatibleDC(nullptr);
    
    pBmp->CreateCompatibleBitmap(CDC::FromHandle(GetDC(nullptr)), dstW, dstH);
    
    CBitmap* pOldDst = dcMem.SelectObject(pBmp);
    CBitmap srcBmp;
    srcBmp.Attach(hBitmapSrc);
    CBitmap* pOldSrc = dcSrc.SelectObject(&srcBmp);
    
    // 高质量缩放
    dcMem.SetStretchBltMode(HALFTONE);
    dcMem.StretchBlt(0, 0, dstW, dstH, &dcSrc, 0, 0, srcW, srcH, SRCCOPY);
    
    dcMem.SelectObject(pOldDst);
    dcSrc.SelectObject(pOldSrc);
    srcBmp.Detach();
    
    return pBmp;
}
```

## 处理 WM_DPICHANGED

当窗口移动到不同 DPI 的显示器时，系统发送 `WM_DPICHANGED`：

```cpp
// 消息映射
BEGIN_MESSAGE_MAP(CMyDialog, CDialog)
    ON_MESSAGE(WM_DPICHANGED, &CMyDialog::OnDpiChanged)
END_MESSAGE_MAP()

LRESULT CMyDialog::OnDpiChanged(WPARAM wParam, LPARAM lParam) {
    UINT dpiX = LOWORD(wParam);
    UINT dpiY = HIWORD(wParam);
    RECT* pRect = reinterpret_cast<RECT*>(lParam);  // 建议的新窗口位置/大小
    
    UINT dpiOld = m_currentDpi;
    m_currentDpi = dpiX;
    
    // 1. 更新字体
    UpdateFonts();
    
    // 2. 缩放控件
    ScaleAllControls(dpiOld, dpiX);
    
    // 3. 移到建议位置（保持物理大小不变）
    SetWindowPos(nullptr,
        pRect->left, pRect->top,
        pRect->right - pRect->left,
        pRect->bottom - pRect->top,
        SWP_NOZORDER | SWP_NOACTIVATE
    );
    
    // 4. 重绘
    Invalidate();
    
    return 0;
}
```

## 测试方法

1. **Windows 设置**：设置 → 显示 → 缩放，改为 125%、150%、200%，观察应用外观。

2. **多显示器测试**：连接两台不同 DPI 的显示器，把窗口在两台显示器间拖动，观察是否正确调整。

3. **工具辅助**：使用 `Inspect`（Accessibility Insights）或 `DpiScaling` 工具测试。

4. **手动修改注册表**（测试用）：
   ```text
   HKCU\Control Panel\Desktop\LogPixels
   ```
   改为 120（125%）或 144（150%）后注销重登录。

遵循以上方案，你的 MFC 应用就能在各种 DPI 设置和显示器组合下显示清晰、布局正确。
',
    word_count = 1404
WHERE slug = 'mfc-dpi-adaptive';

UPDATE posts
SET description = 'MFC 对话框去掉标题栏后实现窗口拖动的完整指南：对比 WM_NCHITTEST、WM_LBUTTONDOWN 与自定义标题栏三种方案及适用场景。',
    content = '现代 GUI 应用越来越多地使用自定义标题栏或完全无标题栏的设计，以实现更流畅的视觉效果。但去掉标题栏后，用户就失去了拖动窗口的能力，需要开发者手动实现。本文介绍三种在 MFC 中实现无标题栏窗口客户区拖动的方法，并进行详细对比。

## 无标题栏窗口需求场景

以下场景常需要自定义拖动：

1. **全屏覆盖式 UI**：如音乐播放器、视频播放器
2. **悬浮工具窗口**：工具栏、调色板
3. **自定义皮肤程序**：整个窗口外观由程序绘制
4. **现代风格应用**：仿照 Windows 11 磁贴风格
5. **游戏内叠加层**：如游戏内聊天框

去掉标题栏通常通过修改窗口样式：

```cpp
// 去掉标题栏（WS_CAPTION 包含 WS_BORDER）
ModifyStyle(WS_CAPTION | WS_THICKFRAME, 0);

// 或者在 PreCreateWindow 中设置
cs.style &= ~(WS_CAPTION | WS_THICKFRAME);
cs.style |= WS_POPUP;
```

## 方法一：WM_NCHITTEST 欺骗法

### 原理

Windows 用 `WM_NCHITTEST` 来确定鼠标点击了窗口的哪个区域（标题栏、边框、客户区等）。非客户区（如标题栏）的拖动由 Windows 系统处理。

通过拦截 `WM_NCHITTEST`，当鼠标在客户区时返回 `HTCAPTION`（假装是标题栏），让 Windows 以为用户在拖动标题栏，从而触发内置的窗口移动逻辑。

### 实现

```cpp
// 在消息映射中添加
BEGIN_MESSAGE_MAP(CMyDialog, CDialog)
    ON_WM_NCHITTEST()
END_MESSAGE_MAP()

LRESULT CMyDialog::OnNcHitTest(CPoint point)
{
    LRESULT hit = CDialog::OnNcHitTest(point);
    
    // 如果点击在客户区，假装点击了标题栏
    if (hit == HTCLIENT) {
        // 可以在这里添加例外区域（如按钮区域不拖动）
        return HTCAPTION;
    }
    
    return hit;
}
```

### 高级版：排除控件区域

```cpp
LRESULT CMyDialog::OnNcHitTest(CPoint point)
{
    LRESULT hit = CDialog::OnNcHitTest(point);
    
    if (hit == HTCLIENT) {
        // 将屏幕坐标转为客户区坐标
        CPoint clientPt = point;
        ScreenToClient(&clientPt);
        
        // 排除按钮区域（不触发拖动）
        CRect btnRect;
        m_btnClose.GetWindowRect(&btnRect);
        ScreenToClient(&btnRect);
        
        if (!btnRect.PtInRect(clientPt)) {
            return HTCAPTION;
        }
    }
    
    return hit;
}
```

### 优缺点

- ✅ 代码极简，Windows 处理所有移动逻辑（包括边界检测、磁吸等）
- ✅ 自动支持窗口磁吸到屏幕边缘
- ✅ 与系统的窗口动画兼容
- ❌ 整个客户区都变成了"标题栏"，右键菜单行为会改变
- ❌ 双击客户区会触发最大化（如果有 WS_MAXIMIZEBOX）
- ❌ 无法精细控制可拖动区域

## 方法二：鼠标消息追踪法（WM_LBUTTONDOWN/MOUSEMOVE）

### 原理

手动追踪鼠标按下、移动、抬起事件，计算偏移量并移动窗口。

### 实现

```cpp
// 头文件中添加成员变量
class CMyDialog : public CDialog {
    BOOL m_bDragging;
    CPoint m_ptDragStart;  // 鼠标按下时的屏幕坐标
    CPoint m_ptWndStart;   // 鼠标按下时窗口左上角屏幕坐标
    // ...
};

// 初始化
CMyDialog::CMyDialog(CWnd* pParent)
    : CDialog(IDD_MYDIALOG, pParent)
    , m_bDragging(FALSE)
{
}

BEGIN_MESSAGE_MAP(CMyDialog, CDialog)
    ON_WM_LBUTTONDOWN()
    ON_WM_LBUTTONUP()
    ON_WM_MOUSEMOVE()
    ON_WM_CAPTURECHANGED()
END_MESSAGE_MAP()

void CMyDialog::OnLButtonDown(UINT nFlags, CPoint point)
{
    // 可选：排除某些区域不触发拖动
    // （point 是客户区坐标）
    
    m_bDragging = TRUE;
    
    // 记录起始位置
    m_ptDragStart = point;
    ClientToScreen(&m_ptDragStart);  // 转为屏幕坐标
    
    CRect rect;
    GetWindowRect(&rect);
    m_ptWndStart = rect.TopLeft();
    
    // 捕获鼠标（即使鼠标移出窗口也能收到消息）
    SetCapture();
    
    CDialog::OnLButtonDown(nFlags, point);
}

void CMyDialog::OnLButtonUp(UINT nFlags, CPoint point)
{
    if (m_bDragging) {
        m_bDragging = FALSE;
        ReleaseCapture();
    }
    
    CDialog::OnLButtonUp(nFlags, point);
}

void CMyDialog::OnMouseMove(UINT nFlags, CPoint point)
{
    if (m_bDragging && (nFlags & MK_LBUTTON)) {
        // 计算当前鼠标屏幕坐标
        CPoint ptCurrent = point;
        ClientToScreen(&ptCurrent);
        
        // 计算位移
        int dx = ptCurrent.x - m_ptDragStart.x;
        int dy = ptCurrent.y - m_ptDragStart.y;
        
        // 移动窗口
        SetWindowPos(nullptr,
            m_ptWndStart.x + dx,
            m_ptWndStart.y + dy,
            0, 0,
            SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE
        );
    }
    
    CDialog::OnMouseMove(nFlags, point);
}

void CMyDialog::OnCaptureChanged(CWnd* pWnd)
{
    // 如果鼠标捕获被其他窗口夺走，停止拖动
    m_bDragging = FALSE;
    CDialog::OnCaptureChanged(pWnd);
}
```

### 优缺点

- ✅ 完全控制拖动区域（可精确排除按钮等控件）
- ✅ 不影响右键菜单等消息
- ✅ 可以添加自定义逻辑（如限制移动范围）
- ❌ 代码量较多
- ❌ 不会自动支持屏幕边缘磁吸（需自行实现）
- ❌ 在某些 DPI 场景下需要额外处理

## 方法三：SendMessage WM_SYSCOMMAND SC_MOVE 法

### 原理

直接发送 `WM_SYSCOMMAND` + `SC_MOVE` 消息，模拟用户点击了系统菜单的"移动"命令，让系统接管移动逻辑。

```cpp
void CMyDialog::OnLButtonDown(UINT nFlags, CPoint point)
{
    // 释放当前鼠标捕获
    ReleaseCapture();
    
    // 发送系统移动命令
    SendMessage(WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
    
    // 注意：SendMessage 会阻塞直到移动结束
    // 这里之后的代码在移动完成后才执行
}
```

### 注意事项

这个方法本质上和方法一（WM_NCHITTEST）效果相同，但调用时机不同。

- `SC_MOVE | HTCAPTION`：模拟从标题栏开始移动
- 调用后 Windows 进入移动模式，直到用户松开鼠标

```cpp
// 更完整的写法，防止在某些情况下出现问题
void CMyDialog::OnLButtonDown(UINT nFlags, CPoint point)
{
    CDialog::OnLButtonDown(nFlags, point);
    
    if (GetCapture() == this) {
        ReleaseCapture();
    }
    
    PostMessage(WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
}
```

使用 `PostMessage` 而非 `SendMessage` 可以避免在消息处理中递归调用。

### 优缺点

- ✅ 代码简洁
- ✅ 支持系统拖动特性（磁吸等）
- ❌ 与方法一本质相同，局限性类似
- ❌ 不够直观

## 三种方法对比表格

| 对比项 | WM_NCHITTEST 法 | 鼠标消息追踪法 | WM_SYSCOMMAND 法 |
|--------|-----------------|----------------|-----------------|
| 代码量 | 极少（~10 行） | 较多（~60 行） | 少（~5 行） |
| 实现复杂度 | 低 | 中 | 低 |
| 拖动区域控制 | 中（需过滤控件） | 高（完全自定义） | 中 |
| 系统磁吸支持 | ✅ 自动 | ❌ 需手动 | ✅ 自动 |
| 右键菜单影响 | 有 | 无 | 有 |
| 双击最大化影响 | 有 | 无 | 有 |
| DPI 友好性 | ✅ 系统处理 | 需注意 | ✅ 系统处理 |
| 自定义动画 | ❌ | ✅ 可以 | ❌ |
| 适用场景 | 简单无标题栏窗口 | 复杂自定义 UI | 简单场景 |

## DPI 适配注意事项

在方法二（鼠标消息追踪法）中，DPI 缩放可能导致拖动不准确：

```cpp
void CMyDialog::OnMouseMove(UINT nFlags, CPoint point)
{
    if (m_bDragging && (nFlags & MK_LBUTTON)) {
        // Windows 10 1607+ 的 Per-Monitor DPI v2
        // ClientToScreen 在 DPI 感知应用中通常是正确的
        // 但如果使用了 DPI 虚拟化，需要额外处理
        
        CPoint ptCurrent = point;
        ClientToScreen(&ptCurrent);  // 已经处理了 DPI 缩放
        
        int dx = ptCurrent.x - m_ptDragStart.x;
        int dy = ptCurrent.y - m_ptDragStart.y;
        
        SetWindowPos(nullptr,
            m_ptWndStart.x + dx,
            m_ptWndStart.y + dy,
            0, 0,
            SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE
        );
    }
}
```

如果应用在 manifest 中声明了 `PerMonitorV2` DPI 感知，`ClientToScreen` 和 `SetWindowPos` 使用的是物理像素，通常不需要额外换算。

### manifest 配置

```xml
<!-- app.manifest -->
<application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
        <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">
            PerMonitorV2
        </dpiAwareness>
    </windowsSettings>
</application>
```

## 推荐选择

- **简单工具窗口**：用方法一（WM_NCHITTEST），代码最少
- **复杂自定义界面**（有按钮、控件等需要精确点击）：用方法二（鼠标消息追踪），控制最精细
- **需要限制移动范围**：用方法二，可在 `OnMouseMove` 中添加边界约束

实际项目中，方法一和方法二最为常用，可根据 UI 复杂程度灵活选择。
',
    word_count = 1615
WHERE slug = 'mfc-drag-window';

UPDATE posts
SET description = 'LeetCode 476 题，用掩码 XOR 实现整数补数，附 C++/Python/Java 三种实现及补数与补码的区别',
    content = 'LeetCode 476 号题"数字的补数"（Number Complement）是一道经典的位运算题，看似简单，却能引出多种思路和技巧。本文从朴素解法到位运算优化，逐步推导，并给出 Python、C++、JavaScript 三语言实现。

## 题目描述

给你一个**正整数** `num`，输出它的补数。补数是对该数的二进制表示取反（仅对有效位取反，不包含前导零）。

**示例：**

```text
输入：num = 5
输出：2
解释：5 的二进制是 101，取反得 010，即 2

输入：num = 1
输出：0
解释：1 的二进制是 1，取反得 0

输入：num = 7
输出：0
解释：7 的二进制是 111，取反得 000，即 0

输入：num = 10
输出：5
解释：10 的二进制是 1010，取反得 0101，即 5
```

**约束**：`1 <= num < 2^31`

## 朴素解法

最直观的方法：逐位取反。

```python
def findComplement_naive(num: int) -> int:
    # 找到最高有效位的位置
    bit = 1
    temp = num
    result = 0
    pos = 0
    
    while temp > 0:
        # 取当前最低位，取反后放到结果对应位置
        current_bit = temp & 1
        flipped = 1 - current_bit  # 0变1，1变0
        result |= (flipped << pos)
        temp >>= 1
        pos += 1
    
    return result
```

时间复杂度 O(log n)，空间复杂度 O(1)。

## 位运算思路推导

### 核心思想：XOR 取反

对二进制数取反，等价于与全 1 掩码进行 XOR 运算：

```text
  101  (5)
XOR
  111  (mask = 全1)
= 010  (2，即结果)
```

问题转化为：如何构造一个与 `num` 等长的"全 1 掩码"？

### 掩码的含义

如果 `num` 有 `k` 位有效位，那么掩码 `mask = 2^k - 1`，即 k 个 1。

```text
num = 5 = 0b101  （3 位）
mask    = 0b111  = 2^3 - 1 = 7
result  = 5 XOR 7 = 2
```

```text
num = 10 = 0b1010  （4 位）
mask     = 0b1111  = 2^4 - 1 = 15
result   = 10 XOR 15 = 5
```

## 掩码生成的三种方法

### 方法一：循环移位

```python
def get_mask_loop(num: int) -> int:
    mask = 1
    while mask <= num:
        mask <<= 1
    return mask - 1
```

解析：
- 从 `mask = 1` 开始，不断左移
- 当 `mask > num` 时，`mask` 是 `2^k`（比 num 多一位）
- `mask - 1` 就是 k 个 1 组成的掩码

```text
num = 5 (0b101):
mask 迭代: 1 → 2 → 4 → 8 (8 > 5, 停止)
mask - 1 = 7 = 0b111  ✓
```

### 方法二：bit_length()

Python 的整数有 `bit_length()` 方法，返回二进制表示的有效位数：

```python
def get_mask_bitlength(num: int) -> int:
    k = num.bit_length()  # 有效位数
    return (1 << k) - 1   # 2^k - 1
```

```text
5.bit_length() = 3
(1 << 3) - 1 = 8 - 1 = 7 = 0b111  ✓
```

这是 Python 中最简洁的方法。

### 方法三：log2 计算

```python
import math

def get_mask_log(num: int) -> int:
    k = math.floor(math.log2(num)) + 1  # 位数
    return (1 << k) - 1
```

注意：浮点数精度问题可能导致 `math.log2` 在某些特殊值（如 `2^k`）时返回不准确的结果，推荐使用 `bit_length()` 代替。

```python
# 安全版本（避免浮点问题）
def get_mask_safe(num: int) -> int:
    k = int(math.log2(num)) + 1
    # 验证并修正
    if (1 << (k-1)) > num:
        k -= 1
    return (1 << k) - 1
```

## 完整解法

### Python

```python
class Solution:
    def findComplement(self, num: int) -> int:
        # 方法一：位移构造掩码
        mask = 1
        while mask <= num:
            mask <<= 1
        return (mask - 1) ^ num
    
    # 方法二：bit_length（更Pythonic）
    def findComplement_v2(self, num: int) -> int:
        return ((1 << num.bit_length()) - 1) ^ num
    
    # 方法三：一行版本
    def findComplement_v3(self, num: int) -> int:
        return num ^ (2 ** num.bit_length() - 1)
```

### C++

```cpp
class Solution {
public:
    int findComplement(int num) {
        // 构造掩码（使用 unsigned 避免溢出）
        unsigned int mask = 1;
        while (mask <= (unsigned int)num) {
            mask <<= 1;
        }
        return (mask - 1) ^ num;
    }
    
    // 使用内置函数（GCC）
    int findComplement_v2(int num) {
        // __builtin_clz 计算前导零数
        // 32 位整数总位数 - 前导零数 = 有效位数
        int k = 32 - __builtin_clz(num);
        // 构造 k 个 1 的掩码
        // 注意：当 k=32 时，(1 << 32) 会溢出，需要特殊处理
        if (k == 32) return ~num;
        int mask = (1 << k) - 1;
        return mask ^ num;
    }
    
    // 更安全的版本（使用 long long 避免溢出）
    int findComplement_v3(int num) {
        long long mask = 1;
        while (mask <= num) {
            mask <<= 1;
        }
        return (int)((mask - 1) ^ num);
    }
};
```

注意 C++ 中的溢出风险：
- `int` 是有符号 32 位，左移到第 31 位会触发未定义行为
- 使用 `unsigned int` 或 `long long` 更安全

### JavaScript

```javascript
/**
 * @param {number} num
 * @return {number}
 */
var findComplement = function(num) {
    // JavaScript 的位运算基于 32 位有符号整数
    let mask = 1;
    while (mask <= num) {
        mask <<= 1;
    }
    return (mask - 1) ^ num;
};

// 使用 Math.clz32（计算 32 位前导零）
var findComplement_v2 = function(num) {
    const k = 32 - Math.clz32(num);
    const mask = (1 << k) - 1;
    return mask ^ num;
};

// 注意：JavaScript 的位运算只支持 32 位整数
// 对于 num >= 2^30 时，(1 << k) 可能出现符号位问题
// 使用 >>>0 转为无符号
var findComplement_safe = function(num) {
    let mask = 1;
    while ((mask >>> 0) <= (num >>> 0)) {
        mask = (mask << 1) >>> 0;
    }
    return ((mask - 1) ^ num) >>> 0;
};
```

## 复杂度分析

所有方法的复杂度均为：

- **时间复杂度**：O(log n)——需要处理 num 的每一位
- **空间复杂度**：O(1)——仅使用常数个变量

实际上，`bit_length()` / `__builtin_clz` 是 O(1) 的硬件指令级操作，在这道题中完全等价，但概念上更接近 O(log n)。

## 相关题目延伸

### LeetCode 461：汉明距离

汉明距离 = 两个整数 XOR 后 1 的个数：
```python
def hammingDistance(x, y):
    return bin(x ^ y).count(''1'')
```

### LeetCode 191：位 1 的个数（汉明重量）

```python
def hammingWeight(n):
    return bin(n).count(''1'')
    # 或用 Brian Kernighan 算法
    count = 0
    while n:
        n &= n - 1  # 清除最低位的 1
        count += 1
    return count
```

### LeetCode 338：比特位计数

```python
def countBits(n):
    dp = [0] * (n + 1)
    for i in range(1, n + 1):
        dp[i] = dp[i >> 1] + (i & 1)
    return dp
```

### 延伸思考：负数的补码

本题的"补数"（complement）与计算机底层的"补码"（two''s complement）不同：
- 本题补数 = 对有效位取反（无符号视角）
- 补码 = 取反 + 1（有符号表示负数的方式）

区分清楚这两个概念，有助于理解更复杂的位运算题。

掌握了掩码构造技巧后，遇到类似的"对有效位操作"的题目，都可以套用这个思路。
',
    word_count = 1368
WHERE slug = 'algorithm-number-complement';

-- Rebuild FTS5 index from published posts
DELETE FROM posts_fts;
INSERT INTO posts_fts (slug, title, description, content)
SELECT slug, title, COALESCE(description, ''), COALESCE(content, '')
FROM posts
WHERE draft = 0 AND slug != 'about';
