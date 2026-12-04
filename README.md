# 奶茶店物语 · 横屏种植 demo

使用 Godot 4.6 / GDScript 的手机横屏 2D 种植育种原型。人物在果园左右行走，靠近土地播种、靠近树木采收，再到商店货架买种、收购筐卖果。

**当前交付为项目源文件：编写环境未安装 Godot，已通过静态检查，尚未完成引擎编译、运行与手机验收。**

## 本版内容

- 一屏果园与一屏商店，固定镜头；960×540 设计区域，宽屏延展后景。
- 已导入的角色 9 帧走路动画、后景、地面、树苗、树、三种种子/花/果素材。
- 左右移动、靠近交互、选种与整株占地预览、清理、扩地、收获与砍树。
- 主动回合生长、自然授粉、双亲基因继承、环境水果表达及批次库存。
- 按数量购种、按批次售果、全部售果确认、背包、手册及发现/采收记录。
- 独立新版存档、自动保存与备份；旧版存档保留。

完整范围、暂定数值、文件分工及验收流程见 [横屏 demo 交付说明](docs/sideview-demo.md)。

## 运行

使用 Godot 4.6 标准版导入根目录的 `project.godot`，等待首次资源导入后按 F5。打开项目和桌面运行不需要导出模板；导出到目标平台时再准备相应模板与 SDK。

也可以使用命令行（把 `godot` 替换为可执行文件绝对路径）：

```bash
godot --headless --path . --editor --import
godot --path .
```

`.godot/` 是本机生成的缓存，不纳入版本控制；克隆项目后由 Godot 重建。中文界面使用随项目分发的 OFL 字体子集，不依赖系统中文字体。

## 操作

| 操作 | 桌面 | 手机 |
|---|---|---|
| 左右移动 | A / D 或方向键 | 按住左下方向按钮 |
| 当前目标交互 / 确认播种 | E | 右下交互按钮 |
| 推进一回合 | N | 右下推进按钮，仅农田可用 |
| 选种 | P | 底部选种按钮 |
| 背包 | B | 顶栏背包 |
| 关闭面板 / 取消预览 | Esc | 关闭或取消按钮 |
| 选择附近目标 / 调整播种位置 | 点击场景 | 点击场景 |

开局提供 100 金币、苹果种子 2 份、桃子和柑橘各 1 份。首次种植苹果：推进一回合进入花期，再推进一回合成熟。走近收获后母树保留，后续每回合可以再次结果。走路、交易、切场景和离线均不增加游戏时间。

## 检查与测试

不需要 Godot 的资源、场景引用和配置检查：

```bash
python3 tools/check_project.py
```

完整静态检查需要 Python 3.10+、`gdtoolkit` 和 `fonttools`，建议装入自己的虚拟环境：

```bash
python3 -m pip install -r tools/requirements-check.txt
python3 tools/check_project.py --gdscript --font
```

取得 Godot 后执行规则回归和场景冒烟测试：

```bash
godot --headless --path . --editor --import
godot --headless --path . --script tests/run_tests.gd -- --test-mode
```

`--test-mode` 禁止读取或写入玩家存档。静态检查只能检查语法和文件结构，不能证明运行行为正确；本次未执行上面的 Godot 测试。

## 项目结构

```text
project.godot              项目入口与横屏设置
data/demo_rules.json       作物、占地、生长、遗传、经济初值
scenes/                    主场景、农田、商店、人物
scripts/core/              状态模型、遗传/环境计算、存档校验
scripts/autoload/          存档与全局状态
scripts/world/             人物移动动画与侧视场景绘制
scripts/ui/                界面和触控
assets/sprites/            PixelLab 原始 PNG 与来源记录
assets/fonts/              中文字体子集及 OFL 许可
tests/                     Godot 回归测试
tools/                     无引擎静态检查与字体构建
docs/                      本版范围、数值和验收说明
```

总设计见 [设计文档](设计文档.md)，当前实施依据见 [设计文档·种植篇](设计文档-种植篇.md)。本版先验证单机种植闭环，奶茶店经营与联机留待后续。
