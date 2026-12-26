/* ---------- shared state ---------- */
const $=s=>document.querySelector(s), RM=matchMedia('(prefers-reduced-motion:reduce)').matches;
const S={t:0,dir:0,place:'bike',level:2,preview:null,hold:0,e:0,ePinch:null,ride:false,sound:false,scan:null,peakV:0,yaw:0,pitch:0,vy:0,vp:0,tx:new Spring(0,60,13),ty:new Spring(0,60,13),wheel:0,wv:0,tick:0,series:'A',scrub:null,play:true};
let W=402,H=720,R=2;
const PLACES=[['bike','Whole bike'],['rides','Rides'],['wheelie','Wheelie'],['battery','Battery'],['controller','Controller'],['power','Power']];
/* readings: replayed from the real recording, one about every 1.2 s, with a real gap at the join */
const hist=[];let recI=0,recT=0;const REC_LEN=REC[REC.length-1][0]+4.6;
const smp=r=>({mph:r[1],V:r[2],A:r[3]});
function prime(at){hist.length=0;S.t=at;for(let lap=-1;lap<1;lap++)for(const r of REC){const t=r[0]+lap*REC_LEN;if(t<=at)hist.push({t,...smp(r)})}recI=REC.findIndex(r=>r[0]>at);recT=0;while(hist[0].t<at-90)hist.shift()}
function feed(){for(;;){if(recI>=REC.length){recI=0;recT+=REC_LEN}const t=REC[recI][0]+recT;if(t>S.t)break;hist.push({t,...smp(REC[recI])});recI++;tock('point')}while(hist.length&&hist[0].t<S.t-90)hist.shift()}
const LAG=1.3, val=h=>S.series==='A'?h.A:S.series==='V'?h.V:h.A*h.V;
const SER={A:{n:'Battery amps',u:'A',max:58,d:1,line:50},W:{n:'Battery watts',u:'W',max:2800,d:0},V:{n:'Battery volts',u:'V',max:56,min:44,d:1}};
/* value at a time, gliding between two real points; null inside a gap of 3 s or more */
function at(t){for(let i=hist.length-1;i>0;i--){const b=hist[i],a=hist[i-1];if(t>=a.t&&t<=b.t){if(b.t-a.t>=3)return null;const k=(t-a.t)/(b.t-a.t),q=k*k*(3-2*k);return{A:mix(a.A,b.A,q),V:mix(a.V,b.V,q),mph:mix(a.mph,b.mph,q)}}}const l=hist[hist.length-1];return l&&t>l.t&&S.t-l.t<3?l:null}
/* the big number only ever shows a real reading; the line glides between them */
let shown=null;let now=null,seen={A:0,V:52.4,mph:0};
const win=()=>{const e=S.t-LAG;return hist.filter(h=>h.t>=e-60&&h.t<=e)};
const peak=()=>win().reduce((m,h)=>!m||val(h)>val(m)?h:m,null);
const fmtV=(v,s=S.series)=>v==null?null:s==='A'&&v<.3?'<':v.toFixed(SER[s].d);

/* ---------- sound ---------- */
let AC=null,lastT=0;
function tone(f,d,g=.05,type='sine',f2=f,noise=0){if(!S.sound||S.ride||!AC)return;const t=AC.currentTime,v=AC.createGain();v.gain.setValueAtTime(g,t);v.gain.exponentialRampToValueAtTime(.0001,t+d);v.connect(AC.destination);const o=AC.createOscillator();o.type=type;o.frequency.setValueAtTime(f,t);o.frequency.exponentialRampToValueAtTime(Math.max(20,f2),t+d);o.connect(v);o.start(t);o.stop(t+d);if(noise){const n=AC.createBufferSource(),b=AC.createBuffer(1,AC.sampleRate*d,AC.sampleRate),c=b.getChannelData(0);for(let i=0;i<c.length;i++)c[i]=(Math.random()*2-1)*(1-i/c.length)**3;n.buffer=b;const q=AC.createBiquadFilter();q.type='bandpass';q.frequency.value=noise;q.Q.value=1.2;n.connect(q);q.connect(v);n.start(t)}}
function tock(k){const n=performance.now();if(k==='spoke'){if(n-lastT<14)return;lastT=n;tone(2100,.018,.03,'square',900,3200)}else if(k==='detent')tone(320,.05,.07,'triangle',120,2400);else if(k==='lock'){tone(95,.22,.16,'sine',48,700);tone(1500,.05,.02,'square',700)}else if(k==='apart')tone(140,.4,.06,'sawtooth',420,1800);else if(k==='together')tone(420,.25,.07,'sawtooth',90,900);else if(k==='scan')tone(120,1.3,.03,'sawtooth',900,2600);else if(k==='scrub')tone(900,.02,.04,'square',700)}

/* ---------- camera ---------- */
const cam={x:new Spring(0,90,19),y:new Spring(0,90,19),z:new Spring(0,90,19),yaw:new Spring(0,90,19),pit:new Spring(0,90,19),span:new Spring(2,90,19),roll:new Spring(0,90,19),fov:new Spring(.4,90,19),sx:new Spring(0,90,19),sy:new Spring(0,90,19)};
const eIn=[],G=17;for(let i=0;i<G;i++)eIn.push(new Spring(0,[120,150,95,170,200,140,210,180,80,80,110,130,160,120,190,175][i]||150,[17,18,15,20,22,18,22,20,14,14,16,17,19,17,21,20][i]||18));
const PIV=[];PIV[P.rear]=PIV[P.hub]=PIV[P.planet]=RA;PIV[P.front]=FA;PIV[P.crank]=BB;
const rot=[];const inv=new Float32Array(16);
let VP=null,eye=[0,0,1],persp=1;
function placeCam(p,snap){for(const k in p)if(cam[k]){if(snap)cam[k].set(p[k]);else cam[k].t=p[k]}}
function buildCam(dt){for(const k in cam)cam[k].step(dt);const f=cam.fov.v,asp=W/H,th=Math.tan(f/2),dist=cam.span.v/(2*th);
  const ya=cam.yaw.v+S.yaw+S.tx.v*.16,pa=clamp(cam.pit.v+S.pitch+S.ty.v*.12,-1.35,1.45),t=[cam.x.v,cam.y.v,cam.z.v];
  const fw=[-Math.sin(ya)*Math.cos(pa),Math.sin(pa),Math.cos(ya)*Math.cos(pa)];eye=add(t,mul(fw,dist));let r=norm(cross([0,1,0],fw)),u=cross(fw,r);const c=Math.cos(cam.roll.v),s=Math.sin(cam.roll.v);[r,u]=[add(mul(r,c),mul(u,s)),add(mul(u,c),mul(r,-s))];
  const V=new Float32Array([r[0],u[0],fw[0],0,r[1],u[1],fw[1],0,r[2],u[2],fw[2],0,-dot(r,eye),-dot(u,eye),-dot(fw,eye),1]);
  const n=Math.max(.03,dist*.05),F=dist+14,pr=new Float32Array(16);pr[0]=1/th;pr[5]=asp/th;pr[8]=-cam.sx.v*2/W;pr[9]=cam.sy.v*2/H;pr[10]=-(F+n)/(F-n);pr[11]=-1;pr[14]=-2*F*n/(F-n);VP=mmul(pr,V);S.right=r;S.up=u;persp=W/cam.span.v;return fw}
const proj=p=>{const q=xf(VP,p);return[(q[0]/q[3]*.5+.5)*W,(.5-q[1]/q[3]*.5)*H,q[3]]};
const partAt=(p,i)=>{const e=eIn[i].v,o=D().out[i]||[0,0,0];return add(p,mul(o,e))};

/* ---------- renderer ---------- */
let gl,g2,cx;
function mats(dt){const E=S.ePinch??S.e;for(let i=0;i<G;i++){const d=D().order[i]||0;eIn[i].t=clamp(E*1.45-d*.45,0,1);eIn[i].step(dt)}
  rot[P.rear]=rot[P.hub]=S.wheel;rot[P.planet]=S.wheel*.4;rot[P.front]=S.front||0;rot[P.crank]=0;
  for(let i=0;i<G;i++){const a=rot[i]||0,c=Math.cos(a),s=Math.sin(a),p=PIV[i]||[0,0,0],o=i<16&&D().out[i]||[0,0,0],e=eIn[i].v,m=gl.M,k=i*16;m[k]=c;m[k+1]=s;m[k+2]=0;m[k+3]=0;m[k+4]=-s;m[k+5]=c;m[k+6]=0;m[k+7]=0;m[k+8]=0;m[k+9]=0;m[k+10]=1;m[k+11]=0;m[k+12]=p[0]-c*p[0]+s*p[1]+o[0]*e;m[k+13]=p[1]-s*p[0]-c*p[1]+o[1]*e;m[k+14]=o[2]*e;m[k+15]=1}
  gl.dim.fill(1);const f=D().focus&&D().focus(S.place);if(f)for(let i=0;i<16;i++)gl.dim[i]=f.includes(i)?1:D().dimTo;for(let i=0;i<16;i++)dimS[i]=mix(dimS[i],gl.dim[i],Math.min(1,dt*7)),gl.dim[i]=dimS[i]}
const dimS=new Array(16).fill(1);
function outlines(col){const m=gl.M,o=[0,0,0];for(const s of B.sweeps){if(!s.l)continue;const k=s.p*16,c=m[k],n=m[k+1],tx=m[k+12],ty=m[k+13],tz=m[k+14],ex=eye[0]-tx,ey=eye[1]-ty,L=[c*ex+n*ey,-n*ex+c*ey,eye[2]-tz],N=s.pts.length;let pa=null,pb=null,fa,fb;
  for(let i=0;i<=(s.closed?N:N-1);i++){const q=i%N,p=s.pts[q],a=s.pts[s.closed?(q-1+N)%N:Math.max(0,q-1)],b=s.pts[s.closed?(q+1)%N:Math.min(N-1,q+1)],t=sub(b,a),v=sub(L,p),d=cross(t,v),l=Math.hypot(d[0],d[1],d[2])||1,r=(typeof s.r==='function'?s.r(q/(N-1)):s.r)/l,A=[p[0]+d[0]*r,p[1]+d[1]*r,p[2]+d[2]*r],Bq=[p[0]-d[0]*r,p[1]-d[1]*r,p[2]-d[2]*r];
    if(pa){gl.put(pa,A,s.p,s.w,s.l,s.k,col);gl.put(pb,Bq,s.p,s.w,s.l,s.k,col)}pa=A;pb=Bq}}}
function wire(col,w){const n=WIRE.length-1,sp=S.flow,li=D().accent();const I=clamp(w/2400,0,1);for(let i=0;i<n;i++){const f=q=>{const k=(q/n*3-sp)%1,z=k<0?k+1:k;return .10+.25*I+(.25+1.5*I)*Math.exp(-((z-.5)**2)*(70-40*I))};gl.put(i<16?partAt(WIRE[i],0):WIRE[i],WIRE[i+1],16,1.2+I*1.6,1,2,li,1,f(i),f(i+1))}}
const sparks=[];
function spark(dt){const hot=lv()===4&&!S.ride&&!RM&&!S.scan&&(S.place==='bike'||S.place==='power');if(hot)for(let i=0;i<(Math.random()<.55?2:0);i++){const a=Math.random()*TAU,s=.5+Math.random()*1.5;sparks.push({p:[Math.cos(a)*.088,.318+Math.sin(a)*.088,(Math.random()-.5)*.14],v:[-Math.sin(a)*s+Math.cos(a)*.4,Math.cos(a)*s+Math.sin(a)*.4,(Math.random()-.5)*1.4],l:.25+Math.random()*.45})}
  for(let i=sparks.length-1;i>=0;i--){const k=sparks[i];k.l-=dt;if(k.l<=0){sparks.splice(i,1);continue}k.v[1]-=3.4*dt;const q=add(k.p,mul(k.v,dt));if(q[1]<.003){q[1]=.003;k.v[1]*=-.4}gl.put(k.p,add(q,mul(k.v,.018)),16,1.1,1,2,[1,.86,.62],Math.min(1,k.l*4),.1,1);k.p=q}}
const lv=()=>S.preview!=null?Math.round(S.preview):S.level;
const ringA=[new Spring(0,90,9),new Spring(0,130,11),new Spring(0,70,8)];
function motorRings(col,al,wf=1){const L=lv();[[.128,24,.30],[.152,60,.62],[.176,5,.86]].forEach(([r,n,f],i)=>{const s=ringA[i],a0=s.v;for(const z of[-.02,.02]){let p=null;for(let j=0;j<=64;j++){const a=a0+j/64*TAU*f,q=[Math.cos(a)*r,.318+Math.sin(a)*r,z];if(p)gl.put(p,q,16,1.1*wf,1,2,col,al*(z<0?.45:1));p=q}}
  for(let j=0;j<n*f;j++){const a=a0+j/n*TAU,c=Math.cos(a),q=Math.sin(a),d=i===2?.017:.007;gl.put([c*r,.318+q*r,.02],[c*(r-d),.318+q*(r-d),.02],16,(i===2?2:.8)*wf,1,2,col,al)}});for(let i=0;i<=L;i++){}}
function draw(dt,fwd){const g=gl.g,d=D(),st=d.style;g.viewport(0,0,gl.cv.width,gl.cv.height);g.clearColor(...st.bg,1);g.clear(g.COLOR_BUFFER_BIT|g.DEPTH_BUFFER_BIT);
  const sc=S.scan?S.scan.pos:99,su=[st.axis||0,sc,st.sign||1,st.fall||60],cut=d.cut?d.cut():[0,0,0],common=u=>{g.uniformMatrix4fv(u.VP,false,VP);g.uniformMatrix4fv(u.M,false,gl.M);g.uniform4f(u.scan,...su);g.uniform3f(u.cut,...cut);if(u.scanCol)g.uniform3f(u.scanCol,...st.scanCol)};
  if(d.tex)d.tex(g);
  if(st.solid){g.enable(g.DEPTH_TEST);g.depthMask(true);g.disable(g.BLEND);g.enable(g.POLYGON_OFFSET_FILL);g.polygonOffset(1,2);const q=gl.mesh;g.useProgram(q.p);common(q.u);g.uniform3f(q.u.eye,...eye);g.uniform3f(q.u.L1,...norm(add(add(mul(S.up,1),mul(S.right,-.5+S.tx.v*.9)),mul(fwd,.75))));g.uniform3f(q.u.hot,...d.accent());g.uniform3f(q.u.face,...(st.face||[0,0,0]));g.uniform1f(q.u.metal,st.metal?1:0);g.uniform1f(q.u.heat,st.metal?S.heat.v:0);g.uniform1f(q.u.reveal,S.scan?S.scan.rev:1);g.bindVertexArray(gl.mV);g.drawArrays(g.TRIANGLES,0,gl.nT);g.disable(g.POLYGON_OFFSET_FILL)}
  /* moving lines */
  gl.nD=0;outlines([1,1,1]);const nOut=gl.nD;const back=d.under?(d.under(),gl.nD):nOut;if(!S.scan&&!(S.place==='rides'&&S.dir===0))wire(null,now?now.A*now.V:0);spark(dt);if(d.over)d.over();
  g.bindBuffer(g.ARRAY_BUFFER,gl.dB);g.bufferSubData(g.ARRAY_BUFFER,0,gl.dyn,0,gl.nD*16);
  g.enable(g.BLEND);g.blendFunc(g.ONE,st.add?g.ONE:g.ONE_MINUS_SRC_ALPHA);g.depthMask(false);if(st.solid)g.enable(g.DEPTH_TEST);else g.disable(g.DEPTH_TEST);
  const q=gl.line;g.useProgram(q.p);common(q.u);g.uniform2f(q.u.res,gl.cv.width,gl.cv.height);g.uniform1f(q.u.px,R*(st.thick||1));g.uniform1f(q.u.glow,st.glow||0);g.uniform1f(q.u.haze,S.haze.v);g.uniform1f(q.u.time,performance.now()/1000%600);g.uniform1f(q.u.bias,.0006);g.uniform1f(q.u.add,st.add?1:0);g.uniform1fv(q.u.dim,gl.dim);
  const lc=d.lineCol();g.uniform3f(q.u.tint,...lc);g.uniform3f(q.u.tint2,...(d.inCol?d.inCol():lc));
  g.bindVertexArray(gl.sV);g.drawArraysInstanced(g.TRIANGLE_STRIP,0,4,gl.nS);
  const dyn=(a,b)=>{if(b<=a)return;g.bindVertexArray(gl.dV);g.bindBuffer(g.ARRAY_BUFFER,gl.dB);[[1,3,0],[2,3,12],[3,4,24],[4,4,40],[5,2,56]].forEach(([l,c,o])=>g.vertexAttribPointer(l,c,g.FLOAT,false,64,a*64+o));g.drawArraysInstanced(g.TRIANGLE_STRIP,0,4,b-a)};
  dyn(0,nOut);g.uniform3f(q.u.tint,1,1,1);g.uniform3f(q.u.tint2,1,1,1);g.uniform4f(q.u.scan,0,99,1,60);g.uniform3f(q.u.cut,0,0,0);dyn(nOut,back);g.disable(g.DEPTH_TEST);dyn(back,gl.nD);g.depthMask(true)}

/* ---------- 2D helpers ---------- */
const T=(s,x,y,f,c,al='left',b='alphabetic')=>{cx.font=f;cx.fillStyle=c;cx.textAlign=al;cx.textBaseline=b;cx.fillText(s,x,y)};
const ln=(x0,y0,x1,y1,c,w=1)=>{cx.strokeStyle=c;cx.lineWidth=w;cx.beginPath();cx.moveTo(x0,y0);cx.lineTo(x1,y1);cx.stroke()};
/* a counter: each wheel lands a little after the one before it */
class Counter{constructor(){this.w=[]}
  draw(c,str,x,y,font,size,col,al='left',dt=.016){c.font=font;c.textBaseline='alphabetic';c.textAlign='center';const dw=c.measureText('0').width,cw=[...str].map(q=>/\d/.test(q)?dw:c.measureText(q).width*1.02),tot=cw.reduce((a,b)=>a+b,0);let px=al==='left'?x:al==='right'?x-tot:x-tot/2;const n=str.length;
    [...str].forEach((q,i)=>{const id=n-i;if(/\d/.test(q)){let s=this.w[id];if(!s)s=this.w[id]=new Spring(+q,210-id*22,20);let t=+q;while(t-s.t>5)t-=10;while(s.t-t>5)t+=10;s.t=t;RM?s.set(t):s.step(dt);const b=Math.floor(s.v),f=s.v-b;c.save();c.beginPath();c.rect(px-dw*.1,y-size*.80,dw*1.2,size*.90);c.clip();c.fillStyle=col;for(const k of[0,1]){const d=(((b+k)%10)+10)%10;if(k===0&&f>.985||k===1&&f<.015)continue;c.fillText(d,px+dw/2,y+(k-f)*size*.92)}c.restore()}else{c.fillStyle=col;c.fillText(q,px+cw[i]/2,y)}px+=cw[i]});return tot}}
const info={rides:{big:'31.0',u:'mph',cap:'Top speed, last ride',rows:[['Distance','0.75 mi'],['Time','2 min'],['Battery used','99 to 96 %']]},
 controller:{big:'346',u:'',cap:'Controller version',rows:[['Variant','230'],['Display build','221122'],['Firmware page','stage 3']]}};
function facts(){const v=shown||seen;if(S.place==='battery')return{big:'96',u:'%',cap:'Battery',rows:[['Volts',v.V.toFixed(1)+' V'],['Battery amps',v.A<.3?'under 0.3 A':v.A.toFixed(1)+' A'],['Watts',Math.round(v.A*v.V)+' W']]};return info[S.place]||null}

/* ---------- actions ---------- */
function go(p){if(p===S.place&&p!=='bike'){p='bike'}S.place=p;S.yaw=norm180(S.yaw);S.vy=S.vp=0;S.home=1;S.scrub=null;if(p!=='bike'&&S.e){}tock('detent');D().enter(p);placeCam(D().view(p));$('#plain').hidden=p!=='wheelie';sync()}
const norm180=a=>{a%=TAU;return a>Math.PI?a-TAU:a<-Math.PI?a+TAU:a};
function apart(v){v=v===undefined?(S.e?0:1):v?1:0;if(S.e===v)return;S.e=v;tock(v?'apart':'together');if(S.place==='bike')placeCam(D().view('bike'));sync()}
function setLevel(n){if(n===S.level)return;S.level=n;tock('lock');ringA.forEach((s,i)=>s.t+=[1.9,-2.7,1.256][i]*(i===2?1:1));S.kick=1;sync()}
function preview(v){const a=lv();S.preview=clamp(v,0,4);if(lv()!==a){tock('detent');ringA[0].t+=.35;ringA[1].t-=.5}}
function sync(){$('#apart').textContent=S.e?'Put together':'Take apart';$('#apart').setAttribute('aria-pressed',!!S.e);document.querySelectorAll('#tabs button').forEach((b,i)=>b.setAttribute('aria-pressed',i===S.dir));$('#say').textContent=PLACES.find(p=>p[0]===S.place)[1]+', level '+S.level}
function open(){S.scan={t:0,pos:-9,rev:0};S.place='bike';S.e=0;S.ePinch=null;S.yaw=S.pitch=0;S.home=0;$('#plain').hidden=true;D().start&&D().start();placeCam(D().view('bike'),true);D().enter('bike');for(const e of eIn)e.set(0);tock('scan');if(RM)S.scan=null;sync()}
function pick(i){S.dir=i;$('#apart').style.top='';document.documentElement.dataset.dir=i;resize();open()}

/* ---------- frame ---------- */
S.heat=new Spring(0,40,10);S.haze=new Spring(0,40,12);S.flow=0;S.kick=0;let last=0,frames=0,slow=0;
function frame(ms){requestAnimationFrame(frame);const raw=(ms-last)/1000;last=ms;const dt=clamp(raw,.001,.05);if(document.hidden)return;
  if(S.play)S.t+=dt;feed();now=at(S.t-LAG);if(now)seen=now;shown=null;if(now)for(let i=hist.length-1;i>=0;i--)if(hist[i].t<=S.t-LAG){shown=hist[i];break}
  if(S.ride){calm(dt);return}
  /* spin, wheel, tilt */
  if(!S.drag){S.yaw+=S.vy*dt;S.pitch+=S.vp*dt;const k=Math.exp(-dt*2.6);S.vy*=k;S.vp*=k;if(S.home||Math.abs(S.pitch)>.9){S.pitch*=Math.exp(-dt*(S.home?6:1.5));if(S.home)S.yaw*=Math.exp(-dt*6)}if(S.home&&Math.abs(S.yaw)<.002&&Math.abs(S.pitch)<.002)S.home=0}
  if(!S.wdrag)S.wv*=Math.exp(-dt*.42);if(Math.abs(S.wv)<.05&&!S.wdrag)S.wv=0;S.wheel+=S.wdrag?0:S.wv*dt;const tk=Math.floor(S.wheel/(TAU/18));if(tk!==S.tick){S.tick=tk;tock('spoke')}
  S.tx.step(dt);S.ty.step(dt);ringA.forEach(s=>s.step(dt));const L=lv();S.heat.t=[0,.12,.3,.75,2.2][L]+(now?now.A/60:0)*.5;S.heat.step(dt);S.haze.t=L===4&&!RM?1:0;S.haze.step(dt);S.flow+=dt*(.12+(now?now.A*now.V/2400:0)*1.7);S.kick*=Math.exp(-dt*4);
  if(S.preview!=null&&Math.round(S.preview)===4&&S.level!==4){S.hold=Math.min(1,S.hold+dt/.7);if(S.hold===1&&!S.held){S.held=1;tock('lock')}}else{S.hold=Math.max(0,S.hold-dt*5);S.held=0}
  if(S.scan){S.scan.t+=dt;if(D().scan(S.scan,dt))S.scan=null}
  const f=buildCam(dt);mats(dt);D().step&&D().step(dt);draw(dt,f);cx.setTransform(R2,0,0,R2,0,0);cx.clearRect(0,0,W,H);D().draw(dt);
  if(raw>.03&&frames++>30){if(++slow>40&&R>1.5){R=1.5;slow=0;gl.size(W,H,R)}}else slow=Math.max(0,slow-.3)}
const cs=new Counter(),ca=new Counter();
function calm(dt){cx.setTransform(R2,0,0,R2,0,0);cx.fillStyle='#000';cx.fillRect(0,0,W,H);S.rideA=Math.min(1,(S.rideA||0)+dt/.35);cx.globalAlpha=sm(0,1,S.rideA);const F=D().font,v=now||seen,mph=Math.round(v.mph),big=Math.min(W*.86,H*.52),fs=D().calmSize*big;cs.draw(cx,String(mph),W/2,H*.50,F(fs,D().calmWeight),fs,'#fff','center',dt);T('mph',W/2,H*.50+34,F(24,500),'#c9ced2','center');
  const y=H*.76,p=F(74,D().calmWeight);T(S.level?'+'+S.level:'0',28,y,p,css(D().accent()));T('Level',28,y+26,F(17,500),'#c9ced2');T('96%',W-28,y,p,'#fff','right');T('Battery',W-28,y+26,F(17,500),'#c9ced2','right');T(v.A<.3?'under 0.3 A':v.A.toFixed(v.A<1?1:0)+' A',W/2,H*.76+80,F(28,500),'#c9ced2','center');cx.globalAlpha=1}

/* ---------- touch ---------- */
const pt=new Map();let g0=null,moved=0;
function down(e){const el=$('#over');try{el.setPointerCapture(e.pointerId)}catch{}const p={x:e.offsetX,y:e.offsetY,x0:e.offsetX,y0:e.offsetY,t:performance.now()};pt.set(e.pointerId,p);
  if(S.scan){S.scan=null;D().skip&&D().skip();g0={k:'dead'};return}if(S.ride)return;
  if(pt.size===2){const[a,b]=[...pt.values()];if(g0&&g0.k==='level'){S.preview=null}S.wdrag=false;S.drag=false;g0={k:'pinch',d:Math.hypot(a.x-b.x,a.y-b.y),e:S.e};return}
  moved=0;const h=D().hit(p.x,p.y);g0={k:h||'orbit',id:e.pointerId};
  if(g0.k==='level'){preview(D().levelAt(p.x,p.y))}
  else if(g0.k==='chart'){scrub(p.x,p.y)}
  else if(g0.k==='orbit'){const c=proj(partAt(RA,P.rear)),rr=.318*persp*(cam.span.v/(2*Math.tan(cam.fov.v/2)))/c[2],d=Math.hypot(p.x-c[0],p.y-c[1]);if(d<rr*1.02&&d>rr*.22&&S.place!=='power'){g0.k='wheel';g0.c=c;g0.a=Math.atan2(p.y-c[1],p.x-c[0]);g0.s=(eye[2]>0?-1:1);S.wdrag=true;S.wv=0;g0.tt=performance.now()}else{S.drag=true;S.home=0;S.vy=S.vp=0}}}
function move(e){const p=pt.get(e.pointerId);if(!p||!g0){if(!e.buttons)hover(e);return}const dx=e.offsetX-p.x,dy=e.offsetY-p.y;p.x=e.offsetX;p.y=e.offsetY;const nt=performance.now(),dt=Math.max(.004,(nt-p.t)/1000);p.t=nt;moved=Math.max(moved,Math.hypot(p.x-p.x0,p.y-p.y0));
  if(g0.k==='pinch'){if(pt.size<2)return;const[a,b]=[...pt.values()],r=Math.hypot(a.x-b.x,a.y-b.y)/g0.d;S.ePinch=clamp(g0.e+(r>1?(r-1)*.9:(r-1)*1.7),0,1);return}
  if(g0.k==='level')preview(D().levelAt(p.x,p.y));else if(g0.k==='chart')scrub(p.x,p.y);else if(D().drag&&D().drag(g0.k,p,dx,dy));
  else if(g0.k==='wheel'){const a=Math.atan2(p.y-g0.c[1],p.x-g0.c[0]);let d=norm180(a-g0.a)*g0.s;g0.a=a;S.wheel+=d;S.wv=mix(S.wv,clamp(d/dt,-70,70),.45)}
  else if(g0.k==='orbit'){const q=.0075,c=Math.cos(cam.roll.v),s=Math.sin(cam.roll.v),X=dx*c+dy*s,Y=dy*c-dx*s;const yy=-X*q,pp=Y*q;S.yaw+=yy;S.pitch+=pp;S.vy=mix(S.vy,yy/dt,.35);S.vp=mix(S.vp,pp/dt,.35)}}
function up(e){const p=pt.get(e.pointerId);pt.delete(e.pointerId);if(!p||!g0)return;const k=g0.k;
  if(k==='pinch'){const v=S.ePinch??S.e,n=g0.e?v>.72?1:0:v>.28?1:0;S.ePinch=null;const o=S.e;S.e=1-n;S.e=o;if(n!==o)apart(n);g0=pt.size?{k:'dead'}:null;return}
  if(k==='level'){const n=lv();if(n===4&&S.level!==4&&S.hold<1){S.preview=null;S.say=2.2;tock('detent')}else{S.preview=null;setLevel(n)}S.hold=0}
  else if(k==='chart'){S.scrubEnd=setTimeout(()=>S.scrub=null,900)}
  else if(k&&k.startsWith('go:')){if(moved<14)go(k.slice(3))}
  else if(D().release&&D().release(k,moved,p));
  else if(moved<9&&(k==='orbit'||k==='wheel')){tap(p.x,p.y)}
  S.drag=S.wdrag=false;if(!pt.size)g0=null}
function tap(x,y){let best=null,bd=64;const C=[['battery',[.67,.79,0],P.shell],['controller',[.57,.525,0],P.lid],['power',RA,P.hub],['rides',FA,P.front],['wheelie',[.85,1.06,0],P.bars]];for(const[n,p,i]of C){const q=proj(partAt(p,i)),d=Math.hypot(q[0]-x,q[1]-y);if(d<bd){bd=d;best=n}}if(best&&best!==S.place)go(best);else if(S.place!=='bike')go('bike')}
function hover(e){if(e.pointerType==='mouse'){S.tx.t=(e.offsetX/W-.5)*1.4;S.ty.t=(e.offsetY/H-.5)*1.2}}
let lastPt=null;function scrub(x,y){clearTimeout(S.scrubEnd);const t=D().chartT(x,y);if(t==null)return;let b=null;for(const h of win())if(!b||Math.abs(h.t-t)<Math.abs(b.t-t))b=h;if(b){if(b!==lastPt){tock('scrub');lastPt=b}S.scrub=b}}

/* ---------- start ---------- */
let R2=2;function resize(){const el=$('#stage'),b=el.getBoundingClientRect();W=Math.max(280,b.width);H=Math.max(360,b.height);R=Math.min(devicePixelRatio||1,2.5);R2=Math.min(devicePixelRatio||1,3);gl.size(W,H,R);const o=$('#over');o.width=Math.round(W*R2);o.height=Math.round(H*R2);D().layout();placeCam(D().view(S.place),true)}
