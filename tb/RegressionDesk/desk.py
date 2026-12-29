import os, sys, re, shlex, csv, json, random, subprocess, signal, time, queue, threading, shutil
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path
import tkinter as tk
from tkinter import ttk, filedialog, messagebox

HOME = Path(__file__).resolve().parent
DEFAULT = dict(jobs="1", repeat="1", seed="递增", timeout="600",
               passed=r"TEST PASSED", failed=r"TEST FAILED|Segmentation fault|Error-\[",
               log="console.log", mode="独立副本")
WIN = os.name == "nt"

def parse(path):
    cases = []
    for i,line in enumerate(path.read_text(encoding="utf-8-sig").splitlines(),1):
        a = shlex.split(line, comments=True)
        if not a: continue
        if a[:2]!=["make","run"] or any(not re.fullmatch(r"\w+=[\w.,/+@:=\-]+",x) for x in a[2:]):
            raise ValueError("第 %d 行仅支持 make run KEY=value，值请使用简单参数"%i)
        d = dict(x.split("=",1) for x in a[2:])
        if len(d)!=len(a)-2 or not re.fullmatch(r"[\w.:-]+",d.get("UVM_TEST",d.get("TEST",""))):
            raise ValueError("第 %d 行缺少测试名或存在重复参数"%i)
        cases.append(d)
    if not cases: raise ValueError("列表为空")
    return cases

def plan(cases,c):
    rows=[]
    for d in cases:
        for n in range(int(c["repeat"])):
            a=d.copy()
            if c["seed"]=="随机": a["SEED"]=str(random.randint(1,2147483646))
            elif c["seed"]=="递增": a["SEED"]=str(int(d.get("SEED",1))+n)
            rows.append(a)
    return rows

def check(log,rc,c):
    if rc: return "FAIL","退出码 %s"%rc
    if not log.is_file(): return "FAIL","缺少本次仿真日志"
    ok=False
    with log.open(encoding="utf8",errors="replace") as f:
        for line in f:
            summary=re.match(r"^\s*UVM_(ERROR|FATAL)\s*:\s*(\d+)\s*$",line)
            if summary and not int(summary[2]): continue
            if summary or re.match(r"^\s*UVM_(ERROR|FATAL)\b",line) or re.search(c["failed"],line):
                return "FAIL",line.strip()[:220]
            if re.search(c["passed"],line): ok=True
    return ("PASS","匹配通过规则") if ok else ("FAIL","未匹配通过规则")

def kill(p):
    if WIN:
        subprocess.run(["taskkill","/T","/F","/PID",str(p.pid)],capture_output=True,
                       creationflags=subprocess.CREATE_NO_WINDOW)
    else:
        try: os.killpg(p.pid,signal.SIGKILL)
        except ProcessLookupError: pass
    if p.poll() is None: p.kill()
    p.wait()

def execute(i,d,base,out,c,stop,events):
    folder=out/("%05d"%i)
    cmd=["make","run"]+[k+"="+v for k,v in d.items()]
    start=time.monotonic()
    state,reason="FAIL",""
    log=folder/"console.log"
    try:
        if stop.is_set(): state="STOPPED";return
        folder.mkdir()
        events.put((i,"RUN","","",log))
        (folder/"command.txt").write_text(" ".join(cmd),encoding="utf8")
        cwd=base
        if c["demo"]:
            cwd=folder
            cmd=[sys.executable,"-I","-u",str(HOME/"demo.py"),d["UVM_TEST"]]
        else:
            if c["mode"]=="独立副本":
                cwd=folder/"work"
                shutil.copytree(base,cwd,symlinks=True,ignore=shutil.ignore_patterns(".git","regression_results"))
            if c["log"]!="console.log":
                name=c["log"].format_map(d)
                if not re.fullmatch(r"[\w./\-]+",name): raise ValueError("日志路径不合法")
                log=(cwd/name).resolve()
                if cwd.resolve() not in log.parents: raise ValueError("日志必须在工作目录内")
        old=log.stat() if log.exists() else None
        if stop.is_set(): state="STOPPED";return
        with (folder/"console.log").open("wb") as f:
            p=subprocess.Popen(cmd,cwd=cwd,stdout=f,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,
                               start_new_session=not WIN,creationflags=subprocess.CREATE_NO_WINDOW if WIN else 0)
            end=time.monotonic()+int(c["timeout"])
            while p.poll() is None:
                if stop.is_set() or time.monotonic()>=end:
                    state="STOPPED" if stop.is_set() else "TIMEOUT"
                    reason="手动停止" if state=="STOPPED" else "超过时限"
                    kill(p);return
                time.sleep(.1)
        if old and log.exists() and old.st_mtime_ns==log.stat().st_mtime_ns and old.st_size==log.stat().st_size:
            reason="日志未更新";return
        if log!=folder/"console.log" and log.is_file():
            shutil.copyfile(log,folder/"sim.log")
            log=folder/"sim.log"
        state,reason=check(log,p.returncode,c)
    except Exception as e: reason=str(e)
    finally:
        events.put((i,state,"%.1fs"%(time.monotonic()-start),reason,log if log.is_file() else folder/"console.log"))

def batch(rows,base,out,c,stop,events):
    try:
        with ThreadPoolExecutor(max_workers=int(c["jobs"])) as pool:
            for i,d in enumerate(rows,1): pool.submit(execute,i,d,base,out,c,stop,events)
    finally: events.put(None)

def report(out,rows,states):
    with (out/"summary.csv").open("w",encoding="utf-8-sig",newline="") as f, \
         (out/"failed.list").open("w",encoding="utf8") as bad, (out/"passed.list").open("w",encoding="utf8") as good:
        w=csv.writer(f)
        w.writerow(["ID","Test","Seed","Status","Time","Detail","Command"])
        for i,d in enumerate(rows,1):
            cmd="make run "+" ".join(k+"="+v for k,v in d.items())
            s,t,r,_=states[i]
            w.writerow([i,d.get("UVM_TEST",d.get("TEST")),d.get("SEED","-"),s,t,r,cmd])
            print(cmd,file=good if s=="PASS" else bad)



BG="#101925"; PANEL="#1b293a"; FG="#edf4fc"; MUT="#a6bad1"; TEAL="#50dfc2"
colors=dict(WAIT=MUT,RUN="#77baff",PASS=TEAL,FAIL="#ff8391",TIMEOUT="#ffbf66",STOPPED="#c7a6ff")
class App:
    def __init__(self,r):
        self.r=r
        r.title("Regression Desk   /   离线回归管理")
        r.geometry("1150x780");r.minsize(930,650);r.configure(bg=BG)
        self.busy=False;self.out=None;self.events=queue.Queue()
        self.rows=[];self.states={}
        st=ttk.Style();st.theme_use("clam")
        st.configure("Treeview",background=PANEL,fieldbackground=PANEL,foreground=FG,rowheight=29,borderwidth=0)
        st.configure("Treeview.Heading",background="#283c52",foreground=FG,padding=6,relief="flat")
        st.map("Treeview",background=[("selected","#32516d")])
        st.configure("Horizontal.TProgressbar",background=TEAL,troughcolor=PANEL,borderwidth=0)
        self.cfg=DEFAULT.copy()
        file=HOME/"settings.json"
        if file.exists():
            try:self.cfg.update(json.loads(file.read_text(encoding="utf8")))
            except Exception as e:messagebox.showwarning("配置读取失败",str(e))
        self.v={k:tk.StringVar(value=v) for k,v in self.cfg.items()}
        self.base=tk.StringVar(value=str(Path.cwd()))
        self.path=tk.StringVar(value=str(HOME/"case.list"))
        self.filter=tk.StringVar(value="全部")
        top=self.line()
        self.label(top,"▰   REGRESSION  DESK",TEAL,15)
        self.label(top,"离线回归管理   /   1.0")
        self.button(top,"使用说明",lambda:self.open(HOME/"README.txt"),side="right")
        self.button(top,"结果目录",lambda:self.open(self.out),side="right")
        self.controls=[]
        for title,var,fun in [("工作目录",self.base,self.directory),("用例列表",self.path,self.choose)]:
            f=self.line();self.label(f,title)
            e=self.entry(f,var);e.pack(side="left",fill="x",expand=True,ipady=4,padx=8)
            self.controls.extend([e,self.button(f,"浏览…",fun)])
        f=self.line()
        for k,title in [("jobs","并行数"),("repeat","每条次数"),("timeout","超时 (秒)"),("seed","Seed"),("mode","工作区")]:
            self.label(f,title)
            if k in ("seed","mode"):
                e=ttk.Combobox(f,textvariable=self.v[k],values=["递增","随机","原值"] if k=="seed" else ["独立副本","原目录"],width=10,state="readonly")
            else:e=self.entry(f,self.v[k],6)
            e.pack(side="left",ipady=3,padx=4)
            self.controls.append(e)
        self.controls.append(self.button(f,"判定规则",self.rules,"right"))
        f=self.line()
        for name,fn in [("▶  开始回归",self.start),("离线演示",lambda:self.start(demo=True)),("重跑失败",lambda:self.start(retry=True))]:
            self.controls.append(self.button(f,name,fn,accent=name.startswith("▶")))
        self.abort=self.button(f,"停止",self.cancel)
        self.abort.config(state="disabled")
        fil=ttk.Combobox(f,textvariable=self.filter,values=["全部"]+list(colors),width=11,state="readonly")
        fil.pack(side="right");fil.bind("<<ComboboxSelected>>",lambda e:self.refresh())
        self.label(f,"状态筛选",side="right")
        f=self.line();self.stats={}
        for s,col in dict(TOTAL=FG,**colors).items():
            a=tk.Label(f,bg=PANEL,fg=col,text=s+"   0",pady=9,font=("Arial",10,"bold"))
            a.pack(side="left",fill="x",expand=True,padx=2);self.stats[s]=a
        self.bar=ttk.Progressbar(self.line(),maximum=1);self.bar.pack(fill="x")
        self.msg=tk.StringVar(value="先点「离线演示」体验流程，或选择工作目录和 case.list。并行数 1 为串行。")
        tk.Label(self.line(),bg=BG,fg=MUT,textvariable=self.msg,anchor="w").pack(fill="x")
        self.log=tk.Text(r,height=7,bg="#0a121e",fg="#c5dbef",relief="flat",padx=10,pady=6,wrap="none",state="disabled")
        self.log.pack(side="bottom",fill="x",padx=20,pady=(0,12))
        f=tk.Frame(r,bg=BG);f.pack(side="bottom",fill="x",padx=20,pady=4)
        self.label(f,"运行日志   /   末尾 32 KB")
        self.button(f,"打开任务目录",self.openjob,"right")
        self.button(f,"复制命令",self.copy,"right")
        f=tk.Frame(r,bg=BG);f.pack(fill="both",expand=True,padx=20)
        self.tree=ttk.Treeview(f,columns=list("abcdef"),show="headings",selectmode="browse")
        for k,t,w in zip("abcdef",["编号","用例","Seed","状态","耗时","判定信息"],[55,235,100,88,70,330]):
            self.tree.heading(k,text=t,anchor="w");self.tree.column(k,width=w,minwidth=35)
        for s,col in colors.items():self.tree.tag_configure(s,foreground=col)
        scroll=ttk.Scrollbar(f,command=self.tree.yview)
        self.tree.configure(yscrollcommand=scroll.set)
        scroll.pack(side="right",fill="y");self.tree.pack(fill="both",expand=True)
        self.tree.bind("<<TreeviewSelect>>",lambda e:self.tail())
        r.protocol("WM_DELETE_WINDOW",self.close)
        r.after(200,self.poll)

    def line(self):
        f=tk.Frame(self.r,bg=BG);f.pack(fill="x",padx=18,pady=5);return f
    def label(self,f,t,col=MUT,size=10,side="left"):
        tk.Label(f,text=t,bg=BG,fg=col,font=("Arial",size,"bold")).pack(side=side,padx=5)
    def entry(self,f,v,w=30):
        return tk.Entry(f,textvariable=v,width=w,bg=PANEL,fg=FG,insertbackground=FG,relief="flat")
    def button(self,f,t,fn,side="left",accent=False):
        a=tk.Button(f,text=t,command=fn,bg=TEAL if accent else "#2b4059",fg=BG if accent else FG,
                    padx=12,pady=4,relief="flat",cursor="hand2")
        a.pack(side=side,padx=4);return a
    def directory(self):
        p=filedialog.askdirectory()
        if p:self.base.set(p)
    def choose(self):
        p=filedialog.askopenfilename(filetypes=[("Case List","*.list"),("All","*")])
        if p:
            self.path.set(p)
            try:self.msg.set("已导入 %d 条命令"%len(parse(Path(p))))
            except Exception as e:messagebox.showerror("导入失败",str(e))
    def rules(self):
        win=tk.Toplevel(self.r,bg=BG);win.title("判定规则");win.transient(self.r);win.grab_set()
        vs={}
        for k,l in [("passed","通过正则"),("failed","失败正则"),("log","日志路径，例如 {UVM_TEST}_{SEED}.log，默认 console.log")]:
            tk.Label(win,text=l,bg=BG,fg=MUT).pack(anchor="w",padx=20,pady=6)
            vs[k]=tk.StringVar(value=self.v[k].get())
            self.entry(win,vs[k],70).pack(padx=20,ipady=6)
        def save():
            try:
                for k in ("passed","failed"):
                    if not vs[k].get():raise ValueError("规则不能为空")
                    re.compile(vs[k].get())
                for k,v in vs.items():self.v[k].set(v.get())
                self.save();win.destroy()
            except Exception as e:messagebox.showerror("保存失败",str(e),parent=win)
        tk.Button(win,text="保存设置",command=save).pack(pady=16)
    def save(self):
        c={k:v.get() for k,v in self.v.items()}
        (HOME/"settings.json").write_text(json.dumps(c,ensure_ascii=False,indent=2),encoding="utf8")
        return c
    def start(self,demo=False,retry=False):
        try:
            c=self.save()
            base=Path(self.base.get()).expanduser().resolve()
            if retry:
                rows=[d for i,d in enumerate(self.rows,1) if self.states[i][0] in ("FAIL","TIMEOUT","STOPPED")]
                if not rows:raise ValueError("暂无失败或超时任务")
                demo=self.demo;base=self.lastbase
            if demo:
                base=HOME
                c.update(jobs="2",timeout="3",repeat="1",seed="原值",log="console.log",passed=DEFAULT["passed"],failed=DEFAULT["failed"])
            if not base.is_dir():raise ValueError("工作目录不存在")
            if not 1<=int(c["jobs"])<=128 or min(int(c["timeout"]),int(c["repeat"]))<1:raise ValueError("并行数 1–128，次数和超时为正整数")
            if not demo and c["mode"]=="原目录" and int(c["jobs"])!=1:raise ValueError("原目录模式仅支持串行，请将并行数设为 1")
            if not retry:rows=plan(parse(HOME/"demo.list" if demo else Path(self.path.get())),c)
            for k in ("passed","failed"):re.compile(c[k])
            if not demo and not shutil.which("make"):raise ValueError("未找到 make，请从已配置仿真环境的终端启动")
            out=base/"regression_results"/(("demo_" if demo else "")+datetime.now().strftime("%Y%m%d_%H%M%S_%f"))
            out.mkdir(parents=True)
            c["demo"]=demo
            (out/"config.json").write_text(json.dumps(c,ensure_ascii=False,indent=2),encoding="utf8")
        except Exception as e:messagebox.showerror("无法开始",str(e));return
        self.demo=demo;self.lastbase=base;self.rows=rows;self.out=out;self.busy=True
        self.states={i:("WAIT","","",None) for i in range(1,len(rows)+1)}
        self.filter.set("全部");self.refresh();self.lock()
        self.msg.set(("演示模式   /   2 并行 · 3 秒超时 · 默认规则     " if demo else "执行中    ")+out.name)
        self.stop=threading.Event()
        threading.Thread(target=batch,args=(rows,base,out,c,self.stop,self.events),daemon=True).start()
    def lock(self):
        for a in self.controls:a.config(state="disabled" if self.busy else ("readonly" if isinstance(a,ttk.Combobox) else "normal"))
        self.abort.config(state="normal" if self.busy else "disabled")
    def cancel(self):
        self.stop.set();self.msg.set("正在停止，等待已开始的文件复制和进程清理完成…")
    def close(self):
        if self.busy:
            if messagebox.askyesno("退出","停止回归并在清理完成后退出？"):
                self.closing=True;self.cancel()
        else:self.r.destroy()
    def refresh(self):
        self.tree.delete(*self.tree.get_children())
        for i in self.states:self.row(i)
        self.count()
    def row(self,i):
        s,t,r,_=self.states[i];d=self.rows[i-1]
        show=self.filter.get() in ("全部",s)
        if not show:
            if self.tree.exists(i):self.tree.delete(i)
            return
        v=(i,d.get("UVM_TEST",d.get("TEST")),d.get("SEED","-"),s,t,r)
        if self.tree.exists(i):self.tree.item(i,values=v,tags=(s,))
        else:self.tree.insert("","end",iid=str(i),values=v,tags=(s,))
    def count(self):
        a=[v[0] for v in self.states.values()]
        self.bar.config(maximum=max(1,len(a)),value=len(a)-a.count("RUN")-a.count("WAIT"))
        for s,l in self.stats.items():l.config(text="%s   %d"%(s,len(a) if s=="TOTAL" else a.count(s)))
    def poll(self):
        changed=False
        while not self.events.empty():
            e=self.events.get()
            if e is None:
                self.busy=False;self.lock()
                try:
                    report(self.out,self.rows,self.states)
                    self.msg.set("已完成    /    "+str(self.out))
                except Exception as err:messagebox.showerror("报告写入失败",str(err))
                if getattr(self,"closing",False):self.r.destroy();return
            else:
                self.states[e[0]]=e[1:];self.row(e[0]);changed=True
        if changed:self.count()
        if changed or self.busy:self.tail()
        self.r.after(350,self.poll)
    def selected(self):
        a=self.tree.selection()
        return int(a[0]) if a else None
    def tail(self):
        i=self.selected();text=""
        if i:
            _,_,text,p=self.states[i]
            if p:
                try:
                    with p.open("rb") as f:
                        f.seek(max(0,p.stat().st_size-32768));text=f.read().decode("utf8","replace") or text
                except OSError:pass
        self.log.config(state="normal");self.log.delete("1.0","end");self.log.insert("end",text);self.log.see("end");self.log.config(state="disabled")
    def copy(self):
        i=self.selected()
        if i:
            self.r.clipboard_clear();self.r.clipboard_append("make run "+" ".join(k+"="+v for k,v in self.rows[i-1].items()))
    def openjob(self):
        i=self.selected()
        if i:self.open(self.out/("%05d"%i))
    def open(self,p):
        if p and p.exists():
            try:
                if WIN:os.startfile(p)
                else:subprocess.Popen(["xdg-open",str(p)])
            except OSError:messagebox.showinfo("文件位置",str(p))

if __name__=="__main__":
    root=tk.Tk();App(root);root.mainloop()
