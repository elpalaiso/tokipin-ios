"""Builds the app and policy string catalogs for 17 languages.

Sources, in order:
  1. Web dictionaries (locales/demo, locales/site), matched by the Korean key (그대로).
  2. Web templates adapted to iOS arguments (조정): {month}/{view}/{count} → %@/%lld.
  3. native_tr.py: iOS-only sentences (별도) and iOS overrides of adjusted rows.
  4. Locale weekday symbols for weekday.* keys (Foundation, per locale).
"""
import glob, json, os, re, sys
sys.path.insert(0, os.path.dirname(__file__))
from native_tr import T as NATIVE, LANGS
from policy_documents import policy_documents

WEB = os.environ.get('TOKIPIN_WEB_LOCALES') or os.path.join(os.path.dirname(__file__), '../../../tokipin/locales')
HERE = os.path.dirname(__file__)
OUT = os.path.join(os.path.dirname(__file__), '../../Tokipin/Localizable.xcstrings')

APPLE = {"en": "en", "ja": "ja", "de": "de", "fr": "fr", "id": "id", "vi": "vi", "tr": "tr", "ru": "ru", "hi": "hi",
         "th": "th", "pt-BR": "pt-BR", "es-ES": "es", "es-419": "es-419", "zh-Hans": "zh-Hans",
         "zh-Hant-TW": "zh-Hant", "zh-Hant-HK": "zh-HK"}

demo = {os.path.basename(f)[:-5]: json.load(open(f)) for f in glob.glob(WEB + '/demo/*.json')}
site = {os.path.basename(f)[:-5]: json.load(open(f)) for f in glob.glob(WEB + '/site/*.json')}
weekdays = json.load(open(os.path.join(HERE, 'weekdays.json')))
NATIVE.update(json.load(open(os.path.join(HERE, 'onboarding.json'))))
# UX v0.8: 이야기 and the 조각 / moment wording; these win over the web dictionaries.
NATIVE.update({k: v for k, v in json.load(open(os.path.join(HERE, 'day_story.json'))).items() if not k.startswith('_')})
keys = set(json.load(open(os.path.join(HERE, 'keys.json'))))
policies, policy_keys = policy_documents(os.path.join(WEB, '..'))

WEB_KEYS = {
    "이날 기록 더 보기": "이날 기록 메뉴",
    "위의 월 숫자를 누르거나 좌우로 밀어 다른 달을 보세요.": "다른 달을 보려면 위에서 원하는 달을 누르거나 화면을 좌우로 밀어 보세요.",
    "함께하기": "사용 통계 공유하기",
}

def web(lang, key):
    for candidate in (WEB_KEYS.get(key, key), key):
        if candidate in demo.get(lang, {}): return demo[lang][candidate]
        if candidate in site.get(lang, {}): return site[lang][candidate]
    return None

def convert(value, mapping):
    """Replace web {placeholders} with iOS format specifiers."""
    if isinstance(value, dict):
        return {k: convert(v, mapping) for k, v in value.items()}
    for name, spec in mapping.items():
        value = value.replace('{' + name + '}', spec)
    return value

# Adjusted rows: iOS key -> (web key, placeholder mapping) or a function(lang) -> value.
VIEW_BACK = {"연간 달력으로": "연간 달력", "월간 달력으로": "월간 달력", "기록한 날로": "기록한 날", "일간으로": "일간"}
DERIVED = {
    "추가할 조각: %lld": ("추가할 조각: {count}", {"count": "%lld"}),
    "이미 있는 조각: %lld": ("이미 있는 조각: {count}", {"count": "%lld"}),
    "초안이 있어 건너뛴 조각: %lld": ("초안이 있어 건너뛴 조각: {count}", {"count": "%lld"}),
    "가져온 조각: %lld": ("가져온 조각: {count}", {"count": "%lld"}),
    "kind.word": ("단어", {}), "kind.emoji": ("이모지", {}), "kind.place": ("장소", {}), "kind.time": ("시간", {}),
    "level.day": ("일간", {}), "level.records": ("기록한 날", {}), "level.month": ("월간 달력", {}),
    "level.year": ("연간 달력", {}),           # TP-0207: Korean menu keeps the short '연간'
    "탐색 보기, %@": ("탐색 보기, {view}", {"view": "%@"}),
    "%@에 남긴 기록이 없어요.": ("{month}에 남긴 기록이 없어요.", {"month": "%@"}),
    "%@, 범위 밖": ("{month}, 범위 밖", {"month": "%@"}),
    "%@, 기록한 날 %lld일": ("{month}, 기록한 날 {count}일", {"month": "%1$@", "count": "%2$lld"}),
    "%lld개 선택": ("{count}개 선택", {"count": "%lld"}),
    "설정으로": ("설정으로 돌아가기", {}),
    "이날 기록 편집": ("이날 기록 수정", {}),
    "이날 더보기": ("이날 기록 더 보기", {}),
}

# TP-0239: iOS saves through the system file exporter rather than a browser download.
NATIVE["저장한 기록을 JSON 파일로 내려받아요."] = {
    "en": "Save your notes as a JSON file.", "ja": "記録をJSONファイルに書き出します。",
    "de": "Speichere deine Notizen als JSON-Datei.", "fr": "Enregistrez vos notes au format JSON.",
    "id": "Simpan catatan sebagai file JSON.", "vi": "Lưu các ghi chú dưới dạng tệp JSON.",
    "tr": "Notlarını JSON dosyası olarak kaydet.", "ru": "Сохраните записи в файл JSON.",
    "hi": "सहेजे हुए नोट JSON फ़ाइल में सेव करें।", "th": "ส่งออกบันทึกเป็นไฟล์ JSON",
    "pt-BR": "Salve suas anotações em um arquivo JSON.", "es-ES": "Guarda tus notas en un archivo JSON.",
    "es-419": "Guarda tus notas en un archivo JSON.", "zh-Hans": "将已保存的记录存为 JSON 文件。",
    "zh-Hant-TW": "將紀錄匯出為 JSON 檔案。", "zh-Hant-HK": "將記錄匯出為 JSON 檔案。"}

NO_TRANSLATE = {"", "%lld", "Aa"}
WEEKDAY = {"weekday.sun": 0, "weekday.mon": 1, "weekday.tue": 2, "weekday.wed": 3, "weekday.thu": 4,
           "weekday.fri": 5, "weekday.sat": 6}
KO_DEFAULT = {"kind.word": "단어", "kind.emoji": "이모지", "kind.place": "장소", "kind.time": "시간",
              "level.day": "일간", "level.records": "기록한 날", "level.month": "월간 달력", "level.year": "연간",
              "weekday.sun": "일", "weekday.mon": "월", "weekday.tue": "화", "weekday.wed": "수",
              "weekday.thu": "목", "weekday.fri": "금", "weekday.sat": "토",
              "story.name": "이야기",
              "%lld자, 최대 %lld자": "%1$lld자, 최대 %2$lld자",
              "메일 앱을 열 수 없어요. 아래 주소로 보내주세요.": "메일 앱을 열 수 없어요. 아래 이메일 주소로 문의해 주세요.",
              "시간 입력, 아래 선택기에서 골라요": "아래에서 시간을 선택하세요",
              "이날 더보기": WEB_KEYS["이날 기록 더 보기"],
              "저장하지 못했어요.\n입력은 이 화면에 남아 있어요.\n저장 공간을 확인해 주세요.": "저장하지 못했어요.\n입력한 내용은 이 화면에 그대로 있어요.\n저장 공간을 확인해 주세요.",
              "저장한 기록을 JSON 파일로 내려받아요.": "기록을 JSON 파일로 저장해요.",
              "주소 복사": "이메일 주소 복사",
              "주소를 복사했어요": "이메일 주소를 복사했어요",
              **WEB_KEYS}

SPEC = re.compile(r'%(?:\d+\$)?(@|lld|d)')

def value_for(key, lang):
    if lang in NATIVE.get(key, {}): return NATIVE[key][lang]
    if key in WEEKDAY: return weekdays[lang][WEEKDAY[key]]
    if key in VIEW_BACK:
        view = web(lang, VIEW_BACK[key])
        return web(lang, "{view} 보기로 돌아가기").replace("{view}", view)
    if key in DERIVED:
        wkey, mapping = DERIVED[key]
        v = web(lang, wkey)
        return None if v is None else convert(v, mapping)
    return web(lang, key)

def unit(v):
    return {"stringUnit": {"state": "translated", "value": v}}

def localization(key, v):
    if isinstance(v, str):
        return unit(v)
    specs = SPEC.findall(key)
    if len(specs) == 1:
        return {"variations": {"plural": {cat: unit(text) for cat, text in v.items()}}}
    # Several arguments: the count goes through a substitution; the other arguments stay positional.
    num = specs.index('lld') + 1
    pos = f'%{num}$lld'
    return {
        "stringUnit": {"state": "translated", "value": "%#@count@"},
        "substitutions": {"count": {
            "argNum": num, "formatSpecifier": "lld",
            "variations": {"plural": {cat: unit(text.replace(pos, '%arg')) for cat, text in v.items()}}}}}

def korean(key):
    """Korean value for a key (the key itself, or the stable-key default). Every key gets one so
    ko.lproj is complete and a Korean app never falls through to the English fallback tables."""
    if key in KO_DEFAULT:
        return unit(KO_DEFAULT[key])
    specs = SPEC.findall(key)
    if 'lld' not in specs:
        return unit(key)
    # Korean has only the "other" plural category; keep the same shape as the other languages.
    counter = iter(range(1, len(specs) + 1))
    positional = SPEC.sub(lambda m: f'%{next(counter)}${m.group(1)}', key)
    if len(specs) == 1:
        return {"variations": {"plural": {"other": unit(key)}}}
    return localization(key, {"other": positional})

# Xcode also maintains native-only rows outside the handoff key list.
if os.path.exists(OUT):
    with open(OUT) as source:
        strings = {key: value for key, value in json.load(source)["strings"].items() if key not in keys}
else:
    strings = {}
missing = []
for key in sorted(keys):
    entry = {}
    if key in NO_TRANSLATE:
        strings[key] = {"shouldTranslate": False}
        continue
    entry["localizations"] = {"ko": korean(key)}
    for lang in LANGS:
        v = value_for(key, lang)
        if v is None:
            missing.append((key, lang))
            continue
        entry["localizations"][APPLE[lang]] = localization(key, v)
    strings[key] = entry

# Policy literals and fallback copy come from the English HTML. The same web dictionary
# key selects the approved translation in each language, including Korean.
policy_strings = {}
for english, web_key in policy_keys.items():
    if site['en'].get(web_key) != english:
        sys.exit(f'English policy text does not match the site dictionary: {web_key}')
    translations = {}
    for tag in ['ko', *APPLE]:
        value = site.get(tag, {}).get(web_key)
        if not isinstance(value, str) or not value.strip():
            missing.append((web_key, tag))
            continue
        translations[APPLE.get(tag, tag)] = unit(value)
    policy_strings[english] = {"localizations": translations}

# Never write a catalog with holes: keep the last verified one and say what is missing.
if missing:
    for m in missing: print('MISSING', m, file=sys.stderr)
    sys.exit(f'{len(missing)} translations missing; {OUT} left unchanged')

for name, source_language, entries in [('Localizable', 'ko', strings), ('Policies', 'en', policy_strings)]:
    output_path = os.path.join(HERE, '../../Tokipin', f'{name}.xcstrings')
    catalog = {"sourceLanguage": source_language, "strings": entries, "version": "1.0"}
    with open(output_path, 'w') as output:
        json.dump(catalog, output, ensure_ascii=False, indent=2, separators=(',', ' : '), sort_keys=True)
        output.write('\n')
with open(os.path.join(HERE, '../../Tokipin/Features/Settings/PolicyDocuments.generated.swift'), 'w') as output:
    output.write(policies)
print(len(strings), 'keys; 0 missing')
