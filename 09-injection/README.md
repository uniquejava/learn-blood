# 09 · 从 Spring 构造器注入到 Blood 的服务装配

[课程目录](../README.md) · [上一章](../08-download/) · [完整示例](main.blood) · [五个测试](checkout_tests.blood) · [下一章](../10-option-result/)

同一本书，普通订单要收运费，活动订单包邮。要让同一个结算函数支持两种运费规则，你会把选择写在哪里？这章先用 Spring 写一遍，再把同一个决策移到 Blood 的入口。

## 先跑起来

在本章目录执行以下命令。示例仅用 Blood 标准库，Java 代码供对照阅读。

```sh
b run
b test
```

没有配置 `b` 快捷命令时，用 `blood` 代替。预期输出如下。

```text
普通订单：共 2 本，实付 8600 分
包邮订单：共 2 本，实付 8000 分
```

每本 4000 分，普通配送未满 10000 分收 600 分，满额免运费。先猜一下，把两处 `receipt(2)` 都改为 `receipt(3)` 后，两行会不会一样？两种订单的金额都会变成 12000 分，原因却不同。一个触发了满额规则，另一个始终包邮。

为突出依赖关系，示例只处理一种书、正数且较小的购买数量，不涉及库存和金额溢出处理。

## 1. 先用熟悉的 Spring 拆开问题

```java
interface Catalog {
    long price();
}

interface Shipping {
    long fee(long subtotal);
}

class Checkout {
    private final Catalog catalog;
    private final Shipping shipping;

    Checkout(Catalog catalog, Shipping shipping) {
        this.catalog = catalog;
        this.shipping = shipping;
    }

    long subtotal(long quantity) {
        return catalog.price() * quantity;
    }

    long total(long quantity) {
        long amount = subtotal(quantity);
        return amount + shipping.fee(amount);
    }

    String receipt(long quantity) {
        return "共 " + quantity + " 本，实付 " + total(quantity) + " 分";
    }
}
```

`quantity` 是每笔订单的数据，调用时传入。`Catalog` 和 `Shipping` 是结算需要的协作者，构造时传入。分清这两类参数，后面读 `needs` 就容易了。

用 Java 配置把两种订单都注册到同一个 Spring 容器。两个 Bean 共享一个目录，各自选择一种运费算法。这里用 lambda 实现只有一个抽象方法的接口。

```java
@Configuration
class StoreConfig {
    @Bean
    Catalog catalog() { return () -> 4000L; }

    @Bean
    Checkout standardCheckout(Catalog catalog) {
        return new Checkout(catalog, amount -> amount >= 10000 ? 0L : 600L);
    }

    @Bean
    Checkout freeCheckout(Catalog catalog) {
        return new Checkout(catalog, amount -> 0L);
    }
}
```

Spring 会为这两个工厂方法解析 `Catalog` 参数。若别的类只需要其中一个 `Checkout`，可以用 `@Qualifier("freeCheckout")` 指明要注入的 Bean。运费策略在这里由 Java 工厂方法直接传入，未单独注册为 Bean。

在 `Checkout` 里，`receipt` 调用了 `total`，两个方法都能访问同一个对象的字段。Blood 示例把它们写成独立函数。依赖由哪些函数使用、在哪里得到实现，可以直接沿函数签名和 `provide` 代码块追踪。

## 2. 用 service 描述调用方可以做什么

```blood
pub service Catalog {
    fn price() -> u64
}

pub service Shipping {
    fn fee(subtotal: u64) -> u64
}
```

读成两句话就够了。“我能查到单价。”“我能根据小计算出运费。”这里还没有决定单价来自哪里，也没有选择运费规则。

容易误解的是名字。Spring 的 `@Service` 常标在具体业务类上，帮助组件扫描。这里的 `service` 更接近上面的 Java 接口。写 `Shipping.fee(amount)` 看似调用静态方法，实际执行的逻辑取决于当前提供的实现。

## 3. 用 layer 实现契约

```blood
pub layer Shipping.Standard: Shipping {
    fn fee(subtotal: u64) -> u64 {
        if subtotal >= 10000 { 0 } else { 600 }
    }
}

pub layer Shipping.Free: Shipping {
    fn fee(subtotal: u64) -> u64 { 0 }
}
```

冒号左边是实现名，右边是它实现的服务。`Shipping.Standard` 和 `Shipping.Free` 都满足同一份契约。前者使用小计，后者无论输入多少都返回 0。

打开源码还能看到 `Catalog.Store`，它给出固定单价 4000。测试文件里另有 `Catalog.Fixture`，单价为 5000。这样买两本恰好落在免运费边界，测试不必修改商店里的价格。

这些带点的实现名采用 `服务名.实现名` 的命名惯例。本章将跨文件使用的实现声明为 `pub`。在 0.0.23 中把 `Shipping.Standard` 改成 `priv layer`，测试文件直接提供它时会遇到 `privacy_violation`。

## 4. needs 为什么要沿调用链写？

先把源码里的 `CheckoutNeeds` 展开，观察每个函数真正需要什么。

```blood
priv fn subtotal(quantity: u64) -> u64 needs { Catalog } {
    Catalog.price() * quantity
}

priv fn total(quantity: u64) -> u64 needs { Catalog, Shipping } {
    let amount = subtotal(quantity)
    amount + Shipping.fee(amount)
}

priv fn receipt(quantity: u64) -> str needs { Catalog, Shipping } {
    "共 $quantity 本，实付 ${total(quantity)} 分"
}
```

```text
receipt(2)                依赖 Catalog、Shipping
└── total(2)              依赖 Catalog、Shipping
    ├── subtotal(2)       只依赖 Catalog
    │   └── Catalog.price()
    └── Shipping.fee(8000)
```

`subtotal` 直接查价格。`total` 既要满足 `subtotal` 的要求，还要自己算运费。`receipt` 虽然只拼字符串，却在插值表达式里调用了 `total`，因此也要能取得两个服务。

**多个普通函数使用相同服务，通常每个函数都要声明这份需求。** 声明多次不会导致重复创建实现。外层提供一次，调用链就可以在这个作用域内使用它。

如果只是想格式化一张收据，可以把计算移到调用处。下面这个版本只接收数据，测试时连价格目录都不用准备。

```blood
priv fn format_receipt(quantity: u64, amount: u64) -> str {
    "共 $quantity 本，实付 $amount 分"
}
```

调用方写 `format_receipt(2, total(2))`，调用方仍需满足 `total` 的依赖。这是缩小依赖范围的一种实用办法。

## 5. bundle 能省掉什么？

[源码](main.blood) 把两组经常一起出现的名字分别归组。

```blood
priv bundle CheckoutNeeds = { Catalog, Shipping }
priv bundle Store = { Catalog.Store, Shipping.Standard }
```

| 在哪里读到 | 展开后 | 回答的问题 |
|---|---|---|
| `needs { CheckoutNeeds }` | `needs { Catalog, Shipping }` | 调用它需要什么服务？ |
| `provide { Store }` | `provide { Catalog.Store, Shipping.Standard }` | 这次选哪一组实现？ |

语法上两者都是 `bundle`，按用途分开命名便于阅读。`CheckoutNeeds` 不指定运费策略，`Store` 选定了普通配送。`bundle` 本身不会启动容器或自动扫描实现。

`total` 和 `receipt` 可以共用 `CheckoutNeeds`。`subtotal` 仍写 `needs { Catalog }`，否则一个只查单价的测试也得准备运费服务。判断是否值得打包，可以问自己“这些函数真的每次都用这一整组依赖吗？”

## 6. provide 在哪里选实现？

```blood
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    provide { Store } {
        std.sys.Stdio.write_out("普通订单：${receipt(2)}\n")?
    }
    provide { Catalog.Store, Shipping.Free } {
        std.sys.Stdio.write_out("包邮订单：${receipt(2)}\n")?
    }
}
```

每个 `provide` 后面都有两对大括号。第一对列实现，第二对圈定使用这些实现的代码。第一笔订单使用普通运费，第二笔保留相同目录，仅换掉运费实现。选择随代码块生效，两个调用都写 `receipt(2)`。

为什么 `main` 的签名里只剩 `std.sys.Stdio`？结算服务已在内部装配，打印仍需标准输出。`main` 能使用标准输出的默认实现。这里的 `fails { std.sys.IoError }` 说明写出可能失败，末尾的 `?` 将它向上传播。`needs` 描述执行条件，`fails` 描述可能出现的错误，两者可以独立阅读。

## 7. 换实现做单元测试

在 Java 中，普通单元测试可以直接构造对象，无需启动 Spring。

```java
var checkout = new Checkout(() -> 5000L, amount -> amount >= 10000 ? 0L : 600L);
assertEquals(10000L, checkout.total(2));
```

Blood 用 `provide` 选择测试目录，并复用正式的运费规则。

```blood
test "swap only the catalog to hit the threshold" {
    provide { Catalog.Fixture, Shipping.Standard } {
        assert total(2) == 10000
    }
}
```

运行 `b test`，再读 [checkout_tests.blood](checkout_tests.blood)。五个测试分别检查最小依赖、9999 与 10000 的分界、替换价格目录、同一函数切换运费规则，以及下面的加急配送。

### 进阶：为什么一个 layer 会 needs 自己实现的服务？

```blood
priv layer Shipping.Express: Shipping needs { Shipping } {
    fn fee(subtotal: u64) -> u64 { Shipping.fee(subtotal) + 200 }
}
```

`provide { Store, Shipping.Express }` 先选定基础运费，再在外面加一层。`Express` 内部调用的 `Shipping.fee` 会交给下层的 `Standard`，因此不会无限递归。Java 里可以把它想成持有 `Shipping delegate` 的装饰器。

| 数量 | 小计 | 基础运费 | 加急费 | 最终金额 |
|---|---:|---:|---:|---:|
| 2 | 8000 | 600 | 200 | 8800 |
| 3 | 12000 | 0 | 200 | 12200 |

这也解释了为什么包装层需要一个基础实现。换成 `Shipping.Free` 作为基础层，加急费依然存在。

## 8. 亲手制造两次编译错误

每次只改一处，执行 `b check` 后先撤销这处修改，再试下一项。

| 改动 | 报错位置 | 修复思路 |
|---|---|---|
| 删除 `receipt` 的 `needs { CheckoutNeeds }` | `receipt` 里调用 `total(quantity)` 的位置 | 把下游要求写回函数签名 |
| 把 `main` 第一处 `provide { Store }` 改成 `provide { Catalog.Store }` | `main` 里调用 `receipt(2)` 的位置 | 补上 `Shipping.Standard` 或恢复 `Store` |

这两种情况在 0.0.23 都会得到 `service_wiring`。先看编译器指出的调用者。如果是普通函数，检查需求是否完整；如果是装配入口，检查有没有选中对应实现。一次诊断可能只指出缺少的一个服务。

## 9. 回到 Spring，哪些概念可以类比？

| Blood | Spring / Java 中最接近的概念 | 使用时要注意 |
|---|---|---|
| `service` | Java 接口 | 定义操作，区别于 Spring 的 `@Service` 注解 |
| `layer` | 接口实现、装饰器 | 可以依赖下层实现，声明本身不会全局注册实例 |
| `needs` | 构造器参数表达的依赖 | 写在函数签名上，间接调用也受检查 |
| `provide` | 工厂方法里选择并组装实际对象 | 选择在代码块内有效，无需按名字查找 Bean |
| `bundle` | 把相关依赖放在一起的配置习惯 | 只给一组成员命名，没有直接对应的 Spring 注解 |

Spring 示例在创建 Bean 时解析构造参数或工厂方法参数。Blood 示例运行 `b check` 就能发现漏掉的服务。Spring 默认的 Bean 单例作用域也不能直接套用到 Blood 的 `provide` 上。这里更像是在某段代码周围明确选好协作者。

延伸阅读可以在终端执行 `b guide effects`。Spring 部分可查阅官方的[构造器注入说明](https://docs.spring.io/spring-framework/reference/core/beans/dependencies/factory-collaborators.html)和 [@Bean 方法说明](https://docs.spring.io/spring-framework/reference/core/beans/java/bean-annotation.html)。

## 课后练习

1. **纯函数收据**。用第 4 节的 `format_receipt` 替换原有收据函数。写一条不含 `provide` 的测试，断言 `format_receipt(2, 8600)` 返回 `"共 2 本，实付 8600 分"`。两个订单的终端输出应保持不变。
2. **会员配送**。实现 `Shipping.Member`，未满 10000 分收 300 分，满额免费。定义一个含 `Catalog.Store` 和会员配送的实现组合。保持 `total` 不动，验证两本 8300 分、三本 12000 分。
3. **组合包装层**。在会员配送外再加 `Shipping.Express`。先算出结果再写测试，两本应为 8500 分，三本为 12200 分。尝试解释为什么包装层里不需要再判断免运费门槛。
