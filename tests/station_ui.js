// Exercise the embedded station UI without a browser, device or network.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const file = path.join(__dirname, "../Herz_Schwarm_BaseStation/Herz_Schwarm_BaseStation.ino");
const html = fs.readFileSync(file, "utf8");
const src = html.split("<script>")[1].split("</script>")[0];
new vm.Script(src);
const elements = {};
const document = {
  getElementById(id) {
    assert(html.includes('id="' + id + '"'), id);
    return elements[id] ||= {
      style: {}, children: [],
      set innerHTML(value) { if (value === "") this.children = []; },
      appendChild(el) { this.children.push(el); }
    };
  },
  createElement() { return {}; }
};
let count = 512, calls = 0, fail = false;
const context = vm.createContext({
  document, AbortController, setTimeout, clearTimeout, wave: false,
  setMqttBadge() {}, rssiClass() {}, rssiFace() {},
  async fetch(url) {
    calls++;
    if (fail) throw Error("offline");
    const pages = Math.max(1, Math.ceil(count / 32));
    const page = Math.min(pages, Number(url.split("=")[1]));
    const peers = Array.from({length: Math.min(32, count - 32*(page-1))},
        (_, i) => ({mac: String(32*(page-1)+i), rssi: -80, fw: "1.10.0", age_ms: 100}));
    return {ok:true, json:async () => ({station:"0.6.0", page, pages, n:count, peers,
      capacity:512, rejected:2, best_rssi:-30, wave:false, ota_default:false})};
  }
});
vm.runInContext(src.slice(src.indexOf("var peerPage="), src.indexOf("async function findBadge")), context);

(async () => {
  await Promise.all([context.load(), context.load()]);
  assert.equal(calls, 1);
  assert.equal(elements.tb.children.length, 32);
  assert.equal(elements.cnt.textContent, 512);
  assert.equal(elements.sig.textContent, "-30 dBm");
  assert.equal(elements.peerLimit.hidden, false);
  assert(elements.prevPage.disabled);
  elements.nextPage.onclick();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(context.peerPage, 2);
  assert(elements.tb.children[0].innerHTML.includes("32"));
  context.peerPage = 16;
  await context.load();
  assert(elements.nextPage.disabled);
  count = 33;
  await context.load();
  assert.equal(context.peerPage, 2);
  assert.equal(elements.tb.children.length, 1);
  assert(elements.peerLimit.hidden);
  fail = true;
  await context.load();
  assert(!context.loadingPeers);
  assert(elements.pulse.textContent.includes("Netz/API"));
  fail = false;
  count = 0;
  await context.load();
  assert(elements.pager.hidden);
  assert.equal(elements.tbl.style.display, "none");
  assert.equal(elements.empty.style.display, "block");
  vm.runInContext(src.slice(src.indexOf("function waveLevel("), src.indexOf("document.getElementById('mqttf').addEventListener")), context);
  const slider = document.getElementById("waveRange");
  slider.setAttribute = () => {};
  const requests = [];
  context.fetch = async url => { requests.push(url); return {ok:true,text:async()=>"ok"}; };
  for(let level=1; level<=5; ++level) {
    slider.value = String(level);
    context.waveLevel(slider);
    assert(elements.waveLabel.textContent);
    await context.doEffect(4);
    assert.equal(requests.pop(), "/api/effect?m=4&range="+level);
  }
  await context.doEffect(10);
  assert.equal(requests.pop(), "/api/effect?m=10");
  console.log("Station UI: pagination, overload, polling and recovery passed.");
})().catch(err => {console.error(err); process.exitCode = 1;});
