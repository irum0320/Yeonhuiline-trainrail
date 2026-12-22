'use strict';
(()=>{
  const $=id=>document.getElementById(id),plan=window.__railVerify;
  if(!plan){$('verification').textContent='완행렬차의 검증 단계에서 실행하세요.';return;}
  document.body.classList.toggle('night',!!plan.night);
  $('stamp').textContent=new Date().toTimeString().substring(0,8);
  $('plan').textContent=[plan.vpn?'VPN 연결 확인 후 조회':'VPN 사용 안 함 선택',plan.mock?'모의 좌표':'현재 위치',plan.name,plan.pwa?'PWA 모드':'일반 모드'].join(' · ');
  function badge(id,txt,state){$(id).textContent=txt;$(id).className='tag '+state;}
  function row(label,value){
    const node=document.createElement('div');node.className='line';
    const a=document.createElement('span'),b=document.createElement('b');
    a.textContent=label;b.textContent=String(value??'')||'제공 안 됨';node.append(a,b);$('interpreted').append(node);
  }
  // Only a local verifier can finish the check. A timeout, missing value or script error is never success.
  const issues=[];
  function warn(message){issues.push(message);}
  function numeric(address){
    if(typeof address!=='string'||address.length>45)return '';
    if(/^(?:0|[1-9]\d{0,2})(?:\.(?:0|[1-9]\d{0,2})){3}$/.test(address))
      return address.split('.').every(n=>Number(n)<=255)?address:'';
    if(!address.includes(':')||!/^[0-9a-f:.]+$/i.test(address))return '';
    try{return new URL('https://['+address+']/').hostname.slice(1,-1);}catch{return '';}
  }
  async function ip(version){
    const control=new AbortController(),timer=setTimeout(()=>control.abort(),8000);
    try{
      const endpoint=version===4?'https://api.ipify.org/?format=json':'https://api6.ipify.org/?format=json';
      const r=await fetch(endpoint,{signal:control.signal,cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer',redirect:'error'});
      if(!r.ok)throw Error();
      const value=(await r.json()).ip;
      if(!numeric(value)||value.includes(':')!==(version===6))throw Error();
      $('v'+version).textContent=value;return value;
    }catch{
      $('v'+version).textContent=control.signal.aborted?'시간 초과':'조회 불가';return false;
    }finally{clearTimeout(timer);}
  }
  async function network(){
    const wanted=plan.vpn?plan.expectedIp||'':'';
    if(wanted){
      $('expected').hidden=false;$('target').textContent=wanted;
      if(!numeric(wanted)){warn('희망 IP 형식을 확인하세요.');badge('netState','주소 오류','warn');return;}
    }
    // Express does not contact an IP service unless this ride has a target.
    if(plan.silent&&!wanted)return;
    const version=wanted.includes(':')?6:4;
    const requests=plan.silent?[version]:[4,6];
    const result=await Promise.all(requests.map(ip));
    if(wanted){
      const observed=result[requests.indexOf(version)],match=!!observed&&numeric(observed)===numeric(wanted);
      const text=match?'희망 IP와 일치합니다.':observed?'희망 IP 불일치 · 설정 '+wanted+' / 실제 '+observed:
        '희망 IP '+wanted+'를 확인할 수 없습니다. IPv'+version+' 조회에 실패했습니다.';
      badge('netState',match?'희망 IP 일치':observed?'희망 IP 불일치':'조회 실패',match?'ok':'warn');
      $('netMessage').textContent=text;
      if(!match)warn(text);
      return;
    }
    const n=result.filter(Boolean).length;
    badge('netState',n===2?'두 경로 확인':n?'한 경로 확인':'조회 실패',n?'ok':'warn');
    if(n===0){$('netMessage').textContent='외부 IP를 조회할 수 없습니다.';warn($('netMessage').textContent);}
    else $('netMessage').textContent=(plan.vpn?'등록된 희망 IP가 없어 주소 비교를 생략했습니다.':'ipify에서 본 접속 주소입니다.')+
      (n===1?' 한쪽 주소만 조회됐습니다.':'');
  }
  function position(){return new Promise(resolve=>{
    let done=false;
    const finish=()=>{clearTimeout(timer);resolve();};
    const fail=err=>{
      if(done)return;done=true;badge('geoState','위치 확인 실패','warn');
      $('position').textContent=err?.code===1?'위치 권한을 확인하세요.':err?.code===3?'위치 요청 시간이 지났습니다.':'현재 위치를 받을 수 없습니다.';
      warn($('position').textContent);finish();
    };
    const timer=setTimeout(()=>fail({code:3}),12000);
    try{navigator.geolocation.getCurrentPosition(({coords:c})=>{
      if(done)return;
      if(!c||!Number.isFinite(c.latitude)||!Number.isFinite(c.longitude)||Math.abs(c.latitude)>90||Math.abs(c.longitude)>180){fail();return;}
      done=true;
      $('lat').textContent=c.latitude.toFixed(6);$('lon').textContent=c.longitude.toFixed(6);
      $('accuracy').textContent=Number.isFinite(c.accuracy)?'± '+c.accuracy.toFixed(1)+' m':'제공 안 됨';
      if(!plan.mock){badge('geoState','현재 위치 수신','ok');$('position').textContent='기기의 위치 서비스가 알려 준 좌표입니다.';finish();return;}
      const rad=Math.PI/180;
      const hav=Math.sin((c.latitude-plan.lat)*rad/2)**2+Math.cos(c.latitude*rad)*Math.cos(plan.lat*rad)*Math.sin((c.longitude-plan.lon)*rad/2)**2;
      const distance=12742000*Math.asin(Math.min(1,Math.sqrt(hav)));
      const ok=distance<=(plan.jitter?5.1:0.2);
      badge('geoState',ok?'설정 범위 일치':'좌표 차이',''+(ok?'ok':'warn'));
      $('position').textContent='설정값과 '+distance.toFixed(1)+' m 차이'+(plan.jitter?' · 반경 5 m 이동 사용':'');
    if(!ok)warn('모의 위치가 설정 범위를 벗어났습니다. '+$('position').textContent);finish();
    },fail,{timeout:10500,maximumAge:0,enableHighAccuracy:true});}catch{fail();}
  });}
  async function device(){
    const n=navigator,api=n.userAgentData,app=!!(n.standalone||matchMedia('(display-mode: standalone)').matches);
    let h={};
    if(api?.getHighEntropyValues)try{h=await Promise.race([api.getHighEntropyValues(['model','platformVersion','fullVersionList']),new Promise(resolve=>setTimeout(()=>resolve({}),3000))]);}catch{}
    const raw={userAgent:n.userAgent,platform:n.platform,language:n.language,clientHints:api?{platform:api.platform,mobile:api.mobile,brands:api.brands,...h}:null,
      screen:{width:screen.width,height:screen.height,devicePixelRatio},maxTouchPoints:n.maxTouchPoints,
      displayModeStandalone:matchMedia('(display-mode: standalone)').matches,navigatorStandalone:n.standalone??null};
    $('plain').textContent=JSON.stringify(raw,null,2);
    const v=window.describeRailDevice(n.userAgent,h,screen,Number.isInteger(n.maxTouchPoints)?n.maxTouchPoints:null,app,api?.platform||'');
    row('기기 종류',({phone:'휴대폰',tablet:'태블릿',computer:'컴퓨터'})[v.kind]);row('분류 이름',v.name);
    row('운영체제',v.os);row('OS 버전',v.ver);row('브라우저',v.browser);
    const token=n.userAgent.match(/(?:SamsungBrowser|EdgA|Edg|FxiOS|Firefox|Version|Chrome|CriOS)\/[0-9.]+/g);
    const brand=(h.fullVersionList||[]).find(b=>/Samsung|Google Chrome|Android WebView|Microsoft Edge/.test(b.brand));
    if(brand?.version)row('버전 힌트',brand.version);
    if(token?.length)row('UA 표기',token.join(' · '));
    row('독립 실행',v.app?'예':'아니요');
    row('모델',v.model);row('화면',v.screen+' CSS px');row('최대 터치',v.touch==null?'제공 안 됨':v.touch+'점');
    const problems=[],checks=[];
    function compare(label,expected,actual){
      const shown=value=>typeof value==='boolean'?(value?'켜짐':'꺼짐'):value;
      if(expected===actual)checks.push(label);
      else {
        problems.push(label);
        warn(label+(actual==null||actual===''?' 정보를 읽을 수 없습니다.':label==='User-Agent'?' 값이 설정과 다릅니다.':
          ' 불일치 · 설정 '+shown(expected)+' / 실제 '+shown(actual)));
      }
    }
    if(plan.ua)compare('User-Agent',plan.ua,raw.userAgent);
    compare('PWA',!!plan.pwa,app);
    if(plan.model)compare('모델',plan.model,h.model);
    if(plan.version)compare('OS 버전',plan.version,h.platformVersion);
    if(plan.model&&plan.mobile!=null){
      compare('운영체제','Android',api?.platform);
      compare('모바일 표시',plan.mobile,api?.mobile);
    }
    for(const item of plan.brands||[]){
      const measured=h.fullVersionList?.find(x=>x.brand===item.brand);
      compare(item.brand+' 버전',item.version,measured?.version);
    }
    badge('deviceState',problems.length?'차이 또는 미제공':plan.ua?'설정 일치':'기본값 수신',problems.length?'warn':'ok');
    $('compare').textContent=(plan.model?'선택값 · '+plan.model+' / Android '+plan.version+'　':'')+(problems.length?'확인 필요 · '+problems.join(', ')+'  ':'')+(checks.length?'일치 · '+checks.join(', '):'')+
      ' · 기기 종류와 이름은 추정값입니다.';
  }
  Promise.all([network(),position(),device()]).then(()=>{
    const ok=issues.length===0;
    const summary=$('summary');
    summary.hidden=false;summary.className=ok?'ok':'warn';
    summary.textContent=ok?'설정한 항목이 모두 일치합니다.':'확인할 항목이 있습니다.\n'+issues.map(x=>'• '+x).join('\n');
    window.__railResult={ok,issues};
  }).catch(()=>{
    $('summary').hidden=false;$('summary').className='warn';
    $('summary').textContent='검증 결과를 읽을 수 없습니다.';
    window.__railResult={ok:false,issues:[$('summary').textContent]};
  });
})();
