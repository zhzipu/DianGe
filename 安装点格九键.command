#!/bin/bash
set -eu
cd "$(dirname "$0")"
sourceApp="$PWD/点格九键.app"
if [[ ! -d "$sourceApp" && -f "$PWD/build.sh" ]]; then
  sourceApp="$PWD/.build/点格Demo/点格九键.app"
fi
folder="$HOME/Library/Input Methods"
target="$folder/点格九键.app"
if [[ ! -d "$sourceApp" ]]; then
  echo "请把安装脚本和点格九键.app 放在同一文件夹内。"
  exit 1
fi
if [[ -e "$target" || -L "$target" ]]; then
  echo "已存在 $target ，没有覆盖。请先切换至其他输入法，再移走旧版。"
  exit 1
fi
/usr/bin/codesign --verify --strict "$sourceApp"
mkdir -p "$folder"
/usr/bin/ditto "$sourceApp" "$target"
/usr/bin/codesign --verify --strict "$target"
echo "已复制到 $target"
if [[ -x ./InputSource ]] && ./InputSource enable; then
  echo "已启用。请在菜单栏输入法菜单中选择点格九键。"
  exit 0
fi
echo "请在「系统设置 → 键盘 → 文本输入 → 编辑 → ＋」添加「点格九键」。"
echo "如果列表中找不到，请保存工作并注销 Mac 用户，重新登录后再添加。"
