# Regression Desk

离线桌面回归工具。读取 `case.list` 中的 `make run` 命令，按指定次数串行或并行执行，依据退出码和日志判定结果。

## 启动

需要 Python 3.9+、Tk 8.6 和图形桌面。源码版在 Windows 和 Linux 上都可以从本目录启动。

```bash
python3 desk.py
```

Windows 也可以运行 `py -3 desk.py`。源码不含便携版运行库、仿真器或许可证。

点击「离线演示」即可自检，无需 Makefile。预期结果为 2 PASS、1 FAIL、1 TIMEOUT。

## 运行项目回归

1. 在配置好仿真环境的终端启动程序，选择平时执行 `make run` 的工作目录。
2. 导入可信的 [case.list](case.list)，将示例测试名替换为实际用例。
3. 首次建议使用原目录、并行数 1、次数 1、Seed 原值。若 make 不输出仿真日志，请在「判定规则」中填写日志相对路径。
4. 并行前确认工作目录可独立复制、磁盘空间充足且任务没有共享输出。

结果保存在工作目录的 `regression_results/` 下。详见[中文使用说明](README.txt)。
