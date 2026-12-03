# 自举种子策略（为什么 bin/mini.c 还在仓库里）

> 2026-12-03 建立。问题：生成物入库（`src/mini/bin/mini.c`，1.1 MB，每次源码变动就重写）
> 造成 diff 噪声、review 失效、冲突频繁。

## 1. 为什么不能直接删

`mini` 是自举编译器：仓内**没有**手写的 C 版编译器，`sh src/mini/build.sh` 的流程是

```
cc bin/mini.c  →  mini.seed  →  编译 main.x  →  bin/mini.c（新）
```

`bin/mini.c` 是唯一的"种子"。删掉它，新克隆没有可编译的种子，等于要求每个人先有一台
已经能跑的 mini —— 死锁。装一个二进制种子更糟（平台相关、不可审计）。

## 2. 因此采取的三条规则

1. **种子入库，但按"生成物"对待**：`.gitattributes` 给 `src/mini/bin/mini.c` 打
   `-diff linguist-generated=true`，`git diff` 只显示"被重写"，不展开 1 MB 正文；
   review 看的是 `main.x` 的改动，不是生成物。
2. **只在真的变化时替换**：`build.sh` 先比对新产物与旧种子，`cmp -s` 相同则不动文件，
   并打印 `mini.c unchanged (self-host is a fixpoint)`。自举确定性已被验证（重建后工作树干净）。
3. **提交纪律**：凡 `mini.c` 变更的提交，提交信息必须写明"由 main.x 的哪处改动引起"；
   只改生成物、不改源的提交一律打回。

## 3. 触发 diff 的正确姿势

```bash
sh src/mini/build.sh            # 生成物变了才会出现在 git status
git diff --stat                 # 只会显示 src/mini/bin/mini.c | Bin  ... 这一行
git diff -- src/mini/main.x     # review 看这个
```

## 4. 什么时候可以彻底移出仓库

只有满足其一：

- 提供**可复现的种子分发**（release 附件 + 校验和 + CI 缓存），且离线构建有文档化降级路径；
- 或 mini 支持"用解释器/其他语言的 stage0"自举，不再依赖 C 种子。

在此之前，删种子 = 破坏可构建性，不做。
