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
