/* ---------- maths ---------- */
const TAU=Math.PI*2, clamp=(v,a,b)=>v<a?a:v>b?b:v, mix=(a,b,t)=>a+(b-a)*t, sm=(a,b,v)=>{v=clamp((v-a)/(b-a),0,1);return v*v*(3-2*v)};
const sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]], add=(a,b)=>[a[0]+b[0],a[1]+b[1],a[2]+b[2]], mul=(a,s)=>[a[0]*s,a[1]*s,a[2]*s];
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2], cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
const norm=a=>{const l=Math.hypot(a[0],a[1],a[2])||1;return[a[0]/l,a[1]/l,a[2]/l]};
function mmul(a,b){const o=new Float32Array(16);for(let c=0;c<4;c++)for(let r=0;r<4;r++)o[c*4+r]=a[r]*b[c*4]+a[4+r]*b[c*4+1]+a[8+r]*b[c*4+2]+a[12+r]*b[c*4+3];return o}
const xf=(m,p)=>[m[0]*p[0]+m[4]*p[1]+m[8]*p[2]+m[12],m[1]*p[0]+m[5]*p[1]+m[9]*p[2]+m[13],m[2]*p[0]+m[6]*p[1]+m[10]*p[2]+m[14],m[3]*p[0]+m[7]*p[1]+m[11]*p[2]+m[15]];
class Spring{constructor(v,k=170,d=24){this.v=v;this.t=v;this.s=0;this.k=k;this.d=d}
  step(dt){const n=Math.max(1,Math.ceil(dt/.008)),h=dt/n;for(let i=0;i<n;i++){this.s+=((this.t-this.v)*this.k-this.s*this.d)*h;this.v+=this.s*h}return this.v}
  set(v){this.v=this.t=v;this.s=0}}
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)/255);
const css=(c,a=1)=>`rgba(${c.map(v=>Math.round(clamp(v,0,1)*255)).join(',')},${a})`;

/* ---------- the bike, in metres: rear axle at x=0, ground at y=0, right side is +z ---------- */
const P={frame:0,shell:1,cells:2,lid:3,board:4,hub:5,stator:6,planet:7,rear:8,front:9,fork:10,bars:11,seat:12,swing:13,crank:14,lamp:15};
const RA=[0,.318,0], FA=[1.168,.308,0], BB=[.47,.315,0];
const B={lines:[],sweeps:[],tri:[]};
/* one line segment: a, b, part, width, light, kind (0 skin, 1 inside, 2 wire) */
const seg=(a,b,p,w=.8,l=.8,k=0)=>B.lines.push([a,b,p,w,l,k]);
const path=(pts,p,w,l,k,closed)=>{for(let i=0;i<pts.length-(closed?0:1);i++)seg(pts[i],pts[(i+1)%pts.length],p,w,l,k)};
const circle=(c,r,n,a0=0,a1=TAU)=>{const o=[],full=Math.abs(a1-a0-TAU)<1e-6;for(let i=0;i<(full?n:n+1);i++){const a=a0+(a1-a0)*i/n;o.push([c[0]+Math.cos(a)*r,c[1]+Math.sin(a)*r,c[2]])}return o};
function sweepMesh(pts,rad,closed,p,k,sides){const n=pts.length,R=[];
  for(let i=0;i<n;i++){const a=pts[closed?(i-1+n)%n:Math.max(0,i-1)],b=pts[closed?(i+1)%n:Math.min(n-1,i+1)],t=norm(sub(b,a));
    let u=Math.abs(t[2])>.9?[1,0,0]:[0,0,1];const s=norm(cross(t,u));u=norm(cross(s,t));const r=typeof rad==='function'?rad(i/(n-1)):rad,ring=[];
    for(let j=0;j<sides;j++){const q=j/sides*TAU,d=add(mul(s,Math.cos(q)),mul(u,Math.sin(q)));ring.push([add(pts[i],mul(d,r)),d])}R.push(ring)}
  for(let i=0;i<n-(closed?0:1);i++)for(let j=0;j<sides;j++){const a=R[i][j],b=R[(i+1)%n][j],c=R[(i+1)%n][(j+1)%sides],d=R[i][(j+1)%sides];B.tri.push([a,b,c,p,k],[a,c,d,p,k])}
  if(!closed)for(const[i,s]of[[0,-1],[n-1,1]]){const t=mul(norm(sub(pts[n-1],pts[0])),s),c=[pts[i],t];for(let j=0;j<sides;j++)B.tri.push([c,[R[i][j][0],t],[R[i][(j+1)%sides][0],t],p,k])}}
/* a tube: solid plus outlines that are worked out each frame from where you look */
function tube(pts,r,p,{w=1.1,l=1,k=0,closed=false,sides=10,mesh=true,ends=true}={}){if(mesh)sweepMesh(pts,r,closed,p,k,sides);B.sweeps.push({pts,r,p,w,l,k,closed});
  if(ends&&!closed)for(const i of[0,pts.length-1]){const t=norm(sub(pts[Math.min(i+1,pts.length-1)],pts[Math.max(0,i-1)])),u=Math.abs(t[2])>.9?[1,0,0]:[0,0,1],s=norm(cross(t,u)),v=cross(s,t),rr=typeof r==='function'?r(i?1:0):r,o=[];
    for(let j=0;j<14;j++){const q=j/14*TAU;o.push(add(pts[i],add(mul(s,Math.cos(q)*rr),mul(v,Math.sin(q)*rr))))}path(o,p,w*.7,l*.7,k,true)}}
const disc=(c,r,h,p,o)=>tube([[c[0],c[1],c[2]-h],[c[0],c[1],c[2]+h]],r,p,{sides:36,...o});
function round(poly,r,n=4){const o=[];poly.forEach((q,i)=>{const a=poly[(i-1+poly.length)%poly.length],b=poly[(i+1)%poly.length],A=norm([a[0]-q[0],a[1]-q[1],0]),C=norm([b[0]-q[0],b[1]-q[1],0]),R=Math.min(q[2]??r,Math.hypot(a[0]-q[0],a[1]-q[1])*.45,Math.hypot(b[0]-q[0],b[1]-q[1])*.45);
  for(let j=0;j<=n;j++){const t=j/n,s=1-t;o.push([q[0]+A[0]*R*s*s+C[0]*R*t*t,q[1]+A[1]*R*s*s+C[1]*R*t*t])}});return o}
function block(poly,h,bev,p,{r=.012,k=0,w=1,l=.95,z=0,cap=true}={}){const q=round(poly,r),n=q.length;let cx=0,cy=0;q.forEach(v=>{cx+=v[0]/n;cy+=v[1]/n});
  const ins=q.map((v,i)=>{const a=q[(i-1+n)%n],b=q[(i+1)%n],t=norm([b[0]-a[0],b[1]-a[1],0]);let N=[t[1],-t[0]];if((v[0]-cx)*N[0]+(v[1]-cy)*N[1]<0)N=[-N[0],-N[1]];return{v,N,i:[v[0]-N[0]*bev,v[1]-N[1]*bev]}});
  const lay=[[-h,'i'],[-h+bev,'v'],[h-bev,'v'],[h,'i']];
  for(let s=0;s<3;s++)for(let i=0;i<n;i++){const j=(i+1)%n,pt=(o,e)=>[[o[e[1]][0],o[e[1]][1],z+e[0]],norm([o.N[0],o.N[1],s===0?-.9:s===2?.9:0])],a=pt(ins[i],lay[s]),b=pt(ins[j],lay[s]),c=pt(ins[j],lay[s+1]),d=pt(ins[i],lay[s+1]);B.tri.push([a,b,c,p,k],[a,c,d,p,k])}
  if(cap)for(const s of[-1,1]){const c=[[cx,cy,z+s*h],[0,0,s]];for(let i=0;i<n;i++)B.tri.push([c,[[...ins[i].i,z+s*h],[0,0,s]],[[...ins[(i+1)%n].i,z+s*h],[0,0,s]],p,k])}
  for(const s of[-1,1]){path(ins.map(o=>[...o.i,z+s*h]),p,w,l,k,true);path(ins.map(o=>[...o.v,z+s*(h-bev)]),p,w*.7,l*.45,k,true)}
  for(let i=2;i<n;i+=5)seg([...ins[i].v,z-h+bev],[...ins[i].v,z+h-bev],p,w*.7,l*.5,k)}
(function build(){
  /* wheels: 20 x 5 rear, 20 x 4.5 front, 36 spokes */
  for(const[c,p,R,t]of[[RA,P.rear,.318,.06],[FA,P.front,.308,.055]]){
    const major=R-t;tube(circle(c,major,56),t,p,{closed:true,w:1.5,l:1,sides:12});
    for(const z of[-.034,.034]){path(circle([c[0],c[1],z],.203,48),p,.8,.75,0,true);path(circle([c[0],c[1],z*.8],.19,48),p,.6,.5,0,true)}
    tube(circle(c,.197,40),.012,p,{closed:true,w:.01,l:0,sides:6});
    for(let i=0;i<44;i++){const a=i/44*TAU;for(const s of[-1,1]){const f=q=>{const m=major+Math.cos(q)*t*1.01,b=a+(s>0?.035:0)+Math.abs(q)*.05;return[c[0]+Math.cos(b)*m,c[1]+Math.sin(b)*m,s*Math.sin(q)*t*1.01]};path([f(.12),f(.55),f(.95)],p,.7,.5,0)}}
    for(let i=0;i<36;i++){const a=i/36*TAU,s=i%2?1:-1,o=(i%4<2?.42:-.42),h=p===P.rear?.082:.03;seg([c[0]+Math.cos(a+o)*h,c[1]+Math.sin(a+o)*h,s*.042],[c[0]+Math.cos(a)*.192,c[1]+Math.sin(a)*.192,s*.01],p,.55,.5,0)}}
  disc(FA,.028,.05,P.front,{sides:20});
  for(const[c,r,z,p]of[[FA,.1015,-.062,P.front],[RA,.09,-.066,P.rear]]){path(circle([c[0],c[1],z],r,48),p,.9,.8,0,true);path(circle([c[0],c[1],z],r*.76,48),p,.6,.5,0,true);for(let i=0;i<18;i++){const a=i/18*TAU;seg([c[0]+Math.cos(a)*r*.78,c[1]+Math.sin(a)*r*.78,z],[c[0]+Math.cos(a+.16)*r*.97,c[1]+Math.sin(a+.16)*r*.97,z],p,.5,.4)}}
  /* geared hub motor: shell, stator with 18 teeth, three planets */
  disc(RA,.088,.052,P.hub,{w:1.4});for(const z of[-.052,.052]){for(const r of[.07,.046,.024])path(circle([0,RA[1],z*1.01],r,40),P.hub,.7,.6,0,true);for(let i=0;i<9;i++){const a=i/9*TAU;path(circle([Math.cos(a)*.058,RA[1]+Math.sin(a)*.058,z*1.02],.004,6),P.hub,.6,.6,0,true)}}
  for(const z of[-.022,.022]){path(circle([0,RA[1],z],.072,54),P.stator,.9,.9,1,true);path(circle([0,RA[1],z],.036,36),P.stator,.8,.8,1,true)}
  for(let i=0;i<18;i++){const a=i/18*TAU,q=(r,d,z)=>[Math.cos(a+d)*r,RA[1]+Math.sin(a+d)*r,z];for(let j=0;j<4;j++){const r=.044+j*.006,d=.05+.012*j;path([q(r,-d,.024),q(r,d,.024),q(r,d,-.024),q(r,-d,-.024)],P.stator,.7,.95,1,true)}path([q(.068,-.13,.022),q(.068,.13,.022),q(.068,.13,-.022),q(.068,-.13,-.022)],P.stator,.7,.6,1,true)}
  for(let i=0;i<3;i++){const a=i/3*TAU+.5,c=[Math.cos(a)*.036,RA[1]+Math.sin(a)*.036,.038],o=[];for(let j=0;j<44;j++){const r=j%4<2?.0195:.017;o.push([c[0]+Math.cos(j/44*TAU)*r,c[1]+Math.sin(j/44*TAU)*r,c[2]])}path(o,P.planet,.8,1,1,true);path(circle(c,.007,12),P.planet,.7,.8,1,true)}
  {const o=[];for(let j=0;j<48;j++){const r=j%4<2?.0165:.014;o.push([Math.cos(j/48*TAU)*r,RA[1]+Math.sin(j/48*TAU)*r,.038])}path(o,P.planet,.8,1,1,true)}
  tube([[0,RA[1],-.1],[0,RA[1],.1]],.009,P.swing,{sides:10});
  /* frame */
  const H0=[.93,.79,0],H1=[.885,.895,0];tube([H0,H1],.029,P.frame,{w:1.2});
  tube([[.925,.80,0],[.80,.60,0],[.585,.385,0],[.47,.33,0]],.029,P.frame,{w:1.3});
  tube([[.90,.855,0],[.70,.695,0],[.47,.655,0]],.022,P.frame,{w:1.1});
  tube([[.47,.34,0],[.455,.50,0],[.45,.665,0]],.022,P.frame,{w:1.1});
  for(const s of[-1,1]){tube([[.46,.655,s*.03],[.30,.715,s*.058],[.05,.765,s*.058]],.012,P.frame,{w:.9,l:.85,sides:8});tube([[.45,.52,s*.03],[.27,.715,s*.055]],.010,P.frame,{w:.8,l:.8,sides:8});}
  disc(BB,.03,.045,P.frame,{sides:20});
  /* swingarm and piggyback coil shock */
  for(const s of[-1,1])tube([[.435,.39,s*.05],[.30,.372,s*.092],[.0,.318,s*.097]],.017,P.swing,{w:1.1});
  tube([[.345,.385,-.09],[.345,.385,.09]],.013,P.swing,{w:.9,sides:8});
  {const a=[.335,.40,0],b=[.425,.61,0],d=sub(b,a),n=norm(d),s=norm(cross(n,[0,0,1])),o=[];tube([a,add(a,mul(d,.45))],.011,P.swing,{w:.8,sides:8});tube([add(a,mul(d,.5)),b],.020,P.swing,{w:.9,sides:10});
   for(let i=0;i<=110;i++){const t=i/110,q=t*TAU*7;o.push(add(add(a,mul(d,.08+.8*t)),add(mul(s,Math.cos(q)*.03),[0,0,Math.sin(q)*.03])))}path(o,P.swing,1,.9,0);tube([add(b,[-.045,-.10,0]),add(b,[-.035,.0,0])],.015,P.swing,{w:.8,sides:8})}
  /* tank battery and its cells: 13 rows of 4 across, 21700 size */
  block([[.50,.705,.02],[.52,.815,.03],[.60,.855,.05],[.80,.885,.04],[.862,.865,.03],[.835,.795,.03],[.735,.715,.02]],.082,.024,P.shell,{w:1.3,r:.02});
  path([[.56,.80,.083],[.76,.832,.083],[.80,.812,.083],[.735,.755,.083],[.56,.738,.083]],P.shell,.7,.5,0,true);path([[.56,.80,-.083],[.76,.832,-.083],[.80,.812,-.083],[.735,.755,-.083],[.56,.738,-.083]],P.shell,.7,.5,0,true);
  for(let i=0;i<13;i++)for(let j=0;j<4;j++){const x=.527+i*.0232+(j%2)*.0116,y=.726+j*.0235+(i*.0012),lim=x>.74?(x-.74)*1.05:0;if(y-.012<.716+lim||y>.80+(x-.5)*.17||x>.835)continue;for(const z of[-.036,.036])path(circle([x,y,z],.0105,10),P.cells,.7,.9,1,true);seg([x-.0105,y,-.036],[x-.0105,y,.036],P.cells,.5,.45,1);seg([x+.0105,y,-.036],[x+.0105,y,.036],P.cells,.5,.45,1)}
  /* controller: cast case with fins, board inside */
  const C0=[[.505,.45],[.505,.60],[.64,.60],[.64,.45]];block(C0,.034,.006,P.lid,{w:1.1,r:.01});for(let i=0;i<8;i++){const y=.466+i*.0168;seg([.515,y,.0345],[.63,y,.0345],P.lid,.6,.5);seg([.515,y,-.0345],[.63,y,-.0345],P.lid,.6,.5)}
  path([[.512,.457,0],[.633,.457,0],[.633,.593,0],[.512,.593,0]],P.board,.9,1,1,true);for(let i=0;i<6;i++){const x=.522+i*.0185;path([[x,.565,.001],[x+.012,.565,.001],[x+.012,.585,.001],[x,.585,.001]],P.board,.7,.9,1,true);seg([x+.006,.565,.001],[x+.006,.548,.001],P.board,.6,.7,1)}
  path([[.555,.50,.002],[.585,.50,.002],[.585,.53,.002],[.555,.53,.002]],P.board,.9,1,1,true);for(let i=0;i<8;i++){const q=.503+i*.0034;seg([.549,q,.002],[.555,q,.002],P.board,.5,.7,1);seg([.585,q,.002],[.591,q,.002],P.board,.5,.7,1)}for(const x of[.525,.612])path(circle([x,.475,.004],.011,14),P.board,.8,.9,1,true);
  for(let i=0;i<5;i++)path([[.592,.505+i*.005,.001],[.606,.505+i*.005,.001],[.612,.548,.001]],P.board,.5,.5,1);
  /* seat */
  block([[.035,.775,.015],[.03,.812,.02],[.10,.832,.05],[.36,.822,.06],[.475,.83,.03],[.492,.80,.02],[.485,.765,.015]],.092,.022,P.seat,{w:1.2});for(let i=0;i<7;i++){const x=.10+i*.05;path([[x,.78,.093],[x+.012,.815,.088],[x+.016,.829,.05],[x+.016,.829,-.05],[x+.012,.815,-.088],[x,.78,-.093]],P.seat,.55,.4)}
  /* inverted fork */
  for(const s of[-1,1]){const u=norm([-.40,.915,0]),a=[1.168,.308,s*.082],b=[1.125,.345,s*.082],top=add(b,mul(u,.485));tube([a,b,add(b,mul(u,.17))],.0165,P.fork,{w:1,sides:10});tube([add(b,mul(u,.15)),top],.026,P.fork,{w:1.2,sides:12});seg(add(b,mul(u,.44)),[.935,.79,0],P.fork,.8,.6)}
  for(const y of[.785,.70]){const x=y>.75?.938:.975;tube([[x+.0,y,-.085],[x-.012,y+.004,0],[x,y,.085]],.013,P.fork,{w:.9,sides:8})}
  tube([[1.168,.308,-.095],[1.168,.308,.095]],.010,P.fork,{sides:10});
  /* bars and screen */
  tube([[.882,.90,0],[.872,.945,0]],.021,P.bars,{sides:10});
  tube([[.80,1.115,-.35],[.835,1.12,-.19],[.875,.955,-.075],[.876,.95,0],[.875,.955,.075],[.835,1.12,.19],[.80,1.115,.35]],.012,P.bars,{w:1.1,sides:8});
  tube([[.845,1.085,-.105],[.845,1.085,.105]],.009,P.bars,{w:.8,sides:8});for(const s of[-1,1]){tube([[.823,1.118,s*.235],[.80,1.115,s*.35]],.0165,P.bars,{w:1,sides:10});tube([[.84,1.112,s*.2],[.88,1.085,s*.25],[.868,1.075,s*.33]],.005,P.bars,{w:.7,l:.8,sides:6})}
  disc([.845,1.10,0],.024,.032,P.bars,{sides:16});
  /* lamp, plate, fenders */
  tube([[1.0,.862,0],[1.035,.850,0]],.056,P.lamp,{w:1.1,sides:24});{const n=norm([.035,-.012,0]),s=[.324,.946,0];for(const r of[.042,.02]){const o=[];for(let j=0;j<28;j++){const q=j/28*TAU;o.push(add([1.037,.849,0],add(mul(s,Math.cos(q)*r),[0,0,Math.sin(q)*r])))}path(o,P.lamp,.7,.8,0,true)}}
  path([[.985,.935,-.05],[.985,.935,.05],[1.01,.86,.085],[1.02,.79,.055],[1.02,.79,-.055],[1.01,.86,-.085]],P.lamp,1,.8,0,true);
  for(const[c,R,a0,a1]of[[RA,.348,.55,1.95],[FA,.336,.75,2.35]]){for(const z of[-.052,0,.052])path(circle([c[0],c[1],z],R-Math.abs(z)*.18,22,a0,a1),P.lamp,z?.9:.6,z?.8:.4);for(const a of[a0,a1])seg([c[0]+Math.cos(a)*(R-.01),c[1]+Math.sin(a)*(R-.01),-.052],[c[0]+Math.cos(a)*(R-.01),c[1]+Math.sin(a)*(R-.01),.052],P.lamp,.9,.8)}
  /* cranks and chain */
  {const c=[BB[0],BB[1],.066],o=[];for(let j=0;j<144;j++){const r=j%4<2?.0745:.0705;o.push([c[0]+Math.cos(j/144*TAU)*r,c[1]+Math.sin(j/144*TAU)*r,c[2]])}path(o,P.crank,.8,.8,0,true);path(circle(c,.055,36),P.crank,.6,.5,0,true);
   for(let i=0;i<5;i++){const a=i/5*TAU;seg([c[0]+Math.cos(a)*.018,c[1]+Math.sin(a)*.018,c[2]],[c[0]+Math.cos(a)*.055,c[1]+Math.sin(a)*.055,c[2]],P.crank,.8,.6)}
   for(const s of[-1,1]){const e=[BB[0]+s*.12,BB[1]-s*.035,s*.088];tube([[BB[0],BB[1],s*.08],e],.010,P.crank,{w:.9,sides:8});block([[e[0]-.05,e[1]-.008],[e[0]-.05,e[1]+.008],[e[0]+.05,e[1]+.008],[e[0]+.05,e[1]-.008]],.045,.004,P.crank,{r:.006,w:.8,l:.8,z:s*.14})}
   seg([0,RA[1]+.034,.066],[BB[0],BB[1]+.0745,.066],P.crank,.9,.6);seg([0,RA[1]-.034,.066],[BB[0],BB[1]-.0745,.066],P.crank,.9,.6);path(circle([0,RA[1],.066],.034,32),P.crank,.8,.7,0,true)}
})();
/* the power wire: battery, controller, motor */
const WIRE=(()=>{const k=[[.66,.76,0],[.60,.70,.03],[.575,.60,.02],[.572,.52,.004],[.53,.455,.03],[.44,.40,.055],[.30,.392,.108],[.12,.352,.112],[.03,.33,.10],[0,.318,.04]],o=[];for(let i=0;i<k.length-1;i++){const a=k[Math.max(0,i-1)],b=k[i],c=k[i+1],d=k[Math.min(k.length-1,i+2)];for(let j=0;j<8;j++){const t=j/8,t2=t*t,t3=t2*t;o.push([0,1,2].map(q=>.5*(2*b[q]+(c[q]-a[q])*t+(2*a[q]-5*b[q]+4*c[q]-d[q])*t2+(3*b[q]-a[q]-3*c[q]+d[q])*t3)))}}o.push(k[k.length-1]);return o})();

/* ---------- WebGL ---------- */
const VS_LINE=`#version 300 es
precision highp float;layout(location=0)in vec2 q;layout(location=1)in vec3 a;layout(location=2)in vec3 b;layout(location=3)in vec4 c;layout(location=4)in vec4 col;layout(location=5)in vec2 lt;
uniform mat4 VP;uniform mat4 M[17];uniform vec2 res;uniform float px,glow,haze,time,bias;uniform float dim[17];uniform vec3 tint,tint2;
out float d;out float hw;out vec3 bp;out vec4 C;flat out float kind;
vec3 hz(vec3 p){float r=length(p.xy-vec2(0.,.318));float k=haze*smoothstep(.62,.0,r)*smoothstep(-.1,.35,p.y-.2);return p+vec3(sin(p.y*70.-time*13.),sin(p.x*60.+time*9.)*.6,cos(p.y*55.-time*11.))*.0055*k;}
void main(){int i=int(c.x+.5);vec4 wa=M[i]*vec4(a,1.),wb=M[i]*vec4(b,1.);wa.xyz=hz(wa.xyz);wb.xyz=hz(wb.xyz);vec4 A=VP*wa,E=VP*wb;float n=.06;
 float ta=0.,tb=1.;if(A.w<n&&E.w<n){gl_Position=vec4(2.,2.,2.,1.);return;}if(A.w<n){ta=(n-A.w)/(E.w-A.w);}if(E.w<n){tb=(n-A.w)/(E.w-A.w);}
 vec4 A2=mix(A,E,ta),E2=mix(A,E,tb);vec2 sa=A2.xy/A2.w*res*.5,sb=E2.xy/E2.w*res*.5,t=sb-sa;float L=length(t);t=L>1e-4?t/L:vec2(1.,0.);vec2 m=vec2(-t.y,t.x);
 hw=max(c.y,.01)*px*.5;float o=hw+1.+glow*px;vec4 p=mix(A2,E2,q.x);vec2 s=(q.x*2.-1.)*t*min(o,1.5*px)+m*q.y*o;p.xy+=s/res*2.*p.w;p.z-=bias*p.w;
 d=q.y*o;bp=mix(a,b,mix(ta,tb,q.x));kind=c.w;C=vec4(col.rgb*(c.w>.5&&c.w<1.5?tint2:tint),col.a*mix(lt.x,lt.y,mix(ta,tb,q.x))*c.z*dim[i]);gl_Position=p;}`;
const FS_COMMON=`uniform vec4 scan;uniform vec3 cut;uniform vec3 scanCol;
bool gone(vec3 p,float k){return k<.5&&cut.x>.5&&p.x<cut.y&&p.z>cut.z;}
float sc(vec3 p){return scan.x<.5?p.x*scan.z:scan.x<1.5?p.y*scan.z:p.z*scan.z;}`;
const FS_LINE=`#version 300 es
precision highp float;in float d;in float hw;in vec3 bp;in vec4 C;flat in float kind;out vec4 o;uniform float glow,px,add;
${FS_COMMON}
void main(){if(gone(bp,kind))discard;float e=scan.y-sc(bp);if(e<0.)discard;float k=clamp(hw+.5-abs(d),0.,1.)*min(1.,hw*2.);float g=glow>0.?exp(-abs(d)/(px*glow*.30))*.42:0.;float h=exp(-e*scan.w);
 vec3 c=mix(C.rgb,scanCol,clamp(h,0.,1.));float a=(k+g)*(C.a+h*1.2);if(a<.003)discard;o=vec4(c*a,add>.5?0.:min(a,1.));}`;
const VS_MESH=`#version 300 es
precision highp float;layout(location=0)in vec3 p;layout(location=1)in vec3 n;layout(location=2)in vec2 k;uniform mat4 VP;uniform mat4 M[17];out vec3 N;out vec3 W;out vec3 bp;flat out float part;flat out float kind;
void main(){int i=int(k.x+.5);vec4 w=M[i]*vec4(p,1.);W=w.xyz;N=mat3(M[i])*n;bp=p;part=k.x;kind=k.y;gl_Position=VP*w;}`;
const FS_MESH=`#version 300 es
precision highp float;in vec3 N;in vec3 W;in vec3 bp;flat in float part;flat in float kind;out vec4 o;uniform vec3 eye,L1,hot,face;uniform float metal,heat,reveal;
${FS_COMMON}
vec3 base(int i){if(i==8||i==9)return vec3(.030,.032,.035);if(i==5||i==14)return vec3(.42,.43,.44);if(i==10)return vec3(.30,.30,.29);if(i==12)return vec3(.05,.045,.042);if(i==1)return vec3(.075,.08,.088);if(i==3)return vec3(.26,.27,.28);if(i==11||i==13)return vec3(.13,.135,.14);return vec3(.10,.105,.112);}
void main(){vec3 p0=bp;if(gone(bp,kind))discard;if(scan.y-sc(bp)<0.)discard;vec3 v=normalize(eye-W),n=normalize(N);if(dot(n,v)<0.)n=-n;
 if(metal<.5){float f=pow(1.-dot(n,v),3.);o=vec4(face+f*face*1.6,1.);return;}
 int i=int(part+.5);vec3 b=base(i),r=reflect(-v,n);float rough=(i==8||i==9||i==12)?6.:46.;float ndl=max(dot(n,L1),0.);float s=pow(max(dot(r,L1),0.),rough);
 float band=smoothstep(.12,.0,abs(r.y-.32))*.55+smoothstep(.5,.0,abs(r.y+.55))*.10;float f=pow(1.-dot(n,v),4.);float mt=(i==8||i==9||i==12)?.12:1.;
 vec3 c=b*(.42+ndl*1.7)+(b*1.1+.05)*(s*2.2+band*1.8)*mt+vec3(.55,.62,.70)*f*.42;float q=exp(-dot(W-vec3(0.,.318,0.),W-vec3(0.,.318,0.))*16.);c+=hot*heat*q*(.25+f*1.4+ndl*.2);if(cut.x>.5&&p0.x<cut.y&&kind<.5)c*=.30;o=vec4(c*reveal,1.);}`;
const VS_TEX=`#version 300 es
precision highp float;layout(location=0)in vec2 q;uniform mat4 VP;uniform vec3 O,U,V;out vec2 t;void main(){t=vec2(q.x,q.y*.5+.5);gl_Position=VP*vec4(O+U*t.x+V*(1.-t.y),1.);}`;
const FS_TEX=`#version 300 es
precision highp float;in vec2 t;uniform sampler2D T;uniform float al;out vec4 o;void main(){o=texture(T,t)*al;}`;
class GL{
  constructor(cv){this.cv=cv;const g=this.g=cv.getContext('webgl2',{antialias:true,alpha:false,powerPreference:'high-performance'});if(!g)throw Error('no webgl2');
    const prog=(v,f)=>{const p=g.createProgram();for(const[t,s]of[[g.VERTEX_SHADER,v],[g.FRAGMENT_SHADER,f]]){const h=g.createShader(t);g.shaderSource(h,s);g.compileShader(h);if(!g.getShaderParameter(h,g.COMPILE_STATUS))throw Error(g.getShaderInfoLog(h));g.attachShader(p,h)}g.linkProgram(p);if(!g.getProgramParameter(p,g.LINK_STATUS))throw Error(g.getProgramInfoLog(p));const u={};for(let i=0;i<g.getProgramParameter(p,g.ACTIVE_UNIFORMS);i++){const n=g.getActiveUniform(p,i).name;u[n.replace('[0]','')]=g.getUniformLocation(p,n)}return{p,u}};
    this.line=prog(VS_LINE,FS_LINE);this.mesh=prog(VS_MESH,FS_MESH);this.tex=prog(VS_TEX,FS_TEX);
    this.quad=g.createBuffer();g.bindBuffer(g.ARRAY_BUFFER,this.quad);g.bufferData(g.ARRAY_BUFFER,new Float32Array([0,-1,1,-1,0,1,1,1]),g.STATIC_DRAW);
    const n=B.lines.length,s=new Float32Array(n*16);B.lines.forEach((l,i)=>s.set([...l[0],...l[1],l[2],l[3],l[4],l[5],1,1,1,1,1,1],i*16));this.nS=n;this.sB=g.createBuffer();g.bindBuffer(g.ARRAY_BUFFER,this.sB);g.bufferData(g.ARRAY_BUFFER,s,g.STATIC_DRAW);this.sV=this.lineVao(this.sB);
    this.cap=7000;this.dyn=new Float32Array(this.cap*16);this.dB=g.createBuffer();g.bindBuffer(g.ARRAY_BUFFER,this.dB);g.bufferData(g.ARRAY_BUFFER,this.dyn.byteLength,g.DYNAMIC_DRAW);this.dV=this.lineVao(this.dB);
    const m=new Float32Array(B.tri.length*24);B.tri.forEach((t,i)=>{for(let j=0;j<3;j++)m.set([...t[j][0],...t[j][1],t[3],t[4]],i*24+j*8)});this.nT=B.tri.length*3;const mb=g.createBuffer();this.mV=g.createVertexArray();g.bindVertexArray(this.mV);g.bindBuffer(g.ARRAY_BUFFER,mb);g.bufferData(g.ARRAY_BUFFER,m,g.STATIC_DRAW);[[0,3,0],[1,3,12],[2,2,24]].forEach(([l,c,o])=>{g.enableVertexAttribArray(l);g.vertexAttribPointer(l,c,g.FLOAT,false,32,o)});
    this.qV=g.createVertexArray();g.bindVertexArray(this.qV);g.bindBuffer(g.ARRAY_BUFFER,this.quad);g.enableVertexAttribArray(0);g.vertexAttribPointer(0,2,g.FLOAT,false,0,0);
    this.T=g.createTexture();g.bindTexture(g.TEXTURE_2D,this.T);for(const[k,v]of[[g.TEXTURE_MIN_FILTER,g.LINEAR],[g.TEXTURE_MAG_FILTER,g.LINEAR],[g.TEXTURE_WRAP_S,g.CLAMP_TO_EDGE],[g.TEXTURE_WRAP_T,g.CLAMP_TO_EDGE]])g.texParameteri(g.TEXTURE_2D,k,v);
    this.M=new Float32Array(17*16);this.dim=new Float32Array(17).fill(1);this.nD=0;this.nOver=0}
  lineVao(buf){const g=this.g,v=g.createVertexArray();g.bindVertexArray(v);g.bindBuffer(g.ARRAY_BUFFER,this.quad);g.enableVertexAttribArray(0);g.vertexAttribPointer(0,2,g.FLOAT,false,0,0);g.bindBuffer(g.ARRAY_BUFFER,buf);[[1,3,0],[2,3,12],[3,4,24],[4,4,40],[5,2,56]].forEach(([l,c,o])=>{g.enableVertexAttribArray(l);g.vertexAttribPointer(l,c,g.FLOAT,false,64,o);g.vertexAttribDivisor(l,1)});return v}
  /* add a moving line */
  put(a,b,p,w,l,k,c,al=1,l0=1,l1=1){if(this.nD>=this.cap)return;const o=this.nD++*16,d=this.dyn;d[o]=a[0];d[o+1]=a[1];d[o+2]=a[2];d[o+3]=b[0];d[o+4]=b[1];d[o+5]=b[2];d[o+6]=p;d[o+7]=w;d[o+8]=l;d[o+9]=k;d[o+10]=c[0];d[o+11]=c[1];d[o+12]=c[2];d[o+13]=al;d[o+14]=l0;d[o+15]=l1}
  size(w,h,r){this.cv.width=Math.round(w*r);this.cv.height=Math.round(h*r);this.px=r}
}
