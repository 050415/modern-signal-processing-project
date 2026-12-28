# 《现代信号处理》课程设计 — MATLAB 仿真与核验程序包

**报告题目**：《强杂波下低空目标微多普勒增强与高分辨特征提取》  
**运行环境**：MATLAB R2024b（Windows 64-bit 实测通过；核心算法与全部实验零外部工具箱依赖）

本目录为完全独立、零本机绝对路径依赖的 MATLAB 程序包，可直接拷贝至任意目录（支持中文及空格路径），无需预先安装或运行 Python 即可执行全部 9 项单元测试、核心课程仿真实验与 8 幅 600 DPI 仿真图导出。

---

## 一、最简运行方式（默认安全隔离输出）

在 MATLAB 命令行中切换至本目录后直接运行：

```matlab
results = run_all();
```

或通过系统命令行批处理运行：

```powershell
matlab -batch "cd('本程序包路径'); results = run_all();"
```

**输出隔离与存档保护机制**：
- 默认执行 `run_all()` 会自动创建独立运行目录 `rerun/run_<时间戳>/{results, figures}`，并在同目录下生成 UTF-8 编码的运行摘要日志 `run_summary_<时间戳>.log`；
- 目录中的 `input_data/`、`results/`、`figures/` 为随报告归档的**只读正式参考基线**，默认运行绝不覆盖，也不会覆盖历史 `rerun/` 记录；
- 支持自定义输出目录：`results = run_all('自定义结果目录', '自定义成图目录')`（若自定义路径指向或包含上述三个受保护基线目录，程序将明确报错以防误覆盖）；
- 绘图脚本始终读取本次新生成的仿真结果文件，避免混用旧数据。

**预计运行时间**：约 105–125 秒（视计算机性能而定）。

---

## 二、目录结构说明

```text
MATLAB_仿真程序/
├── README.md                                  # 本运行说明
├── run_all.m                                  # 一键复现主入口（默认输出至 rerun/<时间戳>/）
├── config_params.m                            # 统一仿真参数配置（formal_suite 默认 / textbook_demo）
├── src/                                       # 第 1—4 章 9 个手写核心算法模块（零外部工具箱依赖）
│   ├── digital_ddc.m                          # 第 1 章：归一化等效数字正交解调
│   ├── gen_echo_signal.m                      # 第 2 章：三阶 AR 相关地物杂波与目标微多普勒建模
│   ├── spec_classic_ar.m                      # 第 3 章：周期图、Welch 与 Levinson-Durbin AR 谱
│   ├── spec_mvdr_apes.m                       # 第 3 章：MVDR（算法 3.6）、前向 APES（算法 3.7）与秩-2 FB-APES [12]
│   ├── freq_subspace.m                        # 第 3 章：MUSIC、Root-MUSIC（算法 3.9）、ESPRIT（算法 3.11 及信号子空间投影）
│   ├── est_source_num.m                       # 第 3 章：AIC 与 MDL 信息论自动定阶准则
│   ├── calc_error_bound.m                     # 第 3 章：多频参数估计克拉美—罗下界（CRLB）
│   ├── filter_wiener_lms.m                    # 第 4 章：维纳滤波、LMS 族（LMS/NLMS/VSS-LMS/泄漏 LMS）与单通道 LP 白化
│   └── filter_mwf.m                           # 第 4 章：阻塞矩阵递推多级维纳滤波器 MWF（算法 4.2—4.3）
├── verify/
│   └── TestCourseAlgorithms.m                 # 9 项独立单元测试（含讲义例题与数值边界核验）
├── experiments/                               # 6 个专项仿真与绘图脚本
│   ├── verify_short_window_v3.m               # 64 点短窗 1 000 帧跨语言逐帧数值复核
│   ├── exp_ch4_adaptive_mwf_compare_v3.m      # 第 4 章 8 种滤波方法 500 帧独立测试与协方差特征谱诊断
│   ├── exp_ch3_full_spectrum_compare_v3.m     # 第 3 章 64 点（13 配置）与 128 点（8 配置）500 帧同帧对照
│   ├── exp_ch3_aic_mdl_order_v3.m             # 第 3 章 AIC/MDL 自动定阶（M=16 与 M=32 双孔径）
│   ├── exp_esprit_diagnostics_v3.m            # ESPRIT 控制变量对照与色噪声/AR(3) 特征谱诊断
│   └── plot_all_matlab_figs_v3.m              # 导出全部 8 幅 600 DPI PNG 与矢量 PDF 仿真图
├── input_data/                                # Python 主仿真预生成的 3 个只读桥接 .mat 数据集
├── results/                                   # 正式报告对应的只读参考仿真数据（.csv 与 .mat）
├── figures/                                   # 正式报告对应的只读参考仿真图（Fig1~Fig8.{png,pdf}）
└── rerun/                                     # 执行 run_all() 后自动生成的独立复验输出目录
```

---

## 三、工具箱依赖与输入数据来源说明

1. **工具箱依赖**：
   - `src/` 与 `experiments/` 下全部核心手写算法与实验脚本均**不依赖任何外部工具箱**；
   - `verify/TestCourseAlgorithms.m` 中的 `testLevinsonDurbinMatchesBuiltIn` 始终先以纯基础 MATLAB 托普利茨 Yule-Walker 直接求解交叉核验（`AbsTol = 1e-11`）；若当前 MATLAB 安装了 Signal Processing Toolbox，则进一步与内置 `levinson()` 函数互验；若未安装该工具箱，将显式提示并保留独立托普利茨互验，不影响运行。
2. **输入数据分工透明说明**：
   - **MATLAB 完全独立生成**：全部 9 项单元测试、第 4 章 500 帧滤波对比（`exp_ch4_adaptive_mwf_compare_v3.m`）以及理想白噪声对照组均在 MATLAB 内由固定种子（`rng(20261224, 'twister')`）独立生成；
   - **读取 Python 预生成桥接输入并由 MATLAB 独立计算**：`input_data/course_eval_samples.mat` 与 `short_window.mat` 由 Python 主仿真在同物理模型下导出，供第 3 章全方法同帧对比、AIC/MDL 定阶、ESPRIT 控制变量对照与跨语言短窗逐帧复核使用，确保所有对比方法作用于完全相同的 500 帧观测记录；
   - **读取 Python 汇总包并由 MATLAB 原生绘图**：`input_data/plot_data_bundle.mat` 提供全信噪比扫描、观测窗长、随机边带间隔及目标分类统计汇总，由 `plot_all_matlab_figs_v3.m` 绘制图 4、图 5、图 7、图 8、图 10、图 11（图 6 与图 9 直接读取本次 MATLAB 实时计算结果绘制）。

---

## 四、预期核心验收指标

| 运行模块 | 关键验收指标 | 预期结果 |
| :--- | :--- | :--- |
| 单元测试（`TestCourseAlgorithms`） | 9 项课本例题与边界测试 | **9/9 通过**（含第 4 章讲义例题 $\mathbf w_{\mathrm o}=[0.8361,-0.7853]^T, J_{\min}=0.1579$） |
| 跨语言短窗复核 | 6 dB / 15 dB 共 1 000 帧 | 成功帧数 **385/500、481/500**；2 Hz 达标 **157/500、360/500**；最大频差 `< 1e-11 Hz` |
| 第 4 章独立 500 帧对比 | 四级 MWF 输出 SINR / 对消增益 | **10.83 ± 0.06 dB / 35.64 dB**；算法 4.3 与 Krylov 权向量最大差 **4.48e-11** |
| 第 3 章 64 点（15 dB，500 帧） | 双频分辨成功率（<5.5 Hz） | OMP+拟合 **96.2%**、Root-MUSIC **86.0%**、TLS-ESPRIT **78.6%**、投影 ESPRIT **78.4%**、前后向 APES **47.8%**、算法 3.11 **0.2%** |
| 第 3 章 128 点（15 dB，500 帧） | 分辨成功率 / 严格达标率（<2 Hz） | OMP+拟合 **100.0% / 100.0%**、Root-MUSIC **100.0% / 96.8%**、MVDR 幅度谱 **99.8% / 96.2%**、投影 ESPRIT **99.8% / 94.0%**、前后向 APES **95.6% / 13.6%** |
| ESPRIT 控制变量对照（64 点，15 dB） | `(M=32, FB)` 全维 / 投影 / TLS | **1.0% / 78.4% / 78.6%**；理想白噪声下全维算法 3.11 为 **2.4%**，投影与 TLS 为 **99.2%** |
| AIC/MDL 双孔径（128 点 MDL） | 6 dB 白噪声 `M=16 → M=32` | **1.6% → 98.8%**；MWF 对消输出双孔径均 **≤ 0.4%**（过估计率 99.6%—100.0%） |
| 正式仿真图导出 | `Fig1`–`Fig8` | 8 幅 600 DPI 不透明 RGB `.png` + 8 幅矢量 `.pdf` 全部输出至本次 `figures/` |
