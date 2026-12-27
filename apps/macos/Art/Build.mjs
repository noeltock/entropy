// Scatter IR1 is the archived contour master. Treat stepped body + two detached pixels
// as three separate light sources. The hand-tuned 24pt UI grid appears in App.swift.
import {createRequire} from 'node:module'
import fs from 'node:fs'
import {execFileSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
const sharp=createRequire(import.meta.url)('sharp')
const original=fs.readFileSync('IR1.svg','utf8')
const [head,rest]=original.split('<g clip-path="url(#tile)">')
const bits=[...head.split('<clipPath id="bits">')[1].split('</clipPath>')[0].matchAll(/<path d="([^"]+)"/g)].map(m=>m[1])
assert.equal(bits.length,3)
const transform=head.match(/transform="(translate\(52[^"]+)"/)[1]
const rim=rest.slice(rest.lastIndexOf('<path d=',rest.lastIndexOf('<g transform="translate(3 3)')))
const gradient=(id,colors,x=0,y=0,x2=1,y2=1)=>'<linearGradient id="'+id+'" x1="'+x+'" y1="'+y+'" x2="'+x2+'" y2="'+y2+'">'+colors.map((color,i)=>'<stop offset="'+i/(colors.length-1)+'" stop-color="#'+color+'"/>').join('')+'</linearGradient>'
const defs=gradient('arc',['FF956B','FF354D','FF306D','F166D8','9872FF'],0,.17,.99,.85)+
gradient('lit',['FFE3AC','FF9C81','FF577D','E784EB','AB8BFF'],0,.17,.99,.85)+
gradient('core',['FFF8DB','FFF3E9','FFADCC','FFF1FF','EDE5FF'],0,.17,.99,.85)+
gradient('sun',['FFF8D6','FFD078','FF805B'],.55,0,.4,1)+
gradient('ice',['8DFFE0','47E0C3','63B8FF'],.1,.1,.9,1)+
gradient('glass',['301924','231220','19152D'])
const plate=head.replace('</defs>',defs+'</defs>').replace('251D2A','251F2E')
const path=(i,f='none',s='none',w=0,blur=0,a=1)=>{
 const p='<g transform="'+transform+'"><path d="'+bits[i]+'" fill="'+f+'" stroke="'+s+'" stroke-width="'+w+'" stroke-linejoin="round"/></g>'
 return blur?'<g filter="url(#b'+blur+')" opacity="'+a+'">'+p+'</g>':p
}
function make(n){
 const small=n<=64, w=n===16?10.5:n===32?7:4.9
 const arc='url(#arc)',hot='url(#lit)',ice='url(#ice)',sun='url(#sun)'
 let fx=path(0,'url(#glass)')
 if(small){
  fx+=path(0,'none',hot,w)+path(1,sun,'#FFD078',1.2)+path(2,ice,'#63DCCF',1.2)
 }else{
  fx+=path(0,'none',arc,10,32,.6)+path(0,'none',arc,8,16,.89)+path(0,'none',arc,5,5,.94)
  fx+=path(0,'none',arc,3.9)+path(0,'none',hot,2.55)+path(0,'none','url(#core)',.9)
  fx+=path(1,'#FF8E3D','none',0,22,.78)+path(1,'#FFB556','none',0,5,.65)+path(1,sun,'#FFF1CE',.6)
  fx+=path(2,'#101F2E')+path(2,'none','#41BFE3',7,16,.68)+path(2,'none','#38E6DB',5,5,.9)
  fx+=path(2,'none',ice,3.45)+path(2,'none','#CBFFF6',.92)
 }
 return plate+'<g clip-path="url(#tile)">'+fx+'</g>'+rim
}
fs.mkdirSync('Entropy.iconset',{recursive:true})
for(const n of [16,32,64,1024]){
 const file='Neon'+(n===1024?'':'-'+n)+'.svg'
 fs.writeFileSync(file,make(n))
 const svg=fs.readFileSync(file,'utf8')
 for(const d of bits)assert(svg.includes('d="'+d+'"'))
}
for(const size of [16,32,128,256,512])for(const scale of [1,2]){
 const n=size*scale
 const dest='Entropy.iconset/icon_'+size+'x'+size+(scale===2?'@2x':'')+'.png'
 const file='Neon'+(n<=64?'-'+n:'')+'.svg'
 await sharp(file,{density:144}).resize(n,n).png().toFile(dest)
}
fs.copyFileSync('Entropy.iconset/icon_512x512@2x.png','Neon.png')
execFileSync('/usr/bin/iconutil',['-c','icns','Entropy.iconset','-o','Entropy.icns'])
