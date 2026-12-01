// SVG 원본을 1024px PNG 4장으로 굽는다: node render.js
const {chromium}=require('playwright');const fs=require('fs');const path=require('path');
(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:1024,height:1024}});
for(const n of ['teacher','student']){const svg=fs.readFileSync(path.join(__dirname,n+'.svg'),'utf8');
 for(const [k,s] of [['round',svg],['bleed',svg.replace('rx="228"','rx="0"')]]){
  await p.setContent(`<body style="margin:0;background:transparent">${s.replace('<svg ','<svg width="1024" height="1024" ')}</body>`);
  await p.screenshot({path:path.join(__dirname,`${n}_${k}.png`),omitBackground:true});}}
await b.close()})();
