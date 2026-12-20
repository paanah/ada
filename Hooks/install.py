"""Install Ada's interactive hooks without changing permission policy."""
import argparse, json, os, pathlib, re, subprocess, tempfile, shlex
from datetime import datetime
home = pathlib.Path.home()
root = pathlib.Path(__file__).resolve().parent.parent
folder = home / 'Library/Application Support/Ada/Hooks'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--check', action='store_true', help='Verify signatures without installing anything')
parser.add_argument('--codex', action='store_true')
parser.add_argument('--claude', action='store_true')
options = parser.parse_args()
bundled = root.name == 'Contents'
app = root.parent if bundled else root / 'Ada.app'
binary = root / 'Helpers/AdaNotify' if bundled else root / '.build/AdaNotify'
helper = folder / 'AdaNotify'

def signing_team(path, identifier):
    info = subprocess.run(['codesign','-dv',str(path)],capture_output=True,text=True,check=True).stderr
    match = re.search(r'^TeamIdentifier=([A-Z0-9]{10})$',info,re.M)
    if not match:
        raise SystemExit('A signed build with an Apple team is required. Run bash build-local.sh.')
    team = match.group(1)
    requirement = f'anchor apple generic and identifier "{identifier}" and certificate leaf[subject.OU] = "{team}"'
    subprocess.run(['codesign','--verify','--strict','-R='+requirement,str(path)],check=True)
    return team

if signing_team(app,'az.panah.Ada') != signing_team(binary,'az.panah.AdaNotify'):
    raise SystemExit('Ada and AdaNotify must be signed by the same team.')
if options.check:
    print('Verified Ada and AdaNotify signatures and team match.')
    raise SystemExit(0)
if bundled and not (options.codex or options.claude):
    parser.error('Select --codex, --claude, or both.')
targets = []
if options.codex or not options.claude:
    targets.append(('Codex',home/'.codex/hooks.json'))
if options.claude or not options.codex:
    targets.append(('Claude',home/'.claude/settings.json'))
for _, path in targets:
    if not path.parent.is_dir():
        raise SystemExit(f'Set up the agent first. Missing directory: {path.parent}')
    if path.exists():
        json.loads(path.read_bytes())
folder.mkdir(parents=True, exist_ok=True, mode=0o700)
if not helper.exists() or binary.read_bytes()!=helper.read_bytes():
    with tempfile.NamedTemporaryFile(dir=folder,delete=False) as f:
        f.write(binary.read_bytes())
    os.chmod(f.name,0o700)
    os.replace(f.name,helper)
def add(name,path):
    existed = path.exists()
    before = path.read_bytes() if existed else b"{}"
    obj = json.loads(before)
    groups = obj.setdefault('hooks',{}).setdefault('PermissionRequest',[])
    command = shlex.quote(str(helper))+' '+name
    matches = [h for g in groups for h in g.get('hooks',[]) if h.get('command') == command]
    if name == "Claude":
        notices = obj['hooks'].setdefault('Notification',[])
        if not any(h.get('command') == command for g in notices for h in g.get('hooks',[])):
            notices.append({'matcher':'^(permission_prompt|agent_needs_input)$',
                           'hooks':[{'type':'command','command':command,'timeout':3}]})
    if matches and all(h.get('timeout') == 55 for h in matches) and obj == json.loads(before):
        print(name,'already configured')
        return
    if matches:
        for h in matches: h['timeout'] = 55
    else:
        groups.append({'hooks':[{'type':'command','command':command,'timeout':55}]})
    backup = folder / (name+'-'+datetime.now().strftime('%Y%m%d-%H%M%S')+'.bak')
    with backup.open('xb') as f:
        os.fchmod(f.fileno(),0o600)
        f.write(before)
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
        f.write((json.dumps(obj,ensure_ascii=False,indent=2)+'\n').encode())
    try:
        if existed:
            if path.read_bytes()!=before: raise RuntimeError("Settings changed during installation")
            os.replace(f.name,path)
        else:
            os.link(f.name,path)
    finally:
        pathlib.Path(f.name).unlink(missing_ok=True)
    after = json.loads(path.read_bytes())
    assert after == obj
    print(name,'updated and verified')
for name,path in targets:
    add(name,path)
