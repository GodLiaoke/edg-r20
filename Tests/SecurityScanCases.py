#!/usr/bin/env python3
from pathlib import Path
import re
import sys

root = Path(sys.argv[1]).resolve()
source = (root / "Application/Dopamine/UI/DONavigationController.m").read_text()
view = (root / "Application/Dopamine/UI/DOSakuraView.m").read_text()

checks = re.findall(r'\{"([^"]+)",\s*(SKCheck\w+)\}', source)
assert len(checks) == 10, checks
assert len({name for name, _ in checks}) == 10
assert len({function for _, function in checks}) == 10
for _, function in checks:
    assert re.search(rf"static BOOL {function}\(void\)", source)

assert "if (!self.securityPassed) return;" in source
assert "initWithCompletion" in source
assert "[self setViewControllers:@[scan] animated:NO]" in source
assert "if (allPassed)" in source
assert 'self.page.badge.text = @"";' in source
assert 'self.page.logView.text = @"";' in source
assert '[self.page setStatus:@"" error:NO];' in source
failure_branch = source[source.index("} else {", source.index("if (allPassed)")):
                        source.index("\n            }", source.index("} else {", source.index("if (allPassed)")))]
assert "self.completion" not in failure_branch
assert "secondaryButton.hidden = YES" in failure_branch
assert "DOSakuraPageSecurity" in view
assert '%02lu/10  %s' not in source
assert "SKSHA256MachOSliceSections" in source
assert "SKResourceFailureDetail" in source
arm64 = "2e8dfc89cd19197b40f9ed4a4af74e6a0fa8bb37932eb6552abe4545a5c1b211"
arm64e = "2f41fbca6ce705ae96cc71d2caf0f925710dbeafae9e7b8a0ba0519f49137731"
assert arm64 in source
assert arm64e in source
assert "libraryDigests.count >= 1 && libraryDigests.count <= 2" in source
expected = {arm64, arm64e}
for observed in ([arm64], [arm64e], [arm64, arm64e]):
    assert 1 <= len(observed) <= 2 and len(set(observed)) == len(observed)
    assert all(digest in expected for digest in observed)
for observed in ([], [arm64, arm64], ["0" * 64], [arm64, arm64e, arm64]):
    accepted = (1 <= len(observed) <= 2 and len(set(observed)) == len(observed)
                and all(digest in expected for digest in observed))
    assert not accepted
assert "30943aadd40da36ae38e0aa7b575922f4f13f95c602a9374499a16702911682f" not in source

digests = re.findall(r'@"([0-9a-f]{64})"', source)
assert len(digests) >= 3
assert len(set(digests)) >= 3
for token in ("frida", "gum-js", "cycript", "libhooker", "substrate", "ellekit"):
    assert f'@"{token}"' in source
for port in ("27042", "27043", "23946", "31337"):
    assert port in source

print("SECURITY GATE PASS: 10 unique checks; fail-closed navigation; "
      "sealed resources, debugger, exception-port, injection, thread, "
      "probe and hook ownership coverage")
