import json, urllib.request, zlib, struct, base64, time
U = "http://127.0.0.1:8080/v1/chat/completions"
def post(p, t=300):
    r = urllib.request.Request(U, json.dumps(p).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(r, timeout=t) as f: return json.load(f)
def png4():  # 256x256: red TL, green TR, blue BL, yellow BR
    C = {(0,0):(255,0,0),(0,1):(0,255,0),(1,0):(0,0,255),(1,1):(255,255,0)}
    raw = b"".join(b"\0" + b"".join(bytes(C[(y//128, x//128)]) for x in range(256)) for y in range(256))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")
res = {}
m = post({"messages":[{"role":"user","content":"¿Cuál es la capital de Francia? Responde en una palabra."}],"max_tokens":2048})["choices"][0]
res["chat"] = {"content": m["message"]["content"], "reasoning_len": len(m["message"].get("reasoning_content") or ""), "finish": m["finish_reason"]}
res["chat_ok"] = "par" in m["message"]["content"].lower() and res["chat"]["reasoning_len"] > 0 and "<think>" not in m["message"]["content"]
tools = [{"type":"function","function":{"name":"get_weather","description":"Get weather for a city","parameters":{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]}}}]
msgs = [{"role":"user","content":"What's the weather in Madrid? Use the tool."}]
m = post({"messages":msgs,"tools":tools,"max_tokens":2048})["choices"][0]
tc = m["message"].get("tool_calls") or []
ok1 = bool(tc) and tc[0]["function"]["name"] == "get_weather" and "madrid" in tc[0]["function"]["arguments"].lower()
if tc:
    msgs += [m["message"], {"role":"tool","tool_call_id":tc[0]["id"],"content":json.dumps({"temp_c":21,"sky":"sunny"})}]
    m2 = post({"messages":msgs,"tools":tools,"max_tokens":2048})["choices"][0]
    res["tool_final"] = m2["message"]["content"]
    ok2 = "21" in (m2["message"]["content"] or "")
else: ok2 = False
res["tools_ok"] = ok1 and ok2
img = "data:image/png;base64," + base64.b64encode(png4()).decode()
t = time.time()
m = post({"messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":img}},{"type":"text","text":"This image has four colored quadrants. Answer exactly in the form: top-left=<color>, top-right=<color>, bottom-left=<color>, bottom-right=<color>."}]}],"max_tokens":3000,"chat_template_kwargs":{"enable_thinking":False}})["choices"][0]
v = m["message"]["content"].lower().replace(" ", "")
res["vision"] = m["message"]["content"]; res["vision_s"] = round(time.time()-t, 2)
res["vision_ok"] = all(s in v for s in ["top-left=red","top-right=green","bottom-left=blue","bottom-right=yellow"])
print(json.dumps(res, ensure_ascii=False, indent=1))
