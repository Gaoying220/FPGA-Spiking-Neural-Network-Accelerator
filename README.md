# Chiplab: 45-DSP FPGA SNN experiments

论文 *A Resource-Efficient FPGA Spiking Neural Network Accelerator with Temporal Weight Reuse for Visual–Tactile Material Recognition* 的配套实验材料，包括视觉–触觉数据、模型参数、核心RTL、训练记录和硬件验证报告。

本仓库用于核验论文中的识别准确率、软硬件计算一致性、资源占用、时序和功耗估计。各项结果的输入数据、测试条件和复现方法见下文及配套文档。

## 内容

| 路径 | 内容 |
|---|---|
| `data/fusion/raw/tactile/` | 论文使用的35份原始触觉CSV，保留时间戳和159个原始数值通道 |
| `data/fusion/raw/vision/` | 实际使用的862张视觉图像：596张训练、266张验证 |
| `data/fusion/processed/` | 23-ms重采样帧、64帧窗口索引、8维视觉嵌入和固定验证配对 |
| `data/mnist/`, `data/fashion_mnist/` | 官方来源及校验值、训练/验证划分索引、全测试集预测；原始数据通过官方链接下载 |
| `models/` | 三项任务的整数参数；融合模型另附训练状态和归一化数组，使用NPZ而非pickle |
| `experiments/` | 原始逐轮训练记录、模型选择、验证及测试结果 |
| `hardware/` | 45-DSP核心RTL、ROM、输入向量；图像任务附35例和10例测试平台 |
| `reports/` | 布线后的资源、时序、功耗报告、SAIF、仿真日志及复算记录 |
| `scripts/` | 数据完整性检查、软件复算和图像RTL仿真入口 |
| `software/` | 从原实验保留的数值参考实现和图像训练入口 |

## 复现方法

安装Python 3.10或更高版本，然后：

```text
python -m pip install -r requirements.txt
python scripts/verify_release.py
python scripts/verify_fusion.py --check-raw
python scripts/evaluate_images.py mnist --download
python scripts/evaluate_images.py fashion_mnist --download
```

脚本读取仓库中的参数与数据，将复算结果写入 `verification/`。MNIST和Fashion-MNIST的原始数据通过所列官方来源下载。完整运行说明见 [REPRODUCING.md](REPRODUCING.md)。

## 结果口径

| 任务 | 软件评估准确率 | 核心DSP | 计时范围 | 功耗估计 |
|---|---:|---:|---|---:|
| 视觉–触觉融合 | 5163/5272 = 97.9325% | 45 | 预编码64帧窗口，1053核心周期，100MHz，10.53µs | 独立核心0.318W，3.368µJ/窗口 |
| MNIST | 9695/10000 = 96.95% | 45 | 首像素至结果，142.857MHz，平均69.426µs | 0.280W，19.443µJ/图 |
| Fashion-MNIST | 8679/10000 = 86.79% | 45 | 首像素至结果，142.857MHz，平均69.4302µs | 0.295W，20.486µJ/图 |

融合记录按材料类别合成配对，不是同一物体、同一次接触的同步视觉–触觉数据。验证集参与模型选择；相邻窗口有56帧重叠，但源文件在训练/验证之间分离。两个图像任务准确率来自官方测试集上的硬件匹配整数软件，35例RTL和10例网表仿真用于抽样一致性验证。

功耗均为无SDF的布线后功能SAIF回标Vivado估计，不是板上电源轨测量；每图能量是连续10图活动区间的平均值。`reports/soc_cpu_reset/` 中的1.422W属于包含DDR/PHY的完整SoC，并保持CPU复位、原始触觉前端空闲；它不等于正常运行CPU功耗，也不等于45-DSP核心功耗。

## 数据来源与验证记录

- [DATA_CARD.md](DATA_CARD.md)：数据采集、划分、配对方式和评估条件。
- [REPRODUCING.md](REPRODUCING.md)：软件评估、RTL验证和训练入口。
- [provenance.json](provenance.json)：文件来源、原始哈希及处理方式；原始CSV、图像和ROM保留原始字节，数值数组保持一致。
- [verification/release_validation.json](verification/release_validation.json)：软件复算和RTL验证结果。
- [MANIFEST.json](MANIFEST.json)与[SHA256SUMS](SHA256SUMS)：文件清单及SHA-256校验值。
- [RIGHTS.md](RIGHTS.md)：材料使用条款与外部依赖。
