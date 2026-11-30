"""
publish_web.py — собрать Flutter-приложение для браузера и выложить его в корень
репозитория: оттуда сайт раздаёт Vercel.

Запуск из корня репозитория:
    python tools/publish_web.py              # собрать и выложить
    python tools/publish_web.py --no-build   # выложить уже собранное

Затем: git add -A && git commit && git push — Vercel обновит сайт
(если проект связан с GitHub; иначе — Redeploy в Vercel).
"""

import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, 'app')
OUT = os.path.join(APP, 'build', 'web')
LIST = os.path.join(ROOT, '.web-files')  # что выложено в прошлый раз (чтобы убрать старое)

# canvaskit (37 МБ) не выкладываем: браузер берёт движок отрисовки Flutter с CDN Google
SKIP_TOP = {'canvaskit'}


def main():
    if '--no-build' not in sys.argv:
        subprocess.run('flutter build web --release', cwd=APP, check=True, shell=True)

    # 1. Убрать файлы прошлой публикации
    if os.path.exists(LIST):
        for rel in open(LIST, encoding='utf-8').read().split():
            path = os.path.join(ROOT, rel)
            if os.path.isfile(path):
                os.remove(path)
        # пустые папки, оставшиеся после удаления
        for rel in sorted({os.path.dirname(r) for r in open(LIST, encoding='utf-8').read().split()}, key=len, reverse=True):
            path = os.path.join(ROOT, rel)
            if rel and os.path.isdir(path) and not os.listdir(path):
                os.rmdir(path)

    # 2. Скопировать новую сборку
    published = []
    for dirpath, dirnames, filenames in os.walk(OUT):
        rel_dir = os.path.relpath(dirpath, OUT)
        if rel_dir == '.':
            dirnames[:] = [d for d in dirnames if d not in SKIP_TOP]
        for name in filenames:
            src = os.path.join(dirpath, name)
            rel = os.path.normpath(os.path.join(rel_dir, name)).replace('\\', '/')
            dst = os.path.join(ROOT, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
            published.append(rel)

    with open(LIST, 'w', encoding='utf-8', newline='\n') as f:   # \n — одинаково в Windows и Linux
        f.write('\n'.join(sorted(published)) + '\n')

    size = sum(os.path.getsize(os.path.join(ROOT, r)) for r in published)
    print(f'Выложено файлов: {len(published)}, {size / 1024 / 1024:.1f} МБ')


if __name__ == '__main__':
    main()
