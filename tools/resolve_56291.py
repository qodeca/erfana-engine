#!/usr/bin/env python3
"""Reconcile electron/electron#56291 with PR 54314 (run inside the PR pick).

#56291 ("detach guest WebContents on dispose", Electron main 2026-12-17;
backported to 46-x-y as #56378, same code)
fixes the inner-WebContents <webview>: an attached guest is owned by the
embedder's frame tree, so Dispose() removes its outer frame through a new
static WebContents::RemoveFromOuterFrame(), and DetachFromOuterFrame() gets
its inverted check fixed.

PR 54314 removes that model: the guest is a top-level WebContents owned by
api::WebContents (never externally_owned_), there is no outer frame and no
DetachFromOuterFrame. Dispose() -> DisposeNative() already deletes the guest
WebContents, so #56291's intent (a closed guest is really gone, nothing can
reach a stale BrowserPluginGuest delegate) holds without its code. Resolution:

1. electron_api_web_contents_impl.cc: the conflict block (upstream rewrote
   DetachFromOuterFrame, the PR deleted it) -> take the PR side (delete).
2. electron_api_web_contents.cc: drop #56291's attached_guest capture and the
   RemoveFromOuterFrame call in Dispose() (merged cleanly, but dangling).
3. electron_api_web_contents.h: drop the RemoveFromOuterFrame declaration.
4. spec/webview.spec.ts: drop the 'detachFromOuterFrame' test (the API is
   gone); keep 'removes the guest frame when the guest calls window.close',
   which still states the intent and holds under Surface Embed.

Usage: resolve_56291.py <checkout>. No-op (exit 0, prints 'absent') when the
target does not carry #56291. Exits non-zero when the code no longer looks as
expected, so a person re-checks instead of a silent wrong merge.
"""
import os, re, sys

wt = sys.argv[1]
P = lambda rel: os.path.join(wt, rel)
IMPL = 'shell/browser/api/electron_api_web_contents_impl.cc'
WC = 'shell/browser/api/electron_api_web_contents.cc'
H = 'shell/browser/api/electron_api_web_contents.h'
SPEC = 'spec/webview.spec.ts'

def rd(rel):
    # newline='': no newline translation, so Windows writes LF as read.
    with open(P(rel), encoding='utf-8', newline='') as f:
        return f.read()

def wr(rel, s):
    with open(P(rel), 'w', encoding='utf-8', newline='') as f:
        f.write(s)

h = rd(H)
impl = rd(IMPL)
if 'RemoveFromOuterFrame' not in h and 'RemoveFromOuterFrame' not in impl:
    # 'absent' only when nothing of #56291 is left anywhere; a renamed or
    # partly merged variant must stop here, not slip through as a pass.
    if 'attached_guest' in rd(WC) or '<<<<<<<' in impl:
        raise SystemExit('resolve_56291: no RemoveFromOuterFrame, but #56291-like code or a conflict is present')
    print('absent')
    sys.exit(0)
if '<<<<<<<' not in impl:
    # #56291 is in the target, so the PR's deletion of DetachFromOuterFrame
    # must conflict here. No conflict means the cherry-pick did not run through.
    raise SystemExit('resolve_56291: %s carries #56291 but has no conflict block (cherry-pick incomplete?)' % IMPL)
done = []

# 1. impl.cc conflict: keep the PR side of any block that only carries
#    upstream's outer-frame helpers.
pat = re.compile(r'<<<<<<< [^\n]*\n(.*?)=======\n(.*?)>>>>>>> [^\n]*\n', re.S)
def repl(m):
    ours, theirs = m.group(1), m.group(2)
    if 'RemoveFromOuterFrame' in ours and theirs.strip() == '':
        stripped = re.sub(r'//[^\n]*', '', ours)
        # only the two outer-frame functions may be in the block
        names = set(re.findall(r'void WebContents::(\w+)\(', stripped))
        if names <= {'RemoveFromOuterFrame', 'DetachFromOuterFrame'}:
            return theirs
    raise SystemExit('resolve_56291: unknown conflict in %s:\n%s' % (IMPL, ours[:400]))
impl2 = pat.sub(repl, impl)
if impl2 != impl:
    done.append('impl.cc conflict -> PR side')
if 'RemoveFromOuterFrame' in impl2 or 'DetachFromOuterFrame' in impl2:
    raise SystemExit('resolve_56291: outer-frame code still in %s' % IMPL)
wr(IMPL, impl2)

# 2. Dispose() in web_contents.cc
wc = rd(WC)
capture = re.compile(
    r'  // An attached <webview> guest is owned by its embedder\'s frame tree[^\n]*\n'
    r'(?:  //[^\n]*\n)*'
    r'  base::WeakPtr<content::WebContents> attached_guest;\n'
    r'  if \(is_guest\(\) && native_lifecycle_->externally_owned_[^{]*\{\n'
    r'    attached_guest = web_contents\(\)->GetWeakPtr\(\);\n'
    r'  \}\n')
call = re.compile(r'\n?  if \(attached_guest\)\n    RemoveFromOuterFrame\(attached_guest\.get\(\)\);\n')
wc2, n1 = capture.subn('', wc)
wc2, n2 = call.subn('', wc2)
if (n1, n2) != (1, 1) or 'attached_guest' in wc2 or 'RemoveFromOuterFrame' in wc2:
    raise SystemExit('resolve_56291: Dispose() in %s does not look as expected (%d,%d)' % (WC, n1, n2))
wr(WC, wc2)
done.append('Dispose() hunk dropped')

# 3. header
h2, n = re.subn(r'  static void RemoveFromOuterFrame\(content::WebContents\* web_contents\);\n', '', h)
if n != 1 or 'RemoveFromOuterFrame' in h2:
    raise SystemExit('resolve_56291: declaration in %s not found' % H)
wr(H, h2)
done.append('header decl dropped')

# 4. spec: drop the one test that calls the removed detachFromOuterFrame
if os.path.exists(P(SPEC)):
    s = rd(SPEC)
    test = re.compile(
        r'\n      it\(\'can detach an attached guest via detachFromOuterFrame[^\n]*\n'
        r'(?:(?!      \}\);\n).*\n)*?'
        r'      \}\);\n')
    s2, n = test.subn('', s, count=1)
    if n == 1:
        wr(SPEC, s2)
        done.append('detachFromOuterFrame spec dropped')

print('resolved: ' + '; '.join(done))
