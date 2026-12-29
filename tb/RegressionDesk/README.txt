Regression Desk 1.0  |  内网桌面回归工具使用说明

一、启动与自检
Windows x64：将整个 Windows 压缩包解压到可写目录，双击 Start.cmd。
保留 runtime 子目录。工具不需要安装 Python，也不访问网络。
Linux：解压源码包，在图形桌面终端执行 python3 desk.py。
需要 Python 3.9+ 和 Tk 8.6。用 python3 -m tkinter 检查桌面依赖。
缺少 Tk 时请使用内网系统安装介质提供的 python3-tk 或 python3-tkinter。
纯命令行服务器没有显示环境时，无法直接显示这个窗口。
Windows 程序只在本机启动命令。若仿真在 Linux，请在那台 Linux 上运行源码版。

点击“离线演示”，约 5 秒可看到 2 PASS、1 FAIL、1 TIMEOUT。
演示使用 demo.list 和 demo.py，固定两路并行、3 秒超时、默认规则，不调用 make。
点击任意任务查看日志，选择 FAIL 可检查错误原因。演示之后点击“开始回归”会运行真实命令。
界面数字段若显示异常，请检查系统中文字体及显示缩放。

二、运行自己的用例
1. 从已配置 make、仿真器、许可证及环境变量的终端启动本工具。提前完成编译。
   工具没有自带 make、VIP、VCS 或许可证。实际仿真所需的网络条件由项目决定。
2. 工作目录选平常执行 make run 的目录。只使用自己信任的工程和列表。
3. 浏览选择 UTF-8 格式的 case.list。示例文件里的 case1、case2 请换为实际测试名。
   每行一条命令，空行及 # 注释跳过。允许 UVM_TEST 或 TEST，变量原样传给 make。
   make run UVM_TEST=case1 COV=1 SEED=1 WAVE=1
   make run UVM_TEST=case2 COV=0 SEED=8 WAVE=0
   只支持简单 KEY=value 参数，不支持带空格的值、管道、重定向、Shell 脚本。
   COV、WAVE 的功能由你的 Makefile 实现。工具不改变工程构建规则。
4. 首次建议选“原目录”、并行数 1、每条次数 1、Seed 原值。确认运行成功后再扩大规模。
   并行数 1 为串行，2 至 128 为并行。每条次数是每一行的运行次数。
   递增从列表 SEED 开始逐次加 1，缺省从 1 开始。随机每次生成整数。原值保留列表参数。
   例如 2 行、次数 3、并行 2 会产生 6 个任务，同时最多运行 2 个。
5. 设置“判定规则”，然后点击“开始回归”。停止会取消排队任务并尝试终止已启动的本地进程树。
   超时为单次命令的秒数，不含复制时间。外部调度系统和脱离进程树的作业需另行管理。

三、工作区选择
原目录：只支持串行，适合依赖 ../rtl、上层脚本、绝对路径或大型构建目录的项目。
独立副本：每个任务复制整个工作目录到编号目录的 work 下，再运行 make。
复制时跳过 .git 和 regression_results，保留符号链接。副本会保留，请预留足够空间。
只选包含必要文件的自包含目录，避免选择磁盘根目录、用户主目录等大范围路径。
如果工程用 ../ 引用外部文件，复制后可能失效。绝对路径、符号链接和共享输出不受隔离，
请先确认波形、覆盖率库等都写在各自副本内，且并行许可证足够，再开启并行。
Windows 无创建符号链接权限时可选原目录串行。工具不会自动清空历史结果。

四、日志与判定
默认 console.log 表示本次 make 的标准输出和错误输出。
如果 Makefile 将仿真日志写入文件，点“判定规则”，填写相对工作目录的路径，例如
   sim.log
   logs/{UVM_TEST}_{SEED}.log
花括号里的变量必须在实际命令中存在。只检查指定日志，console.log 仍保留。
原目录下指定日志须由每次运行重新生成，不能追加旧结果。日志按 UTF-8 读取。
通过和失败表达式使用 Python 正则，逐行匹配，区分大小写。多个关键词用 | 分隔。
   通过    TEST PASSED|SIMULATION SUCCESS
   失败    TEST FAILED|Segmentation fault|Error-\[
非零退出码、缺失或未更新的日志、行首 UVM_ERROR 或 UVM_FATAL、失败正则均判 FAIL。
UVM 汇总中的零错误行会被跳过。失败优先，未找到通过关键词也判 FAIL。
设置保存在程序同目录 settings.json，可关闭程序后用 UTF-8 文本编辑。
jobs 为最大并行数，repeat 为每条次数，passed 和 failed 为正则，timeout 为秒数。
JSON 中正则反斜线要写两次。工具目录和结果目录都需要写权限。

五、定位与重跑
状态筛选可查看通过、失败、超时、等待或运行中的任务。选中任务可复制实际命令。
任务目录有 command.txt、console.log，指定单独日志时另存 sim.log。
工作目录/regression_results/时间戳/ 中包含
  summary.csv    用 Excel 打开查看每次结果和原因
  passed.list    已通过的命令
  failed.list    失败、超时、停止的命令
  config.json    本轮配置
“重跑失败”按上轮实际参数和原工作目录重跑未通过任务，每条只跑一次。
也可以导入 failed.list，Seed 选择原值、次数 1。演示列表仅用于离线演示。
每轮单独保存，开始新一轮后界面展示最新一轮。退出程序前请等待报告写入。
