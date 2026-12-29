import sys, time
name=sys.argv[1]
print("DEMO  /  "+name)
time.sleep(0.8)
if name=="demo_timeout": time.sleep(8)
if name=="demo_error": print("UVM_ERROR @ 350 ns RDATA mismatch")
print("UVM_ERROR : 0")
print("UVM_FATAL : 0")
print("TEST PASSED")
