# 21 · 属性测试与模型检查

[目录](../README.md#章节目录) · [上一章](../20-bookstore/) · [动手练习](#动手练习) · [下一章](../22-ffi/)

上一章的书店每卖出一本书，就在 `orders` 表里添一行。现在店员要按页查看订单，每页最多 25 行。刚好有 25 笔订单时，一页就够了。再来一笔，页面上就得出现通往第二页的链接。

我们用 `page_count(rows)` 算出总页数，供页面生成链接。约定没有订单时不显示分页链接，页数为 0。这样就有了四个容易核对的例子。

```rust
assert page_count(0) == 0
assert page_count(1) == 1
assert page_count(25) == 1
assert page_count(26) == 2
```

如果直接用 `rows / 25` 计算页数，整数除法会舍去余数，第二条和第四条断言就会失败。可一旦要检查更多行数，我们还得为每个输入算一遍正确答案。把实现里的公式搬进测试，很容易连错误也一起搬过去。

其实，只要有订单，就能用两个条件判断页数是否正确。**所有行都放得下，少一页就放不下。** 这样一来，无须预先知道答案，也能检查程序算出的页数。

## 让测试自己挑行数

```rust
test "all rows fit on the pages" (seed: u64, mut random: std.Tape) {
    let rows = random.pick(1000)
    let pages = page_count(rows)
    assert pages * 25 >= rows
    if rows == 0 {
        assert pages == 0
    } else {
        assert (pages - 1) * 25 < rows
    }
}
```

和普通的 `test` 相比，这里多了两个参数。测试运行器提供种子 `seed` 和一份可以记录、重放取值过程的 `std.Tape`。每次调用 `random.pick(1000)` 都会从 0 到 999 中取一个整数，并推进这份记录，所以参数写作 `mut random`。测试本身只用到了后者。

这就是属性测试。我们把一组输入共同满足的条件写成断言，让运行器生成具体的例子。

以 535 行为例。21 页只能放 525 行，第一条断言就会失败。多分一点，给 23 页呢？拿掉最后一页，剩下的 22 页还能放 550 行，最后一条断言又会失败。只有 22 页同时满足这两个条件。零行单独处理，因为这时根本没有最后一页可减。

用种子 0 测试 `rows / 25`，运行器选中了 535 行。发现 21 页放不下这些订单后，它又做了 14 次探测，把能触发同一错误的输入缩小到 1 行。报告第一行的 `0 < 1` 对应这个最小例子。程序只分配了 0 页，连一笔订单也放不下。

```text
fail cases=1 seed=0: assertion_failed: 0 < 1
original: bt1_34_lesson21.all rows fit on the pages_0_535
shrink: 14/192 probes
reduced: bt1_34_lesson21.all rows fit on the pages_0_1
```

这个过程称为收缩。`original` 和 `reduced` 后面的两串文字分别记录原始输入和缩小后的输入。把其中一串传给 `blood test --replay` 就能重放相应的失败。

## 测试里的乘法也可能溢出

最常用的修正是 `(rows + 24) / 25`。在刚才的抽样范围内，这个公式完全够用。可函数接受的是 `u64`，传入 `std.u64.MAX` 时，加法本身就会溢出。

可以从最后一行的位置推导一个等价的算法。第 26 行前面有 25 行，刚好占满一页，它自己落在第二页。第 25 行前面只有 24 行，还没占满一页，它自己就在第一页。

```rust
pub fn page_count(rows: u64) -> u64 {
    if rows == 0 { 0 } else { (rows - 1) / 25 + 1 }
}
```

先排除 0，再减 1，除以 25 以后也有足够的余地加 1。现在能不能让上面的属性测试直接抽取整个 `u64` 范围？

还有一处乘法。即便 `pages` 完全正确，最后一页的容量也可能让 `pages * 25` 超出 `u64`。因此这里把随机输入限制在小范围，另写一条不需要乘法的边界断言。`std.u64.MAX` 除以 25 余 15，确实需要多一页。

```rust
assert page_count(std.u64.MAX) == std.u64.MAX / 25 + 1
```

## 库存一共只有四种状态

假设书店准备推出一项新服务。顾客可以先预留一本书，稍后再决定是否下单。预留后，其他人能买到的书少了一本。顾客取消预留，这本书就重新上架。

测试 `page_count` 时，给出行数就能算出唯一的答案。现在即使只测试「取消预留」这一个动作，也要知道此前有没有人预留过书。我们要检验的规则是，无论怎样交替预留和取消，在架和预留的数量相加始终等于原来的库存。

先把范围缩小到同一种书的三本库存，暂时只考虑预留和取消两个动作。每本书要么在架，要么已被预留。用一对整数 `(在架, 预留)` 表示当前状态，向右走一步是预留，向左走一步是取消。

```text
(3, 0) ⇄ (2, 1) ⇄ (1, 2) ⇄ (0, 3)
```

虽然「预留、取消、再预留」可以无限重复，回到 `(2, 1)` 后，能做的事和上次完全一样。只要下一步仅取决于当前这两个数，检查过一个状态的所有出路之后，再次遇到它就不用重查了。这使得穷举成为可能。

```rust
@derive(Copy, Eq, Hash)
priv struct StockState { available: u64, reserved: u64 }

@derive(Copy)
priv enum StockAction { Reserve, Release }

priv fn apply_action(s: StockState, action: StockAction) -> Option<StockState> {
    match action {
        .Reserve if s.available > 0 => .Some(StockState { available: s.available - 1, reserved: s.reserved + 1 }),
        .Release if s.reserved > 0 => .Some(StockState { available: s.available + 1, reserved: s.reserved - 1 }),
        _ => .None,
    }
}
```

检查器需要记住哪些状态已经访问过。`Eq` 让它能比较两份库存，`Hash` 让它能在哈希表里查找这对数字。每个分支里的 `if` 是匹配的附加条件。比如在 `(3, 0)` 取消预留，动作虽然是 `.Release`，却没有已预留的书可退，最后一个分支就返回 `.None`。

### 怎样让检查器遍历这张图

从初始状态出发，列举每一步允许的动作，检查每个能到达的状态是否满足同一条规则，这就是本例的模型检查。`verify` 包用 `Model` 约定如何描述这个状态机。下面的 `StockModel` 自身没有字段。变化的库存由检查器通过 `s` 传给它，动作由 `a` 传入。`init` 和 `actions` 都向调用方提供的向量里追加结果。

```rust
@derive(Copy)
priv struct StockModel {}

impl verify.Model<StockState, StockAction> for StockModel {
    fn init(_m: Self, mut out: Vec<StockState>) {
        out.push(StockState { available: 3, reserved: 0 })
    }

    fn actions(_m: Self, s: StockState, mut out: Vec<StockAction>) {
        if s.available > 0 { out.push(.Reserve) }
        if s.reserved > 0 { out.push(.Release) }
    }

    fn step(_m: Self, s: StockState, a: StockAction) -> Option<StockState> {
        apply_action(s, a)
    }

    fn check(_m: Self, s: StockState, mut broken: Vec<verify.FailureId>) {
        if s.available + s.reserved != 3 {
            broken.push(verify.FailureId.invariant("stock", .Custom("total_changed")))
        }
    }
}
```

从 `init` 给出的 `(3, 0)` 出发，`actions` 只列出预留。`step` 执行它，得到 `(2, 1)`。在这个新状态上，预留和取消都合法，于是检查器会沿两个方向继续探索。它对每个状态都用 `check` 检查同一个不变量，即库存总数始终为 3。检查失败时，`broken` 里会留下一个名为 `total_changed` 的记录。

```rust
let sp = verify.spec<StockModel, StockState, StockAction>(StockModel {})
let space = sp.explore(.{ name: "bookstore" })
assert space.states_len() == 4
assert space.generated_edges() == 6
```

`spec` 把模型、状态和动作的类型配在一起。`explore` 的参数是给这次检查命名的配置，`.{ ... }` 省略了能由参数位置推断出的类型名。如果检查器无法证明不变量，`explore` 就会让测试失败。后两条断言还要求它找到 4 个状态和 6 条有向边。图上有 3 对相邻状态，每对可以来回走，恰好是 6 条边。

### 取消预留时什么也没做，检查能通过吗？

把 `.Release` 的成功分支临时换成 `.Some(s)`。库存总数显然没变。连续预留仍然可以访问全部 4 个状态，原来的 3 条返回边现在各自指向自己，总边数也没变。刚才的测试会通过。

所以还需要一条直接检查动作的测试。把上图从左到右的四个状态依次放进 `states`，逐对核对目的地。

```rust
assert apply_action(states[0], .Release) == .None
assert apply_action(states[3], .Reserve) == .None
for i in 0..3 {
    assert apply_action(states[i], .Reserve) == .Some(states[i + 1])
    assert apply_action(states[i + 1], .Release) == .Some(states[i])
}
```

开头的两条断言也有独立的用处。模型在列举动作时就排除了这两种请求，遍历再完整也不会执行它们。

回到书店。这里验证了这两个动作如何改变三本书的库存。模型里没有数据库、事务或两个同时下单的顾客。要检验实际程序在写订单失败时会不会恢复库存，仍然需要[第 20 章的回滚测试](../20-bookstore/starter/bookstore_tests.blood)。

## 动手练习

从仓库根目录进入[练习包](starter/)，只改 [main.blood](starter/main.blood)。四条测试都在 [verify_tests.blood](starter/verify_tests.blood) 里。[包清单](starter/package.blood)把 `verify` 列在 `test_deps`，运行演示程序时不需要引入模型检查器。

```sh
cd 21-verify/starter
blood check
blood test --list
blood test --seed 0 -k 'all rows fit on the pages'
```

先保留整数除法。`-k` 按名称筛选测试，`--seed` 指定生成输入所用的种子。检查报告中 `original` 的末尾是 `535`，`reduced` 的末尾是 `1`。执行报告给出的重放命令，确认这 1 行仍会触发 `0 < 1`。

```sh
blood test --replay 'bt1_34_lesson21.all rows fit on the pages_0_1' --engine vm
```

在 `TODO(Step 1)` 修正 `page_count`。第一组有两条测试，分别检查抽样性质和边界值。沿用刚才的重放命令，原本失败的输入现在也应通过。报告可能同时出现 `NON-DETERMINISTIC (if code is unchanged)`。这个提示以代码没变为前提，这里重放前已经修过 `page_count`。

```sh
blood test --tag step1
blood test --seeds 1024 -k 'all rows fit on the pages'
```

在 `TODO(Step 2)` 实现 `apply_action`。用图上的两端检查空库存的处理，再检查中间两种状态各能向哪边走。

```sh
blood test --tag step2
blood test
blood check
blood lint main.blood
blood lint verify_tests.blood
blood build
blood run
```

第二组 2 条，全包 4 条。模型的状态数和边数由断言核对，入口只展示分页结果。

```text
pages(0)=0 pages(1)=1 pages(25)=1 pages(26)=2
```

[参考包](solution/)也保留了两组标签。用 `diff -u main.blood ../solution/main.blood` 对照实现。

### 两个错误，哪条测试会发现？

每次只改 `.Release` 成功分支的一处，运行 `blood test --tag step2`，然后恢复。

| 修改 | 模型检查 | 动作测试 |
|---|---|---|
| 直接返回 `.Some(s)` | 通过 | 失败，取消后仍停在原处 |
| 在架加一，预留数保持不变 | 失败，报告 `total_changed after 2 steps` | 失败，返回的库存不对 |

第二个错误只需要两步就能重现。先预留，`(3, 0)` 变成 `(2, 1)`。再取消，错误的实现会得到 `(3, 1)`。需要在测试里读取反例路径时，可以用 `sp.try_explore(.{ name: "bookstore" })` 查看返回的裁决和轨迹。

还可以把已售数量 `sold` 加进模型，让 `Fulfill` 把一本已预留的书改为已售。先画出现在能到达的状态，考虑哪些动作还可逆，再把不变量改成 `available + reserved + sold == 3`，用检查器核对状态数和边数。

[上一章 · 本地图书订购服务](../20-bookstore/) · [目录](../README.md#章节目录) · [下一章 · 让 C 和 Blood 一起结账](../22-ffi/)
