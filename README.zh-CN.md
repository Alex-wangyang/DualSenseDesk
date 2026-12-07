# DualSense 手柄台

[English](README.md) · 简体中文

忘了手柄上的哪个快捷键连 PS5，哪个连平板或 Mac？用 USB 数据线把 DualSense 接到 Mac，手柄台就能读出手柄保存的四个蓝牙配对槽位。给蓝牙地址取一次名字，以后在其他手柄上读到同一地址，也能认出是哪台设备。

![配对设备页面，展示一只演示手柄的四个槽位](docs/images/paired-devices.png)

## 查看配对

1. 如果想保留现有的四个配对，请先打开**设置**。在支持的 macOS 上，关闭**通过 USB 自动配对手柄**，再插数据线。更改这项本机设置需要管理员授权，蓝牙会短暂重启。关闭后仍可读取槽位。
2. 用 USB 连接标准版 DualSense，点手柄图片进入**配对设备**。四行依次对应 **01 △、02 ○、03 ×、04 □**。
3. 点铅笔或**命名**，为地址填写设备名、选择图标。切换到蓝牙或断开后，仍可查看这只手柄最近一次成功的 USB 读取结果。

换绑时，先在手柄上操作，再接回 USB 刷新。旧设备的名字会留在设备库。想移除记录时，打开**设备库**并选择设备，App 会先核对所有已知手柄的槽位。

## 手柄与测试

| 手柄选择 | 输入测试 |
| --- | --- |
| [![可以旋转的手柄模型](docs/images/controllers.png)](docs/images/controllers.png) | [![带按键示意图的输入测试页](docs/images/input-test.png)](docs/images/input-test.png) |
| 切换手柄、旋转模型、调整配色，查看连接状态与手柄上报的电量。 | 实时查看按键、摇杆、扳机和触控板输入。可显示的信息取决于 USB 或蓝牙报告。 |

截图中的设备名称为虚构示例，按键输入为模拟数据。App 提供简体中文和英文，支持浅色、深色或跟随系统。

## 安装与构建

在 [GitHub Releases](https://github.com/Alex-wangyang/DualSenseDesk/releases) 下载通用 DMG，打开后把 App 拖到「应用程序」。发布页提供 SHA-256 校验文件。v0.6.1 使用临时签名，未经 Apple 公证，Gatekeeper 可能会阻止打开。也可以安装 Apple Command Line Tools，在项目根目录自行构建：

```sh
make test
open build/DualSenseDesk.app
```

运行 `make package` 可构建并校验通用安装镜像，结果保存在 `build/`。测试使用模拟手柄报告、隔离的设备库和临时偏好设置，无需连接手柄。

构建目标为 **macOS 13 或更高版本**，支持 Apple 芯片与 Intel 架构。四槽读取已在标准版 DualSense（USB 产品 ID `0CE6`，固件 `0630`）上实测。DualSense Edge 有待验证。USB 自动配对开关已在 macOS 27.2.1 上验证，其行为可能随系统版本变化。

## 数据与 iCloud

配对记录和设备库保存在 `~/Library/Application Support/DualSenseDesk/`。开启**使用 iCloud Drive 同步**后，同一 Apple 账户的 Mac 通过 iCloud Drive 的 **DualSense Desk** 文件夹共享手柄清单、配色、配对历史、设备名称、图标和界面偏好。实时输入、连接状态以及 USB 自动配对开关来自各台 Mac。

## 许可与署名

原创代码使用 [MIT 许可证](LICENSE)。手柄模型作者为 Taohid Animation，项目使用了 DualSense Studio 改编的版本，许可为 CC BY 4.0。震动测试沿用了 PS5MacCompanion 的部分 MIT 代码。本项目由独立开发者制作，与索尼互动娱乐无关联。[模型署名与改动](Resources/Model-Credits.txt) · [PS5MacCompanion 许可证](Resources/PS5MacCompanion-LICENSE.txt)
