import {parse, merge, inventory, timestamp, csv, flash} from './ledger.mjs';
const $ = id => document.getElementById(id);
const key='herz-schwarm/flash-log/1';
const buttons = [...document.querySelectorAll('[data-role]')];
let rows=[], linked, busy=false;
function draw() {
  const devices=inventory(rows);
  $('summary').textContent=devices.length+' Geräte · '+rows.length+' Protokolleinträge';
  $('devices').replaceChildren();
  for (const d of devices) {
    const tr=$('devices').insertRow();
    const role=d.port.startsWith('WebSerial/Bridge')?'Bridge':'Badge';
    for (const value of [d.mac,role,d.fw || '–',d.time,d.result==='ok'?'OK':'Fehler']) {
      tr.insertCell().textContent=value;
    }
  }
  $('export').disabled=!rows.length;
}
function save(extra) {
  rows=merge(rows,extra);
  draw();
  try {localStorage.setItem(key,csv(rows));}
  catch {$('note').textContent='Speicher gesperrt oder voll. CSV vor dem Schließen herunterladen.';}
}
try {if(localStorage.getItem(key)) rows=parse(localStorage.getItem(key));}
catch {$('note').textContent='Lokales Protokoll nicht lesbar.';}
draw();
$('export').onclick=()=>{
  const a=document.createElement('a');
  a.download='firmware_update_log.csv';
  a.href=URL.createObjectURL(new Blob([csv(rows)],{type:'text/csv;charset=utf-8'}));
  a.click();setTimeout(()=>URL.revokeObjectURL(a.href),5000);
};
$('import').onchange=async e=>{
  const file=e.target.files[0];if(!file)return;
  try {save(parse(await file.text()));}
  catch(err){$('note').textContent=err.message;}
  e.target.value='';
};
$('link').hidden=!window.showOpenFilePicker;
$('link').onclick=async()=>{
  try {
    if(linked) {linked=null;}
    else {
      const [handle]=await showOpenFilePicker({types:[{description:'Firmware-Log',accept:{'text/csv':['.csv']}}]});
      const history=parse(await (await handle.getFile()).text());
      if(await handle.requestPermission({mode:'readwrite'})!=='granted') throw Error('Kein Schreibzugriff');
      linked=handle; save(history);
    }
    $('link').textContent=linked?'CSV trennen':'CSV verbinden';
    $('note').textContent=linked?'Neue Versuche werden zusätzlich an '+linked.name+' angehängt.':'CSV getrennt.';
  } catch(e){if(e.name!=='AbortError')$('note').textContent=e.message;}
};
async function record(row) {
  save([row]);
  if(!linked)return;
  let writer;
  try {
    writer=await linked.createWritable({keepExistingData:true,mode:'exclusive'});
    const file=await linked.getFile();
    const text=await file.text();
    parse(text);
    await writer.seek(file.size);
    await writer.write((text.endsWith('\n')?'':'\n')+row.join(';')+'\n');
    await writer.close();
  } catch {
    if(writer)await writer.abort().catch(()=>{});
    $('note').textContent='Datei nicht aktualisiert. Bitte Browser-Protokoll als CSV herunterladen.';
  }
}
async function fetchOK(path,options={}) {
  const r=await fetch(path,{cache:'no-store',...options});
  if(!r.ok)throw Error('Download fehlgeschlagen: '+path);
  return r;
}
async function images(role) {
  const manifest=await (await fetchOK(role+'.json')).json();
  const build=manifest.builds[0];
  const sums=await (await fetchOK('SHA256SUMS')).text();
  if(build.chipFamily!=='ESP32-S3'||build.parts.length!==4)throw Error('Falsches Manifest');
  const files=await Promise.all(build.parts.map(async ({path,offset},i)=>{
    if(path!==role+'-'+['bootloader','partitions','boot_app0','app'][i]+'.bin' ||
        offset!==[0,32768,57344,65536][i])throw Error('Flash-Adresse ungültig');
    const bytes=new Uint8Array(await (await fetchOK(path)).arrayBuffer());
    const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),x=>x.toString(16).padStart(2,'0')).join('');
    if(!sums.split(/\r?\n/).includes(hash+'  '+path))throw Error('SHA-256 stimmt nicht: '+path);
    let data='';
    for(let n=0;n<bytes.length;n+=8192)data+=String.fromCharCode(...bytes.subarray(n,n+8192));
    return {address:offset,data};
  }));
  return {fw:manifest.version,files};
}
const status=$('msg');
async function run(role,lib) {
  if(busy)return;
  busy=true;
  for(const b of [...buttons,$('link')])b.disabled=true;
  let transport,loader;
  try {
    const port=await navigator.serial.requestPort();
    status.textContent='Firmware wird geprüft …';
    const {fw,files}=await images(role);
    transport=new lib.Transport(port);
    loader=new lib.ESPLoader({transport,baudrate:460800,terminal:{clean(){},write(){},writeLine(){}}});
    const label=role==='badge'?'Badge':'Bridge';
    status.textContent='ESP32-S3 und MAC werden gelesen …';
    status.textContent=await flash(loader,files,{
      confirm:mac=>window.confirm(label+' '+fw+' auf '+mac+' schreiben?\n'+
        (role==='badge'?'Nur Waveshare Matrix. WLAN-OTA wird entfernt.':'Nur USB-Bridge. Keine Ethernet-Basisstation.')+
        '\nEinstellungen können verloren gehen.'),
      md5:image=>window.SparkMD5.hashBinary(image),
      progress:(i,n,total)=>{status.textContent=label+' · Teil '+(i+1)+'/4 · '+Math.floor(100*n/total)+' %';},
      record:(mac,result)=>record([timestamp(),fw,'WebSerial/'+label,result,mac])
    });
  } catch(e){status.textContent=e.name==='NotFoundError'?'Keine Auswahl':'Abbruch · '+e.message;}
  finally {
    if(loader?.chip)try{await loader.after();}catch{status.textContent+=' · RESET drücken';}
    if(transport)try{await transport.disconnect();}catch{status.textContent+=' · USB neu verbinden';}
    busy=false;
    for(const b of [...buttons,$('link')])b.disabled=false;
  }
}
if(!isSecureContext||!navigator.serial) status.textContent='USB benötigt Chrome oder Edge auf einem Computer über HTTPS.';
else try {
  const module=await fetchOK('https://unpkg.com/esptool-js@0.5.7/bundle.js',
    {integrity:'sha256-orxby7OBHkh4HeFl8iZ/nJxR5j+sfohmdldF6KGXzsA='});
  const url=URL.createObjectURL(new Blob([await module.arrayBuffer()],{type:'text/javascript'}));
  const lib=await import(url);
  URL.revokeObjectURL(url);
  if(!window.SparkMD5?.hashBinary)throw Error('MD5 fehlt');
  for(const btn of buttons){btn.disabled=false;btn.onclick=()=>run(btn.dataset.role,lib);}
  status.textContent=$('tag').textContent.includes('-rc.')?'Vorabversion · Für den Testbetrieb vorgesehen.':'USB bereit';
} catch {status.textContent='USB-Modul fehlt. Verbindung prüfen und Seite neu laden.';}
