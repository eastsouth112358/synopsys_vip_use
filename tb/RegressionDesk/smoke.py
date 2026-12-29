import desk as d
r=d.tk.Tk()
r.withdraw()
a=d.App(r)
a.start(demo=True)
def end():
    if a.busy:r.after(200,end);return
    print(a.states)
    assert [v[0] for v in a.states.values()]==['PASS','FAIL','PASS','TIMEOUT']
    assert len(d.parse(a.out/'failed.list'))==2
    r.destroy()
r.after(100,end)
r.after(14000,r.destroy)
r.mainloop()
