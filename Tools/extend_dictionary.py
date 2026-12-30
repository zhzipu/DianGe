# SPDX-FileCopyrightText: 2026 zhzipu
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Rebuild the offline extension without renumbering any words.tsv rows."""
from collections import Counter
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile
import math
import re
import struct
import subprocess
import unicodedata
import jieba
import pypinyin

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Resources'
CACHE = ROOT / '.build' / 'lex16'
CACHE.mkdir(parents=True, exist_ok=True)
THU = 'a30ce79d895d01ab5132a5c74c29703ff7efb4cc'
RIME = '615f87326eb3a03bc529c1e0c63b2f6bd30fa456'
PHRASES = '99b9fa87503f6598c94dd7c083c170b71675410b'

def check(path, digest):
    if sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f'Unexpected source version: {path}')
    return path

def source(name, url, digest):
    target = CACHE / name
    if not target.exists():
        tmp = target.with_suffix('.part')
        subprocess.run(['curl','-fsSL','--retry','2','--max-time','240',url,'-o',str(tmp)], check=True)
        check(tmp, digest).replace(target)
    return check(target, digest)

if pypinyin.__version__ != '0.55.0':
    raise ValueError('Use pypinyin 0.55.0')
core = check(OUT/'words.tsv','071a242cfe74493d9304f421422e4f068f677a988634460d52a5bbe9d2c7acf0')
jieba_file = check(Path(jieba.__file__).with_name('dict.txt'),'7197c3211ddd98962b036cdf40324d1ea2bfaa12bd028e68faa70111a88e12a8')
rime = ZipFile(source('rime.zip', f'https://codeload.github.com/rime/rime-pinyin-simp/zip/{RIME}',
                      'b5b745d035954de1fa3640210e9247043b8b75c6b3b4a0d929fb2d461ff01ec2'))
thu = ZipFile(source('thu.zip', f'https://codeload.github.com/thunlp/THUOCL/zip/{THU}',
                     '0c710aeaf9b75b345c944c3c4f625bb4c8135ee97518dc5be5f444bf5ed1f89b'))
url = f'https://cdn.jsdelivr.net/gh/mozillazg/phrase-pinyin-data@{PHRASES}/'
phrases = source('phrases.txt', url+'large_pinyin.txt','6d88cd05ad11fcd4f855eea2a5a9c639a3c2edc3ea754d2ab402ba128dbe3d2b')
license_file = source('phrase-LICENSE.txt', url+'LICENSE','89ac55df747e4776088c3e77531ef61b973a1a59dd8e6a4548a58996da9a4f70')
(OUT/'phrase-pinyin-data-LICENSE.txt').write_bytes(license_file.read_bytes())
(OUT/'THUOCL-LICENSE.txt').write_bytes(thu.read(f'THUOCL-{THU}/LICENSE'))
(OUT/'rime-pinyin-simp-LICENSE.txt').write_bytes(rime.read(f'rime-pinyin-simp-{RIME}/LICENSE'))

base, chars = set(), {}
for line in core.read_text().splitlines():
    w, py, _ = line.split('\t')
    base.add(w)
    if len(w) == 1:
        chars[(w, py)] = len(chars) + 1
assert len(chars) == 15511
sounds, words = {}, {}
def add(w, weight, origin, reading=None):
    if w in base or not 2 <= len(w) <= 6 or not re.fullmatch('[一-鿿]+', w):
        return
    if reading:
        if len(reading) != len(w) or not all((c,p) in chars for c,p in zip(w,reading)):
            return
        sounds[w] = reading
    if w not in words or weight > words[w][0]:
        words[w] = weight, origin

def plain(p):
    p = p.lower().translate(str.maketrans('üǖǘǚǜ','vvvvv'))
    return ''.join(c for c in unicodedata.normalize('NFD',p) if not unicodedata.combining(c))

for line in phrases.read_text().splitlines():
    if ': ' not in line or line.startswith('#'): continue
    w, py = line.split(': ',1)
    if w in base or w in sounds: continue
    try: w.encode('gb2312')
    except UnicodeEncodeError: continue
    add(w, 2, 'phrase-pinyin-data', plain(py).split())

for line in jieba_file.read_text().splitlines():
    w, n, _ = line.split()
    if int(n) >= 2: add(w, int(n) + 1, 'jieba')
for category in ['IT','chengyu','diming','food','caijing','car','animal','law','medical','lishimingren']:
    raw = thu.read(f'THUOCL-{THU}/data/THUOCL_{category}.txt')
    for line in raw.decode('utf-8-sig').splitlines():
        pair = line.split()
        if len(pair) != 2 or not pair[1].isdigit(): continue
        w, df = pair[0], int(pair[1])
        if df >= (12 if category == 'diming' else 2):
            add(w, min(3500, 6 + int(5*math.sqrt(df))), 'THUOCL')
for line in rime.read(f'rime-pinyin-simp-{RIME}/pinyin_simp.dict.yaml').decode().splitlines():
    values = line.split('\t')
    if len(values) != 3 or not values[2].isdigit(): continue
    w, py, count = values
    if int(count) > 0:
        add(w, min(7500, 10 + int(count)//3), 'Rime', py.split())
for w in """
大模型 大语言模型 语言模型 多模态 人工智能 生成式人工智能 智能体 提示词 上下文 向量数据库
机器学习 深度学习 自然语言处理 语音识别 神经网络 大数据 云计算 服务器 数据库 数据分析
开源项目 源代码 代码仓库 软件更新 应用程序 系统设置 辅助功能 触摸屏 触屏 悬浮窗
浮窗 屏幕键盘 悬浮输入法 触屏键盘 本地词库 词频 候选词 九键 九键拼音 全拼
全键盘 输入习惯 简体中文 繁体中文 简拼 多音字 退格键 回车键 上滑 下滑
左滑 右滑 长按 剪贴板 快捷键 表情包 截屏 录屏 截图 蓝牙耳机
无线网络 无线充电 移动支付 扫码支付 二维码 微信支付 朋友圈 短视频 直播间 公众号
小程序 小红书 抖音 网约车 高铁站 新能源汽车 充电桩 共享单车 外卖 快递柜
快递员 订单号 验证码 登录密码 文件夹 系统权限 手机号 没关系 没事儿 不用谢
不好意思 辛苦啦 等一下 马上到 路上小心 明天再说 待会儿 一会儿 可以的 收到了
没问题的 好的好的 谢谢啦 我知道了 在哪里 在干嘛 什么时候 怎么回事 怎么办 怎么样了
好久不见 有时间 方便吗 先这样 回头聊 有空吗 晚点聊 早上好 下午好 晚上好
点格九键
""".split():
    add(w, 12000, '点格')
digits = str.maketrans('abcdefghijklmnopqrstuvwxyz','22233344455566677778889999')
records, sources = [], Counter()
for w,(weight,origin) in words.items():
    py = sounds.get(w) or pypinyin.lazy_pinyin(w)
    if len(py) != len(w): continue
    ids = [chars.get(pair) for pair in zip(w,py)]
    if not all(ids): continue
    code = ''.join(py).translate(digits)
    if len(code) > 20: continue
    key = 1
    for n in code: key = (key << 3) | (int(n) - 2)
    records.append((key,-weight,w,ids))
    sources[origin] += 1
records.sort()
print('New words:',len(records),sources,'Total unique words:',len(base)+len(records))
assert len(records) > 250000
with (OUT/'extended.dgx').open('wb') as f:
    f.write(struct.pack('<4sIII',b'DGX1',len(records),len(chars),0))
    for key,negative,w,ids in records:
        f.write(struct.pack('<QHH6H',key,-negative,len(ids),*ids,*([0]*(6-len(ids)))))
