"""Copies the web's per-language sample scenes (tokipin locales/samples/<tag>.json) into
Tokipin/Resources/SampleScenes.json, keyed by the app's localization ids.

    python3 tools/sync_sample_scenes.py [--rev origin/main]

Reads the web repo next to this one (../tokipin) through `git show`, so an outdated
working tree there does not matter. The scene order and story scenes stay in
SampleGenerator.swift (the web keeps them in trial-content.js).
"""
import argparse, json, os, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.environ.get('TOKIPIN_WEB_REPO') or os.path.join(HERE, '../../tokipin')
OUT = os.path.join(HERE, '../Tokipin/Resources/SampleScenes.json')
APPLE = {'ko': 'ko', 'en': 'en', 'ja': 'ja', 'de': 'de', 'fr': 'fr', 'id': 'id', 'vi': 'vi', 'tr': 'tr', 'ru': 'ru',
         'hi': 'hi', 'th': 'th', 'pt-BR': 'pt-BR', 'es-ES': 'es', 'es-419': 'es-419', 'zh-Hans': 'zh-Hans',
         'zh-Hant-TW': 'zh-Hant', 'zh-Hant-HK': 'zh-HK'}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--rev', default='origin/main')
    rev = parser.parse_args().rev
    commit = subprocess.check_output(['git', '-C', WEB, 'rev-parse', '--short', rev], text=True).strip()
    packs = {}
    for tag, apple in APPLE.items():
        text = subprocess.check_output(['git', '-C', WEB, 'show', f'{rev}:locales/samples/{tag}.json'], text=True)
        packs[apple] = json.loads(text)
    with open(OUT, 'w', encoding='utf-8') as out:
        out.write('{\n  "source": ' + json.dumps(f'tokipin@{commit} locales/samples') + ',\n  "packs": {\n')
        lines = [f'    {json.dumps(k)}: ' + json.dumps(packs[k], ensure_ascii=False, separators=(',', ':')) for k in sorted(packs)]
        out.write(',\n'.join(lines) + '\n  }\n}\n')
    print(f'wrote {len(packs)} languages from tokipin@{commit}')

if __name__ == '__main__':
    main()
