#!/usr/bin/env python3
"""Resolve the two known conflicts of PR 54314 in electron_api_web_contents.cc.

1. NativeLifecycle observer block: keep the target's DidReceiveFindReply AND
   add the PR's SurfaceEmbedChildWebContentsAttached.
2. FillObjectTemplate: keep the target's (newer) SetMethod style and apply the
   PR's intent by hand: drop attachToIframe/detachFromOuterFrame, add
   _getSurfaceEmbedToken.
"""
import re, sys
p = sys.argv[1]
s = open(p, encoding='utf-8', newline='').read()
pat = re.compile(r'<<<<<<< [^\n]*\n(.*?)=======\n(.*?)>>>>>>> [^\n]*\n', re.S)
blocks = pat.findall(s)
out = []
n = 0
def repl(m):
    global n
    n += 1
    ours, theirs = m.group(1), m.group(2)
    if 'SurfaceEmbedChildWebContentsAttached' in theirs and 'FillObjectTemplate' not in theirs and len(theirs) < 600:
        # both sides lack the closing brace (it follows the conflict)
        return ours + '  }\n' + theirs
    if 'attachToIframe' in ours:
        a = ours
        new = re.sub(
            r'( *)\.SetMethod<&WebContents::AttachToIframe>\("attachToIframe"\)\n'
            r' *\.SetMethod<&WebContents::DetachFromOuterFrame>\("detachFromOuterFrame"\)\n',
            lambda mm: mm.group(1) + '.SetMethod<&WebContents::GetSurfaceEmbedToken>("_getSurfaceEmbedToken")\n', a)
        new = re.sub(
            r'( *)\.SetMethod\("attachToIframe", &WebContents::AttachToIframe\)\n'
            r' *\.SetMethod\("detachFromOuterFrame", &WebContents::DetachFromOuterFrame\)\n',
            lambda mm: mm.group(1) + '.SetMethod("_getSurfaceEmbedToken", &WebContents::GetSurfaceEmbedToken)\n', new)
        assert new != a, 'attachToIframe lines not found in ours'
        return new
    raise SystemExit('unknown conflict #%d:\n%s' % (n, ours[:400]))
s2 = pat.sub(repl, s)
assert '<<<<<<<' not in s2 and '>>>>>>>' not in s2
open(p, 'w', encoding='utf-8', newline='').write(s2)
print('resolved', n, 'conflicts')
