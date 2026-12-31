"""The app's own text exists in Japanese and English wherever it is written."""
import plistlib
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
JAPANESE = re.compile('[\u3041-\u30ff\u4e00-\u9fff]')
# Never shown: the puppet show's cast and its log of who looked at whom, which tests read.
INTERNAL = {'PuppetShowEnsemble.swift', 'PuppetShowCast.swift'}
# The language's own name, the same in every language.
OWN_NAME = '"日本語"'


def calls(source):
    """The text of each `localized(...)` call, with its start."""
    for match in re.finditer(r'\blocalized\(', source):
        depth, index, quoted = 1, match.end(), []
        while depth:
            char = source[index]
            if quoted and quoted[-1] == '"':
                if char == '\\':
                    if source[index + 1] == '(':
                        quoted.append('(')
                    index += 1
                elif char == '"':
                    quoted.pop()
            elif char == '"':
                quoted.append('"')
            elif char == '(':
                quoted.append('n') if quoted else None
                depth += not quoted
            elif char == ')':
                if quoted:
                    quoted.pop()
                else:
                    depth -= 1
            index += 1
        yield match.start(), index, source[match.start():index]


def swift_files():
    for folder in ('Sources', 'iOS'):
        for path in sorted((ROOT / folder).rglob('*.swift')):
            if 'UITests' not in str(path) and path.name not in INTERNAL:
                yield path


class LocalizationTests(unittest.TestCase):
    def test_japanese_text_goes_through_localized(self):
        missing, count = [], 0
        for path in swift_files():
            if path.name == 'TransportIntents.swift':
                continue
            source = re.sub(r'(?m)^\s*//.*$', '', path.read_text())
            rest = source
            for start, end, text in reversed(list(calls(source))):
                count += 1
                rest = rest[:start] + rest[end:]
            for line in rest.replace(OWN_NAME, '').split('\n'):
                if JAPANESE.search(line.split(' // ')[0]):
                    missing.append(f'{path.relative_to(ROOT)}: {line.strip()}')
        self.assertGreater(count, 200)
        self.assertEqual(missing, [])

    def test_english_has_no_japanese(self):
        wrong = []
        for path in swift_files():
            for _, _, text in calls(path.read_text()):
                # Swift's `localized` takes the English second: after the first separator that follows the Japanese.
                english = re.split(r'",\s*(?=[\w"])', text, maxsplit=1)[-1]
                if text.startswith('localized("') and re.search('[\u3041-\u30ff\u4e00-\u9fff「」、。：]', english):
                    wrong.append(f'{path.relative_to(ROOT)}: {text}')
        self.assertEqual(wrong, [])

    def test_transport_intents_are_translated(self):
        titles = re.findall(r'LocalizedStringResource = "([^"]+)"', (ROOT / 'iOS/Shared/TransportIntents.swift').read_text())
        strings = (ROOT / 'iOS/LCMPiOS/en.lproj/Localizable.strings').read_text()
        self.assertEqual(sorted(re.findall(r'^"([^"]+)" =', strings, re.M)), sorted(titles))

    def test_the_permission_text_is_in_both_languages(self):
        with (ROOT / 'iOS/LCMPiOS-Info.plist').open('rb') as file:
            text = plistlib.load(file)['NSAppleMusicUsageDescription']
        self.assertIn(text, (ROOT / 'iOS/LCMPiOS/ja.lproj/InfoPlist.strings').read_text())
        self.assertIn('NSAppleMusicUsageDescription', (ROOT / 'iOS/LCMPiOS/en.lproj/InfoPlist.strings').read_text())


if __name__ == '__main__':
    unittest.main()
