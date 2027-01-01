# SPDX-FileCopyrightText: 2026 zhzipu
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Generate the standalone CC BY-SA 4.0 English word list in frequency order."""
from hashlib import sha256
from pathlib import Path
import re
import subprocess

root = Path(__file__).resolve().parents[1]
rev = '525f9b560de45753a5ea01069454e72e9aa541c6'
url = f'https://raw.githubusercontent.com/hermitdave/FrequencyWords/{rev}/content/2018/en/en_50k.txt'
cache = root / '.build/english/complete.txt'
cache.parent.mkdir(parents=True, exist_ok=True)
digest = '5351ff405b1126ef555791dd4d9798a48e3e9a501a9fc481a9da957752cfb458'
if not cache.exists() or sha256(cache.read_bytes()).hexdigest() != digest:
    subprocess.run(['curl', '-fsSL', '--retry', '3', url, '-o', str(cache)], check=True)
if sha256(cache.read_bytes()).hexdigest() != digest:
    raise ValueError('English frequency list checksum mismatch')

# Prefer common chat and typing vocabulary over subtitle-specific tokens.
priority = """hello world thank thanks please good morning night afternoon evening
welcome sorry tomorrow today yesterday happy birthday everyone friend
computer keyboard english chinese input method message language
technology internet software application settings project
code coding codex chatgpt openai github python swift javascript
macos apple iphone ipad android oppo mini
i'm i'll i've i'd don't won't can't didn't doesn't wouldn't couldn't
it's let's you're we're they're that's there's here's what's how's""".split()
words = dict.fromkeys(priority)
for line in cache.read_text(encoding='utf8').splitlines():
    word = line.split()[0].lower().replace('`', "'")
    if re.fullmatch("[a-z]{2,24}", word) or word in ('a', 'i'):
        words.setdefault(word)
for word in (root/'Resources/english-next.txt').read_text().split():
    words.setdefault(word)
(root/'Resources/english.txt').write_text(''.join(w+'\n' for w in words), encoding='utf8')
print(len(words), 'words')
