# SPDX-FileCopyrightText: 2026 zhzipu
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Generate the bundled offline T9 table with jieba 0.42.1 and pypinyin 0.55.0."""
from pathlib import Path
import re
import jieba
from pypinyin import lazy_pinyin, pinyin, Style

entries = {}
def add(word, py, freq):
    if all(re.fullmatch('[a-z]+', p) for p in py):
        key = (word, ' '.join(py))
        entries[key] = max(entries.get(key, 0), freq)

with Path(jieba.__file__).with_name('dict.txt').open() as f:
    for line in f:
        word, count, _ = line.split()
        freq = int(count)
        if not re.fullmatch('[一-鿿]{1,6}',word): continue
        if len(word) == 1:
            for i, sound in enumerate(pinyin(word, style=Style.NORMAL,heteronym=True)[0]):
                add(word,[sound],freq if i==0 else max(1,freq//20))
        elif freq >= 8:
            add(word,lazy_pinyin(word),freq)

for i, word in enumerate('''你好 你好啊 你好吗 谢谢 谢谢你 中国 我爱你 我爱中国 早上好 晚上好 早安 晚安 微信 北京 上海 广州 深圳 九宫格 输入法 拼音 中文 中文输入法 中文拼音 九宫格输入法 悬浮键盘 键盘 苹果 电脑 世界 你好世界 再见 朋友 明天 今天 现在 你们 我们 他们 可以 好的 好啊 没问题 不客气 对不起 没关系 在吗 哈哈 哈哈哈 收到 明白 明天见 下次见 回头见 辛苦了 开心 测试 试试 试一下 这是 一个 这是一个 测试一下 工作 学习 吃饭 吃了吗 天气 天气很好 今天天气很好 今天天气怎么样 新年快乐 生日快乐 大家好 我是 我要 我想 真的 是的 不是 怎么 怎么样 什么 可以吗 没有 时间 快乐 加油 欢迎 欢迎使用 很高兴认识你 音乐 银行 重庆 行吗 绿茶 旅行 北京大学 人工智能 语音 数字 触控板 鼠标'''.split()):
    add(word,lazy_pinyin(word), 3000000-i*1000)
for i, word in enumerate('你我他她它好的是在了不有这那吗谢谢爱啊没想要来去和们中国人呢哦嗯吧很也就到会能给说请再见家吃看对行早晚嘛哈做呀'.replace('谢谢','谢')):
    add(word,lazy_pinyin(word),2000000-i*10000)
with open('Resources/words.tsv','w') as out:
    for (word, reading), score in sorted(entries.items(),key=lambda item:-item[1]):
        out.write(f'{word}\t{reading}\t{score}\n')
print(len(entries))
