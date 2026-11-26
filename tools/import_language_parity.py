#!/usr/bin/env python3
"""Add Android locales without replacing existing iOS translations.

Regenerate only this migration's locales; --refresh-rtl updates Android-backed
RTL prose while preserving native iOS wording and other pending work.
"""
from pathlib import Path
import argparse, ast, collections, json, plistlib, re, xml.etree.ElementTree as ET

PROJECT = Path(__file__).resolve().parents[1]
ANDROID = PROJECT.parents[1] / 'android/Math_Tricks/app/src/main/res'
OUTPUT = PROJECT / 'Math_Tricks/Resources'
SOURCE = PROJECT / 'tools/localization'
LOCALES = dict(az='az', cs='cs', fil='b+fil', gu='gu', hi='hi', mr='mr', ms='ms', nl='nl', sv='sv', ta='ta', te='te', ur='ur')
RTL = {'ar': 'ar', 'fa': 'fa', 'he': 'iw', 'ur': 'ur'}
FORMAT = re.compile(r'(?<!%)%(?!%)(?:(\d+)\$)?([-+ #0]*\d*(?:\.\d+)?)(lld|ld|d|s|@|f)')
STRINGS = re.compile(r'^("(?:[^"\\]|\\.)*") = ("(?:[^"\\]|\\.)*");$', re.M)

def read(path):
    return {json.loads(k): json.loads(v) for k, v in STRINGS.findall(path.read_text())}

def write(path, values):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(''.join(json.dumps(k, ensure_ascii=False) + ' = ' + json.dumps(v, ensure_ascii=False) + ';\n' for k, v in sorted(values.items())))

def resources(folder):
    return {n.get('name'): n for f in sorted(folder.glob('*.xml')) for n in ET.parse(f).getroot() if n.get('name') and n.tag in ('string', 'string-array', 'plurals')}

def raw(key, values):
    value = ''.join(values[key].itertext()).strip()
    if value.startswith('@string/'):
        return raw(value.split('/', 1)[1], values)
    for a, b in [(r'\n', '\n'), (r'\u0025', '%'), (r'\u0020', ' '), (r"\'", "'"), (r'\"', '"')]:
        value = value.replace(a, b)
    return re.sub(r'\\u([0-9a-fA-F]{4})', lambda match: chr(int(match[1], 16)), value)

def plain(value):
    return re.sub('<[^>]+>', '', re.sub(r'<br\s*/?>', '\n', value))

def norm(value):
    return re.sub(r'[^\w%]+', ' ', FORMAT.sub('%', plain(value)).lower()).strip()

def assignment(path, name):
    for node in ast.parse(path.read_text()).body:
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == name for t in node.targets):
            return ast.literal_eval(node.value)
    raise KeyError(name)

BASE = resources(ANDROID / 'values')
BY_TEXT = {}
for k, n in BASE.items():
    if n.tag == 'string' and not re.search(r'alarm|challenge|ringing|ringtone|simon|wake|shake|admob|package_|preference_', k):
        BY_TEXT.setdefault(norm(raw(k, BASE)), k)
MAPPING = json.loads((PROJECT / 'docs/LOCALIZATION_REPORT.json').read_text())['interfaceMappings']
CLOUD = assignment(PROJECT / 'tools/import_cloud_localizations.py', 'keymap')
ALIASES = {
    'previous_step': 'ct_previous', 'new_game': 'ct_start', 'player': 'player_name',
    'save_exit': 'ct_save_and_exit', 'skip': 'ct_skip', 'sort': 'statistics_sort_label',
    'table_grid': 'ct_view_grid', 'table_list': 'ct_view_list',
    'result': 'ct_result_title', 'select_all': 'ct_select_all',
    'speech': 'option_tts', 'speech_both': 'tts_both',
    'pro.title': 'activity_main_b_buy_pro', 'pro.close': 'pw_close',
    'pro.unavailable': 'premium_unavailable', 'pro.pending': 'premium_pending',
    'pro.verification_error': 'premium_verify_failed', 'pro.error': 'cloud_retry_later',
    'cloud.save': 'cloud_save', 'cloud.restore': 'cloud_restore',
    'cloud.cloudSection': 'cloud_title', 'cloud.filesTitle': 'file_backup_save',
    'cloud.fileSave': 'file_backup_save', 'cloud.exportFile': 'file_backup_save',
    'cloud.fileSummary': 'file_backup_note', 'cloud.linkedElsewhere': 'cloud_account_changed',
    'cloud.deleteAccount': 'cloud_delete_account', 'cloud.deleteConfirm': 'cloud_delete_account_confirm',
    'cloud.resetLocalOnly': 'progress_reset_local_confirm', 'cloud.resetCloudFailed': 'cloud_retry_later',
    'ct_cloud_counts': 'ct_cloud_counts', 'ct_cloud_conflict': 'ct_cloud_conflict',
}
# An alias is used only if that resource exists; native-only copy stays explicit.
ALIASES = {k: v for k, v in ALIASES.items() if v in BASE}

def source_key(table, key, english):
    if table == 'Interface' and key in ALIASES: return ALIASES[key]
    if table == 'Interface' and key.startswith('cloud.') and key[6:] in CLOUD: return CLOUD[key[6:]]
    if key in BASE and BASE[key].tag == 'string': return key
    if table == 'Interface' and key in MAPPING: return MAPPING[key]
    return BY_TEXT.get(norm(english))

def adapt(value, english, table):
    # C++ consumes Android-style placeholders in Catalog/Steps. Swift tables
    # retain each English argument's ABI type, position, width and precision.
    if table in ('Catalog', 'Steps'): return value
    expected = {}
    for index, match in enumerate(FORMAT.finditer(english), 1):
        expected[int(match[1] or index)] = (match[2], match[3])
    counter = 0
    def replace(match):
        nonlocal counter
        counter += 1
        index = int(match[1] or counter)
        if index not in expected: raise ValueError(('Unexpected argument', english, value))
        width, kind = expected[index]
        return '%' + (match[1] + '$' if match[1] else '') + width + kind
    converted = FORMAT.sub(replace, value)
    actual = {int(m[1] or i): m[3] for i, m in enumerate(FORMAT.finditer(converted), 1)}
    if actual != {i: v[1] for i, v in expected.items()}: raise ValueError(('Argument mismatch', english, converted))
    return converted

def generate(locale, suffix, refresh=False):
    translated = resources(ANDROID / ('values-' + suffix))
    values = {**BASE, **translated}
    native_path = SOURCE / ('parity.' + locale + '.json')
    native = json.loads(native_path.read_text()) if native_path.exists() else {}
    existing_native = SOURCE / ('native.' + locale + '.json')
    protected = json.loads(existing_native.read_text()) if existing_native.exists() else {}
    missing = []
    report = collections.Counter()
    for template in sorted((OUTPUT / 'en.lproj').glob('*.strings')):
        table = template.stem
        target = OUTPUT / (locale + '.lproj') / template.name
        result = read(target) if refresh and target.exists() else {}
        for key, english in read(template).items():
            name = table + '.' + key
            source = source_key(table, key, english)
            if table == 'Steps' and key.startswith('subtraction_place_'):
                result[key] = ''.join(list(values['subtraction_place_names'])[int(key.rsplit('_', 1)[1])].itertext())
                continue
            if refresh and (key in protected or key.startswith(('cloud.', 'pro.')) or not source or source not in translated): continue
            if name in native or key in native:
                value = native.get(name, native.get(key)); report['native'] += 1
            elif source and source in values:
                value = raw(source, values)
                if table not in ('Catalog', 'Steps', 'MainRich'): value = plain(value)
                value = value.replace('Google Play', 'App Store')
                if key in ('cloud.signedOut', 'cloud.signIn', 'cloud.connecting', 'cloud.accountChanged'):
                    value = value.replace('Google', 'Apple / Google')
                report['android' if source in translated else ('shared' if BASE[source].get('translatable') == 'false' else 'androidFallback')] += 1
            elif english in ('OK',): value = english
            else:
                missing.append((name, english)); continue
            result[key] = adapt(value, english, table)
        if not missing: write(target, result)
    if missing: return missing
    plurals = {}
    for key in ['results_share_clean_intro', 'results_share_tricks_intro']:
        forms = {}
        template = plistlib.loads((OUTPUT / 'en.lproj/Results.stringsdict').read_bytes())[key]['count']
        for item in values[key]:
            value = ''.join(item.itertext()).strip().replace(r'\n', '\n').replace(r"\'", "'")
            forms[item.get('quantity')] = adapt(value, template.get(item.get('quantity'), template['other']), 'Results')
        plurals[key] = {'NSStringLocalizedFormatKey': '%#@count@', 'count': {'NSStringFormatSpecTypeKey': 'NSStringPluralRuleType', 'NSStringFormatValueTypeKey': 'lld', **forms}}
    (OUTPUT / (locale + '.lproj/Results.stringsdict')).write_bytes(plistlib.dumps(plurals, sort_keys=False))
    return dict(report)

def main(default_refresh_rtl=False):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--refresh-rtl', action='store_true', default=default_refresh_rtl)
    parser.add_argument('--list-native', action='store_true')
    args = parser.parse_args()
    if args.list_native:
        for template in sorted((OUTPUT / 'en.lproj').glob('*.strings')):
            for key, english in read(template).items():
                if not source_key(template.stem, key, english) and not key.startswith('subtraction_place_') and english != 'OK':
                    print(template.stem + '.' + key, '=', english.replace('\n', r'\n'))
        return
    report = {locale: generate(locale, suffix) for locale, suffix in LOCALES.items()}
    errors = {k: v for k, v in report.items() if isinstance(v, list)}
    if errors: raise SystemExit(json.dumps(errors, ensure_ascii=False, indent=2))
    if args.refresh_rtl:
        for locale, suffix in RTL.items():
            if locale not in LOCALES: report[locale] = generate(locale, suffix, refresh=True)
    (PROJECT / 'docs/LANGUAGE_PARITY_REPORT.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print('Imported', len(LOCALES), 'locales; RTL refreshed:', args.refresh_rtl)

if __name__ == '__main__': main()
