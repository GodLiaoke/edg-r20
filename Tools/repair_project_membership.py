#!/usr/bin/env python3
"""Normalize imported source/resource membership without rewriting unrelated objects."""
from pathlib import Path
import json
import re
import subprocess

project = Path(__file__).resolve().parents[1] / 'Application/Dopamine.xcodeproj/project.pbxproj'
data = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', str(project)]))
objects = data['objects']
target = next(v for v in objects.values() if v.get('isa') == 'PBXNativeTarget' and v['name'] == 'Dopamine')
destinations = {objects[i]['isa']: i for i in target['buildPhases']}
sources, resources = [], []
for key, value in objects.items():
    if value.get('isa') != 'PBXBuildFile':
        continue
    reference = objects.get(value.get('fileRef'), {})
    path = reference.get('path', '')
    if Path(path).name in ('SDAuthClient.mm', 'SDAuthProtectedCore.c'):
        continue
    if not path.startswith('ESPOverlay/'):
        continue
    if Path(path).suffix in ('.c', '.cpp', '.m', '.mm'):
        sources.append(key)
    elif path.startswith('ESPOverlay/Resources/'):
        resources.append(key)

assert len(sources) == 20 and len(resources) == 9
imported = set(sources + resources)
text = project.read_text()
for identifier, phase in objects.items():
    if 'files' not in phase or not phase.get('isa', '').endswith('BuildPhase'):
        continue
    files = [value for value in phase['files'] if value not in imported]
    if identifier == destinations['PBXSourcesBuildPhase']:
        files = sources + files
    elif identifier == destinations['PBXResourcesBuildPhase']:
        files = resources + files
    if files == phase['files']:
        continue
    pattern = r'(^\t\t' + identifier + r' /\*[^\n]*\*/ = \{\n.*?\bfiles = \(\n)(.*?)(\n\t\t\t\);)'
    text, count = re.subn(pattern, lambda match: match[1] + ''.join('\t\t\t\t' + item + ',\n' for item in files).rstrip('\n') + match[3], text, count=1, flags=re.M | re.S)
    assert count == 1, identifier
project.write_text(text)
print('MEMBERSHIP PASS: 20 sources and 9 resources belong to Dopamine only')
