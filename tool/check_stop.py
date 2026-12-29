"""Exercise the compiled Stop helper with a synthetic HOME. --live sends one synthetic request to DeepSeek."""
import datetime as dt
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time
import uuid

live = "--live" in sys.argv
exe = pathlib.Path("build/helper/turncast-hook").resolve()
with tempfile.TemporaryDirectory(prefix="turncast-check-") as tmp:
    root = pathlib.Path(tmp).resolve()
    env = {"HOME": str(root), "PATH": os.environ["PATH"]}
    if live:
        env["DEEPSEEK_API_KEY"] = os.environ["DEEPSEEK_API_KEY"]
    def cmd(mode, data=""):
        return subprocess.check_output([exe,mode,"codex"],env=env,text=True,input=data,timeout=5).strip()
    store = root/"Library/Application Support/Turncast/History.turncast/turncast.json"
    import shutil
    installed=store.parent.parent/"turncast-hook"
    installed.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(exe,installed)
    exe=installed
    cmd("install")
    cmd("enable-deepseek")
    time.sleep(.03)
    sid = str(uuid.uuid4())
    def write_thread(s,turns,start):
        f=root/".codex"/"sessions"/("rollout-test-"+s+".jsonl")
        f.parent.mkdir(parents=True,exist_ok=True)
        rows=[]
        def add(t,kind,payload):
            rows.append(json.dumps({"type":kind,"timestamp":dt.datetime.fromtimestamp(t,dt.timezone.utc).isoformat(),"payload":payload},ensure_ascii=False))
        add(start-1,"session_meta",{"source":"cli","id":s,"cwd":"/demo"})
        for n,(user,answer) in enumerate(turns):
            t=start+n*5
            add(t,"event_msg",{"type":"task_started","turn_id":str(n)})
            add(t+.1,"event_msg",{"type":"item_completed","item":{"type":"UserMessage","content":[{"type":"text","text":user}]}})
            add(t+.5,"event_msg",{"type":"task_complete","turn_id":str(n),"last_agent_message":answer})
        f.write_text("\n".join(rows)+"\n")
        return f
    base=time.time()
    for i in range(6):
        write_thread(str(uuid.uuid4()),[("给列表加一个搜索框。","已支持按名称实时过滤列表内容，测试全部通过。"),("再加排序功能。","添加完成。")],base-60-i)
    q,a="给列表加一个搜索框。","支持按名称过滤，测试通过。"
    turns=[("先做列表。","列表已做好。"),(q,a)]
    path=write_thread(sid,turns,base-5)
    payload=json.dumps({"hook_event_name":"Stop","session_id":sid,"turn_id":"1","last_assistant_message":a,"transcript_path":str(path),"cwd":"/demo"})
    start=time.monotonic()
    assert cmd("stop",payload)=="{}"
    elapsed=time.monotonic()-start
    assert cmd("stop",payload)=="{}"
    while True:
        rows=json.loads(store.read_text())["rows"]
        assert len(rows)==1
        r=rows[0]
        if r.get("job") in ("done","needsKey","failed") or time.monotonic()-start>110:break
        time.sleep(.15)
    print("Stop %.0f ms, state %s, prior %s, example count %d, %s" % (elapsed*1000,r.get("job"),len(r.get("prior",[])),len(r.get("examples",[])),r.get("jobError","")))
    assert r["job"]==("done" if live else "needsKey")
    assert elapsed<5 and len(r["examples"])==5 and len(r["prior"])==1 and r["inputHash"]
    if live:
        assert r["primaryModel"]["host"]=="api.deepseek.com" and r["primaryModel"]["automatic"] and r["suggestion"]
        print(r["primaryModel"]["model"],r["suggestion"])
    cmd("disable-deepseek")
    assert not json.loads(cmd("status"))["automaticDeepSeek"]
