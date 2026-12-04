# 中文界面字体

`GroveSans.otf` 是 Noto Sans CJK SC Regular 的字符子集，按本项目脚本和配置中的文字生成，并将衍生字体重命名为 Grove Sans。它让中文界面在没有系统中文字体的设备上仍可显示。

- 上游：https://github.com/notofonts/noto-cjk
- 字体许可：随附 [OFL.txt](OFL.txt)，SIL Open Font License 1.1。
- 原字体版权：2010–2012 Google Corporation。
- 原文件：Debian/Ubuntu `fonts-noto-cjk` 提供的 `NotoSansCJK-Regular.ttc`，选择其中的简体中文字体。

修改中文界面文案后，使用 fonttools 重新生成：

```bash
python3 tools/build_font.py /usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc
python3 tools/check_project.py --font
```

子集只保证现有界面文案、ASCII 与常用标点；未来开放玩家自定义中文名称前应改用完整字体或扩充字符集。字体无需联网加载。
