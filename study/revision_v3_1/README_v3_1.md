# 《现代信号处理》课程设计交付总览（V3.1 最终封版）

**报告题目**：《强杂波下低空目标微多普勒增强与高分辨特征提取》  
**课程信息**：重庆大学微电子与通信工程学院 · 《现代信号处理》（`COMM6A004`，教学班 `46240-1`，任课教师：钱君辉教授）  
**团队成员**：吴汉鹏（组长，20230658）、黄鹏峻（20230582）、叶向阳（20230635）、王玉珏（20233556）、代森（20235206）、周鹏飞（20231253）

---

## 一、两类交付物清晰分层

### A. 教师正式提交包（纯净无开发杂项，直接交付）

- 目录：`study/revision_v3_1/正式提交/`
- 压缩包：`study/revision_v3_1/正式提交_现代信号处理课程设计.zip`

```text
正式提交/
├── 现代信号处理课程设计报告.docx      # 无版本后缀可编辑正式 Word（32 页）
├── 现代信号处理课程设计报告.pdf       # Word 原生导出正式 PDF（32 页，零空白尾页）
└── MATLAB_仿真程序/                   # 独立可移植 MATLAB R2024b 程序包（默认 run_all() 输出至 rerun/<时间戳>/）
    ├── README.md
    ├── run_all.m
    ├── config_params.m
    ├── src/                           # 9 个零外部工具箱依赖核心算法
    ├── verify/                        # TestCourseAlgorithms.m（9 项单元测试）
    ├── experiments/                   # 6 个专项仿真与绘图脚本
    ├── input_data/                    # 只读预生成桥接 .mat（3 个）
    ├── results/                       # 只读正式参考仿真结果（11 个文件）
    └── figures/                       # 只读正式参考仿真图（Fig1~Fig8.{png,pdf}）
```

> 说明：本轮完全不涉及 PPT 文件；`正式提交/` 与 ZIP 包中不含任何审稿记录、开发日志、`__pycache__`、历史版本或临时目录。

### B. 科研归档与 V3.1 验收资料（本目录内完整保存，供追溯复核）

- 正文源稿：`study/revision_v3_1/manuscript_revision_v3_1.txt`
- Python 复现、编排与严格验收脚本：`study/revision_v3_1/python_repro/`
  - `build_report_v3_1.py`、`reproduce_v3_1.py`、`verify_v3_1.py`、`verify_standalone_pkg_v3_1.py`、`controls_v3_1.py`、`export_mat_bundle_v3_1.py`、`requirements_v3_1.txt`
- 配套核验文档：`study/revision_v3_1/docs/`
  - `三审意见逐项修改说明.md`
  - `最终数据与图表溯源表.md`
  - `最终仿真程序运行说明.md`
  - `最终验收报告_V3.1.md`
- 实机验证 UTF-8 日志与 32 页渲染图：`study/revision_v3_1/dev_logs/`

> **跨目录引用透明说明**：`正式提交/MATLAB_仿真程序/` 可完全脱离本仓库独立拷贝运行；`python_repro/` 中的全链路 Python 复现与报告编译脚本依赖本仓库既有公共文件（`study/radar.py`、`study/experiments.py`、`study/stats.py`、`study/confirm.py`、`study/data/`、`study/swarm_work/bg_images/` 及根目录 `现代信号处理课程报告模板.docx`），因此科研归档需结合完整项目目录使用。全部历史目录（`study/revision_v3/`、`study/revision_v2/`、`study/data/`、`study/report/`、`matlab_sim/` 等）均完整保留未改动。
