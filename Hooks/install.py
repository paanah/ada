"""Install Ada's interactive hooks without changing permission policy."""
import json, os, pathlib, shutil, subprocess, tempfile, shlex
from datetime import datetime
home = pathlib.Path.home()
root = pathlib.Path(__file__).resolve().parent.parent
folder = home / 'Library/Application Support/Ada/Hooks'
folder.mkdir(parents=True, exist_ok=True, mode=0o700)
helper = folder / 'AdaNotify'
binary = root / '.build/AdaNotify'
if not helper.exists() or binary.read_bytes()!=helper.read_bytes():
    with tempfile.NamedTemporaryFile(dir=folder,delete=False) as f:
        f.write(binary.read_bytes())
    os.chmod(f.name,0o700)
    os.replace(f.name,helper)
def add(name,path):
    before = path.read_bytes()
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
    if path.read_bytes()!=before: raise RuntimeError("Settings changed during installation")
    os.replace(f.name,path)
    after = json.loads(path.read_bytes())
    assert after == obj
    print(name,'updated and verified')
add('Codex',home/'.codex/hooks.json')
add('Claude',home/'.claude/settings.json')
