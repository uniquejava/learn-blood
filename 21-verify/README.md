# 21 · 属性测试与模型检查

[目录](../README.md#章节目录) · [上一章](../20-bookstore/) · [练习起点](starter/) · [参考答案](solution/)

每页能放 25 行，怎么验证任意行数都能分到足够的页，最后一页也不多余？书店只有 3 本书，反复预留和归还后，怎么验证库存总数始终为 3？

这一章用两种方法回答这两个问题。

1. **属性测试**用 `std.Tape` 生成输入，检查分页结果应满足的性质。断言失败时，Blood 会尝试缩小反例，并给出 `--replay` 令牌供你复现。
2. **模型检查**用 `pkg/verify` 描述库存状态和允许的动作，遍历模型中所有可达状态，检查库存总量。再用具体的转移测试确认每次操作确实移动了一本书。

## 先看成品效果

运行成品程序 `main.blood`，会输出四个边界行数的分页结果：

```text
pages(0)=0 pages(1)=1 pages(25)=1 pages(26)=2
```

运行 `blood test` 时，分页属性测试默认在虚拟机中跑 8 个样例。其余三条测试检查分页边界、库存不变量和每个动作的结果。首次运行的输出节选如下。

```text
lesson21.all rows fit on the pages (depth 0, Direct) vm
  pass cases=8
ok listed=0 picked=4 executed=4 passed=4 failed=0 skipped=0 refused=0
```

从仓库根目录运行参考答案。

```sh
(cd 21-verify/solution && blood test && blood run)
```

括号里的命令在子 Shell 中执行，结束后终端仍在仓库根目录。

---

## 准备工作：认识目录结构并确认起点

打开 [starter/](starter/) 目录，里面有四个文件：

- [starter/package.blood](starter/package.blood)：包清单，通过 `test_deps: [Dep { name: "verify", source: .Blood }]` 仅在测试阶段引入 `verify`，无需额外的 `caps` 或 `grants`。
- [starter/package.lock](starter/package.lock)：依赖锁文件，固定 `verify` 的精确版本（`test_only: true`）。
- [starter/main.blood](starter/main.blood)：源码骨架，刻意预埋了经典的 `rows / 25` 分页 Bug（Step 1）和待补全的库存状态转移函数 `apply_action`（Step 2）。
- [starter/verify_tests.blood](starter/verify_tests.blood)：独立测试文件，包含 Step 1 的 `std.Tape` 属性测试与边界测试，以及 Step 2 的有限状态模型检查和动作测试。

先进入 `starter/` 确认起步状态：

```sh
cd 21-verify/starter
blood check
blood test --list
```

你会看到 `ok: check`，以及列出的 4 条测试（注意第一条结尾标的是 `vm`——带 `std.Tape` 的属性测试固定在 VM 上运行）：

- `@tag("step1")`：`all rows fit on the pages`（`vm`）
- `@tag("step2")`：`each action moves one copy or rejects an empty source`（`native`）
- `@tag("step1")`：`page count handles boundaries without overflow`（`native`）
- `@tag("step2")`：`reserving and releasing preserve all three copies`（`native`）

---

## Step 1：先亲眼看 `std.Tape` 抓出分页 Bug 并收缩到最小反例，再修复 `page_count`

### 先跑红灯：体验自动收缩与 `--replay`

先保留起始代码，用种子 0 运行分页属性测试。

```sh
blood test --seed 0 -k 'all rows fit on the pages'
```

`rows / 25` 向下取整，给 535 行数据只分配了 21 页，最多放下 525 行。Blood 0.0.25 经过 14 次探测，把反例缩小到 **1 行**。

```text
lesson21.all rows fit on the pages (depth 0, Direct) vm
  fail cases=1 seed=0: assertion_failed: 525 < 535
  original: bt1_34_lesson21.all rows fit on the pages_0_535
  shrink: 14/192 probes
  reduced: bt1_34_lesson21.all rows fit on the pages_0_1
  rerun: blood test --replay 'bt1_34_lesson21.all rows fit on the pages_0_1' --engine vm
```

顺手执行它打印的 `--replay` 命令，可以精准复现 `1` 行这个最小失败现场：

```sh
blood test --replay 'bt1_34_lesson21.all rows fit on the pages_0_1' --engine vm
```

输出会直接报出 `assertion_failed: 0 < 1`。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 1)` 注释的 `page_count` 函数。

### 写什么

把 `rows / 25` 改成既向上取整、又绝不会在 `std.u64.MAX` 附近溢出的写法：

```rust
pub fn page_count(rows: u64) -> u64 {
    if rows == 0 { 0 } else { (rows - 1) / 25 + 1 }
}
```

### 为什么这样写

1. **检查页数是否恰好够用**。[verify_tests.blood](starter/verify_tests.blood) 通过 `random.pick(1000)` 抽取 0 到 999 行的输入。
   ```rust
   assert pages * 25 >= rows
   if rows == 0 {
       assert pages == 0
   } else {
       assert (pages - 1) * 25 < rows
   }
   ```
   第一条断言保证所有行都放得下。零行时必须返回零页。有数据时，少一页就必须放不下。接近 `std.u64.MAX` 时，连正确页数乘以 25 都可能溢出，所以单独用边界测试核对最大行数对应的页数。

2. **为什么不写 `(rows + 24) / 25`？**
   当 `rows` 接近 `std.u64.MAX` 时，`rows + 24` 会先整数溢出。先判 `rows == 0` 返回 `0`，再算 `(rows - 1) / 25 + 1`，在 `0..=std.u64.MAX` 全域都安全。

### 怎么验证

```sh
blood test --tag step1
```

预期 2 条测试全部变绿。想更彻底地压测一下？可以顺手跑 1024 个随机种子：

```sh
blood test --seeds 1024 -k 'all rows fit on the pages'
```

---

## Step 2：实现 `apply_action`——用 `pkg/verify` 穷举图书预留状态机

属性测试靠随机抽样，而**模型检查（Model Checking）**在状态空间有限时直接做**穷举证明**。这一步延续[第 20 章](../20-bookstore/)的书店主题：一共有 **3 本书**，每本书要么在架（`available`），要么被预留（`reserved`），有两个动作：

- `Reserve`：当 `available > 0` 时，把 1 本书从 `available` 挪到 `reserved`；
- `Release`：当 `reserved > 0` 时，把 1 本书从 `reserved` 挪回 `available`。

两个动作都只能移动一本书。来源为空时返回 `.None`。模型检查的不变量是**每个可达状态都满足 `s.available + s.reserved == 3`**。

### 改哪里

打开 [starter/main.blood](starter/main.blood)，找到带 `// TODO(Step 2)` 注释的 `apply_action` 函数。

### 写什么

补全 `apply_action`：

```rust
priv fn apply_action(s: StockState, action: StockAction) -> Option<StockState> {
    match action {
        .Reserve if s.available > 0 => .Some(StockState { available: s.available - 1, reserved: s.reserved + 1 }),
        .Release if s.reserved > 0 => .Some(StockState { available: s.available + 1, reserved: s.reserved - 1 }),
        _ => .None,
    }
}
```

### 为什么这样写

1. **看一眼 [verify_tests.blood](starter/verify_tests.blood) 里的 `verify.Model<StockState, StockAction>`**：
   - `init`：放入初始状态 `{ available: 3, reserved: 0 }`；
   - `actions`：列出当前状态下允许执行的动作（`Reserve` / `Release`）；
   - `step`：调用我们写的 `apply_action(s, a)` 计算下一状态；
   - `check`：一旦 `s.available + s.reserved != 3`，就向 `broken` 报告 `verify.FailureId.invariant("stock", .Custom("total_changed"))`。
2. **用 `sp.explore` 穷举证明，并同时断言图规模**：
   ```rust
   let sp = verify.spec<StockModel, StockState, StockAction>(StockModel {})
   let space = sp.explore(.{ name: "bookstore" })
   assert space.states_len() == 4
   assert space.generated_edges() == 6
   ```
   `sp.explore(...)` 会断言结论为 `.Proved`。按 `(在架, 预留)` 排列，预期状态图为 `(3,0) ⇄ (2,1) ⇄ (1,2) ⇄ (0,3)`，共 4 个状态、6 条有向边。

   **为什么还要单独测试动作？** 如果归还时直接返回 `.Some(s)`，连续预留仍能走遍 4 个状态。归还操作虽然变成原地不动，总量和边数却都没变。第二条测试逐一核对 6 条边的目标，还会检查模型跳过的两种非法动作，即无书可预留和无书可归还。
3. **如果写错了会怎样？**
   假设你在 `.Release` 分支里手滑把 `available + 1` 写上了，却忘了写 `reserved - 1`：运行 `blood test --tag step2` 时，`verify` 立刻会报出：
   ```text
   expected proved, got violated bookstore stock custom:total_changed: bookstore breaks stock custom:total_changed after 2 steps
   ```
   检查 `sp.try_explore(...).verdict` 的 `.Violated` 分支，从 `witness` 的 `.Trace` 中可以读出最短反例路径：`[StockAction.Reserve, StockAction.Release]`。

### 怎么验证

```sh
blood test --tag step2
```

预期两条测试都通过。状态数和边数由测试中的断言核对，终端默认只输出测试摘要。

> **小提示**
> - 本章的 `verify` 放在 `test_deps` 中，只有 `blood test` 会编译它；`blood run` 产物不带任何测试框架依赖。
> - `sp.explore()` 遇到违例会直接断言失败；想在测试里自己读出状态图统计或反例轨迹，用 `sp.try_explore()`。

---

## 最终验收

在 `21-verify/starter` 目录下运行以下命令，确认 4 条测试通过，再检查、构建并运行程序。

```sh
blood test
blood check
blood lint main.blood
blood lint verify_tests.blood
blood build
blood run
```

全部绿灯后，可以对比一下 `starter/` 与 `solution/`：

```sh
cd ..
diff -ru -x lesson21 -x .blood starter solution
```

---

## 课后挑战

1. **故意写错 `Release` 看最短反例**：在 `starter/main.blood` 里临时把 `reserved: s.reserved - 1` 改为 `reserved: s.reserved`，跑 `blood test --tag step2` 观察报错；再用 `sp.try_explore(.{ name: "bookstore" })` 检查违例轨迹（记得测完恢复正确代码）。
2. **加一个 `sold` 字段与 `Fulfill` 动作**：把 `StockState` 扩成 `{ available: u64, reserved: u64, sold: u64 }`，新增 `StockAction.Fulfill`（当 `reserved > 0` 时把 1 本书从 `reserved` 挪到 `sold`），保持不变量 `available + reserved + sold == 3`，看看可达状态数和边数各变成了多少？
3. **继续深入**：运行 `blood guide testing` 或 `blood show --sig verify.property verify.compare verify.breaks`，了解 `verify.property`、`verify.compare` 差分测试和 `verify.breaks` 变异检查。
