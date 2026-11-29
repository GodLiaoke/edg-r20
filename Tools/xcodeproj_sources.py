"""Minimal OpenStep (quoted) pbxproj parser + target source extractor.

Handles the `"key" = value;` dialect used by the R20 project (every key and
string is quoted) as well as the classic unquoted Xcode dialect, so it can dump
per-target sources/build settings on Linux runners without Xcode.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

TOKEN_RE = re.compile(
    r'''
    (?P<ws>\s+)
  | (?P<comment>/\*.*?\*/|//[^\n]*)
  | (?P<str>"(?:[^"\\]|\\.)*")
  | (?P<sym>[{}()=;,])
  | (?P<bare>[^\s{}()=;,"]+)
    ''',
    re.VERBOSE | re.DOTALL,
)

ESCAPES = {'n': '\n', 't': '\t', 'r': '\r', '"': '"', '\\': '\\', "'": "'"}


def unquote(token: str) -> str:
    body = token[1:-1]
    out = []
    i = 0
    while i < len(body):
        ch = body[i]
        if ch == '\\' and i + 1 < len(body):
            nxt = body[i + 1]
            out.append(ESCAPES.get(nxt, nxt))
            i += 2
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


def tokenize(text: str):
    pos = 0
    while pos < len(text):
        m = TOKEN_RE.match(text, pos)
        if not m:
            raise SystemExit(f'parse failure at offset {pos}: {text[pos:pos+40]!r}')
        pos = m.end()
        kind = m.lastgroup
        if kind in ('ws', 'comment'):
            continue
        raw = m.group()
        if kind == 'str':
            yield 'str', unquote(raw)
        elif kind == 'sym':
            yield raw, raw
        else:
            yield 'bare', raw
    return


class Parser:
    def __init__(self, text: str):
        self.tokens = list(tokenize(text))
        self.i = 0

    def peek(self):
        return self.tokens[self.i] if self.i < len(self.tokens) else (None, None)

    def take(self, expect=None):
        kind, value = self.peek()
        if expect is not None and value != expect:
            raise SystemExit(f'expected {expect!r}, found {value!r} at token {self.i}')
        self.i += 1
        return kind, value

    def parse(self):
        kind, value = self.peek()
        if value == '{':
            return self.parse_dict()
        if value == '(':
            return self.parse_array()
        self.take()
        return value

    def parse_dict(self):
        self.take('{')
        result = {}
        while True:
            kind, value = self.peek()
            if value == '}':
                self.take('}')
                return result
            key = self.parse()
            self.take('=')
            result[key] = self.parse()
            self.take(';')

    def parse_array(self):
        self.take('(')
        items = []
        while True:
            kind, value = self.peek()
            if value == ')':
                self.take(')')
                return items
            items.append(self.parse())
            kind, value = self.peek()
            if value == ',':
                self.take(',')


def load(path: Path) -> dict:
    return Parser(path.read_text(encoding='utf-8', errors='surrogateescape')).parse()


def walk_group(objects: dict, group_id: str, prefix: str, out: dict):
    """Resolve PBXGroup children into path->id map."""
    node = objects[group_id]
    path = node.get('path', '')
    base = f'{prefix}{path}/' if path else prefix
    for child_id in node.get('children', []):
        child = objects.get(child_id)
        if not child:
            continue
        if child.get('isa') in ('PBXGroup', 'PBXVariantGroup', 'XCVersionGroup'):
            walk_group(objects, child_id, base, out)
        elif child.get('isa') == 'PBXFileReference':
            child_path = child.get('path', '')
            out[child_id] = (base + child_path) if child.get('sourceTree') == '<group>' else child_path
        elif child.get('isa') == 'PBXReferenceProxy':
            out[child_id] = child.get('path', '')


def build_file_paths(objects: dict, ref_paths: dict, phase_id: str):
    phase = objects[phase_id]
    entries = []
    for build_file_id in phase.get('files', []):
        build_file = objects.get(build_file_id, {})
        ref = build_file.get('fileRef')
        entries.append((build_file_id, ref, ref_paths.get(ref, '<unresolved>')))
    return entries


def describe(project: dict, target_names: set[str] | None, out_json: Path | None):
    objects = project['objects']
    root = project.get('rootObject')
    proj_node = objects[root]
    main_group = proj_node['mainGroup']
    ref_paths: dict[str, str] = {}
    walk_group(objects, main_group, '', ref_paths)

    targets = []
    for target_id in proj_node.get('targets', []):
        target = objects[target_id]
        name = target.get('name', target.get('productName', '?'))
        record = {
            'id': target_id,
            'name': name,
            'productType': target.get('productType', ''),
            'productName': target.get('productName', ''),
            'phases': [],
            'configurations': {},
        }
        for phase_id in target.get('buildPhases', []):
            phase = objects[phase_id]
            isa = phase.get('isa', '')
            entry = {'isa': isa, 'name': phase.get('name', '')}
            if isa == 'PBXSourcesBuildPhase':
                entry['sources'] = [p for _, _, p in build_file_paths(objects, ref_paths, phase_id)]
            elif isa == 'PBXFrameworksBuildPhase':
                entry['libraries'] = [p for _, _, p in build_file_paths(objects, ref_paths, phase_id)]
            elif isa == 'PBXResourcesBuildPhase':
                entry['resources'] = [p for _, _, p in build_file_paths(objects, ref_paths, phase_id)]
            elif isa == 'PBXCopyFilesBuildPhase':
                entry['files'] = [p for _, _, p in build_file_paths(objects, ref_paths, phase_id)]
            elif isa == 'PBXShellScriptBuildPhase':
                entry['script'] = phase.get('shellScript', '')
            record['phases'].append(entry)
        config_list = objects.get(target.get('buildConfigurationList', ''), {})
        for config_id in config_list.get('buildConfigurations', []):
            config = objects[config_id]
            record['configurations'][config.get('name', '?')] = config.get('buildSettings', {})
        targets.append(record)

    if target_names:
        targets = [t for t in targets if t['name'] in target_names]
    return targets


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument('--project', default='Application/Dopamine.xcodeproj/project.pbxproj', type=Path)
    ap.add_argument('--target', action='append', default=[])
    ap.add_argument('--json', type=Path)
    ap.add_argument('--list-targets', action='store_true')
    ap.add_argument('--sources-only', action='store_true')
    args = ap.parse_args(argv)

    project = load(args.project)
    objects = project['objects']
    root = objects[project['rootObject']]
    if args.list_targets:
        for target_id in root.get('targets', []):
            t = objects[target_id]
            print(f"{t.get('name','?'):24s} {t.get('productType','')}")
        return 0

    wanted = set(args.target) if args.target else None
    targets = describe(project, wanted, args.json)

    if args.json:
        args.json.write_text(json.dumps({'targets': targets}, indent=1))
        print(f'wrote {args.json} ({len(targets)} targets)')

    if args.sources_only:
        for t in targets:
            for phase in t['phases']:
                if phase['isa'] == 'PBXSourcesBuildPhase':
                    for src in phase.get('sources', []):
                        print(src)
        return 0

    for t in targets:
        print(f"== {t['name']}  ({t['productType']})")
        for phase in t['phases']:
            isa = phase['isa'].replace('PBX', '').replace('BuildPhase', '')
            if 'sources' in phase:
                print(f'  sources: {len(phase["sources"])}')
                for s in phase['sources']:
                    print(f'    {s}')
            elif 'libraries' in phase:
                print(f'  frameworks: {[Path(p).name for p in phase["libraries"]]}')
            elif 'resources' in phase:
                print(f'  resources: {len(phase["resources"])}')
            elif 'files' in phase:
                print(f'  copy: {phase["files"]}')
            elif 'script' in phase:
                print(f'  script: {phase["script"][:200]!r}')
            else:
                print(f'  {isa}')
        rel = t['configurations'].get('Release') or t['configurations'].get('Debug') or {}
        keep = {k: rel[k] for k in ('PRODUCT_NAME', 'PRODUCT_MODULE_NAME', 'PRODUCT_BUNDLE_IDENTIFIER',
                                    'GCC_PREPROCESSOR_DEFINITIONS', 'OTHER_LDFLAGS', 'HEADER_SEARCH_PATHS',
                                    'FRAMEWORK_SEARCH_PATHS', 'LIBRARY_SEARCH_PATHS', 'INFOPLIST_FILE',
                                    'MACH_O_TYPE', 'APPLICATION_EXTENSION_API_ONLY', 'CLANG_CXX_LANGUAGE_STANDARD')
                if k in rel}
        print(f'  settings: {keep}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))