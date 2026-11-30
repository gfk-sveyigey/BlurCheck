"""Portable structural checks; actual Swift build and XCTest run on macOS CI."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

project = Path('BlurCheck.xcodeproj/project.pbxproj').read_text()
identifiers = re.findall(r'^([A-F0-9]{24}) =', project, re.M)
assert len(identifiers) == len(set(identifiers)), 'Duplicate project object'
references = set(re.findall(r'\b[A-F0-9]{24}\b', project))
assert references == set(identifiers), 'Unresolved project reference'
paths = re.findall(r'path = "([^"]+\.swift)"', project)
for path in paths:
    assert Path(path).is_file(), f'Missing source: {path}'
expected = {str(path) for root in ('BlurCheck', 'BlurCheckTests') for path in Path(root).rglob('*.swift')}
assert set(paths) == expected, 'Swift source missing from project'
scheme = ET.parse('BlurCheck.xcodeproj/xcshareddata/xcschemes/BlurCheck.xcscheme')
for reference in scheme.findall('.//BuildableReference'):
    assert reference.attrib['BlueprintIdentifier'] in references, 'Invalid scheme target'
print(f'Project validation passed: {len(identifiers)} objects, {len(paths)} Swift sources, valid Scheme XML.')

# Portable release checks. These deliberately do not claim Swift compilation.
import plistlib
import subprocess

for root in ('BlurCheck/Core', 'BlurCheck/Detectors', 'BlurCheck/Models'):
    for source in Path(root).rglob('*.swift'):
        assert not re.search(r'^import SwiftUI\b', source.read_text(), re.M), f'UI dependency in algorithm layer: {source}'
manifest_path = Path('BlurCheck/App/PrivacyInfo.xcprivacy')
manifest = plistlib.loads(manifest_path.read_bytes())
assert manifest['NSPrivacyTracking'] is False
assert manifest['NSPrivacyCollectedDataTypes'] == []
assert manifest['NSPrivacyTrackingDomains'] == []
assert manifest['NSPrivacyAccessedAPITypes'] == []
assert str(manifest_path) in project, 'Privacy manifest missing from project'
info = plistlib.loads(Path('BlurCheck/App/Info.plist').read_bytes())
assert info['LSSupportsOpeningDocumentsInPlace'] is True
assert info['CFBundleDocumentTypes'][0]['LSItemContentTypes'] == ['public.image']
assert 'INFOPLIST_FILE = BlurCheck/App/Info.plist' in project
assert 'files = (' in project, 'Missing build phases'
assert re.fullmatch(r'\d+\.\d+\.\d+-alpha\.\d+\n?', Path('VERSION').read_text())
for name in ('README.md', 'CONTRIBUTING.md', 'LICENSE', 'PRIVACY.md', 'docs/RELEASE_CHECKLIST.md'):
    assert Path(name).is_file(), f'Missing release document: {name}'
version = Path('VERSION').read_text().strip()
assert Path(f'docs/releases/{version}.md').is_file(), 'Missing versioned release notes'
count = sum(len(re.findall(r'^\s+func test\w+\(', p.read_text(), re.M)) for p in Path('BlurCheckTests').glob('*.swift'))
print(f'Release static checks passed; {count} XCTest methods present (not executed).')
