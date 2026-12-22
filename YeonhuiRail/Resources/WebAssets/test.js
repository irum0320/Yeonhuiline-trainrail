'use strict';
const $ = id => document.getElementById(id);
const ctx = document.querySelector('canvas').getContext('2d');
const sunset = location.hash === '#sunset';
if (sunset) document.documentElement.classList.add('sunset');
$('agent').textContent = navigator.userAgent;
let watchId = null;
let latest = null;

// A small, intentionally schematic equirectangular map. No remote tile requests.
const shores = [
  [[-168,66],[-161,71],[-127,70],[-95,76],[-80,73],[-92,57],[-81,52],[-78,62],[-58,53],[-65,45],[-76,40],[-81,25],[-84,30],[-96,28],[-97,21],[-88,21],[-83,11],[-77,8],[-85,8],[-93,16],[-104,19],[-117,32],[-125,44],[-123,53],[-142,60],[-163,55],[-157,62]],
  [[-73,60],[-67,47],[-56,48],[-59,55]], [[-74,78],[-61,83],[-22,82],[-18,72],[-44,59],[-54,64],[-56,75]],
  [[-81,8],[-72,12],[-62,10],[-49,1],[-35,-6],[-41,-19],[-49,-28],[-57,-37],[-64,-43],[-68,-55],[-74,-52],[-74,-28],[-81,-7]],
  [[-17,16],[-11,29],[0,36],[11,37],[17,32],[32,31],[36,20],[44,12],[51,11],[47,3],[41,-3],[39,-18],[31,-24],[27,-34],[18,-35],[12,-22],[13,-7],[8,4],[-8,5]],
  [[-10,36],[-9,44],[0,44],[-5,48],[7,54],[16,55],[24,60],[24,65],[20,61],[11,56],[5,60],[14,68],[32,71],[41,65],[63,67],[75,73],[104,77],[116,72],[143,72],[164,68],[179,66],[168,60],[159,60],[156,50],[151,60],[137,55],[142,47],[133,42],[129,35],[125,38],[122,31],[114,22],[107,21],[108,12],[104,9],[100,14],[102,3],[96,12],[91,22],[87,22],[78,8],[72,19],[62,25],[53,27],[58,21],[48,14],[43,14],[34,30],[26,38],[17,42],[17,38],[7,44],[1,40]],
  [[-8,50],[-6,58],[1,53],[0,50]], [[-23,64],[-19,67],[-13,65]], [[48,-13],[50,-18],[45,-26],[44,-20]],
  [[130,32],[139,37],[144,44],[145,41],[140,34],[134,32]], [[95,5],[109,-7],[115,-9],[105,-9]],
  [[109,3],[118,7],[119,-4],[111,-4]], [[120,18],[125,11],[124,6],[120,12]], [[132,-2],[149,-6],[151,-10],[140,-8]],
  [[113,-22],[123,-15],[131,-12],[137,-16],[142,-10],[153,-26],[149,-37],[139,-36],[132,-32],[115,-35]],
  [[166,-46],[173,-40],[177,-36],[176,-42],[169,-47]], [[144,-40],[149,-41],[147,-44]]
];
function draw(position) {
  const gradient = ctx.createLinearGradient(0,0,0,180);
  gradient.addColorStop(0,sunset?'#362452':'#183995');
  gradient.addColorStop(1,sunset?'#ba5368':'#0986bb');
  ctx.fillStyle=gradient; ctx.fillRect(0,0,360,180);
  for(const [offset,color] of [[2,sunset?'#832c58':'#125782'],[0,sunset?'#ffd48d':'#74dfc2']]) {
    ctx.fillStyle=color;
    for(const shape of shores) {
      ctx.beginPath();
      for(const [lon,lat] of shape) ctx.lineTo(180+lon,90-lat+offset);
      ctx.closePath(); ctx.fill();
    }
  }
  ctx.fillStyle='#d5faff35';
  for(let x=0;x<360;x+=30) ctx.fillRect(x,0,1,180);
  for(let y=0;y<180;y+=30) ctx.fillRect(0,y,360,1);
  if(!position)return;
  const x=Math.min(359,Math.round(180+position.coords.longitude));
  const y=Math.min(179,Math.round(90-position.coords.latitude));
  ctx.fillStyle='#ffffffaa';ctx.fillRect(x,0,1,180);ctx.fillRect(0,y,360,1);
  for(const [radius,color] of [[10,'#132365'],[9,'#ffffff'],[7,'#ff424d'],[3,'#ffffff']]) {
    ctx.beginPath();ctx.arc(x+.5,y+.5,radius,0,Math.PI*2);ctx.fillStyle=color;ctx.fill();
  }
}
function status(text,active=false) {
  $('state').textContent=text;
  $('state').classList.toggle('live',active);
  $('watch').textContent=watchId===null?'구독 시작':'구독 중지';
}
function show(p) {
  latest=p;
  $('error').hidden=true;
  $('lat').textContent=p.coords.latitude.toFixed(6);
  $('lon').textContent=p.coords.longitude.toFixed(6);
  $('acc').textContent=p.coords.accuracy.toFixed(1)+' m';
  $('time').textContent=new Date(p.timestamp).toTimeString().slice(0,8);
  status(watchId===null?'요청 완료':'구독 중',watchId!==null);
  draw(p);
}
function stop() {
  if(watchId!==null) navigator.geolocation.clearWatch(watchId);
  watchId=null;
  status(latest?'구독 중지 · 마지막 위치':'구독 중지');
}
function fail(e) {
  stop();
  status('위치 오류');
  $('error').textContent='위치를 받을 수 없습니다. 위치 권한과 설정을 확인하세요. '+(e.message||'');
  $('error').hidden=false;
}
$('once').onclick=()=>{
  status('요청 중');
  try { navigator.geolocation.getCurrentPosition(show,fail,{timeout:15000}); } catch(e) {fail(e);}
};
$('watch').onclick=()=>{
  if(watchId!==null) {stop();return;}
  try {
    watchId=navigator.geolocation.watchPosition(show,fail);
    status('수신 대기 중');
  } catch(e) {fail(e);}
};
draw(null);
$('watch').click();
