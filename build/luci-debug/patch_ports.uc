'use strict';
import { readfile, writefile } from 'fs';

const f = '/www/luci-static/resources/view/status/include/29_ports.js';
const anchor = 'known_ports.sort(function(a,b){return L.naturalCompare(a.device,b.device);});';
// v2：插入片段带错误上报（window.__portPatchErr），便于从浏览器定位
const ins = "try{['wan0','wlan0'].forEach(function(w){var dup=false;for(var k=0;k<known_ports.length;k++){if(known_ports[k].device===w){dup=true;break}}if(!dup)known_ports.push({role:(w==='wan0')?'wan':'lan',device:w,netdev:network.instantiateDevice(w)})})}catch(e){window.__portPatchErr=(''+e)+(e.stack?' | '+e.stack:'')}";
const marker = "window.__portPatchErr";

let t = readfile(f);
if (index(t, marker) >= 0) {
	print('already patched (v2)\n');
} else if (index(t, anchor) > 0) {
	const n = index(t, anchor);
	writefile(f, substr(t, 1, n - 1) + ins + "\n" + substr(t, n));
	print('patched ok (v2)\n');
} else {
	die('anchor not found\n');
}
