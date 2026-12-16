export const header = 'timestamp;firmware;port;result;mac';
export function normalize(mac) {
  const value = mac.trim().replaceAll('-', ':').toUpperCase();
  if (!/^(?:[0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(value)) throw Error('MAC ungültig');
  return value;
}

export function parse(text) {
  const [first, ...lines] = text.replace(/^\uFEFF/,'').split(/\r?\n/);
  if (first !== header) throw Error('Bitte firmware_update_log.csv auswählen');
  return lines.filter(Boolean).map(line => {
    const fields = line.split(';');
    const [time,fw,port,result,mac] = fields;
    if (fields.length !== 5 || !Number.isFinite(Date.parse(time)) ||
        !['ok','upload_failed','ok_mac_unread'].includes(result) ||
        fields.some(field => /^[\s]*[=+@-]|[\r\n\t]/.test(field)) ||
        !fw || !port || (result === 'ok' && !mac)) throw Error('Ungültiger CSV-Eintrag');
    return [time,fw,port,result,mac ? normalize(mac) : ''];
  });
}

export function merge(...lists) {
  return [...new Map(lists.flat().map(row => [row.join(';'), row])).values()]
    .sort((a,b) => Date.parse(a[0])-Date.parse(b[0]));
}

export function inventory(rows) {
  const devices = new Map();
  for (const [time,fw,port,result,mac] of rows) {
    if (!mac) continue;
    const old = devices.get(mac);
    devices.set(mac, {mac,time,result,fw:result==='ok'?fw:old?.fw,
      port:result==='ok'?port:(old?.port || port)});
  }
  return [...devices.values()].sort((a,b)=>Date.parse(b.time)-Date.parse(a.time));
}

export function csv(rows) {
  return [header,...rows.map(row=>row.join(';')),''].join('\n');
}

export function timestamp(now = new Date()) {
  const offset = -now.getTimezoneOffset();
  const local = new Date(+now + offset*60000).toISOString().slice(0,19).replace('T',' ');
  const pad = n=>String(n).padStart(2,'0');
  return local+' '+(offset<0?'-':'+')+pad(Math.floor(Math.abs(offset)/60))+pad(Math.abs(offset)%60);
}

export async function flash(loader, files, options) {
  await loader.main();
  if (loader.chip.CHIP_NAME !== 'ESP32-S3') throw Error('Abbruch: kein ESP32-S3');
  const mac = normalize(await loader.chip.readMac(loader));
  if (!options.confirm(mac)) return 'Abgebrochen';
  let result = 'upload_failed';
  try {
    await loader.writeFlash({fileArray:files,flashSize:'keep',flashMode:'keep',flashFreq:'keep',
      eraseAll:false,compress:true,calculateMD5Hash:options.md5,reportProgress:options.progress});
    result = 'ok';
  } finally {
    await options.record(mac,result);
  }
  return mac+' · Firmware geschrieben und geprüft';
}
